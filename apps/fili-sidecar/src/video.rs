//! Capture and encoding: `PipeWire` node of niri's screen cast -> H.264 access units (Annex B).
//!
//! VA path (zero copy): niri offers only `BGRx` dmabufs (DRM `XR24`), and the Intel VA driver does not list `XR24`
//! for `vapostproc`. The same bytes are `AR24` with the alpha ignored, so a probe on `vapostproc`'s sink pad
//! answers the caps queries with the `XR24` twins of what it accepts, and relabels the caps event as `AR24`.

use gstreamer as gst;
use gstreamer::prelude::*;
use gstreamer_app as gst_app;
use std::sync::mpsc::Sender;
use std::sync::{Arc, Mutex};
use std::time::Instant;

use crate::config::Config;

pub struct Frame {
    pub data: Vec<u8>,
    /// Capture time in 90 kHz ticks.
    pub rtp_time: u64,
    pub at: Instant,
    /// From the frame taken for conversion and encoding to the encoded frame at the sink.
    pub encode: Option<std::time::Duration>,
}

pub enum VideoEvent {
    Frame(Frame),
    Error(String),
}

pub struct Video {
    pipeline: gst::Pipeline,
    sink: gst_app::AppSink,
}

fn has(name: &str) -> bool {
    gst::ElementFactory::find(name).is_some()
}

/// The encoder `Video::start` picks (same order), or why there is none.
pub fn encoder_name() -> Result<&'static str, String> {
    gst::init().map_err(|e| format!("gstreamer: {e}"))?;
    for needed in ["pipewiresrc", "h264parse"] {
        if !has(needed) {
            return Err(format!("gstreamer element {needed} missing (packages gstreamer1-pipewire, gst-plugins-bad1)"));
        }
    }
    let va = has("vapostproc");
    Ok(if va && has("vah264lpenc") {
        "vah264lpenc"
    } else if va && has("vah264enc") {
        "vah264enc"
    } else if has("x264enc") {
        "x264enc"
    } else {
        return Err("no H.264 encoder: install gst-plugins-bad1 (VA-API) or gst-plugins-ugly1 (x264)".into());
    })
}

