//! Settings: `~/.config/filigrane/fili-sidecar.toml` (optional), then the command line.

use serde::Deserialize;
use std::path::PathBuf;

#[derive(Debug, Clone, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Config {
    /// TCP port of the page and the signalling, UDP port of the media.
    pub port: u16,
    /// Size of the virtual output in pixels, "WIDTHxHEIGHT".
    pub size: String,
    /// Scale of the virtual output (2 for a tablet held at arm's length).
    pub scale: f64,
    /// Where the output goes next to the focused one: right, left, above, below.
    pub side: String,
    /// Refresh rate of the virtual output in Hz.
    pub refresh: u32,
    /// Encoder quantizer (lower = better and heavier), used by the constant-QP encoders.
    pub qp: u32,
    /// Bitrate in kbit/s, used by the encoders that have one.
    pub bitrate: u32,
    /// Seconds between two keyframes when nothing asks for one.
    pub keyframe_interval: u32,
    /// Name of the niri output.
    pub output: String,
    /// Show a copy of the focused screen instead of a screen of its own (`--mirror`).
    pub mirror: bool,
}

impl Default for Config {
    fn default() -> Self {
        Config {
            port: 7300,
            size: "2048x1536".into(),
            scale: 2.0,
            side: "right".into(),
            refresh: 60,
            qp: 24,
            bitrate: 20000,
            keyframe_interval: 4,
            output: "SIDECAR-1".into(),
            mirror: false,
        }
    }
}

impl Config {
    pub fn load() -> Result<Config, String> {
        let path = config_dir().join("fili-sidecar.toml");
        match std::fs::read_to_string(&path) {
            Ok(text) => toml::from_str(&text).map_err(|e| format!("{}: {e}", path.display())),
            Err(_) => Ok(Config::default()),
        }
    }

    pub fn dimensions(&self) -> Result<(u16, u16), String> {
        let (w, h) = self.size.split_once('x').ok_or_else(|| format!("bad size {:?}, expected WIDTHxHEIGHT", self.size))?;
        let parse = |s: &str| s.trim().parse::<u16>().ok().filter(|v| *v >= 320);
        match (parse(w), parse(h)) {
            (Some(w), Some(h)) => Ok((w & !1, h & !1)),
            _ => Err(format!("bad size {:?}", self.size)),
        }
    }

    /// Applies `--mirror`, `--size`, `--scale`, `--side`, `--port` from the command line.
    pub fn apply_args(&mut self, args: &[String]) -> Result<(), String> {
        let mut it = args.iter();
        while let Some(flag) = it.next() {
            let mut value = || it.next().cloned().ok_or_else(|| format!("{flag} needs a value"));
            match flag.as_str() {
                "--mirror" => self.mirror = true,
                "--size" => self.size = value()?,
                "--scale" => self.scale = value()?.parse().map_err(|_| "bad --scale".to_string())?,
                "--side" => self.side = value()?,
                "--port" => self.port = value()?.parse().map_err(|_| "bad --port".to_string())?,
                other => return Err(format!("unknown option {other}")),
            }
        }
        if !["right", "left", "above", "below"].contains(&self.side.as_str()) {
            return Err(format!("bad side {:?}: right, left, above or below", self.side));
        }
        if !(0.5..=4.0).contains(&self.scale) {
            return Err(format!("bad scale {}", self.scale));
        }
        self.dimensions()?;
        Ok(())
    }
}

fn config_dir() -> PathBuf {
    std::env::var_os("XDG_CONFIG_HOME").map(PathBuf::from).unwrap_or_else(|| home().join(".config")).join("filigrane")
}

pub fn home() -> PathBuf {
    std::env::var_os("HOME").map(PathBuf::from).unwrap_or_else(|| "/".into())
}

/// `$XDG_RUNTIME_DIR/fili-sidecar`: state of the running daemon.
pub fn runtime_dir() -> PathBuf {
    std::env::var_os("XDG_RUNTIME_DIR").map(PathBuf::from).unwrap_or_else(std::env::temp_dir).join("fili-sidecar")
}

/// `~/.local/state/filigrane/fili-sidecar`: the log.
pub fn state_dir() -> PathBuf {
    std::env::var_os("XDG_STATE_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home().join(".local/state"))
        .join("filigrane/fili-sidecar")
}
