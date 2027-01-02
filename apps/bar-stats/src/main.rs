// Single process of the fili-shell (Quickshell), started by FiliShell.qml: `bar-stats PIPE`. A main thread that sleeps
// in poll() between two deadlines, and one for the network (net_thread), whose reads can hang; reads /proc and /sys directly, without running top, ps, awk or udevadm. One line per
// update on the standard output:
// stat cpu|mem|temp|disk|net|remote|air|vpn|backup JSON   fili-bar modules (protocol of the custom Waybar modules)
// stat display JSON                                       brightness (at start and on `bar refresh 23`), screen and kbd fields in %
// ac 0|1                                                  charger plugged in or not (at start, then at every event)
// info TOPIC JSON                                         card requested on the standard input (`info network|traffic|power|monitor|mods`, see
//                                                         info.rs and traffic.rs)
// any line written in PIPE (fili-shell client, scripts), copied as is
// An application killed for lack of memory is read from the system log (oom.rs) and reported with fili-incident.
// Kernel events (netlink uevent) for the charger, airplane mode and network interfaces: nothing is polled
// for them. Ends when the bar closes the output or dies.
mod i18n;
mod info;
mod mods;
mod oom;
// The libc calls, behind safe functions: the only module allowed unsafe code
#[allow(unsafe_code)]
mod sys;
mod traffic;

use i18n::{num, tr, trf, unit};
use info::js;
use sys::{ipv4, local_time, nonblock, uevent_socket};

use std::{
    collections::HashMap,
    env, fs,
    io::Write,
    os::{
        fd::AsRawFd,
        unix::fs::{MetadataExt, OpenOptionsExt},
    },
    process,
    sync::{Arc, Mutex, MutexGuard, PoisonError, mpsc},
    time::{Duration, Instant},
};

struct Proc {
    name: String,
    ticks: u64, // utime + stime
    rss_kb: u64,
}

fn procs(page_kb: u64) -> HashMap<u32, Proc> {
    let mut out = HashMap::new();
    let Ok(dir) = fs::read_dir("/proc") else { return out };
    for e in dir.flatten() {
        let Some(pid) = e.file_name().to_str().and_then(|s| s.parse::<u32>().ok()) else { continue };
        let Ok(stat) = fs::read_to_string(format!("/proc/{pid}/stat")) else { continue };
        // name between the first "(" and the last ")" (it can contain spaces or parentheses)
        let (Some(a), Some(b)) = (stat.find('('), stat.rfind(')')) else { continue };
        let f: Vec<&str> = stat[b + 2..].split_whitespace().collect();
        if f.len() < 22 {
            continue;
        }
        let n = |i: usize| f[i].parse::<u64>().unwrap_or(0);
        out.insert(pid, Proc { name: stat[a + 1..b].to_string(), ticks: n(11) + n(12), rss_kb: n(21) * page_kb });
    }
    out
}

// (busy, total) in ticks since boot; "id" alone counts as idle (like top)
fn cpu_times() -> (u64, u64) {
    let s = fs::read_to_string("/proc/stat").unwrap_or_default();
    let v: Vec<u64> = s.lines().next().unwrap_or("").split_whitespace().skip(1).filter_map(|x| x.parse().ok()).collect();
    let total: u64 = v.iter().take(8).sum();
    (total - v.get(3).copied().unwrap_or(0), total)
}

// Pango and JSON: remove what would break either, like the old script
fn clean(s: &str) -> String {
    s.chars().filter(|c| !matches!(c, '&' | '<' | '>' | '"' | '\\')).take(22).collect()
}

fn emit(line: &str) {
    let mut out = std::io::stdout().lock();
    if writeln!(out, "{line}").and_then(|()| out.flush()).is_err() {
        process::exit(0);
    }
}

fn stat(name: &str, json: &str) {
    emit(&format!("stat {name} {json}"));
}

// CPU and memory: a single walk of /proc for both (top 5 of each in the tooltip)
struct Usage {
    page_kb: u64,
    hz: f64,
    prev: HashMap<u32, Proc>,
    prev_cpu: (u64, u64),
    prev_t: Instant,
    // Biggest CPU consumers of the last interval (name, %), for the monitor card
    top: Vec<(String, f64)>,
}

impl Usage {
    fn new(page_kb: u64, hz: f64) -> Self {
        Usage { page_kb, hz, prev: procs(page_kb), prev_cpu: cpu_times(), prev_t: Instant::now(), top: Vec::new() }
    }

    // % of a CPU used by the process since the previous reading (same pid and same name)
    // display figures: f64 is exact up to 2^53, far above any counter shown here
    #[allow(clippy::cast_precision_loss)]
    fn pct(&self, pid: u32, p: &Proc, secs: f64) -> f64 {
        let d = p.ticks.saturating_sub(self.prev.get(&pid).filter(|q| q.name == p.name).map_or(p.ticks, |q| q.ticks));
        d as f64 / self.hz / secs * 100.0
    }

    // Ranking only, writing nothing (bar-stats info monitor)
    fn top_only(&mut self) {
        let now = procs(self.page_kb);
        let secs = self.prev_t.elapsed().as_secs_f64();
        let mut top: Vec<(f64, &Proc)> = now.iter().map(|(pid, p)| (self.pct(*pid, p, secs), p)).collect();
        top.sort_by(|a, b| b.0.total_cmp(&a.0));
        self.top = top.iter().take(5).map(|(pct, p)| (clean(&p.name), *pct)).collect();
    }

