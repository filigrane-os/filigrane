//! fili-sidecar: a tablet or a laptop as an extended display of the niri session.
//!
//! `fili-sidecar on` creates a virtual niri output, casts it through niri's D-Bus screen cast, encodes it in
//! H.264 (VA-API when there is one) and streams it over WebRTC to the device's browser; touches come back through
//! a data channel to a virtual pointer bound to that output. `off` undoes everything. Nothing stays resident.

mod config;
mod display;
mod input;
mod niri;
mod receive;
mod rtc;
mod screencast;
// The libc calls, behind safe functions
#[allow(unsafe_code)]
mod sys;
mod video;
// Hands raw Wayland handles to GStreamer and maps a memfd: unsafe by nature, each block says why it holds
#[allow(unsafe_code)]
mod window;

use std::fmt::Write as _;
use std::io::Read;
use std::net::{TcpListener, UdpSocket};
use std::path::PathBuf;
use std::process::{Command, ExitCode, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, mpsc};
use std::time::{Duration, Instant};

use config::Config;

const USAGE: &str = "\
usage: fili-sidecar on [--mirror] [--size WxH] [--scale S] [--side right|left|above|below] [--port N]
       fili-sidecar off
       fili-sidecar disconnect
       fili-sidecar adb [--mirror]
       fili-sidecar status [--json]
       fili-sidecar receive [--window] http://HOST:PORT/#CODE

Makes a tablet or a laptop an extended display: open the printed address in its browser.
disconnect sends the connected device away and changes the pairing code (the old address stops working).
adb uses an Android device on a USB cable (USB debugging on): forwards the port with `adb reverse` and opens
the page on the device; starts the display first when it is off. ANDROID_SERIAL picks one of several devices.
receive is the native receiver, on a Linux laptop: full-screen window, VA-API decoding, lower latency than a
browser (no jitter buffer). Give it the host's address with its code; closing the window ends it.
--window opens a window instead of full screen; FILI_SIDECAR_SINK=fakesink (tests) opens none.
Settings: ~/.config/filigrane/fili-sidecar.toml (port, size, scale, side, refresh, qp, bitrate).";

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let result = match args.first().map(String::as_str) {
        Some("on") => cmd_on(&args[1..]),
        Some("off") => cmd_off(),
        Some("disconnect") => cmd_disconnect(),
        Some("adb") => cmd_adb(&args[1..]),
        Some("receive") => receive::run(&args[1..]),
        Some("status") => cmd_status(args.get(1).is_some_and(|a| a == "--json")),
        Some("serve") => serve(&args[1..]),
        Some("-h" | "--help" | "help") => {
            println!("{USAGE}");
            Ok(())
        }
        _ => {
            eprintln!("{USAGE}");
            return ExitCode::from(2);
        }
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("fili-sidecar: {e}");
            ExitCode::FAILURE
        }
    }
}

// ---------------------------------------------------------------------------------------------------------------
// State of the running daemon: $XDG_RUNTIME_DIR/fili-sidecar/state.json

#[derive(serde::Serialize, serde::Deserialize, Default)]
struct State {
    pid: u32,
    output: String,
    url: String,
    urls: Vec<String>,
    encoder: String,
    /// The device gets a copy of a screen, not a screen of its own.
    #[serde(default)]
    mirror: bool,
    /// QR code of `url` (SVG), for the bar's panel.
    qr: String,
    client: Option<serde_json::Value>,
}

fn state_path() -> PathBuf {
    config::runtime_dir().join("state.json")
}

fn read_state() -> Option<State> {
    let text = std::fs::read_to_string(state_path()).ok()?;
    let state: State = serde_json::from_str(&text).ok()?;
    alive(state.pid).then_some(state)
}

fn write_state(state: &State) {
    let dir = config::runtime_dir();
    let _ = std::fs::create_dir_all(&dir);
    let tmp = dir.join("state.json.tmp");
    if let Ok(text) = serde_json::to_vec_pretty(state)
        && std::fs::write(&tmp, text).is_ok()
    {
        let _ = std::fs::rename(&tmp, state_path());
    }
}

