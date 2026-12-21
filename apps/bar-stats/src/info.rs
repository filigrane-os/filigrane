// Cards of the fili-tooltip and fili-panel (network, power, monitor), as JSON {title, hint, rows: [[label, value]...]}
// (rows with an empty value removed). Requested by the bar on the standard input (`info TOPIC`, reply `info TOPIC JSON`)
// or on the command line (`bar-stats info TOPIC`). Read from /proc and /sys; only `iw` (Wi-Fi) and `ping` are run.
use crate::i18n::{self, tr, trf};
use crate::sys::{self, ipv4};
use crate::{Usage, ac_online, counter, default_iface, human};
use std::fmt::Write as _;
use std::{fs, net::Ipv4Addr, net::Ipv6Addr, process};

// Escaped JSON string
pub fn js(s: &str) -> String {
    let mut o = String::from("\"");
    for c in s.chars() {
        match c {
            '"' => o.push_str("\\\""),
            '\\' => o.push_str("\\\\"),
            '\n' => o.push_str("\\n"),
            c if u32::from(c) < 0x20 => {
                let _ = write!(o, "\\u{:04x}", u32::from(c));
            }
            c => o.push(c),
        }
    }
    o.push('"');
    o
}

pub fn card(title: &str, hint: &str, rows: &[(&str, String)]) -> String {
    let rows: Vec<String> =
        rows.iter().filter(|(_, v)| !v.trim().is_empty()).map(|(k, v)| format!("[{},{}]", js(k), js(v))).collect();
    format!(r#"{{"title":{},"hint":{},"rows":[{}]}}"#, js(title), js(hint), rows.join(","))
}

fn read(p: &str) -> String {
    fs::read_to_string(p).map(|s| s.trim().to_string()).unwrap_or_default()
}

// Gateway of the default route (/proc/net/route: address in hexadecimal, bytes in machine order)
pub fn gateway(iface: &str) -> Option<Ipv4Addr> {
    fs::read_to_string("/proc/net/route").ok()?.lines().skip(1).find_map(|l| {
        let f: Vec<&str> = l.split_whitespace().collect();
        (f.len() > 2 && f[0] == iface && f[1] == "00000000")
            .then(|| u32::from_str_radix(f[2], 16).ok())
            .flatten()
            .map(|v| Ipv4Addr::from(v.to_le_bytes()))
    })
}

// First global IPv6 address (/proc/net/if_inet6, scope 00)
fn ipv6(iface: &str) -> String {
    fs::read_to_string("/proc/net/if_inet6")
        .unwrap_or_default()
        .lines()
        .find_map(|l| {
            let f: Vec<&str> = l.split_whitespace().collect();
            (f.len() == 6 && f[5] == iface && f[3] == "00")
                .then(|| u128::from_str_radix(f[0], 16).ok())
                .flatten()
                .map(|v| Ipv6Addr::from(v).to_string())
        })
        .unwrap_or_default()
}

fn dns() -> String {
    let r = fs::read_to_string("/etc/resolv.conf").unwrap_or_default();
    r.lines().filter_map(|l| l.strip_prefix("nameserver")).map(str::trim).collect::<Vec<_>>().join(", ")
}

// `ping -c 1` to the gateway: "12.3 ms"
pub fn ping_time(out: &str) -> String {
    out.split("time=")
        .nth(1)
        .and_then(|t| t.split_whitespace().next())
        .and_then(|t| t.parse::<f64>().ok())
        .map(|t| format!("{t:.1} ms"))
        .unwrap_or_default()
}
pub fn ping_cmd(gw: Ipv4Addr) -> process::Command {
    let mut c = process::Command::new("ping");
    c.args(["-n", "-c", "1", "-W", "1", &gw.to_string()]);
    c
}

fn net_hint() -> &'static str {
    tr("click: network panel · right click: network menu")
}

