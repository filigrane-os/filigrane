# Plan: Sismographe (fili-stats), the resource history of every application

Status: scope accepted on 2026-12-08, nothing written yet. Next step: P1 (collector).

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
| Kernel: `PSI`, `TASKSTATS`, `TASK_IO_ACCOUNTING`, `BPF_SYSCALL`, `CGROUP_BPF` | running kernel | P2 and P3 |

The shared code of `budget` and `traffic.rs` moves into one small library crate (`apps/fili-proc`, path dependency)
instead of being copied a third time.

## Cost rules

1. **Cumulative counters, not snapshots.** CPU time, bytes read and written, network bytes are totals in the kernel:
   one sample every 30 s loses nothing between two samples, the collector stores the difference. A process that ends
   between two samples is caught through the `cutime`/`cstime` of its parent (P1) or exactly by its cgroup (P2).
2. **Adaptive rate.** 30 s by default, 5 s while the window is open (it asks through a control file), no sample while
   the machine is suspended; memory every 30 s from `statm` (cheap), PSS from `smaps_rollup` at most every 10 min.
   File descriptors and threads every 10 min.
3. **Rare writes.** Samples stay in memory and go to disk in one block every 10 min (and on exit), so the SSD is not
   woken every 30 s.
4. **Downsampling with age.** Raw 30 s points for 48 h, mean + max per 5 min for 30 days, per hour for one year.
   Compact binary records (varint deltas), one file per day, under `~/.local/state/filigrane/fili-stats/`.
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
- P2, cgroups v2: each application started by niri or the launcher and each runit service runs in its own cgroup
  (`fili-cg run <name> -- cmd`, a few lines in the run scripts and the `spawn` lines). The kernel then keeps exact
  accounting, short processes included, and the collector reads a handful of files per application.
- Versions: the xbps package version of each application (`xbps-query`, read at start and after an update) is stored
  with its samples, so two versions can be compared.

## Measures

| Measure | Source (P1 / P2) | What it shows |
|---|---|---|
| CPU time | `/proc/PID/stat` / `cpu.stat` | load, by application |
| Memory (RSS, PSS, swap) | `statm`, `smaps_rollup`, `status` / `memory.current`, `memory.peak`, `memory.swap.current` | leaks, peaks |
| Disk read and write | `/proc/PID/io` / `io.stat` | programs rewriting files in a loop |
| Network down and up | `sock_diag` TCP per process + interface counters (rest = "other traffic") / eBPF `cgroup_skb` (P3) | heavy or unexpected traffic |
| Wakeups | `voluntary_ctxt_switches` + `nonvoluntary_ctxt_switches` | battery drain without visible CPU |
| GPU per application | `/proc/PID/fdinfo` (`drm-engine-*`, `drm-memory-*`) | costly rendering |
| Pressure | `/proc/pressure/{cpu,memory,io}` / `cgroup.pressure` per application | "the machine is slow", and who causes it |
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
- `fili-stats query` (JSON): `apps`, `series APP METRIC --since 7d --step 5m`, `findings`, `compare APP V1 V2`. Lia and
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

1. **P1, collector**: `apps/fili-proc` (shared code from `budget` and `traffic.rs`), `apps/fili-stats` daemon
   started by niri (`spawn-at-startup`), `/proc` + `sock_diag` + interface counters + PSI + machine sensors, storage
   and downsampling, `fili-stats query` and `fili-stats top --since`. Done when `budget diff` shows it under the
   ceilings after 24 h and `query` returns a day of data.
2. **P2, cgroups**: `fili-cg`, niri `spawn` lines and runit run scripts, collector reading cgroups when present (falls
   back to `/proc`), PSI and OOM per application.
3. **P3, analysis**: findings, incidents, weekly report, `release`. Optional eBPF network accounting in a tiny root
   service (UDP and QUIC included: Chrome uses QUIC a lot, which `sock_diag` does not see), off by default.
4. **P4, window and bar**: the window in its own repository (`filigrane-os/fili-stats`, pinned by `apps/fili-stats/upstream`
   like the other window applications; the collector moves with it), bar sparklines, about card, Lia brief.

## Open questions

- Root services (`/proc/PID/io` unreadable as the user): P1 shows them for CPU and memory only; full detail needs P2
  (cgroup files are world-readable) or the P3 root service.
- Containers (podman): one entry per container through their cgroup in P2; one "containers" entry in P1.
