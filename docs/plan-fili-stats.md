# Plan: Sismographe (fili-stats), the resource history of every application

Status: scope accepted on 2026-12-08. P1 (collector) written on 2026-12-13, see « P1 as built »; its 24 h measurement is
still to do. P3 (analysis) written the same day, before P2, see « P3 as built ». P2 became a network counter in the kernel (0.2.0).

## What it is

Activity monitors (`htop`, `btop`, the bar tooltips) show the present. Sismographe keeps the history, per application
and per service, and turns it into answers: who drained the battery last night, which program leaks memory, did
Casier 1.32 get heavier than 1.31, what talks to the network while the screen is locked. It is a small resident
collector plus a window that only runs when opened.

The first rule is that measuring costs nothing visible: the OS must stay out of the way (`AGENTS.md`, « Ressources »).

## What already exists (reuse, do not rewrite)

| Piece | Where | Reused for |
|---|---|---|
| Grouping of processes per program, system vs user work, PSS | `apps/budget` | attribution of processes to an application |
| TCP bytes per process through netlink `sock_diag`, no privilege | `apps/bar-stats/src/traffic.rs` | network per application (P1) |
| OOM kills read from socklog, turned into incidents | `apps/bar-stats/src/oom.rs` | events on the graphs |
| Incidents, events, `ctl` catalogue, context | `docs/api.md` | output of the analysis, queries by Lia or scripts |
| Kernel: `PSI`, `TASKSTATS`, `TASK_IO_ACCOUNTING`, `BPF_SYSCALL`, `CGROUP_BPF` | running kernel | network counter |

## P1 as built

Where this section and the rest of the plan differ, this section is right.

- **No shared crate.** `bootstrap.sh` and `distro/build-repo.sh` treat every folder of `apps/` as one tool and hash only
  its own files, so the netlink code of `traffic.rs` is copied into `apps/fili-stats/src/net.rs`.
- **Text files, not binary**: one per UTC day, one letter per line kind (format at the top of `src/store.rs`), readable
  with `rg`. Only groups that did something are written between two keyframes (every 10 min).
- **Commands**: `run`, `top`, `series`, `events`, `status` (cost of the collector), `compact`, `fast`; `--json` for
  programs. They replace the `query` command.
- **The kernel walks its whole TCP table for each socket read** (about 10 ms here, whatever the number of connections).
  The sockets are therefore read in one dump for IPv4 and IPv6, and only after 256 KiB on the interface or at a
  keyframe. Attribution of small traffic can be up to 10 min late; no byte of an open connection is lost.
- **Memory is `RssAnon`, not PSS**: `smaps_rollup` took 225 ms for 400 processes, three times all the other details.
  RSS is kept too, but adds shared pages once per process (Chrome: 17 GB of RSS for 6 GB allocated).
- **Disk counters** are read only for processes that used CPU since the last sample; they are cumulative.
- **Wakeups** are the time slices of `schedstat`, all threads, every 10 min.
- **Measured cost** (2026-12-13, 8 cores, about 400 processes, 10 min with a keyframe and a write): 0.066 % of one CPU and
  3.1 MB of RSS. Slightly above the two ceilings (0.05 %, 3 MB); to be judged on the 24 h measurement.
- **Network**: the bytes of `tcp_info` are payload only, so the headers are added from the segment counts (66 bytes per IPv4
  segment, 86 per IPv6 one). Connections closed between two reads are announced by the kernel (multicast groups of
  `sock_diag`, no root needed) with their final counters; one that was never seen open goes to the last program that
  talked to the same address (kept in memory only, never written). Over 21 minutes of use about half of the bytes were
  still `other-traffic`: UDP and QUIC, and short connections to an address never seen before.
- `app_id` aliases are left to P4, where names are shown.

## P3 as built

P3 came before P2: the rules work on what P1 records, while P2 needs a root hook at login (the session lives in one cgroup
owned by root) and mostly adds the pressure and the exact memory peak of each application.

- **Commands**: `findings`, `report` (top consumers, change since the period before, findings), `compare APP [VERSION...]`,
  `release APP` (a README table line), `check`. `--json` for the first three.
- **Versions**: the collector writes a `version` event when an application or a service starts, read from the xbps package
  database; `dev` for a program run from the home folder.