// Network card; ping: time to the gateway if already measured
// display figures: f64 is exact up to 2^53, far above any counter shown here
#[allow(clippy::cast_precision_loss)]
pub fn network(ping: &str) -> String {
    let Some(iface) = default_iface() else {
        let mut all: Vec<String> = fs::read_dir("/sys/class/net")
            .into_iter()
            .flatten()
            .flatten()
            .filter_map(|e| e.file_name().into_string().ok())
            .filter(|n| n != "lo")
            .collect();
        all.sort();
        return card(tr("Offline"), net_hint(), &[(tr("Interfaces"), all.join(" "))]);
    };
    let gw = gateway(&iface).map(|g| g.to_string()).unwrap_or_default();
    let ip4 = ipv4(&iface).map(|(a, p)| format!("{a}/{p}")).unwrap_or_default();
    let common = |mut rows: Vec<(&'static str, String)>| {
        rows.extend([
            (tr("IP address"), ip4.clone()),
            ("IPv6", ipv6(&iface)),
            (tr("Gateway"), gw.clone()),
            (tr("Gateway ping"), ping.to_string()),
            ("DNS", dns()),
            (tr("Received"), human(counter(&iface, "rx_bytes") as f64)),
            (tr("Sent"), human(counter(&iface, "tx_bytes") as f64)),
        ]);
        rows
    };
    if fs::metadata(format!("/sys/class/net/{iface}/wireless")).is_ok() {
        let out = process::Command::new("iw").args(["dev", &iface, "link"]).output();
        let text = out.map(|o| String::from_utf8_lossy(&o.stdout).into_owned()).unwrap_or_default();
        let val =
            |k: &str| text.lines().find_map(|l| l.trim_start().strip_prefix(k).map(|v| v.trim().to_string())).unwrap_or_default();
        let dbm = val("signal:").split_whitespace().next().and_then(|v| v.parse::<i64>().ok());
        let q = dbm.map(|d| format!("{} % ({d} dBm)", (2 * (d + 100)).clamp(0, 100))).unwrap_or_default();
        let freq = val("freq:").split('.').next().and_then(|f| f.parse::<i64>().ok());
        let band = freq
            .map(|f| {
                let (b, c) = if f >= 5925 {
                    ("6".into(), (f - 5950) / 5)
                } else if f >= 4900 {
                    ("5".into(), (f - 5000) / 5)
                } else {
                    (i18n::num(2.4, 1), if f == 2484 { 14 } else { (f - 2407) / 5 })
                };
                trf("%1 GHz, channel %2", &[&b, &c])
            })
            .unwrap_or_default();
        let two = |k: &str| val(k).split_whitespace().take(2).collect::<Vec<_>>().join(" ");
        let rate = format!("{} ↓  {} ↑", two("rx bitrate:"), two("tx bitrate:"));
        let rows = common(vec![(tr("Signal"), q), (tr("Band"), band), (tr("Link rate"), rate), (tr("Interface"), iface.clone())]);
        card(&val("SSID:"), net_hint(), &rows)
    } else {
        let speed = read(&format!("/sys/class/net/{iface}/speed"));
        let speed = if speed.is_empty() || speed.starts_with('-') { String::new() } else { format!("{speed} Mbit/s") };
        card(&format!("Ethernet {iface}"), net_hint(), &common(vec![(tr("Speed"), speed)]))
    }
}

// Same level as the fili-bar (PowerModule.qml) and `bar-status batwatch`: now / full (current full capacity),
// the kernel "capacity" (relative to the design capacity on some firmwares) only as the fallback
pub fn battery_level(dir: &str) -> Option<u8> {
    let num = |f: &str| read(&format!("{dir}/{f}")).parse::<u64>().ok();
    ["charge", "energy"]
        .iter()
        .find_map(|k| {
            let now = num(&format!("{k}_now"))?;
            let full = num(&format!("{k}_full")).filter(|f| *f > 0)?;
            Some(((200 * now + full) / (2 * full)).min(100) as u8)
        })
        .or_else(|| num("capacity").map(|c| c.min(100) as u8))
}

