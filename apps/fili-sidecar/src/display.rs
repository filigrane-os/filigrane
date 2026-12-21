//! The display of one session: niri output (a virtual one, or the focused screen when mirroring), screen cast,
//! encoder and virtual pointer. Made when a device's
//! offer is accepted and dropped when it leaves, so that nothing changes on the desktop while nobody watches
//! (the pointer cannot wander onto an output no device shows, a panel cannot open there).

use std::sync::mpsc::{self, Sender};

use crate::config::Config;
use crate::input::{InputEvent, Pointer};
use crate::video::{Video, VideoEvent};
use crate::{niri, screencast};

pub struct Display {
    /// The virtual output made for this session; none when a real screen is copied.
    output: Option<String>,
    /// The pointer is in the picture (else the device draws its own).
    pub cursor: bool,
    video: Option<Video>,
    cast: Option<screencast::Cast>,
    input: Option<Sender<InputEvent>>,
}

impl Display {
    pub fn open(
        cfg: &Config,
        cursor: bool,
        frames: Sender<VideoEvent>,
        wake: impl Fn() + Send + Sync + Clone + 'static,
    ) -> Result<Display, String> {
        let (source, logical, made) = if cfg.mirror {
            let (name, logical) = niri::mirrored(&cfg.output)?;
            (name, logical, None)
        } else {
            let (w, h) = cfg.dimensions()?;
            niri::create(cfg)?;
            (cfg.output.clone(), (f64::from(w) / cfg.scale, f64::from(h) / cfg.scale), Some(cfg.output.clone()))
        };
        // From here on, Drop removes the virtual output again whatever fails next.
        let mut d = Display { output: made, cursor, video: None, cast: None, input: None };
        let cast = screencast::record_monitor(&source, cursor)?;
        eprintln!("fili-sidecar: output {source} on, PipeWire node {}", cast.node_id);
        d.video = Some(Video::start(cast.node_id, cfg, frames, wake)?);
        d.cast = Some(cast);
        let pointer = Pointer::new(&source, logical)?;
        let (tx, rx) = mpsc::channel();
        std::thread::spawn(move || pointer.run(rx));
        d.input = Some(tx);
        Ok(d)
    }

    pub fn request_keyframe(&self) {
        if let Some(v) = &self.video {
            v.request_keyframe();
        }
    }

    pub fn input(&self, ev: InputEvent) {
        if let Some(tx) = &self.input {
            let _ = tx.send(ev);
        }
    }
}

impl Drop for Display {
    fn drop(&mut self) {
        // Pointer thread, encoder, cast, then the output (its windows go back to the other screens).
        self.input = None;
        self.video = None;
        self.cast = None;
        if let Some(output) = &self.output {
            niri::remove(output);
            eprintln!("fili-sidecar: output {output} off");
        }
    }
}
