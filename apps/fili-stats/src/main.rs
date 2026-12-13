// Sismographe (fili-stats): resource history of every application and service (plan: docs/plan-fili-stats.md).
// fili-stats run                      the collector (started by niri, one per user)
// fili-stats top [--since 1d] [--by cpu|bg|mem|peak|disk|write|net|wake|gpu|focus] [--kind a|s|t|k|c|u|o] [-n 20] [--json]
// fili-stats series NAME|machine METRIC [--since 1d] [--step 5m]      JSON points
// fili-stats events [--since 1d] [--json]                              start, end, sleep, collector
// fili-stats status [--json]                                           collector cost and data size
// fili-stats compact                                                   downsample old files now
// fili-stats fast                                                      5 s samples for the next minute
mod collect;
mod machine;
mod net;
mod procs;
mod report;
mod store;

use std::{env, fs, process};

const USAGE: &str = "usage: fili-stats run | top [--since 1d] [--by cpu|bg|mem|peak|disk|write|net|wake|gpu|focus] [--kind a|s|t|k|c|u|o] [-n N] [--json]
       | series NAME|machine METRIC [--since 1d] [--step 5m] | events [--since 1d] [--json] | status [--json] | compact | fast
group metrics:   cpu bg-cpu rss read write rx tx procs focus own swap threads fds wake gpu
machine metrics: cpu mem swap psi-cpu psi-mem psi-mem-full psi-io rx tx battery temp freq locked";

fn main() {
    // `fili-stats top | head` ends quietly: Rust ignores SIGPIPE, and println! then panics
    unsafe { libc::signal(libc::SIGPIPE, libc::SIG_DFL) };
    let args: Vec<String> = env::args().skip(1).collect();
    let rest = args.get(1..).unwrap_or(&[]);
    let code = match args.first().map(String::as_str) {
        Some("run") => collect::run(),
        Some("top") => report::top(rest),
        Some("series") => report::series(rest),
        Some("events") => report::events(rest),
        Some("status") => report::status(rest),
        Some("compact") => {
            let n = store::compact(&store::dir(), collect::now() as i64 / 86400);
            println!("{n} file(s) downsampled or removed");
            0
        }
        Some("fast") => {
            let dir = store::dir();
            let ok = fs::create_dir_all(&dir).and_then(|_| fs::write(dir.join("fast"), b"")).is_ok();
            if ok { 0 } else { 1 }
        }
        Some("-h" | "--help" | "help") => {
            println!("{USAGE}");
            0
        }
        _ => {
            eprintln!("{USAGE}");
            2
        }
    };
    process::exit(code);
}