    // display figures: f64 is exact up to 2^53, far above any counter shown here
    #[allow(clippy::cast_precision_loss)]
    fn step(&mut self) {
        let now = procs(self.page_kb);
        let cur_cpu = cpu_times();
        let secs = self.prev_t.elapsed().as_secs_f64();
        self.prev_t = Instant::now();
        let (busy, total) = (cur_cpu.0 - self.prev_cpu.0, cur_cpu.1 - self.prev_cpu.1);
        let usage = (busy * 100).checked_div(total).unwrap_or(0);
        let mut top: Vec<(f64, &Proc)> = now.iter().map(|(pid, p)| (self.pct(*pid, p, secs), p)).collect();
        top.sort_by(|a, b| b.0.total_cmp(&a.0));
        self.top = top.iter().take(5).map(|(pct, p)| (clean(&p.name), *pct)).collect();
        let tip: Vec<String> = top
            .iter()
            .take(5)
            .map(|(pct, p)| {
                let mem = if p.rss_kb >= 1_048_576 {
                    format!("{:.1}G", p.rss_kb as f64 / 1_048_576.0)
                } else {
                    format!("{}M", p.rss_kb / 1024)
                };
                format!("{:<22} {pct:5.1}%  {mem}", clean(&p.name))
            })
            .collect();
        stat("cpu", &format!(r#"{{"text":"{usage}%","tooltip":"<tt>{}</tt>"}}"#, tip.join("\\n")));

        let info = fs::read_to_string("/proc/meminfo").unwrap_or_default();
        let field = |k: &str| {
            info.lines()
                .find(|l| l.starts_with(k))
                .and_then(|l| l.split_whitespace().nth(1))
                .and_then(|v| v.parse::<u64>().ok())
                .unwrap_or(0)
        };
        let used = field("MemTotal:").saturating_sub(field("MemAvailable:")) as f64 / 1_048_576.0;
        // RSS summed by process name
        let mut by_name: HashMap<&str, u64> = HashMap::new();
        for p in now.values() {
            *by_name.entry(&p.name).or_default() += p.rss_kb;
        }
        let mut top: Vec<(&str, u64)> = by_name.into_iter().collect();
        top.sort_by_key(|a| std::cmp::Reverse(a.1));
        let tip: Vec<String> = top
            .iter()
            .take(5)
            .map(|(n, kb)| {
                let v = if *kb >= 1_048_576 {
                    trf("%1 GiB", &[&num(*kb as f64 / 1_048_576.0, 1)])
                } else {
                    trf("%1 MiB", &[&(kb / 1024)])
                };
                format!("{:<22} {v}", clean(n))
            })
            .collect();
        stat("mem", &format!(r#"{{"text":"{used:.1}G","tooltip":"<tt>{}</tt>"}}"#, tip.join("\\n")));

        self.prev = now;
        self.prev_cpu = cur_cpu;
    }
}

// CPU probe: hwmon coretemp (Intel), k10temp/zenpower (AMD) or cpu_thermal (ARM), then zone x86_pkg_temp; failing that the
// first available probe (hwmon*/temp1_input then thermal_zone*/temp); nothing in a VM. The first hwmon is often the NVMe.
fn temp_path() -> Option<String> {
    for dir in fs::read_dir("/sys/class/hwmon").into_iter().flatten().flatten() {
        let name = fs::read_to_string(dir.path().join("name")).unwrap_or_default();
        let p = dir.path().join("temp1_input");
        if matches!(name.trim(), "coretemp" | "k10temp" | "zenpower" | "cpu_thermal") && fs::metadata(&p).is_ok() {
            return p.to_str().map(String::from);
        }
    }
    for (dir, prefix, file) in [("/sys/class/hwmon", "hwmon", "temp1_input"), ("/sys/class/thermal", "thermal_zone", "temp")] {
        let mut names: Vec<String> = fs::read_dir(dir)
            .into_iter()
            .flatten()
            .flatten()
            .filter_map(|e| e.file_name().into_string().ok())
            .filter(|n| n.starts_with(prefix))
            .collect();
        names.sort();
        if let Some(p) = names.iter().map(|n| format!("{dir}/{n}/{file}")).find(|p| fs::metadata(p).is_ok()) {
            return Some(p);
        }
    }
    None
}

// Shown only when the temperature is high: from 70 °C, hidden again below 65 °C (hysteresis)
// °C: the CPU temperature appears in the bar from TEMP_SHOW and goes away below TEMP_HIDE
const TEMP_SHOW: i64 = 70;
const TEMP_HIDE: i64 = 65;

struct Temp {
    path: Option<String>,
    shown: bool,
}

impl Temp {
    fn step(&mut self) {
        match self.path.as_ref().and_then(|p| fs::read_to_string(p).ok()).and_then(|s| s.trim().parse::<i64>().ok()) {
            Some(t) if (self.shown && t / 1000 >= TEMP_HIDE) || t / 1000 >= TEMP_SHOW => {
                self.shown = true;
                let c = t / 1000;
                let class = if c >= 90 { "critical" } else { "" };
                stat(
                    "temp",
                    &format!(r#"{{"text":" {c}°","class":"{class}","tooltip":{}}}"#, js(&trf("CPU temperature: %1 °C", &[&c]))),
                );
            }
            _ => {
                self.shown = false;
                stat("temp", r#"{"text":""}"#);
            }
        }
    }
}

// Readable size in bytes (base 1024, like Waybar), units written the way of the region
fn human(b: f64) -> String {
    let units = ["B", "KiB", "MiB", "GiB", "TiB"].map(unit);
    let mut v = b;
    let mut i = 0;
    while v >= 1024.0 && i < units.len() - 1 {
        v /= 1024.0;
        i += 1;
    }
    format!("{} {}", num(v, usize::from(i != 0)), units[i])
}

// Mounts watched for free space: the system disk and /tmp (a tmpfs is its own filesystem, in RAM, and fills up
// on its own); /tmp is skipped when it lives on the same device as /
const DISK_MOUNTS: [&str; 2] = ["/", "/tmp"];

#[derive(Default)]
struct DiskWatch {
    shown: bool,
    // One warning notification per mount and per time it goes over 95 %
    warned: [bool; 2],
}

// (used, total, avail, percent) of a mount, like df
// display figures: f64 is exact up to 2^53, far above any counter shown here
#[allow(clippy::cast_precision_loss)]
fn mount_usage(path: &str) -> Option<(f64, f64, f64, f64)> {
    let c = std::ffi::CString::new(path).ok()?;
    let s = sys::statvfs(&c)?;
    let f = s.f_frsize as f64;
    let (total, free, avail) = (s.f_blocks as f64 * f, s.f_bfree as f64 * f, s.f_bavail as f64 * f);
    let used = total - free;
    if used + avail <= 0.0 {
        return None;
    }
    Some((used, total, avail, (used * 100.0 / (used + avail)).round()))
}

// Biggest entry directly under a mount (du, once per warning), "name (size)"
fn biggest_entry(mount: &str) -> Option<String> {
    let out = process::Command::new("sh")
        .args(["-c", r#"du -skx "$1"/* "$1"/.[!.]* 2>/dev/null | sort -n | tail -1"#, "sh", mount])
        .output()
        .ok()?;
    let line = String::from_utf8_lossy(&out.stdout).trim().to_string();
    let (kb, path) = line.split_once('\t')?;
    Some(format!("{} ({})", path, human(kb.parse::<f64>().ok()? * 1024.0)))
}

// One notification, from a thread so that du never holds the loop
fn warn_disk_full(mount: &'static str, pct: f64) {
    std::thread::spawn(move || {
        let mut body = trf("%1 is %2 % full.", &[&mount, &num(pct, 0)]);
        if let Some(b) = biggest_entry(mount) {
            body.push(' ');
            body.push_str(&trf("Biggest: %1", &[&b]));
        }
        let _ = process::Command::new("notify-send")
            .args(["-a", "fili-disk", "-u", "critical", tr("Disk almost full"), &body])
            .status();
    });
}

// Disk space of the watched mounts (statvfs), like the Waybar disk module
// The fullest one is shown only when almost full: from 90 %, hidden again below 88 % (hysteresis);
// from 95 % the bar item turns critical and one notification names the biggest entry
fn disk(w: &mut DiskWatch) {
    use std::os::unix::fs::MetadataExt;
    type Usage = (f64, f64, f64, f64);
    let root_dev = fs::metadata("/").map(|m| m.dev()).ok();
    let mut worst: Option<(&'static str, Usage)> = None;
    for (i, mount) in DISK_MOUNTS.iter().enumerate() {
        if i > 0 && fs::metadata(mount).map(|m| m.dev()).ok() == root_dev {
            w.warned[i] = false;
            continue;
        }
        let Some(u) = mount_usage(mount) else { continue };
        if u.3 >= 95.0 {
            if !w.warned[i] {
                w.warned[i] = true;
                warn_disk_full(mount, u.3);
            }
        } else if u.3 < 90.0 {
            w.warned[i] = false;
        }
        if worst.is_none_or(|(_, b)| u.3 > b.3) {
            worst = Some((mount, u));
        }
    }
    let Some((mount, (used, total, avail, pct))) = worst else { return };
    w.shown = (w.shown && pct >= 88.0) || pct >= 90.0;
    if !w.shown {
        stat("disk", r#"{"text":""}"#);
        return;
    }
    let class = if pct >= 95.0 { "critical" } else { "" };
    stat(
        "disk",
        &format!(
            r#"{{"text":" {pct}%","class":"{class}","tooltip":{}}}"#,
            js(&trf("%1: %2 / %3 (%4 free)", &[&mount, &human(used), &human(total), &human(avail)]))
        ),
    );
}

// Interface of the default route: IPv4 (/proc/net/route, destination 0), else IPv6 (/proc/net/ipv6_route). A network
// that only has IPv6 for a while (DHCPv4 not done yet, router advertisements already in) still reaches the internet: it
// is not "offline".
fn default_iface() -> Option<String> {
    let read = |p| fs::read_to_string(p).unwrap_or_default();
    default_route_v4(&read("/proc/net/route")).or_else(|| default_route_v6(&read("/proc/net/ipv6_route")))
}

fn default_route_v4(table: &str) -> Option<String> {
    table.lines().skip(1).find_map(|l| {
        let f: Vec<&str> = l.split_whitespace().collect();
        (f.len() > 1 && f[1] == "00000000").then(|| f[0].to_string())
    })
}

// ::/0 on an interface other than lo, up (RTF_UP 0x1) and not a reject route (RTF_REJECT 0x200: the kernel's own
// "unreachable" default on lo)
fn default_route_v6(table: &str) -> Option<String> {
    table.lines().find_map(|l| {
        let f: Vec<&str> = l.split_whitespace().collect();
        let flags = u32::from_str_radix(f.get(8)?, 16).ok()?;
        (f.len() == 10
            && f[0].bytes().all(|b| b == b'0')
            && f[1] == "00"
            && f[9] != "lo"
            && flags & 0x1 != 0
            && flags & 0x200 == 0)
            .then(|| f[9].to_string())
    })
}

fn counter(iface: &str, name: &str) -> u64 {
    fs::read_to_string(format!("/sys/class/net/{iface}/statistics/{name}")).ok().and_then(|s| s.trim().parse().ok()).unwrap_or(0)
}

// Network, like the Waybar network module: only writes when the state changes (rates refreshed every 30 s);
// SSID and frequency through `iw` only when the link changes (iwd exposes nothing in /sys)
#[derive(Default)]
struct Net {
    last_key: String,
    last_level: i64,
    ssid: String,
    freq: String,
    prev: Option<(String, u64, u64, Instant)>,
    rates: (f64, f64),
    since: Option<Instant>,
}

impl Net {
    // display figures: f64 is exact up to 2^53, far above any counter shown here; saturates, NaN becomes 0, intended clamp
    #[allow(clippy::cast_precision_loss, clippy::cast_possible_truncation)]
    fn step(&mut self) -> Option<String> {
        let iface = default_iface();
        let ip = iface.as_deref().and_then(ipv4).map(|(a, _)| a);
        let key = format!("{iface:?} {ip:?}");
        let wifi = iface.as_deref().is_some_and(|i| fs::metadata(format!("/sys/class/net/{i}/wireless")).is_ok());
        let changed = key != self.last_key;
        // Wi-Fi link quality in % (/proc/net/wireless: out of 70) and icon step: 0 to 3
        let q = if wifi {
            iface
                .as_deref()
                .and_then(|i| {
                    fs::read_to_string("/proc/net/wireless")
                        .ok()?
                        .lines()
                        .find(|l| l.trim_start().starts_with(&format!("{i}:")))
                        .and_then(|l| l.split_whitespace().nth(2).and_then(|v| v.trim_end_matches('.').parse::<f64>().ok()))
                        .map(|v| (v * 100.0 / 70.0).round() as i64)
                })
                .unwrap_or(0)
        } else {
            0
        };
        let level = if !wifi {
            -1
        } else if q >= 70 {
            3
        } else if q >= 45 {
            2
        } else {
            i64::from(q >= 20)
        };
        if changed && wifi {
            let out = process::Command::new("iw").args(["dev", iface.as_deref().unwrap_or(""), "link"]).output();
            let text = out.map(|o| String::from_utf8_lossy(&o.stdout).into_owned()).unwrap_or_default();
            let field =
                |k: &str| text.lines().find_map(|l| l.trim().strip_prefix(k).map(|v| v.trim().to_string())).unwrap_or_default();
            self.ssid = field("SSID:");
            self.freq = field("freq:").split('.').next().unwrap_or("").to_string();
        }
        if !(changed || level != self.last_level || self.since.is_none_or(|t| t.elapsed() >= Duration::from_secs(30))) {
            return None;
        }
        if let Some(i) = iface.as_deref() {
            let (rx, tx, now) = (counter(i, "rx_bytes"), counter(i, "tx_bytes"), Instant::now());
            if let Some((pi, prx, ptx, pt)) = &self.prev {
                let secs = now.duration_since(*pt).as_secs_f64();
                if pi == i && secs > 0.0 {
                    self.rates = (rx.saturating_sub(*prx) as f64 / secs, tx.saturating_sub(*ptx) as f64 / secs);
                }
            }
            self.prev = Some((i.to_string(), rx, tx, now));
        }
        self.since = Some(Instant::now());
        self.last_key = key;
        self.last_level = level;
        let ipt = ip.map_or_else(|| tr("no IPv4").into(), |a| a.to_string());
        let bw = format!("↓ {}/s  ↑ {}/s", human(self.rates.0), human(self.rates.1));
        Some(match iface.as_deref() {
            None => format!(
                r#"{{"text":{},"class":"disconnected","tooltip":{}}}"#,
                js(&format!(" {}", tr("offline"))),
                js(tr("No connection (click: Wi-Fi)"))
            ),
            Some(_) if wifi => {
                // Icon by quality (codes md-wifi_strength_1..4, Fili Icons font): solid stroke = good signal
                let glyph = ['\u{F091F}', '\u{F0922}', '\u{F0925}', '\u{F0928}'][usize::try_from(level).unwrap_or(0)];
                let ghz = self.freq.parse::<f64>().map(|f| num(f / 1000.0, 1)).unwrap_or_default();
                let full = clean(&self.ssid);
                let name = if full.chars().count() > 16 {
                    format!("{}…", full.chars().take(15).collect::<String>())
                } else {
                    full.clone()
                };
                format!(r#"{{"text":"{glyph} {name}","class":"wifi","tooltip":"{full} ({q}%)  {ghz} GHz\n{ipt}\n{bw}"}}"#)
            }
            Some(i) => format!(r#"{{"text":" {i}","class":"ethernet","tooltip":"{i}: {ipt}\n{bw}"}}"#),
        })
    }
}

// A driver whose firmware hangs (brcmfmac: 5 to 11 s per read, seen on 2026-12-28) keeps the kernel's network lock, and
// every reader of the network state waits for it. Those reads therefore have their own thread; this is what the main
// loop knows of it
const NET_LIMIT: Duration = Duration::from_secs(5);

#[derive(Default)]
struct NetHealth {
    since: Option<Instant>, // start of the read in progress
    stuck: bool,            // reported in the bar, until a read is quick again
    ssid: String,
}

impl NetHealth {
    // A read in progress for too long, not reported yet
    fn overdue(&mut self, now: Instant) -> bool {
        let late = self.since.is_some_and(|t| now.duration_since(t) >= NET_LIMIT);
        late && !std::mem::replace(&mut self.stuck, true)
    }

    // End of a read; true: too long, and not reported yet
    fn end(&mut self, now: Instant) -> bool {
        let new = self.overdue(now);
        self.stuck &= self.since.take().is_some_and(|t| now.duration_since(t) >= NET_LIMIT);
        new
    }
}

type SharedHealth = Arc<Mutex<NetHealth>>;

fn locked_health(h: &SharedHealth) -> MutexGuard<'_, NetHealth> {
    h.lock().unwrap_or_else(PoisonError::into_inner)
}

fn stat_net_stuck() {
    let tip = js(tr("The network driver is not responding: the state of the connection is unknown"));
    stat("net", &format!(r#"{{"text":"{}","class":"stuck","tooltip":{tip}}}"#, '\u{f071}'));
}

// One read of the network state, timed
fn timed<T>(health: &SharedHealth, read: impl FnOnce() -> T) -> T {
    locked_health(health).since = Some(Instant::now());
    let out = read();
    if locked_health(health).end(Instant::now()) {
        stat_net_stuck();
    }
    out
}

// Bar module every 5 s; each message asks for the network card (sent at once, then again with the gateway ping)
fn net_thread(health: &SharedHealth, cards: &mpsc::Receiver<()>) {
    let mut net = Net::default();
    let mut due = Instant::now();
    loop {
        match cards.recv_timeout(due.saturating_duration_since(Instant::now())) {
            Ok(()) => {
                let (card, gw) = timed(health, || (info::network(""), default_iface().and_then(|i| info::gateway(&i))));
                emit(&format!("info network {card}"));
                if let Some(out) = gw.and_then(|g| info::ping_cmd(g).output().ok()) {
                    let ping = info::ping_time(&String::from_utf8_lossy(&out.stdout));
                    emit(&format!("info network {}", timed(health, || info::network(&ping))));
                }
                // Asked again meanwhile: these cards answer it
                while cards.try_recv().is_ok() {}
            }
            Err(mpsc::RecvTimeoutError::Timeout) => {
                // Reported as stuck: the module is written again as soon as a read is quick
                if locked_health(health).stuck {
                    net.since = None;
                }
                let line = timed(health, || net.step());
                let mut h = locked_health(health);
                h.ssid.clone_from(&net.ssid);
                if let Some(l) = line.filter(|_| !h.stuck) {
                    stat("net", &l);
                }
                drop(h);
                due = Instant::now() + Duration::from_secs(5);
            }
            Err(mpsc::RecvTimeoutError::Disconnected) => return,
        }
    }
}

// Established incoming SSH sessions (local port 22), like `ss -Htn state established '( sport = :22 )'`
fn ssh_in() -> usize {
    ["/proc/net/tcp", "/proc/net/tcp6"]
        .iter()
        .filter_map(|p| fs::read_to_string(p).ok())
        .map(|s| {
            s.lines()
                .skip(1)
                .filter(|l| {
                    let f: Vec<&str> = l.split_whitespace().collect();
                    f.len() > 3 && f[3] == "01" && f[1].ends_with(":0016")
                })
                .count()
        })
        .sum()
}

// Airplane mode: a software-blocked radio (`rfkill list` "Soft blocked: yes")
fn airplane() -> bool {
    fs::read_dir("/sys/class/rfkill")
        .into_iter()
        .flatten()
        .flatten()
        .any(|e| fs::read_to_string(e.path().join("soft")).is_ok_and(|s| s.trim() == "1"))
}

// VPN interfaces that are up (IFF_UP)
fn vpn() -> String {
    let mut up: Vec<String> = fs::read_dir("/sys/class/net")
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| e.file_name().into_string().ok())
        .filter(|n| ["tun", "tap", "wg", "tailscale", "proton", "nordlynx"].iter().any(|p| n.starts_with(p)))
        .filter(|n| {
            fs::read_to_string(format!("/sys/class/net/{n}/flags"))
                .ok()
                .and_then(|f| u32::from_str_radix(f.trim().trim_start_matches("0x"), 16).ok())
                .is_some_and(|f| f & 1 != 0)
        })
        .collect();
    up.sort();
    up.join(" ")
}

// flock lock held (backup running), read from /proc/locks: testing it with flock could make watch-backup fail
fn locked(path: &str) -> bool {
    let Ok(ino) = fs::metadata(path).map(|m| m.ino().to_string()) else { return false };
    fs::read_to_string("/proc/locks")
        .unwrap_or_default()
        .lines()
        .any(|l| l.split_whitespace().any(|t| t.matches(':').count() == 2 && t.rsplit(':').next() == Some(ino.as_str())))
}

// Charger plugged in: mains power supply (type Mains) online; None without a known mains supply (VM, desktop)
fn ac_online() -> Option<bool> {
    let mut found = None;
    for e in fs::read_dir("/sys/class/power_supply").into_iter().flatten().flatten() {
        if fs::read_to_string(e.path().join("type")).is_ok_and(|t| t.trim() == "Mains") {
            let on = fs::read_to_string(e.path().join("online")).is_ok_and(|s| s.trim() == "1");
            found = Some(found.unwrap_or(false) || on);
        }
    }
    found
}

// restic backup (watch-backup): hidden without configuration (distribution without a NAS), active during the backup
// (lock held), failed if the last attempt failed, idle otherwise; the drawer (BarState.qml) hides it at rest
fn backup(dir: &str, env: &str) -> String {
    if fs::metadata(env).is_err() {
        return r#"{"text":""}"#.into();
    }
    let g = '\u{f0ee}';
    if locked(&format!("{dir}/backup.lock")) {
        return format!(r#"{{"text":"{g}","class":"active","tooltip":{}}}"#, js(tr("NAS backup running...")));
    }
    let last = fs::metadata(format!("{dir}/backup.stamp")).map_or(tr("never").into(), |m| local_time(m.mtime(), c"%d/%m %H:%M"));
    if fs::read_to_string(format!("{dir}/backup.status")).is_ok_and(|s| s.trim() == "fail") {
        let tip = trf("Last backup failed (last success: %1). Click: retry", &[&last]);
        format!(r#"{{"text":"{g}","class":"failed","tooltip":{}}}"#, js(&tip))
    } else {
        let tip = trf("NAS backup (last: %1). Click: back up now", &[&last]);
        format!(r#"{{"text":"{g}","class":"idle","tooltip":{}}}"#, js(&tip))
    }
}

// Charger too weak for the load (or bad cable, bad port): plugged in, yet the battery reports Discharging again and
// again. One sample per round (5 s); 30 s of discharge out of the last 2 min, so the brief state right after plugging
// in is ignored. Said once, then again after 30 min if it is still the case.
#[derive(Default)]
struct WeakCharger {
    samples: u32, // one bit per round, the last 24
    warned: Option<Instant>,
}

#[derive(Debug, PartialEq)]
enum Charger {
    Warn,
    Unplugged, // after a warning: its alert is stale
}

impl WeakCharger {
    fn sample(&mut self, plugged: bool, discharging: bool, now: Instant) -> Option<Charger> {
        if !plugged {
            self.samples = 0;
            return self.warned.take().map(|_| Charger::Unplugged);
        }
        self.samples = ((self.samples << 1) | u32::from(discharging)) & 0xff_ffff;
        let due = self.warned.is_none_or(|t| now.duration_since(t) >= Duration::from_mins(30));
        (self.samples.count_ones() >= 6 && due).then(|| {
            self.warned = Some(now);
            Charger::Warn
        })
    }
}

// Slow-changing indicators, without polling by the bar: read from /proc and /sys without running anything, written only
// when they change (stat): incoming SSH, airplane mode, VPN, backup.
struct Watch {
    seen: HashMap<&'static str, String>,
    state: String,
    restic: String,
    batwatch: String,
    low: bool,
    bat_seen: String,
    weak: WeakCharger,
    tick: u64,
    ac: Option<bool>,
}

const BAT: &str = "/sys/class/power_supply/BAT0";

impl Watch {
    fn new() -> Self {
        let home = env::var("HOME").unwrap_or_default();
        Watch {
            seen: HashMap::new(),
            state: format!("{home}/.local/state/watch"),
            restic: format!("{home}/.config/restic/env"),
            batwatch: format!("{home}/.local/bin/bar-status"),
            low: false,
            bat_seen: String::new(),
            weak: WeakCharger::default(),
            tick: 0,
            ac: None,
        }
    }

    fn put(&mut self, name: &'static str, json: String) {
        if self.seen.get(name) != Some(&json) {
            stat(name, &json);
            self.seen.insert(name, json);
        }
    }

    // Modules written directly: at start, at every round, and right after a click or watch-backup (bar
    // refresh) or a kernel event (rfkill, network interface)
    fn indicators(&mut self, ssh: bool) {
        let j = backup(&self.state, &self.restic);
        self.put("backup", j);
        if ssh || !self.seen.contains_key("remote") {
            let n = ssh_in();
            let j = if n > 0 {
                format!(r#"{{"text":"","class":"active","tooltip":{}}}"#, js(&trf("%1 incoming SSH session(s)", &[&n])))
            } else {
                r#"{"text":""}"#.into()
            };
            self.put("remote", j);
        }
        let j = if airplane() {
            format!(r#"{{"text":"","class":"active","tooltip":{}}}"#, js(tr("Airplane mode (click: turn off)")))
        } else {
            r#"{"text":""}"#.into()
        };
        self.put("air", j);
        let v = vpn();
        let j = if v.is_empty() {
            r#"{"text":""}"#.into()
        } else {
            format!(r#"{{"text":" VPN","class":"active","tooltip":{}}}"#, js(&trf("VPN on: %1", &[&v])))
        };
        self.put("vpn", j);
    }

    fn ac(&mut self) {
        let a = ac_online();
        if a.is_some() && a != self.ac {
            emit(if a == Some(true) { "ac 1" } else { "ac 0" });
        }
        self.ac = a;
    }

    fn step(&mut self) {
        self.tick += 1;
        // /proc/net/tcp* costs more (sockets walked): one round out of three
        self.indicators(self.tick.is_multiple_of(3));
        // Low battery: alert and shutdown stay in `bar-status batwatch`, started only when the state
        // moves below 10 % on battery, and once on return (charger plugged in) to re-arm the alert.
        // status queries the hardware (~1 ms, against a few µs for the level): read only below 10 %
        let cap = info::battery_level(BAT).unwrap_or(100);
        let status =
            if cap <= 10 || self.low { fs::read_to_string(format!("{BAT}/status")).unwrap_or_default() } else { String::new() };
        let now_low = status.trim() == "Discharging" && cap <= 10;
        // The charger is part of it: unplugging may leave status and level as they were
        let fp = format!("{} {cap} {:?}", status.trim(), self.ac);
        if (now_low || self.low) && fp != self.bat_seen {
            let _ = process::Command::new(&self.batwatch).arg("batwatch").stdout(process::Stdio::null()).status();
        }
        (self.low, self.bat_seen) = (now_low, fp);
        // Near full, some firmwares report Discharging on mains without anything being wrong; the status is only read
        // on mains
        let plugged = self.ac == Some(true);
        let discharging = plugged
            && info::battery_level(BAT).is_some_and(|l| l < 95)
            && fs::read_to_string(format!("{BAT}/status")).is_ok_and(|s| s.trim() == "Discharging");
        if let Some(event) = self.weak.sample(plugged, discharging, Instant::now()) {
            let arg = if event == Charger::Warn { "warn" } else { "close" };
            let _ = process::Command::new(&self.batwatch).args(["charger", arg]).stdout(process::Stdio::null()).status();
        }
    }
}

// Subsystems of the pending events (SUBSYSTEM=...), without blocking
fn uevents(fd: i32) -> Vec<String> {
    let mut out = Vec::new();
    let mut buf = [0u8; 8192];
    loop {
        let n = sys::recv(fd, &mut buf);
        if n <= 0 {
            return out;
        }
        for kv in buf[..n.unsigned_abs()].split(|&b| b == 0) {
            if let Some(s) = kv.strip_prefix(b"SUBSYSTEM=") {
                out.push(String::from_utf8_lossy(s).into_owned());
            }
        }
    }
}

// Complete lines read from a non-blocking descriptor (the rest is kept in buf); None at the end of the stream
fn lines(fd: i32, buf: &mut Vec<u8>) -> Option<Vec<String>> {
    let mut chunk = [0u8; 4096];
    loop {
        let n = sys::read(fd, &mut chunk);
        if n == 0 {
            return None;
        }
        if n < 0 {
            break;
        }
        buf.extend_from_slice(&chunk[..n.unsigned_abs()]);
    }
    let mut out = Vec::new();
    while let Some(i) = buf.iter().position(|&b| b == b'\n') {
        let l: Vec<u8> = buf.drain(..=i).collect();
        out.push(String::from_utf8_lossy(&l[..i]).into_owned());
    }
    Some(out)
}

// Title of the throughput card: the Wi-Fi network (SSID known to Net), else the interface
fn traffic_title(ssid: &str) -> String {
    let Some(i) = default_iface() else { return String::new() };
    if fs::metadata(format!("/sys/class/net/{i}/wireless")).is_err() {
        return format!("Ethernet {i}");
    }
    if ssid.is_empty() { i } else { clean(ssid) }
}

// SSID of the current network, asked to iw (one-off command only: iw can hang, see NetHealth)
fn ssid() -> String {
    let out = process::Command::new("iw").args(["dev", &default_iface().unwrap_or_default(), "link"]).output();
    let text = out.map(|o| String::from_utf8_lossy(&o.stdout).into_owned()).unwrap_or_default();
    text.lines().find_map(|l| l.trim().strip_prefix("SSID:").map(|v| v.trim().to_string())).unwrap_or_default()
}

// `bar-stats info TOPIC`: a card on the standard output (network with the ping, monitor over 1 s)
fn info_cli(topic: &str, page_kb: u64, hz: f64) {
    let json = match topic {
        "network" => {
            let gw = default_iface().and_then(|i| info::gateway(&i));
            let ping = gw
                .and_then(|g| info::ping_cmd(g).output().ok())
                .map(|o| info::ping_time(&String::from_utf8_lossy(&o.stdout)))
                .unwrap_or_default();
            info::network(&ping)
        }
        "traffic" => {
            let first = traffic::sample();
            std::thread::sleep(Duration::from_secs(2));
            traffic::traffic(&traffic_title(&ssid()), Some(&first), &traffic::sample()).unwrap_or_default()
        }
        "power" => info::power(),
        "display" => info::display(),
        "mods" => mods::json(),
        "monitor" => {
            let mut usage = Usage::new(page_kb, hz);
            std::thread::sleep(Duration::from_secs(1));
            // Sortie de step (stat cpu/mem) inutile ici: seul le classement compte
            usage.top_only();
            info::monitor(&usage)
        }
        _ => {
            eprintln!("usage: bar-stats info network|traffic|power|display|monitor");
            process::exit(2);
        }
    };
    println!("{json}");
}

// the deadline names follow the modules they pace; the main loop, one linear sequence of steps; splitting it would scatter the flow
#[allow(clippy::similar_names, clippy::too_many_lines)]
fn main() {
    let (page_kb, hz) = (sys::page_size() / 1024, sys::clock_ticks());
    let args: Vec<String> = env::args().collect();
    if args.get(1).map(String::as_str) == Some("info") {
        return info_cli(args.get(2).map_or("", String::as_str), page_kb, hz);
    }
    let Some(fifo) = args.get(1) else {
        eprintln!("usage: bar-stats FIFO   (started by the fili-shell, see FiliShell.qml) | bar-stats info TOPIC");
        process::exit(2);
    };
    // Started by `exec` from the bar: stops with it
    sys::term_with_parent();
    // Read-write: never an end of file when a client closes the pipe (like `cat 0<>pipe`)
    let pipe = fs::OpenOptions::new().read(true).write(true).custom_flags(libc::O_NONBLOCK).open(fifo).unwrap_or_else(|e| {
        eprintln!("bar-stats: {fifo}: {e}");
        process::exit(1);
    });
    let uev = uevent_socket();
    // Requests of the bar on the standard input; ignored once closed
    let mut stdin_fd = 0;
    nonblock(stdin_fd);

    let mut usage = Usage::new(page_kb, hz);
    let mut temp = Temp { path: temp_path(), shown: false };
    let mut disk_watch = DiskWatch::default();
    let health = SharedHealth::default();
    let (ask_card, cards) = mpsc::channel();
    let shared = Arc::clone(&health);
    std::thread::spawn(move || net_thread(&shared, &cards));
    let mut watch = Watch::new();
    let mut memory_kills = oom::Watch::new();
    watch.ac();
    watch.indicators(true);
    stat("display", &info::display());
    // Throughput card: last sample (rates since then on the next request) and the second sample of a first hover
    let mut traffic_prev: Option<traffic::Sample> = None;
    let mut traffic_due: Option<Instant> = None;

    // Deadlines: CPU and memory 10 s (quick first display), temperature 15 s, disk 1 min, network thread check and indicators 5 s
    let t0 = Instant::now();
    let mut next = [t0 + Duration::from_millis(500), t0, t0, t0, t0 + Duration::from_secs(5)];
    let every = [10, 15, 60, 5, 5].map(Duration::from_secs);
    let (mut pipe_buf, mut stdin_buf) = (Vec::new(), Vec::new());
    loop {
        let now = Instant::now();
        for (i, due) in next.iter_mut().enumerate() {
            if *due > now {
                continue;
            }
            match i {
                0 => usage.step(),
                1 => temp.step(),
                2 => disk(&mut disk_watch),
                3 => {
                    if locked_health(&health).overdue(Instant::now()) {
                        stat_net_stuck();
                    }
                }
                _ => {
                    watch.step();
                    memory_kills.step();
                }
            }
            *due = now + every[i];
        }
        if traffic_due.is_some_and(|d| d <= Instant::now()) {
            traffic_due = None;
            let cur = traffic::sample();
            if let Some(c) = traffic::traffic(&traffic_title(&locked_health(&health).ssid), traffic_prev.as_ref(), &cur) {
                emit(&format!("info traffic {c}"));
            }
            traffic_prev = Some(cur);
        }
        let wait =
            next.iter().chain(traffic_due.iter()).min().map_or(Duration::ZERO, |d| d.saturating_duration_since(Instant::now()));

        let mut fds = [
            libc::pollfd { fd: pipe.as_raw_fd(), events: libc::POLLIN, revents: 0 },
            libc::pollfd { fd: uev.unwrap_or(-1), events: libc::POLLIN, revents: 0 },
            libc::pollfd { fd: stdin_fd, events: libc::POLLIN, revents: 0 },
        ];
        let r = sys::poll(&mut fds, i32::try_from(wait.as_millis()).unwrap_or(i32::MAX).saturating_add(1));
        if r <= 0 {
            continue;
        }
        if fds[0].revents & libc::POLLIN != 0 {
            for l in lines(pipe.as_raw_fd(), &mut pipe_buf).unwrap_or_default() {
                // Click on airplane, SSH or VPN (bar-toggle...), start or end of a backup (watch-backup): state re-read at once
                if l.starts_with("bar refresh") {
                    if l.split_whitespace().any(|n| matches!(n, "14" | "18" | "21" | "22")) {
                        watch.indicators(true);
                    }
                    if l.split_whitespace().any(|n| n == "23") {
                        stat("display", &info::display());
                    }
                }
                emit(&l);
            }
        }
        if let Some(fd) = uev.filter(|_| fds[1].revents & libc::POLLIN != 0) {
            let subs = uevents(fd);
            if subs.iter().any(|s| s == "power_supply") {
                watch.ac();
            }
            if subs.iter().any(|s| s == "rfkill" || s == "net") {
                watch.indicators(false);
            }
        }
        if fds[2].revents & (libc::POLLIN | libc::POLLHUP) != 0 {
            match lines(stdin_fd, &mut stdin_buf) {
                None => stdin_fd = -1,
                Some(reqs) => {
                    for topic in reqs.iter().filter_map(|l| l.strip_prefix("info ")) {
                        let json = match topic.trim() {
                            "network" => {
                                let _ = ask_card.send(());
                                continue;
                            }
                            "traffic" => {
                                // Rates since the previous request of this hover (re-asked every 5 s), else "measuring"
                                // now and the card 2 s later
                                let cur = traffic::sample();
                                let title = traffic_title(&locked_health(&health).ssid);
                                let recent = traffic_prev.take().filter(|p| cur.since(p) < Duration::from_secs(12));
                                let card = traffic::traffic(&title, recent.as_ref(), &cur);
                                if card.is_none() {
                                    traffic_due = Some(Instant::now() + Duration::from_secs(2));
                                }
                                traffic_prev = Some(cur);
                                card.unwrap_or_else(|| traffic::measuring(&title))
                            }
                            "power" => info::power(),
                            "monitor" => info::monitor(&usage),
                            "mods" => mods::json(),
                            _ => continue,
                        };
                        emit(&format!("info {} {json}", topic.trim()));
                    }
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn default_route_ipv6_only_network_is_not_offline() {
        let v4_empty = "Iface\tDestination\tGateway \tFlags\n";
        let v4 = "Iface\tDestination\tGateway \tFlags\nwlp1\t0001A8C0\t00000000\t0001\nwlp1\t00000000\t0101A8C0\t0003\n";
        let v6 = "\
fe800000000000000000000000000000 40 00000000000000000000000000000000 00 00000000000000000000000000000000 00000100 00000009 00000000 00000001 wlp1
00000000000000000000000000000000 00 00000000000000000000000000000000 00 fe80000000000000f6f91efffe853b70 0000012f 00000005 00000000 08400003 wlp1
00000000000000000000000000000000 00 00000000000000000000000000000000 00 00000000000000000000000000000000 ffffffff 00000001 00000000 00200200       lo
";
        let unreachable_only = v6.lines().filter(|l| l.ends_with(" lo")).collect::<Vec<_>>().join("\n");
        assert_eq!(default_route_v4(v4).as_deref(), Some("wlp1"));
        assert_eq!(default_route_v4(v4_empty), None);
        assert_eq!(default_route_v6(v6).as_deref(), Some("wlp1"));
        assert_eq!(default_route_v6(&unreachable_only), None, "the kernel's unreachable default on lo is offline");
        assert_eq!(default_route_v6(""), None);
    }

    #[test]
    fn watched_mounts_report_a_percentage_and_a_missing_one_nothing() {
        for m in DISK_MOUNTS {
            let (used, total, avail, pct) = mount_usage(m).expect("watched mount readable");
            assert!(used <= total && avail <= total);
            assert!((0.0..=100.0).contains(&pct), "{m}: {pct}");
        }
        assert!(mount_usage("/nonexistent-fili-mount").is_none());
    }

    #[test]
    fn biggest_entry_names_the_largest_file_of_a_mount() {
        let d = std::env::temp_dir().join(format!("fili-biggest-{}", std::process::id()));
        fs::create_dir_all(&d).unwrap();
        fs::write(d.join("small"), vec![0u8; 4096]).unwrap();
        fs::write(d.join("big"), vec![0u8; 1 << 20]).unwrap();
        let b = biggest_entry(d.to_str().unwrap()).unwrap();
        let _ = fs::remove_dir_all(&d);
        assert!(b.contains("/big"), "{b}");
    }

    #[test]
    fn weak_charger_warns_once_then_closes_on_unplug() {
        let (mut w, t) = (WeakCharger::default(), Instant::now());
        // Right after plugging in: a few rounds still discharging
        for _ in 0..3 {
            assert_eq!(w.sample(true, true, t), None);
        }
        for _ in 0..30 {
            assert_eq!(w.sample(true, false, t), None);
        }
        // Flipping status
        let events: Vec<_> = (0..40).filter_map(|i| w.sample(true, i % 3 != 0, t)).collect();
        assert_eq!(events, [Charger::Warn]);
        assert_eq!(w.sample(true, true, t + Duration::from_mins(30)), Some(Charger::Warn));
        assert_eq!(w.sample(false, false, t), Some(Charger::Unplugged));
        assert_eq!(w.sample(false, false, t), None);
    }

    #[test]
    fn a_hung_network_read_is_reported_once_until_a_quick_one() {
        let (mut h, t) = (NetHealth::default(), Instant::now());
        let at = |s| t + Duration::from_secs(s);
        assert!(!h.overdue(at(60)), "no read in progress");
        h.since = Some(t);
        assert!(!h.overdue(at(4)));
        assert!(h.overdue(at(5)), "reported while the read still hangs");
        assert!(!h.overdue(at(10)), "once");
        assert!(!h.end(at(11)) && h.stuck, "a slow end does not clear it");
        h.since = Some(at(20));
        assert!(!h.end(at(21)) && !h.stuck, "a quick read clears it");
        h.since = Some(at(30));
        assert!(h.end(at(36)) && h.stuck, "slow read ended between two checks of the main loop");
    }
}