impl Video {
    /// `notify` is called after each event is queued (wakes the WebRTC loop).
    // one linear sequence of steps; splitting it would scatter the flow
    #[allow(clippy::too_many_lines)]
    pub fn start(
        node_id: u32,
        cfg: &Config,
        tx: Sender<VideoEvent>,
        notify: impl Fn() + Send + Sync + Clone + 'static,
    ) -> Result<Video, String> {
        gst::init().map_err(|e| format!("gstreamer: {e}"))?;
        for needed in ["pipewiresrc", "h264parse"] {
            if !has(needed) {
                return Err(format!("gstreamer element {needed} missing (packages gstreamer1-pipewire, gst-plugins-bad1)"));
            }
        }
        let gop = (cfg.refresh * cfg.keyframe_interval).max(1);
        let src = format!("pipewiresrc name=src path={node_id} do-timestamp=true keepalive-time=500");
        let tail = "h264parse config-interval=-1 \
                    ! video/x-h264,stream-format=byte-stream,alignment=au \
                    ! appsink name=sink sync=false max-buffers=8 drop=false";
        let leaky = "queue name=q max-size-buffers=1 max-size-bytes=0 max-size-time=0 leaky=downstream";
        let va = has("vapostproc");
        let (_encoder, desc) = if va && has("vah264lpenc") {
            (
                "vah264lpenc",
                format!(
                    "{src} ! video/x-raw(memory:DMABuf),format=DMA_DRM ! {leaky} ! vapostproc name=pp \
                     ! video/x-raw(memory:VAMemory),format=NV12 \
                     ! vah264lpenc rate-control=cqp qpi={qp} qpp={qp} qpb={qp} b-frames=0 ref-frames=1 \
                       key-int-max={gop} target-usage=6 \
                     ! video/x-h264,profile=high ! {tail}",
                    qp = cfg.qp
                ),
            )
        } else if va && has("vah264enc") {
            (
                "vah264enc",
                format!(
                    "{src} ! video/x-raw(memory:DMABuf),format=DMA_DRM ! {leaky} ! vapostproc name=pp \
                     ! video/x-raw(memory:VAMemory),format=NV12 \
                     ! vah264enc rate-control=cbr bitrate={br} b-frames=0 ref-frames=1 key-int-max={gop} \
                       target-usage=6 \
                     ! video/x-h264,profile=high ! {tail}",
                    br = cfg.bitrate
                ),
            )
        } else if has("x264enc") {
            (
                "x264enc",
                format!(
                    "{src} ! {leaky} ! videoconvert ! video/x-raw,format=I420 \
                     ! x264enc tune=zerolatency speed-preset=ultrafast bitrate={br} key-int-max={gop} \
                       bframes=0 ! video/x-h264,profile=constrained-baseline ! {tail}",
                    br = cfg.bitrate
                ),
            )
        } else {
            return Err("no H.264 encoder: install gst-plugins-bad1 (VA-API) or gst-plugins-ugly1 (x264)".into());
        };
        eprintln!("fili-sidecar: pipeline: {desc}");

        let pipeline = gst::parse::launch(&desc)
            .map_err(|e| format!("pipeline: {e}"))?
            .downcast::<gst::Pipeline>()
            .map_err(|_| "pipeline: not a pipeline".to_string())?;
        if std::env::var_os("FILI_SIDECAR_TRACE").is_some() {
            trace_buffers(&pipeline);
        }
        if let Some(pp) = pipeline.by_name("pp") {
            relabel_xr24(&pp)?;
        }
        let sink = pipeline.by_name("sink").and_then(|e| e.downcast::<gst_app::AppSink>().ok()).ok_or("pipeline: no appsink")?;

        let t0 = Instant::now();
        // When the last frame left the leaky queue (taken for conversion and encoding), for the latency log. The
        // encoder holds no frame (FILI_SIDECAR_TRACE: one out per one in, 1-5 ms) but drops the very first, so the
        // output goes with the latest input rather than with a queue of them.
        let entered = Arc::new(Mutex::new(None::<Instant>));
        if let Some(pad) = pipeline.by_name("q").and_then(|q| q.static_pad("src")) {
            let entered = entered.clone();
            pad.add_probe(gst::PadProbeType::BUFFER, move |_, _| {
                if let Ok(mut t) = entered.lock() {
                    *t = Some(Instant::now());
                }
                gst::PadProbeReturn::Ok
            });
        }
        let frame_tx = tx.clone();
        let frame_notify = notify.clone();
        sink.set_callbacks(
            gst_app::AppSinkCallbacks::builder()
                .new_sample(move |sink| {
                    let sample = sink.pull_sample().map_err(|_| gst::FlowError::Eos)?;
                    let Some(buffer) = sample.buffer() else { return Ok(gst::FlowSuccess::Ok) };
                    let Ok(map) = buffer.map_readable() else { return Ok(gst::FlowSuccess::Ok) };
                    // RTP time from the wall clock: niri's frames come on damage, and pipewiresrc's keepalive
                    // repeats a buffer with its old timestamp (two frames must never share an RTP time).
                    let at = Instant::now();
                    let encode = entered.lock().ok().and_then(|mut t| t.take()).map(|t| at - t);
                    let frame = Frame {
                        encode,
                        data: map.as_slice().to_vec(),
                        rtp_time: u64::try_from(at.duration_since(t0).as_micros() * 9 / 100).unwrap_or(u64::MAX),
                        at,
                    };
                    if frame_tx.send(VideoEvent::Frame(frame)).is_err() {
                        return Err(gst::FlowError::Flushing);
                    }
                    frame_notify();
                    Ok(gst::FlowSuccess::Ok)
                })
                .build(),
        );

        // Errors of the pipeline end the session.
        let bus = pipeline.bus().ok_or("pipeline: no bus")?;
        std::thread::spawn(move || {
            for msg in bus.iter_timed(gst::ClockTime::NONE) {
                match msg.view() {
                    gst::MessageView::Error(e) => {
                        let text = format!("{} ({})", e.error(), e.debug().unwrap_or_default());
                        let _ = tx.send(VideoEvent::Error(text));
                        notify();
                        break;
                    }
                    gst::MessageView::Eos(_) => {
                        let _ = tx.send(VideoEvent::Error("end of stream".into()));
                        notify();
                        break;
                    }
                    _ => {}
                }
            }
        });

        pipeline.set_state(gst::State::Playing).map_err(|e| format!("pipeline: {e}"))?;
        Ok(Video { pipeline, sink })
    }

    /// Asks the encoder for a keyframe (new viewer, picture loss).
    pub fn request_keyframe(&self) {
        let event = gstreamer_video::UpstreamForceKeyUnitEvent::builder().all_headers(true).build();
        if let Some(pad) = self.sink.static_pad("sink") {
            pad.push_event(event);
        }
    }
}

impl Drop for Video {
    fn drop(&mut self) {
        let _ = self.pipeline.set_state(gst::State::Null);
    }
}

