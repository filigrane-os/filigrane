//! `fili-sidecar receive URL`: the native receiver, for a Linux laptop next to the host. Same protocol as the page
//! (offer to `/offer`, receive-only H.264 track, data channel `input`), without a browser: VA-API decoding into a
//! full-screen waylandsink, no jitter buffer (frames go to the decoder as they complete), pointer from the
//! window's navigation events.

use std::io::{Read, Write};
use std::net::{SocketAddr, TcpStream, ToSocketAddrs, UdpSocket};
use std::sync::mpsc;
use std::time::{Duration, Instant};

use gstreamer as gst;
use gstreamer::prelude::*;
use gstreamer_app as gst_app;
use gstreamer_video::NavigationEvent;
use str0m::change::{SdpAnswer, SdpPendingOffer};
use str0m::channel::ChannelId;
use str0m::media::{Direction, KeyframeRequestKind, MediaKind, Mid};
use str0m::net::{Protocol, Receive};
use str0m::{Candidate, Event, IceConnectionState, Input, Output, Rtc};

/// The parts of a pairing address `http://HOST:PORT/#CODE`.
fn parse_url(url: &str) -> Result<(String, String), String> {
    let rest = url.strip_prefix("http://").ok_or("the address must start with http://")?;
    let (host, code) = rest.split_once("/#").ok_or("the address has no pairing code (#…)")?;
    if code.is_empty() || host.is_empty() {
        return Err("incomplete address".into());
    }
    let host = if host.contains(':') { host.to_string() } else { format!("{host}:7300") };
    Ok((host, code.to_string()))
}

/// POST of the offer, the answer from the body (HTTP/1.1, one request per connection).
fn post_offer(host: &str, code: &str, body: &[u8]) -> Result<Vec<u8>, String> {
    let addr = host.to_socket_addrs().map_err(|e| format!("{host}: {e}"))?.next().ok_or("no address")?;
    let mut s = TcpStream::connect_timeout(&addr, Duration::from_secs(5)).map_err(|e| format!("{host}: {e}"))?;
    s.set_read_timeout(Some(Duration::from_secs(10))).ok();
    let head = format!(
        "POST /offer?t={code} HTTP/1.1\r\nHost: {host}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
        body.len()
    );
    s.write_all(head.as_bytes()).and_then(|_| s.write_all(body)).map_err(|e| e.to_string())?;
    let mut resp = Vec::new();
    s.read_to_end(&mut resp).map_err(|e| e.to_string())?;
    let split = resp.windows(4).position(|w| w == b"\r\n\r\n").ok_or("bad HTTP reply")?;
    let status = String::from_utf8_lossy(&resp[..split]).lines().next().unwrap_or("").to_string();
    let body = resp[split + 4..].to_vec();
    match status.split(' ').nth(1) {
        Some("200") => Ok(body),
        Some("403") => Err("wrong or old pairing code (Disconnect changes it): take the address again".into()),
        Some("409") => Err(format!("busy: {}", String::from_utf8_lossy(&body).trim())),
        _ => Err(format!("host refused the offer: {status}")),
    }
}

/// The local address that routes to the host (a host candidate on it).
fn local_ip_towards(host: SocketAddr) -> Result<std::net::IpAddr, String> {
    let s = UdpSocket::bind(("0.0.0.0", 0)).map_err(|e| e.to_string())?;
    s.connect(host).map_err(|e| format!("no route to {host}: {e}"))?;
    Ok(s.local_addr().map_err(|e| e.to_string())?.ip())
}

struct Decoder {
    pipeline: gst::Pipeline,
    src: gst_app::AppSrc,
    /// Push to the sink (parse + decode), summed over the frames since the last log: (frames, total, max).
    lat: std::sync::Arc<std::sync::Mutex<(u32, Duration, Duration)>>,
}