fn alive(pid: u32) -> bool {
    pid > 0 && sys::signal(pid, 0)
}

fn log_path() -> PathBuf {
    config::state_dir().join("sidecar.log")
}

// ---------------------------------------------------------------------------------------------------------------
// Commands

/// Port and pairing code of an address `http://<ip>:<port>/#<code>`.
fn port_and_code(url: &str) -> Option<(u16, &str)> {
    let rest = url.strip_prefix("http://")?;
    let (host, code) = rest.split_once("/#")?;
    let port = host.rsplit_once(':')?.1.parse().ok()?;
    Some((port, code))
}

/// Runs adb; its error text when it fails.
fn adb(args: &[&str]) -> Result<String, String> {
    let out = Command::new("adb").args(args).stdin(Stdio::null()).output().map_err(|e| {
        if e.kind() == std::io::ErrorKind::NotFound {
            "adb is not installed (android-tools)".to_string()
        } else {
            format!("adb: {e}")
        }
    })?;
    let text = String::from_utf8_lossy(&out.stdout).into_owned();
    if out.status.success() {
        Ok(text)
    } else {
        let err = String::from_utf8_lossy(&out.stderr);
        Err(format!("adb {}: {}", args[0], err.trim().trim_start_matches("adb: ").trim_start_matches("error: ")))
    }
}

/// Name of an Android device on USB with debugging on (an ADB interface: class ff, subclass 42, protocol 01),
/// read from sysfs without starting adb. Empty name when the device gives none.
fn android_on_usb() -> Option<String> {
    let read = |p: &std::path::Path| std::fs::read_to_string(p).map(|s| s.trim().to_string()).unwrap_or_default();
    for entry in std::fs::read_dir("/sys/bus/usb/devices").ok()?.flatten() {
        let dir = entry.path();
        if read(&dir.join("bInterfaceClass")) == "ff"
            && read(&dir.join("bInterfaceSubClass")) == "42"
            && read(&dir.join("bInterfaceProtocol")) == "01"
        {
            // The interface is a link into the device's directory, which holds the product name.
            let product = std::fs::canonicalize(&dir).ok().and_then(|d| d.parent().map(|p| p.join("product")));
            return Some(product.map(|p| read(&p)).unwrap_or_default());
        }
    }
    None
}

/// Set by `fili-sidecar adb`: the port it forwards, and whether it started the adb server (`off` undoes both).
fn adb_marker() -> PathBuf {
    config::runtime_dir().join("adb")
}

fn adb_server_running() -> bool {
    std::net::TcpStream::connect_timeout(&([127, 0, 0, 1], 5037).into(), Duration::from_millis(200)).is_ok()
}

/// Removes the forward of `fili-sidecar adb`, and stops the adb server when it started it.
fn adb_cleanup() {
    let Ok(text) = std::fs::read_to_string(adb_marker()) else { return };
    let _ = std::fs::remove_file(adb_marker());
    let mut parts = text.split_whitespace();
    if let Some(port) = parts.next() {
        let _ = adb(&["reverse", "--remove", &format!("tcp:{port}")]);
    }
    if parts.next() == Some("started") {
        let _ = adb(&["kill-server"]);
    }
}

fn cmd_adb(args: &[String]) -> Result<(), String> {
    let started = !adb_server_running();
    let devices = adb(&["devices"])?;
    let ready = devices.lines().skip(1).filter(|l| l.split_whitespace().nth(1) == Some("device")).count();
    if ready == 0 {
        let hint = if devices.contains("unauthorized") {
            "allow USB debugging on the device (the prompt on its screen)"
        } else {
            "no Android device: plug it in and turn USB debugging on"
        };
        return Err(hint.into());
    }
    // With options, `on` also changes the mode of a running display
    if read_state().is_none() || !args.is_empty() {
        cmd_on(args)?;
    }
    let state = read_state().ok_or("the display is not on")?;
    let (port, code) = port_and_code(&state.url).ok_or("unexpected address in the state")?;
    adb(&["reverse", &format!("tcp:{port}"), &format!("tcp:{port}")])?;
    let mark = format!(
        "{port} {}",
        if started || std::fs::read_to_string(adb_marker()).is_ok_and(|t| t.contains("started")) { "started" } else { "kept" }
    );
    let _ = std::fs::write(adb_marker(), mark);
    // localhost is a secure context: WebCodecs and full screen work without https.
    let url = format!("http://localhost:{port}/#{code}");
    adb(&["shell", "am", "start", "-a", "android.intent.action.VIEW", "-d", &format!("'{url}'")])?;
    println!("opened on the device: {url}");
    Ok(())
}