- **`check`** is started by the collector every hour, in a process of its own (the history it reads would stay in the memory
  of the collector). A *warning* becomes an incident (`fili-incident usage`), at most once a week for the same rule and
  application (`notified`, next to the data); a *notice* is only listed. Cost on seven days of raw samples (23 MB, more than
  compaction ever leaves): 0.4 s of CPU, 19 MB.
- **Rules** (`src/analysis.rs`), on the last 24 h unless said otherwise, « background » = without the focus:

| Rule | Notice | Warning |
|---|---|---|
| busy | 10 % of a core for an hour in the background | 80 % for 20 min, still going |
| locked | 5 % of a core while the screen is locked (30 min at least) | |
| leak | memory only goes up for 6 h, by 30 % and 100 MiB | by 500 MiB; or open files, threads (by 50 %) |
| wakeups | 300 per second, application never focused | |
| writes | 4 GiB in the background | |
| unusual | background CPU or network twice the median of the days before (4 days at least) and 5 deviations above | |
| regression | a version against the one before, 4 h each: background CPU +50 %, memory +30 % | |
| pressure | programs waited 30 min for the CPU, 5 min for memory, 15 min for the disk | |
| heat | the processor was slowed down by its heat for 2 min in 24 h, or stayed within 5 °C of its limit for 30 min | slowed down for 10 min, the last time less than 2 h ago |

- **Compacted rows keep the background part** of CPU and writes (`bg_cpu`, `bg_wr`): a 5-minute bucket with 30 s of focus
  counted as fully in use otherwise, and the days before looked quieter than today.
- The network per application of a regression, and the automatic weekly report, are left for the window (P4).

## Cost rules

1. **Cumulative counters, not snapshots.** CPU time, bytes read and written, network bytes are totals in the kernel:
   one sample every 30 s loses nothing between two samples, the collector stores the difference. A process that ends
   between two samples is caught through the `cutime`/`cstime` of its parent.
2. **Adaptive rate.** 30 s by default, 5 s while the window is open (it asks through a control file), no sample while
   the machine is suspended; memory every 30 s from `statm` (cheap), details at most every 10 min.
   File descriptors and threads every 10 min.
3. **Rare writes.** Samples stay in memory and go to disk in one block every 10 min (and on exit), so the SSD is not
   woken every 30 s.
4. **Downsampling with age.** Raw 30 s points for 48 h, mean + max per 5 min for 30 days, per hour for one year.
   One text file per day, under `~/.local/state/filigrane/fili-stats/`.
   Target: a few MB per day before downsampling, under 50 MB in total.
5. **The collector measures itself** and the result is recorded like any other program. Ceilings: under 3 MB of RSS,
   under 0.05 % of one CPU on average, checked with `budget save` / `budget diff` and added to
   `dotfiles/config/budget/limits`.
6. Rust, `libc` only, no async runtime, one thread. No Prometheus, Grafana, netdata or collectd (resident, heavy).

## Attribution: what an "application" is

- P1, from `/proc`: a process belongs to the window application or service it descends from (process tree, like
  `budget`): direct children of niri (and the niri `spawn` wrappers), of `runsv` (system and user services), of the
  terminals (counted under the terminal, with the command as detail). Chrome, Electron and their helpers collapse into
  one entry. The `app_id` of niri windows (`niri msg -j windows`, read on change only) gives the displayed name and the
  alias (`fili-file` = Casier).
- Cgroups were planned (P2) and dropped: for services they would only add the disk writes of root, and that needs the memory
  controller on for the whole machine. `/proc` already gives their CPU and memory. The real gap was the network, closed by
  the counter in the kernel (below). Applications are not moved to cgroups either.
- Versions: the xbps package version of each application (`xbps-query`, read at start and after an update) is stored
  with its samples, so two versions can be compared.

## Measures

