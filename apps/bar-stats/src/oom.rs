// Applications killed for lack of memory, by earlyoom (the usual case) or by the kernel. Both say it in the system log,
// which socklog writes under /var/log/socklog (readable by the socklog group): only the lines added since the start are
// read, one stat per file when nothing changed. Each kill of one of the user's processes becomes an incident
// (`fili-incident oom NAME MIB`), at most one every 10 minutes per name.
use std::{
    collections::HashMap,
    env, fs,
    io::{Read, Seek, SeekFrom},
    os::unix::fs::MetadataExt,
    path::PathBuf,
    process,
    time::{Duration, Instant},
};

const REPEAT: Duration = Duration::from_secs(600);

#[derive(Debug, PartialEq)]
pub struct Kill {
    pub name: String,
    pub mib: u64,
    pub uid: u32,
}

// A name that is safe to show and to pass as an argument
fn clean_name(s: &str) -> String {
    let s: String = s.chars().filter(|c| c.is_alphanumeric() || " ._-+:".contains(*c)).take(40).collect();
    s.trim_start_matches(['-', ' ']).to_string()
}

fn number_after(line: &str, key: &str) -> Option<u64> {
    let rest = line[line.find(key)? + key.len()..].trim_start();
    rest[..rest.find(|c: char| !c.is_ascii_digit()).unwrap_or(rest.len())].parse().ok()
}

// earlyoom: `... earlyoom: sending SIGTERM to process 12 uid 1000 "name": oom_score 8, VmRSS 1472 MiB, cmdline "..."`
// kernel:   `kern.err: [1.2] Out of memory: Killed process 12 (name) total-vm:..kB, anon-rss:2048kB, ..., UID:1000 ...`
pub fn parse(line: &str) -> Option<Kill> {
    if let Some(at) = line.find("earlyoom: sending SIG") {
        let line = &line[at..];
        let quoted = &line[line.find(" \"")? + 2..];
        let mut name = quoted[..quoted.find("\": ")?].to_string();
        // The kernel keeps 15 characters of a name: the command line has the rest
        if name.len() == 15
            && let Some(cmd) = line.split_once("cmdline \"").map(|(_, c)| c)
        {
            let program = cmd.split([' ', '"']).next().unwrap_or("").rsplit('/').next().unwrap_or("");
            if program.starts_with(&name) {
                name = program.to_string();
            }
        }
        let uid = number_after(line, " uid ")? as u32;
        let mib = number_after(line, "VmRSS ").unwrap_or(0);
        let name = clean_name(&name);
        return (!name.is_empty()).then_some(Kill { name, mib, uid });
    }
    if !line.contains("kern.") {
        return None;
    }
    let rest = &line[line.find("ut of memory: Killed process ")?..];
    let name = clean_name(&rest[rest.find('(')? + 1..rest.find(") ")?]);
    let uid = number_after(rest, "UID:")? as u32;
    let mib = number_after(rest, "anon-rss:").unwrap_or(0) / 1024;
    (!name.is_empty()).then_some(Kill { name, mib, uid })
}

// New whole lines of a log file; a rotated file (another inode, or shorter) is read from its start
struct Tail {
    path: PathBuf,
    at: Option<(u64, u64)>, // inode, offset
}

impl Tail {
    fn new(path: PathBuf) -> Self {
        let at = fs::metadata(&path).ok().map(|m| (m.ino(), m.len()));
        Tail { path, at }
    }

    fn lines(&mut self) -> Vec<String> {
        let Ok(meta) = fs::metadata(&self.path) else { return Vec::new() };
        let (ino, len) = (meta.ino(), meta.len());
        let offset = match self.at {
            Some((i, o)) if i == ino && o <= len => o,
            _ => 0,
        };
        // Never more than the last 64 KiB
        let from = offset.max(len.saturating_sub(65536));
        self.at = Some((ino, from));
        if from == len {
            return Vec::new();
        }
        let mut buf = Vec::new();
        let read = fs::File::open(&self.path).and_then(|mut f| {
            f.seek(SeekFrom::Start(from))?;
            f.take(len - from).read_to_end(&mut buf)
        });
        let Some(end) = read.ok().and_then(|_| buf.iter().rposition(|&b| b == b'\n')) else { return Vec::new() };
        self.at = Some((ino, from + end as u64 + 1));
        String::from_utf8_lossy(&buf[..end]).lines().map(str::to_string).collect()
    }
}