fn cmd_on(args: &[String]) -> Result<(), String> {
    let mut cfg = Config::load()?;
    cfg.apply_args(args)?;
    let mut code = None;
    if let Some(state) = read_state() {
        if state.mirror == cfg.mirror {
            println!("already on: {}", state.url);
            return Ok(());
        }
        // Extend <-> mirror: start again with the same pairing code, so the device reconnects by itself
        code = port_and_code(&state.url).map(|(_, c)| c.to_string());
        stop(true)?;
    }
    let _ = std::fs::create_dir_all(config::state_dir());
    let log = std::fs::File::create(log_path()).map_err(|e| format!("{}: {e}", log_path().display()))?;
    let exe = std::env::current_exe().map_err(|e| e.to_string())?;
    let mut child = {
        use std::os::unix::process::CommandExt;
        Command::new(exe)
            .envs(code.map(|c| (CODE_ENV, c)))
            .arg("serve")
            .args(args)
            .stdin(Stdio::null())
            .stdout(log.try_clone().map_err(|e| e.to_string())?)
            .stderr(log)
            .process_group(0)
            .spawn()
            .map_err(|e| format!("cannot start the daemon: {e}"))?
    };
    let deadline = Instant::now() + Duration::from_secs(10);
    loop {
        if let Some(state) = read_state().filter(|s| s.pid == child.id()) {
            println!("{}", state.url);
            print_qr(&state.url);
            return Ok(());
        }
        if let Ok(Some(_)) = child.try_wait() {
            let mut text = String::new();
            let _ = std::fs::File::open(log_path()).and_then(|mut f| f.read_to_string(&mut text));
            let last = text.lines().rfind(|l| !l.contains("pipeline:")).unwrap_or("the daemon stopped");
            return Err(last.trim_start_matches("fili-sidecar: ").to_string());
        }
        if Instant::now() > deadline {
            let _ = child.kill();
            return Err(format!("the daemon did not start in time (log: {})", log_path().display()));
        }
        std::thread::sleep(Duration::from_millis(50));
    }
}

fn print_qr(url: &str) {
    if sys::stdout_is_tty() {
        let _ = Command::new("qrencode").args(["-t", "ansiutf8", "-m", "2", url]).status();
    }
}

fn cmd_off() -> Result<(), String> {
    stop(false)
}

/// `keep_adb`: the display starts again at once, the cable forward stays.
// every command returns Result, dispatched the same way
#[allow(clippy::unnecessary_wraps)]
fn stop(keep_adb: bool) -> Result<(), String> {
    let output = match read_state() {
        Some(state) => {
            sys::signal(state.pid, libc::SIGTERM);
            let deadline = Instant::now() + Duration::from_secs(5);
            while alive(state.pid) && Instant::now() < deadline {
                std::thread::sleep(Duration::from_millis(50));
            }
            if alive(state.pid) {
                sys::signal(state.pid, libc::SIGKILL);
            }
            if !keep_adb {
                adb_cleanup();
            }
            state.output
        }
        None => Config::load().map_or_else(|_| Config::default().output, |c| c.output),
    };
    // A daemon that died without cleaning leaves its output behind.
    if niri::has_output(&output) {
        niri::remove(&output);
    }
    let _ = std::fs::remove_file(state_path());
    Ok(())
}

fn cmd_disconnect() -> Result<(), String> {
    let state = read_state().ok_or("fili-sidecar is off")?;
    sys::signal(state.pid, libc::SIGUSR1);
    Ok(())
}