/// Makes `vapostproc` take niri's `XR24` dmabufs as `AR24`.
fn relabel_xr24(pp: &gst::Element) -> Result<(), String> {
    let pad = pp.static_pad("sink").ok_or("vapostproc: no sink pad")?;
    let accepted = pad.query_caps(None);
    let mut offered = gst::Caps::new_empty();
    {
        let offered = offered.get_mut().unwrap();
        for (s, features) in accepted.iter_with_features() {
            if !features.contains("memory:DMABuf") {
                continue;
            }
            let formats: Vec<String> = match s.get::<gst::List>("drm-format") {
                Ok(list) => list.iter().filter_map(|v| v.get::<String>().ok()).collect(),
                Err(_) => s.get::<String>("drm-format").map(|f| vec![f]).unwrap_or_default(),
            };
            let twins: Vec<String> = formats
                .iter()
                .filter_map(|f| f.strip_prefix("AR24").map(|rest| format!("XR24{rest}")))
                .chain(formats.iter().filter(|f| f.starts_with("XR24")).cloned())
                .collect();
            if twins.is_empty() {
                continue;
            }
            let mut s = s.to_owned();
            s.set("drm-format", gst::List::new(twins));
            offered.append_structure_full(s, Some(features.to_owned()));
        }
    }
    if offered.is_empty() {
        return Err("vapostproc accepts no AR24/XR24 dmabuf".into());
    }
    eprintln!("fili-sidecar: dmabuf formats offered to niri: {offered}");

    pad.add_probe(gst::PadProbeType::QUERY_DOWNSTREAM | gst::PadProbeType::EVENT_DOWNSTREAM, move |_, info| {
        match &mut info.data {
            Some(gst::PadProbeData::Query(q)) => match q.view_mut() {
                gst::QueryViewMut::Caps(c) => {
                    let result = match c.filter() {
                        Some(filter) => filter.intersect_with_mode(&offered, gst::CapsIntersectMode::First),
                        None => offered.clone(),
                    };
                    c.set_result(&result);
                    gst::PadProbeReturn::Handled
                }
                gst::QueryViewMut::AcceptCaps(a) => {
                    // Only the XR24 caps are ours to answer; vapostproc checks the relabelled AR24 itself.
                    let xr24 = a.caps().iter().any(|s| s.get::<String>("drm-format").is_ok_and(|f| f.starts_with("XR24")));
                    if !xr24 {
                        return gst::PadProbeReturn::Ok;
                    }
                    let ok = a.caps().can_intersect(&offered);
                    a.set_result(ok);
                    gst::PadProbeReturn::Handled
                }
                _ => gst::PadProbeReturn::Ok,
            },
            Some(gst::PadProbeData::Event(ev)) => {
                if let gst::EventView::Caps(c) = ev.view() {
                    let mut caps = c.caps().to_owned();
                    let mut changed = false;
                    for s in caps.make_mut().iter_mut() {
                        if let Ok(f) = s.get::<String>("drm-format")
                            && let Some(rest) = f.strip_prefix("XR24")
                        {
                            s.set("drm-format", format!("AR24{rest}"));
                            changed = true;
                        }
                        // niri announces a variable rate (0/1), which the encoders refuse: use the maximum.
                        if s.get::<gst::Fraction>("framerate").is_ok_and(|f| f.numer() == 0) {
                            let max = s.get::<gst::Fraction>("max-framerate").unwrap_or(gst::Fraction::new(60, 1));
                            s.set("framerate", max);
                            changed = true;
                        }
                    }
                    if changed {
                        *ev = gst::event::Caps::new(&caps);
                    }
                }
                gst::PadProbeReturn::Ok
            }
            _ => gst::PadProbeReturn::Ok,
        }
    });
    Ok(())
}

/// `FILI_SIDECAR_TRACE=1`: prints when each buffer leaves each element (latency hunting).
fn trace_buffers(pipeline: &gst::Pipeline) {
    let t0 = Instant::now();
    for el in pipeline.iterate_elements().into_iter().flatten() {
        let name = el.name().to_string();
        if let Some(pad) = el.static_pad("src") {
            pad.add_probe(gst::PadProbeType::BUFFER, move |_, info| {
                if let Some(gst::PadProbeData::Buffer(b)) = &info.data {
                    let ms = t0.elapsed().as_secs_f64() * 1000.0;
                    eprintln!("trace {ms:>9.1} ms {name} size={}", b.size());
                }
                gst::PadProbeReturn::Ok
            });
        }
    }
}