pub struct Watch {
    logs: [Tail; 2],
    uid: u32,
    told: HashMap<String, Instant>,
}

impl Watch {
    pub fn new() -> Self {
        // FILI_SOCKLOG: another log folder, for the tests
        let dir = PathBuf::from(env::var("FILI_SOCKLOG").unwrap_or_else(|_| "/var/log/socklog".into()));
        // SAFETY: getuid cannot fail
        let uid = unsafe { libc::getuid() };
        Watch { logs: ["daemon", "kernel"].map(|n| Tail::new(dir.join(n).join("current"))), uid, told: HashMap::new() }
    }

    pub fn kills(&mut self, now: Instant) -> Vec<Kill> {
        let lines: Vec<String> = self.logs.iter_mut().flat_map(Tail::lines).collect();
        let mut out = Vec::new();
        for kill in lines.iter().filter_map(|l| parse(l)).filter(|k| k.uid == self.uid) {
            if self.told.get(&kill.name).is_none_or(|t| now.duration_since(*t) >= REPEAT) {
                self.told.insert(kill.name.clone(), now);
                out.push(kill);
            }
        }
        out
    }

    // One thread per incident: fili-incident waits for the answer to its notification
    pub fn step(&mut self) {
        for kill in self.kills(Instant::now()) {
            std::thread::spawn(move || {
                let _ = process::Command::new("fili-incident")
                    .args(["oom", &kill.name, &kill.mib.to_string()])
                    .stdin(process::Stdio::null())
                    .stdout(process::Stdio::null())
                    .status();
            });
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    const EARLY: &str = "2026-12-07T10:00:00.1 daemon.notice: earlyoom: sending SIGTERM to process 3688 uid 1000 \"chrome\": oom_score 896, oom_score_adj 300, VmRSS 1472 MiB, cmdline \"/opt/google/chrome/chrome --type=renderer\"";
    const KERNEL: &str = "2026-12-07T10:00:00.1 kern.err: [12.5] Out of memory: Killed process 77 (python3) total-vm:9000000kB, anon-rss:2097152kB, file-rss:0kB, shmem-rss:0kB, UID:1000 pgtables:4096kB oom_score_adj:0";

    #[test]
    fn earlyoom_and_kernel_kills_are_read() {
        assert_eq!(parse(EARLY), Some(Kill { name: "chrome".into(), mib: 1472, uid: 1000 }));
        assert_eq!(parse(KERNEL), Some(Kill { name: "python3".into(), mib: 2048, uid: 1000 }));
        let long =
            EARLY.replace("\"chrome\"", "\"fili-mail-windo\"").replace("/opt/google/chrome/chrome", "/usr/bin/fili-mail-window");
        assert_eq!(parse(&long).unwrap().name, "fili-mail-window");
        assert_eq!(parse("daemon.notice: earlyoom: mem avail: 5535 of 11258 MiB"), None);
        assert_eq!(parse("user.notice: Out of memory: Killed process 1 (x) UID:1000"), None);
    }

    #[test]
    fn only_new_lines_of_the_user_are_reported_once_per_name() {
        let dir = env::temp_dir().join(format!("bar-stats-oom-{}", process::id()));
        fs::create_dir_all(&dir).unwrap();
        let log = dir.join("current");
        fs::write(&log, format!("{EARLY}\n")).unwrap();
        // SAFETY: getuid cannot fail
        let uid = unsafe { libc::getuid() };
        let mine = EARLY.replace("uid 1000", &format!("uid {uid}"));
        let mut w = Watch { logs: [Tail::new(log.clone()), Tail::new(dir.join("none"))], uid, told: HashMap::new() };
        let t = Instant::now();
        assert!(w.kills(t).is_empty(), "what was there before the start");
        let mut f = fs::OpenOptions::new().append(true).open(&log).unwrap();
        let other = EARLY.replace("uid 1000", "uid 4242");
        write!(f, "{other}\n{mine}\n{mine}\n{}", &mine[..40]).unwrap();
        assert_eq!(w.kills(t).len(), 1);
        writeln!(f, "{}", &mine[40..]).unwrap();
        assert!(w.kills(t).is_empty(), "same name, too soon");
        // Rotation: a new file
        fs::remove_file(&log).unwrap();
        fs::write(&log, format!("{mine}\n")).unwrap();
        assert_eq!(w.kills(t + REPEAT).len(), 1);
        fs::remove_dir_all(dir).unwrap();
    }
}