// every command returns Result, dispatched the same way
#[allow(clippy::unnecessary_wraps)]
fn cmd_status(json: bool) -> Result<(), String> {
    let state = read_state();
    if json {
        let v = match &state {
            Some(s) => serde_json::json!({
                "on": true, "url": s.url, "urls": s.urls, "output": s.output,
                "encoder": s.encoder, "mirror": s.mirror, "qr": s.qr, "client": s.client, "android": android_on_usb(),
            }),
            None => serde_json::json!({ "on": false, "android": android_on_usb() }),
        };
        println!("{v}");
        return Ok(());
    }
    match state {
        None => println!("off"),
        Some(s) => {
            let shows = if s.mirror { "copy of the screen".to_string() } else { format!("output {}", s.output) };
            println!("on: {} ({shows}, encoder {})", s.url, s.encoder);
            match s.client.as_ref().filter(|c| !c.is_null()) {
                Some(c) => println!(
                    "device: {} {}{}",
                    c["address"].as_str().unwrap_or(""),
                    c["name"].as_str().unwrap_or(""),
                    if c["connected"] == true { "" } else { " (connecting)" }
                ),
                None => println!("device: none"),
            }
        }
    }
    Ok(())
}

// ---------------------------------------------------------------------------------------------------------------
// Daemon

fn remove_qr() {
    if let Ok(entries) = std::fs::read_dir(config::runtime_dir()) {
        for e in entries.flatten().filter(|e| e.file_name().to_string_lossy().starts_with("qr-")) {
            let _ = std::fs::remove_file(e.path());
        }
    }
}

/// The pairing code handed to the daemon that replaces a running one.
const CODE_ENV: &str = "FILI_SIDECAR_CODE";

fn new_token() -> String {
    let mut bytes = [0u8; 9];
    if let Ok(mut f) = std::fs::File::open("/dev/urandom") {
        let _ = f.read_exact(&mut bytes);
    }
    bytes.iter().fold(String::with_capacity(2 * bytes.len()), |mut s, b| {
        let _ = write!(s, "{b:02x}");
        s
    })
}

/// Writes the QR code of `url` next to the state (a new name per pairing code, so the panel never shows a cached one).
fn write_qr(url: &str, token: &str) -> String {
    let dir = config::runtime_dir();
    let _ = std::fs::create_dir_all(&dir);
    remove_qr();
    let Ok(code) = qrcode::QrCode::new(url.as_bytes()) else { return String::new() };
    let svg = code.render::<qrcode::render::svg::Color>().min_dimensions(256, 256).quiet_zone(true).build();
    let path = dir.join(format!("qr-{}.svg", &token[..8.min(token.len())]));
    match std::fs::write(&path, svg) {
        Ok(()) => path.to_string_lossy().into_owned(),
        Err(_) => String::new(),
    }
}