| Measure | Source | What it shows |
|---|---|---|
| CPU time | `/proc/PID/stat` | load, by application |
| Memory (RSS, PSS, swap) | `statm`, `smaps_rollup`, `status` | leaks, peaks |
| Disk read and write | `/proc/PID/io` | programs rewriting files in a loop |
| Network down and up | `sock_diag` TCP per process + interface counters (rest = "other traffic") / eBPF `cgroup_skb` on the root cgroup | heavy or unexpected traffic |
| Wakeups | `voluntary_ctxt_switches` + `nonvoluntary_ctxt_switches` | battery drain without visible CPU |
| GPU per application | `/proc/PID/fdinfo` (`drm-engine-*`, `drm-memory-*`) | costly rendering |
| Pressure | `/proc/pressure/{cpu,memory,io}` | "the machine is slow", and who causes it |
| Threads, file descriptors | `status`, `/proc/PID/fd` (every 10 min) | handle and thread leaks |
| Machine | battery power (`power_supply`), CPU temperature and frequency (`hwmon`, `cpufreq`) | heat, throttling, drain |
| State | screen locked, focused application (`fili-context`), suspended | "idle" vs "in use" |

Events stored next to the samples and drawn as marks on the graphs: application start and end, version change,
xbps transaction (install dates of the package database), suspend and resume, OOM kill, incident.

Not collected: hosts, domains, URLs, window titles, file names. Bytes and times only.

## Analysis (rules, no AI)

Each rule is explainable in one sentence and shown with its graph.

- **Idle activity**: CPU, network, disk or wakeups while the application is not focused, or the screen is locked. The
  best bug finder: a background application should do almost nothing.
- **Leak**: memory (or descriptors, threads) rising steadily for hours without coming back down (slope + minimum of
  the sliding window).
- **Anomaly**: deviation from the application's own baseline (median and MAD per hour of use), not from a fixed
  ceiling.
- **Regression**: same application, two versions, same kind of use: CPU per active hour, memory median and peak,
  network per hour.
- **Pressure cause**: during a PSI spike, the applications whose usage jumped.

Outputs:
- Incidents through `fili-incident` (one per finding, throttled), never a new notification channel.
- A weekly report (top consumers, changes from last week, findings), shown in the window and readable as JSON.
- JSON commands: `top --json`, `series APP METRIC --since 7d --step 5m`, then `findings` and `compare APP V1 V2` (P3). Lia and
  scripts use it; Sismographe works without Lia.
- `fili-stats release APP`: the version / CPU / RAM line for the README of an application, measured from real use
  (replaces the hand measurement done at each release).

## Window (P4)

Qt Quick, kit `Fili.UI`, anatomy of Casier (`app-window.md`), menu shared with the fili-bar, about card, debug panel.

- Sidebar: Overview, Applications, Services, Network, Findings, Reports.
- Overview: stacked area of CPU, memory, network per application over a chosen period (hour, day, week, month), event
  marks, pressure band.
- Application page: its series, its versions side by side, its findings, idle vs in-use split.
- Heat map of the week (hours x days) for one metric.
- Charts drawn with plain Qt Quick `Shape`/`Canvas` items, no shader effects (software rendering).
- Bar module: sparklines in the existing system tooltip, read from the collector's latest block.

## Phases

1. **P1, collector** (written): `apps/fili-stats` daemon
   started by niri (`spawn-at-startup`), `/proc` + `sock_diag` + interface counters + PSI + machine sensors, storage
   and downsampling, `fili-stats top` and `fili-stats series`. Done when `budget diff` shows it under the
   ceilings after 24 h and `series` returns a day of data.
2. **P2, network counter** (written, 0.2.0; replaces the cgroups): three eBPF programs loaded at boot by the runit service
   `fili-stats` (`fili-stats traffic on`), nothing resident as root but `pause`. Bytes per socket with the process that opened
   it, UDP and QUIC included; readable by every user, no address kept. Without it the collector uses `sock_diag`. Tested in
   a virtual machine: attribution of TCP, UDP and ended programs, removal, no measurable slowdown. The kernel also keeps the
   name of the program and of its closest parents, so a program that lives less than one sample is counted under the one
   behind it. Left in "other traffic": UDP sockets opened before the counter, connections accepted by a server that has
   ended, and packets without a socket. First 53 minutes on a real machine: nothing unnamed received, 0.7 % sent.
3. **P3, analysis** (written): findings, incidents, report, `release`.
4. **P4, window and bar**: the window in its own repository (`filigrane-os/fili-stats`, pinned by `apps/fili-stats/upstream`
   like the other window applications; the collector moves with it), bar sparklines, about card, Lia brief.

## Open questions

- Root services (`/proc/PID/io` unreadable as the user): CPU, memory and network; not their disk writes.
- Containers (podman): one "containers" entry.