// saturates, NaN becomes 0, intended clamp; short names of a battery formula
#[allow(clippy::cast_possible_truncation, clippy::many_single_char_names)]
pub fn power() -> String {
    let b = "/sys/class/power_supply/BAT0";
    let r = |f: &str| read(&format!("{b}/{f}"));
    let Some(level) = battery_level(b) else {
        return card(tr("Mains power"), tr("click: system menu"), &[]);
    };
    let st = r("status");
    let num = |f: &str| r(f).parse::<f64>().ok();
    // charge_* (µAh) and current_now (µA), or energy_* (µWh) and power_now (µW) depending on the hardware
    let (now, full, design, cur, volt) = match num("charge_now") {
        Some(n) => (n, num("charge_full"), num("charge_full_design"), num("current_now"), num("voltage_now")),
        None => (num("energy_now").unwrap_or(0.0), num("energy_full"), num("energy_full_design"), num("power_now"), None),
    };
    let c = cur.unwrap_or(0.0).abs();
    let w = match volt {
        Some(v) => c * v / 1e12,
        None => c / 1e6,
    };
    let watts = if w > 0.05 { format!("{} W", i18n::num(w, 1)) } else { String::new() };
    let full_v = full.unwrap_or(0.0);
    let t = if c > 0.0 && st == "Discharging" {
        now / c
    } else if c > 0.0 && st == "Charging" {
        (full_v - now) / c
    } else {
        -1.0
    };
    let hours = if t > 0.0 { format!("{} h {:02}", t as i64, ((t - t.trunc()) * 60.0) as i64) } else { String::new() };
    let health = design.filter(|d| *d > 0.0).map(|d| format!("{} %", (full_v * 100.0 / d) as i64)).unwrap_or_default();
    let ac = ac_online() == Some(true);
    let (state, tl) = match st.as_str() {
        "Discharging" => (tr("On battery").to_string(), tr("Time left")),
        "Charging" => (tr("Charging").to_string(), tr("Full in")),
        // "Full" below 99 %: charge threshold reached (battery preserved), like "Holding" in Omarchy
        "Full" => ((if level < 99 { tr("Plugged in, charge limited") } else { tr("Full") }).to_string(), tr("Time")),
        _ => (if ac { tr("Plugged in, charging paused").to_string() } else { st.clone() }, tr("Time")),
    };
    let model = format!("{} {}", r("manufacturer"), r("model_name"));
    card(
        &trf("Battery %1 %", &[&level]),
        tr("click: power panel · right click: system menu"),
        &[
            (tr("State"), state),
            (tl, hours),
            (tr("Power draw"), watts),
            (tr("Power source"), (if ac { tr("Mains") } else { tr("Battery") }).into()),
            (tr("Health"), health),
            (tr("Cycles"), r("cycle_count")),
            (tr("Model"), model.trim().to_string()),
        ],
    )
}

// Short size in the `df -h` style: 9.5G, 234G
fn short(b: f64) -> String {
    let mut v = b / 1024.0;
    let mut u = 'K';
    for n in ['M', 'G', 'T'] {
        if v < 1024.0 {
            break;
        }
        v /= 1024.0;
        u = n;
    }
    // Arrondi au-dessus, comme df
    if v < 10.0 { format!("{:.1}{u}", (v * 10.0).ceil() / 10.0) } else { format!("{:.0}{u}", v.ceil()) }
}