impl Decoder {
    /// `input` gets the pointer of the window, as the page's messages.
    fn start(input: mpsc::Sender<String>) -> Result<Decoder, String> {
        gst::init().map_err(|e| format!("gstreamer: {e}"))?;
        let has = |n: &str| gst::ElementFactory::find(n).is_some();
        let decode = if has("vah264dec") {
            "vah264dec"
        } else if has("avdec_h264") {
            "avdec_h264 ! videoconvert"
        } else if has("openh264dec") {
            "openh264dec ! videoconvert"
        } else {
            return Err("no H.264 decoder: install gst-plugins-bad1 (VA-API) or gst-libav".into());
        };
        // FILI_SIDECAR_SINK: another sink for tests (fakesink), the window otherwise.
        let sink = std::env::var("FILI_SIDECAR_SINK").unwrap_or_else(|_| "waylandsink fullscreen=true".into());
        let desc = format!(
            "appsrc name=src is-live=true format=time do-timestamp=true \
               caps=video/x-h264,stream-format=byte-stream,alignment=au \
             ! h264parse ! {decode} ! {sink} name=sink sync=false"
        );
        let pipeline = gst::parse::launch(&desc)
            .map_err(|e| format!("pipeline: {e}"))?
            .downcast::<gst::Pipeline>()
            .map_err(|_| "pipeline: not a pipeline".to_string())?;
        let src = pipeline.by_name("src").and_then(|e| e.downcast::<gst_app::AppSrc>().ok()).ok_or("pipeline: no appsrc")?;
        if let Some(pad) = pipeline.by_name("sink").and_then(|s| s.static_pad("sink")) {
            let size = std::sync::Arc::new(std::sync::Mutex::new((0f64, 0f64)));
            pad.add_probe(gst::PadProbeType::EVENT_UPSTREAM | gst::PadProbeType::EVENT_DOWNSTREAM, move |_, info| {
                let Some(gst::PadProbeData::Event(ev)) = &info.data else { return gst::PadProbeReturn::Ok };
                if let gst::EventView::Caps(c) = ev.view() {
                    if let Ok(v) = gstreamer_video::VideoInfo::from_caps(c.caps()) {
                        *size.lock().unwrap() = (v.width() as f64, v.height() as f64);
                    }
                } else if ev.type_() == gst::EventType::Navigation {
                    let (w, h) = *size.lock().unwrap();
                    if let Some(msg) = NavigationEvent::parse(ev).ok().and_then(|n| input_message(&n, w, h)) {
                        let _ = input.send(msg);
                    }
                }
                gst::PadProbeReturn::Ok
            });
        }
        // appsrc stamps each frame with the running time of its push; the decoder keeps it.
        let lat = std::sync::Arc::new(std::sync::Mutex::new((0u32, Duration::ZERO, Duration::ZERO)));
        if let Some(sink) = pipeline.by_name("sink")
            && let Some(pad) = sink.static_pad("sink")
        {
            let lat = lat.clone();
            pad.add_probe(gst::PadProbeType::BUFFER, move |pad, info| {
                if let (Some(gst::PadProbeData::Buffer(b)), Some(el)) = (&info.data, pad.parent_element())
                    && let (Some(now), Some(pts)) = (el.current_running_time(), b.pts())
                    && now >= pts
                {
                    let d = Duration::from_nanos((now - pts).nseconds());
                    let mut l = lat.lock().unwrap();
                    l.0 += 1;
                    l.1 += d;
                    l.2 = l.2.max(d);
                }
                gst::PadProbeReturn::Ok
            });
        }
        pipeline.set_state(gst::State::Playing).map_err(|e| format!("pipeline: {e}"))?;
        Ok(Decoder { pipeline, src, lat })
    }

    /// "decode A ms (max B)" since the last call.
    fn take_latency(&self) -> Option<String> {
        let mut l = self.lat.lock().ok()?;
        let line = (l.0 > 0)
            .then(|| format!("decode {:.1} ms (max {:.1})", l.1.as_secs_f64() * 1000.0 / l.0 as f64, l.2.as_secs_f64() * 1000.0));
        *l = (0, Duration::ZERO, Duration::ZERO);
        line
    }

    fn push(&self, data: Vec<u8>) {
        let _ = self.src.push_buffer(gst::Buffer::from_mut_slice(data));
    }

    /// The pipeline's error, if it stopped (window closed, decoder failure).
    fn error(&self) -> Option<String> {
        let bus = self.pipeline.bus()?;
        while let Some(msg) = bus.pop() {
            match msg.view() {
                gst::MessageView::Error(e) => return Some(e.error().to_string()),
                gst::MessageView::Eos(_) => return Some("end of stream".into()),
                _ => {}
            }
        }
        None
    }
}

impl Drop for Decoder {
    fn drop(&mut self) {
        let _ = self.pipeline.set_state(gst::State::Null);
    }
}