/// Asks the fili-bar to re-read the display module (its icon shows the sidecar); nothing when there is no bar.
fn notify_bar() {
    let _ = Command::new("sh")
        .args(["-c", r#"PATH="${FILI_BIN:-$HOME/.local/bin}:$PATH" exec fili-shell bar refresh 23"#])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map(|mut c| std::thread::spawn(move || c.wait()));
}

// one linear sequence of steps; splitting it would scatter the flow
#[allow(clippy::too_many_lines)]
fn serve(args: &[String]) -> Result<(), String> {
    let signals = sys::block_signals(&[libc::SIGTERM, libc::SIGINT, libc::SIGHUP, libc::SIGUSR1]);
    let mut cfg = Config::load()?;
    cfg.apply_args(args)?;

    // Sockets first: a busy port fails before anything changes on screen.
    let listener = TcpListener::bind(("0.0.0.0", cfg.port)).map_err(|e| format!("port {} (TCP): {e}", cfg.port))?;
    let mut sockets = Vec::new();
    for ip in rtc::local_addresses() {
        match UdpSocket::bind((ip, cfg.port)) {
            Ok(s) => {
                s.set_nonblocking(true).map_err(|e| e.to_string())?;
                sockets.push(s);
            }
            Err(e) => eprintln!("fili-sidecar: udp {ip}:{}: {e}", cfg.port),
        }
    }
    if sockets.is_empty() {
        return Err(format!("port {} (UDP): no address to listen on", cfg.port));
    }
    let primary = rtc::primary_address().ok_or("no network address")?;
    let addresses: Vec<std::net::IpAddr> =
        sockets.iter().filter_map(|s| s.local_addr().ok()).map(|a| a.ip()).filter(|ip| !ip.is_loopback()).collect();
    let port = cfg.port;
    // Main address and every address, for a pairing code.
    let urls_of = move |token: &str| {
        let url = |ip: &std::net::IpAddr| format!("http://{ip}:{port}/#{token}");
        (url(&primary), addresses.iter().map(url).collect::<Vec<_>>())
    };
    let first_token = std::env::var(CODE_ENV).ok().filter(|c| !c.is_empty()).unwrap_or_else(new_token);
    let (url, urls) = urls_of(&first_token);
    let qr = write_qr(&url, &first_token);
    let token: rtc::Token = Arc::new(Mutex::new(first_token));

    // The output is made when a device connects (display.rs); check now what it needs, so that `on` fails at once.
    cfg.dimensions()?;
    let encoder = video::encoder_name()?;
    let cleanup_output = cfg.output.clone();
    let result = (|| {
        let (waker, wake_rx) = rtc::wake_pair().map_err(|e| e.to_string())?;
        let (frame_tx, frame_rx) = mpsc::channel();
        let open_display = {
            let (cfg, waker) = (cfg.clone(), waker.clone());
            Box::new(move |cursor| {
                let w = waker.clone();
                display::Display::open(&cfg, cursor, frame_tx.clone(), move || w.wake())
            })
        };

        let (ctl_tx, ctl_rx) = mpsc::channel();
        let w = waker.clone();
        let http_token = token.clone();
        std::thread::spawn(move || rtc::serve_http(listener, http_token, ctl_tx, w));

        let client: rtc::ClientSlot = Arc::new(Mutex::new(None));
        let state = Arc::new(Mutex::new(State {
            pid: std::process::id(),
            output: cfg.output.clone(),
            url: url.clone(),
            urls,
            encoder: encoder.to_string(),
            mirror: cfg.mirror,
            qr,
            client: None,
        }));
        write_state(&state.lock().unwrap());
        notify_bar();
        eprintln!("fili-sidecar: on at {url} ({encoder}), waiting for a device");

        let stop = Arc::new(AtomicBool::new(false));
        let kick = Arc::new(AtomicBool::new(false));
        {
            let (stop, kick, waker, token, state) = (stop.clone(), kick.clone(), waker.clone(), token.clone(), state.clone());
            std::thread::spawn(move || {
                loop {
                    let sig = signals.wait();
                    if sig != libc::SIGUSR1 {
                        stop.store(true, Ordering::Relaxed);
                        waker.wake();
                        return;
                    }
                    // disconnect: new pairing code first, so the page that reconnects at once is refused.
                    let fresh = new_token();
                    let (url, urls) = urls_of(&fresh);
                    (*token.lock().unwrap()).clone_from(&fresh);
                    {
                        let mut st = state.lock().unwrap();
                        st.qr = write_qr(&url, &fresh);
                        st.url = url;
                        st.urls = urls;
                        write_state(&st);
                    }
                    kick.store(true, Ordering::Relaxed);
                    waker.wake();
                }
            });
        }

        let slot = client.clone();
        let on_client_change = Box::new(move || {
            let mut st = state.lock().unwrap();
            st.client = slot.lock().unwrap().as_ref().and_then(|c| serde_json::to_value(c).ok());
            write_state(&st);
            notify_bar();
        });
        rtc::Loop { sockets, wake_rx, ctl: ctl_rx, frames: frame_rx, open_display, client, on_client_change, stop, kick }.run()
    })();
    niri::remove(&cleanup_output);
    let _ = std::fs::remove_file(state_path());
    remove_qr();
    notify_bar();
    eprintln!("fili-sidecar: off");
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn address_parts() {
        assert_eq!(port_and_code("http://192.0.2.10:7300/#abc"), Some((7300, "abc")));
        assert_eq!(port_and_code("http://192.0.2.10/#abc"), None);
        assert_eq!(port_and_code("https://x:1/#a"), None);
    }
}