// saturates, NaN becomes 0, intended clamp; display figures: f64 is exact up to 2^53, far above any counter shown here
#[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss, clippy::cast_precision_loss)]
pub fn monitor(usage: &Usage) -> String {
    let load: Vec<String> = read("/proc/loadavg").split_whitespace().take(3).map(String::from).collect();
    let info = read("/proc/meminfo");
    let field = |k: &str| {
        info.lines()
            .find(|l| l.starts_with(k))
            .and_then(|l| l.split_whitespace().nth(1))
            .and_then(|v| v.parse::<f64>().ok())
            .unwrap_or(0.0)
    };
    let gio = 1_048_576.0;
    let (mt, ma, st, sf) = (field("MemTotal:"), field("MemAvailable:"), field("SwapTotal:"), field("SwapFree:"));
    let mem = trf("%1 / %2 GiB", &[&i18n::num((mt - ma) / gio, 1), &i18n::num(mt / gio, 1)]);
    let swap =
        if st > 0.0 { trf("%1 / %2 GiB", &[&i18n::num((st - sf) / gio, 1), &i18n::num(st / gio, 1)]) } else { String::new() };
    let disk = if let Some(s) = sys::statvfs(c"/") {
        let f = s.f_frsize as f64;
        let (total, used, avail) = (s.f_blocks as f64 * f, (s.f_blocks - s.f_bfree) as f64 * f, s.f_bavail as f64 * f);
        format!("{} / {} ({}%)", short(used), short(total), (used * 100.0 / (used + avail)).ceil())
    } else {
        String::new()
    };
    let temp = fs::read_dir("/sys/class/thermal")
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| read(&format!("{}/temp", e.path().display())).parse::<i64>().ok())
        .max()
        .filter(|t| *t > 0)
        .map(|t| format!("{} °C", t / 1000))
        .unwrap_or_default();
    let up = read("/proc/uptime").split_whitespace().next().and_then(|v| v.parse::<f64>().ok()).unwrap_or(0.0) as u64;
    let (d, h, m) = (up / 86400, up % 86400 / 3600, up % 3600 / 60);
    let up = if d > 0 { trf("%1 d %2 h %3", &[&d, &h, &format!("{m:02}")]) } else { trf("%1 h %2", &[&h, &format!("{m:02}")]) };
    let top: Vec<String> = usage.top.iter().map(|(n, p)| format!("{n} {} %", i18n::num(*p, 1))).collect();
    card(
        tr("System"),
        "",
        &[
            (tr("Load"), load.join("  ")),
            (tr("Memory"), mem),
            (tr("Swap"), swap),
            (tr("Disk /"), disk),
            (tr("Temperature"), temp),
            (tr("Uptime"), up),
            (tr("Processes"), top.join(", ")),
        ],
    )
}

// Brightness in % (screen: backlight class excluding the Touch Bar; keyboard: *kbd_backlight leds), -1 if absent
// saturates, NaN becomes 0, intended clamp
#[allow(clippy::cast_possible_truncation)]
fn level(class: &str, pick: impl Fn(&str) -> bool) -> i64 {
    let mut names: Vec<String> = fs::read_dir(format!("/sys/class/{class}"))
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| e.file_name().into_string().ok())
        .filter(|n| pick(n))
        .collect();
    names.sort();
    names
        .iter()
        .find_map(|n| {
            let c = read(&format!("/sys/class/{class}/{n}/brightness")).parse::<f64>().ok()?;
            let m = read(&format!("/sys/class/{class}/{n}/max_brightness")).parse::<f64>().ok().filter(|m| *m > 0.0)?;
            Some((c * 100.0 / m).round() as i64)
        })
        .unwrap_or(-1)
}

// Displays module of the bar (stat display): brightness of the screen, and of the keyboard for the keyboard fili-panel
pub fn display() -> String {
    let screen = level("backlight", |n| !n.contains("appletb"));
    let kbd = level("leds", |n| n.contains("kbd_backlight"));
    let mut text = if screen >= 0 { format!("\u{f108} {screen}%") } else { "\u{f108}".into() };
    let sidecar = sidecar_on();
    if sidecar {
        // Tablet glyph: a device extends the desktop (fili-sidecar)
        text.push_str(" \u{f10a}");
    }
    format!(r#"{{"text":{},"screen":{screen},"kbd":{kbd},"sidecar":{sidecar}}}"#, js(&text))
}

// fili-sidecar is on: its state file names a live process
fn sidecar_on() -> bool {
    let Ok(dir) = std::env::var("XDG_RUNTIME_DIR") else { return false };
    let state = read(&format!("{dir}/fili-sidecar/state.json"));
    let pid = state
        .split_once("\"pid\"")
        .and_then(|(_, rest)| rest.trim_start_matches([':', ' ']).split(|c: char| !c.is_ascii_digit()).next())
        .and_then(|n| n.parse::<i32>().ok());
    pid.is_some_and(|p| p > 0 && sys::alive(p))
}