/// A navigation event of the window as a message of the page (`input.rs`): coordinates are video pixels.
fn input_message(n: &NavigationEvent, w: f64, h: f64) -> Option<String> {
    if w <= 0.0 || h <= 0.0 {
        return None;
    }
    let norm = |x: f64, y: f64| ((x / w).clamp(0.0, 1.0), (y / h).clamp(0.0, 1.0));
    let button = |b: i32| match b {
        2 => "m",
        3 => "r",
        _ => "l",
    };
    Some(match n {
        NavigationEvent::MouseMove { x, y, .. } => {
            let (x, y) = norm(*x, *y);
            format!(r#"{{"t":"m","x":{x:.5},"y":{y:.5}}}"#)
        }
        NavigationEvent::MouseButtonPress { button: b, .. } => format!(r#"{{"t":"d","b":"{}"}}"#, button(*b)),
        NavigationEvent::MouseButtonRelease { button: b, .. } => format!(r#"{{"t":"u","b":"{}"}}"#, button(*b)),
        // One wheel step = 15 logical pixels at scale 2 (libinput's step), as a fraction of the output.
        NavigationEvent::MouseScroll { delta_x, delta_y, .. } => {
            format!(r#"{{"t":"s","dx":{:.5},"dy":{:.5},"w":true}}"#, -delta_x * 30.0 / w, -delta_y * 30.0 / h)
        }
        _ => return None,
    })
}

pub fn run(args: &[String]) -> Result<(), String> {
    let url = args.first().ok_or("usage: fili-sidecar receive http://HOST:PORT/#CODE")?;
    let (host, code) = parse_url(url)?;
    let host_addr = host.to_socket_addrs().map_err(|e| format!("{host}: {e}"))?.next().ok_or("no address")?;
    let ip = local_ip_towards(host_addr)?;
    let sock = UdpSocket::bind((ip, 0)).map_err(|e| format!("udp: {e}"))?;
    let local = sock.local_addr().map_err(|e| e.to_string())?;

    let mut rtc =
        Rtc::builder().clear_codecs().enable_h264(true).set_stats_interval(Some(Duration::from_secs(5))).build(Instant::now());
    rtc.add_local_candidate(Candidate::host(local, "udp").map_err(|e| e.to_string())?);
    let mut api = rtc.sdp_api();
    let mid = api.add_media(MediaKind::Video, Direction::RecvOnly, None, None, None);
    let channel = api.add_channel("input".into());
    let (offer, pending): (_, SdpPendingOffer) = api.apply().ok_or("no offer")?;
    let body = serde_json::to_vec(&offer).map_err(|e| e.to_string())?;
    let answer: SdpAnswer = serde_json::from_slice(&post_offer(&host, &code, &body)?).map_err(|e| format!("answer: {e}"))?;
    rtc.sdp_api().accept_answer(pending, answer).map_err(|e| format!("answer: {e}"))?;
    eprintln!("fili-sidecar: offer answered by {host}, connecting from {local}");

    let (input_tx, input_rx) = mpsc::channel();
    let decoder = Decoder::start(input_tx)?;
    let mut s = Receiver { rtc, mid, channel, open: false, keyframe_asked: None, frames: 0, frames_logged: 0, rtt: None };
    let mut buf = vec![0u8; 65536];
    let mut last_stats = Instant::now();
    loop {
        // Latency every 10 s, as the page does: network round trip and decoding (no jitter buffer here).
        if last_stats.elapsed() >= Duration::from_secs(10) {
            last_stats = Instant::now();
            let rtt = s.rtt.map(|d| format!("rtt {} ms, ", d.as_millis())).unwrap_or_default();
            let dec = decoder.take_latency().unwrap_or_default();
            eprintln!("fili-sidecar: stats: {rtt}{dec}, {} frames", s.frames - s.frames_logged);
            s.frames_logged = s.frames;
        }
        let timeout = s.drive(&sock, &decoder)?;
        if let Some(e) = decoder.error() {
            return Err(format!("video: {e}"));
        }
        while let Ok(msg) = input_rx.try_recv() {
            s.send(&msg);
        }
        // Short waits: the window's pointer comes through a channel, not through the socket.
        let wait = timeout.saturating_duration_since(Instant::now()).clamp(Duration::from_millis(1), Duration::from_millis(4));
        sock.set_read_timeout(Some(wait)).map_err(|e| e.to_string())?;
        match sock.recv_from(&mut buf) {
            Ok((n, source)) => {
                if let Ok(r) = Receive::new(Protocol::Udp, source, local, &buf[..n]) {
                    let _ = s.rtc.handle_input(Input::Receive(Instant::now(), r));
                }
            }
            Err(e) if matches!(e.kind(), std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut) => {
                let _ = s.rtc.handle_input(Input::Timeout(Instant::now()));
            }
            Err(e) => return Err(format!("udp: {e}")),
        }
        if !s.rtc.is_alive() {
            eprintln!("fili-sidecar: disconnected");
            return Ok(());
        }
    }
}

struct Receiver {
    rtc: Rtc,
    mid: Mid,
    channel: ChannelId,
    open: bool,
    keyframe_asked: Option<Instant>,
    frames: u64,
    frames_logged: u64,
    rtt: Option<Duration>,
}

impl Receiver {
    fn send(&mut self, msg: &str) {
        if self.open
            && let Some(mut ch) = self.rtc.channel(self.channel)
        {
            let _ = ch.write(false, msg.as_bytes());
        }
    }

    fn ask_keyframe(&mut self) {
        if self.keyframe_asked.is_some_and(|t| t.elapsed() < Duration::from_millis(500)) {
            return;
        }
        if let Some(mut w) = self.rtc.writer(self.mid) {
            let _ = w.request_keyframe(None, KeyframeRequestKind::Pli);
            self.keyframe_asked = Some(Instant::now());
        }
    }

    /// Runs str0m until it waits; the time of its next timeout.
    fn drive(&mut self, sock: &UdpSocket, decoder: &Decoder) -> Result<Instant, String> {
        loop {
            match self.rtc.poll_output().map_err(|e| e.to_string())? {
                Output::Timeout(t) => return Ok(t),
                Output::Transmit(t) => {
                    let _ = sock.send_to(&t.contents, t.destination);
                }
                Output::Event(ev) => match ev {
                    Event::IceConnectionStateChange(IceConnectionState::Disconnected) => self.rtc.disconnect(),
                    Event::Connected => eprintln!("fili-sidecar: connected"),
                    Event::ChannelOpen(id, _) if id == self.channel => {
                        self.open = true;
                        let name = std::fs::read_to_string("/etc/hostname").unwrap_or_default();
                        let name = name.trim().replace('"', "");
                        self.send(&format!(
                            r#"{{"t":"h","name":"{} (Linux)"}}"#,
                            if name.is_empty() { "fili-sidecar" } else { &name }
                        ));
                    }
                    Event::MediaIngressStats(st) => {
                        if st.rtt.is_some() {
                            self.rtt = st.rtt;
                        }
                    }
                    Event::MediaData(d) => {
                        if !d.contiguous {
                            self.ask_keyframe();
                        }
                        self.frames += 1;
                        if self.frames == 1 {
                            eprintln!("fili-sidecar: first frame");
                        }
                        decoder.push(d.data.to_vec());
                    }
                    _ => {}
                },
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pairing_address() {
        assert_eq!(parse_url("http://192.0.2.10:7300/#abc").unwrap(), ("192.0.2.10:7300".into(), "abc".into()));
        assert_eq!(parse_url("http://host/#abc").unwrap(), ("host:7300".into(), "abc".into()));
        assert!(parse_url("http://192.0.2.10:7300/").is_err());
        assert!(parse_url("https://192.0.2.10:7300/#abc").is_err());
    }

    #[test]
    fn navigation_to_page_messages() {
        let m =
            NavigationEvent::MouseMove { x: 1024.0, y: 384.0, modifier_state: gstreamer_video::NavigationModifierType::empty() };
        assert_eq!(input_message(&m, 2048.0, 1536.0).unwrap(), r#"{"t":"m","x":0.50000,"y":0.25000}"#);
        let p = NavigationEvent::MouseButtonPress {
            button: 3,
            x: 0.0,
            y: 0.0,
            modifier_state: gstreamer_video::NavigationModifierType::empty(),
        };
        assert_eq!(input_message(&p, 2048.0, 1536.0).unwrap(), r#"{"t":"d","b":"r"}"#);
        assert!(input_message(&m, 0.0, 0.0).is_none());
    }
}
