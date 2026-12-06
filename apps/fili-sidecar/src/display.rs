//! The virtual display of one session: niri output, screen cast, encoder and virtual pointer. Made when a device's
//! offer is accepted and dropped when it leaves, so that nothing changes on the desktop while nobody watches
//! (the pointer cannot wander onto an output no device shows, a panel cannot open there).

use std::sync::mpsc::{self, Sender};

use crate::config::Config;
use crate::input::{InputEvent, Pointer};
use crate::video::{Video, VideoEvent};
use crate::{niri, screencast};

pub struct Display {
    output: String,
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
        niri::create(cfg)?;
        // From here on, Drop removes the output again whatever fails next.
        let mut d = Display { output: cfg.output.clone(), cursor, video: None, cast: None, input: None };
        let cast = screencast::record_monitor(&cfg.output, cursor)?;
        eprintln!("fili-sidecar: output {} on, PipeWire node {}", cfg.output, cast.node_id);
        d.video = Some(Video::start(cast.node_id, cfg, frames, wake)?);
        d.cast = Some(cast);
        let (w, h) = cfg.dimensions()?;
        let pointer = Pointer::new(&cfg.output, (w as f64 / cfg.scale, h as f64 / cfg.scale))?;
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
        niri::remove(&self.output);
        eprintln!("fili-sidecar: output {} off", self.output);
    }
}
