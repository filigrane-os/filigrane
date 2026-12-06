//! The virtual output, through `niri msg` (fili-niri carries the virtual-output patch).

use crate::config::Config;
use std::process::Command;

fn niri(args: &[&str]) -> Result<String, String> {
    let out = Command::new("niri").arg("msg").args(args).output().map_err(|e| format!("niri msg: {e}"))?;
    if out.status.success() {
        Ok(String::from_utf8_lossy(&out.stdout).into_owned())
    } else {
        let err = String::from_utf8_lossy(&out.stderr);
        Err(format!("niri msg {}: {}", args.join(" "), err.trim()))
    }
}

pub fn outputs() -> Result<serde_json::Value, String> {
    let text = niri(&["-j", "outputs"])?;
    serde_json::from_str(&text).map_err(|e| format!("niri outputs: {e}"))
}

pub fn has_output(name: &str) -> bool {
    outputs().map(|o| o.get(name).is_some()).unwrap_or(false)
}

/// Creates the output, sets its scale and puts it next to the focused output.
pub fn create(cfg: &Config) -> Result<(), String> {
    let (w, h) = cfg.dimensions()?;
    if has_output(&cfg.output) {
        remove(&cfg.output);
    }
    let anchor = anchor_output(&cfg.output)?;
    niri(&[
        "create-virtual-output",
        "--name",
        &cfg.output,
        "--width",
        &w.to_string(),
        "--height",
        &h.to_string(),
        "--refresh-rate",
        &cfg.refresh.to_string(),
    ])
    .map_err(|e| {
        if e.contains("unrecognized subcommand") {
            "this niri cannot create virtual outputs (fili-niri 26.04_203 or later is needed)".to_string()
        } else {
            e
        }
    })?;
    niri(&["output", &cfg.output, "scale", &cfg.scale.to_string()])?;
    let (ax, ay, aw, ah) = anchor;
    let lw = (w as f64 / cfg.scale).round() as i64;
    let lh = (h as f64 / cfg.scale).round() as i64;
    let (x, y) = match cfg.side.as_str() {
        "left" => (ax - lw, ay),
        "above" => (ax, ay - lh),
        "below" => (ax, ay + ah),
        _ => (ax + aw, ay),
    };
    niri(&["output", &cfg.output, "position", "set", "--", &x.to_string(), &y.to_string()])?;
    Ok(())
}

/// Removes the output if it is there (a session's Display may already have removed it).
pub fn remove(name: &str) {
    if !has_output(name) {
        return;
    }
    if let Err(e) = niri(&["remove-virtual-output", name]) {
        eprintln!("fili-sidecar: {e}");
    }
}

/// Logical rectangle of the focused output (or the first other output).
fn anchor_output(ours: &str) -> Result<(i64, i64, i64, i64), String> {
    let focused = niri(&["-j", "focused-output"])
        .ok()
        .and_then(|t| serde_json::from_str::<serde_json::Value>(&t).ok())
        .filter(|o| o["name"].as_str() != Some(ours));
    let output = match focused {
        Some(o) if !o["logical"].is_null() => o,
        _ => outputs()?
            .as_object()
            .and_then(|m| m.values().find(|o| o["name"].as_str() != Some(ours) && !o["logical"].is_null()).cloned())
            .ok_or("no output to put the sidecar next to")?,
    };
    let l = &output["logical"];
    let get = |k: &str| l[k].as_i64().unwrap_or(0);
    Ok((get("x"), get("y"), get("width"), get("height")))
}
