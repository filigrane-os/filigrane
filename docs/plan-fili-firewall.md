# Plan: a firewall application (idea, not started)

Status: idea agreed on 2026-12-14, for later (after Sismographe 0.2). Plan developed on 2026-12-15. Nothing is written.
Name: **Douane** (`fili-firewall`, agreed 2026-12-15): customs check what comes in and what goes out. Three modes
(strict, medium, light) and rule editing agreed the same day.

## What it is

Settings > Firewall (`SettingsFirewall.qml`, root helper `fili-firewall-apply`, iptables) decides what may come **in**.
This application would also decide what may go **out**, program by program, in the spirit of Little Snitch on the Mac.
Sismographe says who uses the network; this one says who may.

It came from a question about Sismographe: "how can I be sure that an application did not send personal data to some
site?" A log of the sites was considered and dropped: names of hosting companies say little, it is read once the data has
left, it would keep a sensitive list, and the content is encrypted anyway. Refusing is a guarantee, a log is not.

## What it protects against, and what not

- **For**: programs that behave but talk too much (telemetry, update checks, remote content, crash reports), and the
  wish to be sure that a given application has no network at all (a PDF viewer, a notes application, an agent's tool).
- **Not for**: malware running as the user. It can ask an allowed program to connect for it (the browser through
  `xdg-open`, D-Bus, a local proxy), replace a program in a folder the user can write, or wait for root. The
  application says so in its about card and in the first-run text, in plain words, and never claims more.

## Prior art: OpenSnitch

The Linux equivalent of Little Snitch. A daemon in Go (`opensnitchd`) running as root, holding every new connection in
an nfqueue until a rule or the user answers; eBPF for the process and DNS; a GUI in Python and PyQt talking to it over
gRPC; rules in JSON under `/etc/opensnitchd/`. Not in the Void repositories (checked 2026-12-15).

Before writing our own: build it in a VM, measure the daemon and the GUI with `budget`, and read how it handles
interpreters, DNS and the Chromium helpers. Expected outcome: a resident root daemon in the path of every packet and
a Python GUI go against the resource rules, so we write our own and take its good ideas. If it turns out light, a
Filigrane window over its daemon is the other road.

## Mechanism (proposed)

The same pattern as the traffic counter of Sismographe (`fili-stats/core/src/traffic.rs`): small eBPF programs written
as instructions, loaded once at boot by a runit service, pinned in bpffs, **nothing of ours resident as root**.

- **Refusing**: `cgroup/connect4`, `connect6`, `sendmsg4` and `sendmsg6` on the root cgroup (TCP, UDP, QUIC). Returning 0
  makes the system call fail with `EPERM`, which programs already handle as "no network". Loopback (`127.0.0.0/8`, `::1`)
  is always allowed: local IPC depends on it. Unix sockets (Wayland, D-Bus, PipeWire) are not touched.
- **Deciding at exec, not at connect**: a tracing program on `sched_process_exec` reads the executable of the task
  (device and inode of `mm->exe_file`) and looks it up in the rules map; one on `sched_process_fork` copies the verdict
  of the parent. The verdict is kept per process (a map by `tgid`, cleaned at exit). The connect hook then does one
  lookup. Field offsets come from `/sys/kernel/btf/vmlinux` at load time (present on the running kernel), as the parent
  walk of Sismographe already does.
- **Inheritance**: a refusal is inherited and never widened by a child. `curl` started by a refused application is
  refused even if `curl` itself is allowed; `curl` started by an allowed application follows its own rule when it has
  one, else the one of its parent. This covers the helpers of the browser and the tools run by an agent.
- **Scope**: processes of the user session only (uid ≥ 1000). Root services (`dhcpcd`, `iwd`, `ntpd`, `xbps-install`)
  are not filtered: they run as root and could remove the rules anyway.
- **Processes started before the programs**: none in practice (loaded before the session); after a reload, the service
  walks `/proc` once to fill the map.
- **If the programs are not loaded**: nothing is refused (fail open). The Settings page, the window and `fili-doctor`
  show it in red: a firewall that cuts the network on a bug is worse than one that says it is off.
- **Kernel**: `CGROUP_BPF`, `BPF_SYSCALL`, BTF, all present on 6.18. The BPF LSM is enabled too (`bpf` in
  `/sys/kernel/security/lsm`): `socket_connect` would be the alternative hook if the cgroup one falls short.

## How a program is recognised

- By its executable file (device + inode, kept with its path for display). A name can be taken by any program; a path
  can be replaced by another file; the inode of a file owned by root cannot be changed by the user.
- Programs from a package: the window shows the package (`xbps-query -o`) and its version. After an update the inode
  changes: the service re-resolves the paths of the rules after each `xbps-install` (hook of Arrivage, or a check of the
  paths' inodes at the next exec of the program), so an update does not reset the rules.
- Programs in a folder the user can write (`~/.local/bin`, `~/.cargo/bin`, a `target/` folder): rules are possible but
  marked "unverified", since any program running as the user can replace the file.
- Interpreters (`python3`, `sh`, `node`, `perl`) never get a rule of their own: a script inherits the rule of the
  application that runs it. Rules by script path would be too easy to fool.
- The name shown is the alias of the application (`fili-file` = Casier, via the `app_id` of its window, like
  Sismographe), falling back to the program name.

## Rules and who may change them

- The user's rules live in their own file, `~/.config/filigrane/fili-firewall.toml` (one table `[apps."PROGRAM"]` per
  rule, format below), not in `firewall.toml`: the Settings page and the `fili-firewall` script rewrite that one whole
  and would drop the tables. The engine (`fili-firewall-engine`, root through pkexec) validates the new rules read on
  its standard input, installs the root-owned copy (`/etc/filigrane/fili-firewall.toml`) and puts it in the map. The rules map is writable by root only: an application cannot allow itself.
- Polkit, two actions: **tightening** (refusing, narrowing to `lan`) needs no password (`allow_active = yes`);
  **widening** asks for it (`auth_admin_keep`, as the incoming rules today). The helper compares with the installed
  copy and refuses a widening called through the first action.
- What happens to a program without a rule is set by the mode (below).

## Modes: strict, medium, light

One setting, `mode = "light" | "medium" | "strict"` in `fili-firewall.toml`, chosen at first run and changed in the window
or the Settings page. The mode only sets how much Douane talks to the user and what a program without a rule may do;
the rules the user wrote apply the same way in every mode.

| | Light (default) | Medium | Strict |
|---|---|---|---|
| Program without a rule | allowed, silently | allowed; its first connection is announced once ("Casier used the network for the first time"), with Refuse and Local network only | refused, then asked (step 4): Allow once, Always, Local network only, Never |
| Program in a folder the user can write ("unverified") | allowed | asked, as in strict | asked |
| Tools run by an agent (`fili-ai-session` and below) | allowed | asked | refused unless a rule allows them |
| Notification of a refusal | only for rules the user wrote, at most one per program per day | one per program per hour | each new program and site, at most one per program per hour |
| After a package update | rules follow the program, nothing said | idem | rules follow the program; a new program of the package is asked |
| Needs | step 1 | steps 1 and 4 (the announcement reuses the notification of step 4) | step 4 |

- Answers given to a question become rules (origin "asked", with the date), editable like the others. "Allow once" is
  not a rule: it lasts until the program ends.
- Changing mode follows the polkit split: towards strict is tightening (no password), towards light is widening
  (password).
- Light is the default: the OS must be forgotten, and an unexpected question at the first boot would be the opposite.
  The first-run screen of the window presents the three modes in one sentence each.
- The three modes are chosen in the window (first run and the Mode sheet, one framed choice each) and in Settings >
  Firewall.

## Creating, editing and deleting rules

A rule is: the program (path, shown with its alias and package), the verdict (`all`, `lan`, `none`, `sites` with its
list of names), an optional note (why), the origin (written or asked) and the date. In `fili-firewall.toml`:

```toml
[apps."/usr/bin/fili-preview"]
allow = "none"
note = "PDF viewer, no reason to go online"

[apps."/usr/bin/fili-mail"]
allow = "sites"
sites = ["imap.example.org", "smtp.example.org"]
```

- **Window**: the Outgoing list has Add (pick a running application, an installed one from the launcher list, or a
  file), Edit (sheet with the verdict, the sites, the note) and Delete, from the toolbar, the context menu, the bar menu
  (Rule > New…, Edit…, Delete) and the keys (⌘N, Enter, ⌫ with a confirmation). From the Refused list and from a
  notification, "Make a rule…" opens the sheet already filled. The incoming rules (ports) get the same three actions.
- **Command line and `ctl`**: `fili-firewall rule add PROGRAM all|lan|none|sites [--site NAME…] [--note TEXT]`,
  `rule set`, `rule rm`, `rule list [--json]`; the same verbs in the `ctl` catalog, so Lia and the bar menu fallback use
  them.
- Deleting a rule sends the program back to the mode's behaviour; deleting a refusal is a widening, so it asks for the
  password like any widening. Every change goes through the root helper, which validates the whole file, so a hand
  edit of `fili-firewall.toml` is checked the same way and refused with a clear message if invalid.
- An unknown program in a rule (path that does not exist) is kept, shown greyed: it may come back with a package.

## Refusals must be visible

A refused application looks broken. The connect hook adds each refusal to a small ring buffer (program, time, address
family, port; no address is kept, as in Sismographe). A user reader (`fili-firewall watch`, started at login, blocked
on the buffer: no CPU at rest, about 1 MB, to measure) sends at most one notification per program per hour, "Épreuve
tried to reach the network and was refused", with an action to open the window, and a `fili-event` (the frequency
depends on the mode). Without the
reader, the counts are still in a map the window and the bar read when opened.

## Steps

State on 2026-12-15: steps 0 and 1 are written in `filigrane-os/fili-firewall` (local clone `~/Projects/fili-firewall`,
not published yet): the engine `fili-firewall-engine` (four programs: connect and sendmsg, IPv4 and IPv6; `lan` is
already in the kernel), `rule`, `mode`, `refusals`, `status`, `watch`, the polkit actions (`tighten` and `refresh`
without a password, `apply` with one, chosen by the first argument), the runit service. Unit tests pass;
the kernel test bench (`sudo make bench`: a test cgroup only, the machine is not filtered) has not run yet. Left for
step 1: the verbs forwarded by the `fili-firewall` script of the distribution, the list in Settings > Firewall, the
watcher started at login, a week with Épreuve refused.

0. **Prototype in a VM** (as for the Sismographe counter): the six programs, loading and unloading, then the tests:
   TCP, UDP and QUIC refused with `EPERM`; DNS of a refused program refused (glibc sends it itself); loopback allowed;
   inheritance (refused parent → allowed `curl` refused); fork-exec chains of Chromium; no measurable slowdown
   (`iperf3`, page loads); unload leaves no trace. OpenSnitch measured at the same time. Done when the tests pass and
   the decision "own or OpenSnitch" is written here.
1. **No network**, one switch per application (allowed, refused), light mode only: `fili-firewall rule add|set|rm|list`
   with `all` and `none`, the list in Settings > Firewall, notification on refusal. Tried first on one that should not need it (Épreuve), after checking what
   it loses (remote images, links: links go through the browser and keep working). Done when Épreuve runs a week
   refused without a visible loss, and `budget diff` shows nothing.
2. **The application** (own repository `filigrane-os/fili-firewall`, pinned by `apps/fili-firewall/upstream`, kit
   `fili-ui`, standard window anatomy): sidebar Incoming / Outgoing / Refused, the mode in the footer; rules created,
   edited and deleted from the window (section above); per application its rule, its package and
   its refusals of the last days (from the map, nothing written to disk beyond the counts). The incoming rules of the
   Settings page move there; the page keeps the main switch, the state (loaded or not) and a button that opens the window.
   The root helper and the eBPF loader move to the repository with it, as the collector moved to Sismographe. Menu in
   the bar, about card, Lia brief, `ctl` catalog (`rule add`, `rule set`, `rule rm`, `rule list`, `mode`, `refusals`), share: `NO_SHARE`.
3. **Finer rules**:
   - 3a, **local network only**: the same address ranges as the incoming rules (`LAN4`, `LAN6`), plus loopback. Cheap: a
     comparison in the connect hook. Built with step 1 (verdict `lan`, `classify4`/`classify6`, tested by the bench).
   - 3b, **chosen sites**: the kernel sees addresses, not names. A `cgroup_skb` ingress program reads the DNS answers to
     the program (UDP 53 from the resolver) and fills a map address → name per program, kept for the TTL; the connect
     hook allows an address only if that program resolved an allowed name to it. Limits: shared addresses (CDNs) let
     through any site behind them; DNS over HTTPS or TLS (Chromium "secure DNS", Firefox) is invisible, so site rules
     are not offered for browsers.
4. **Ask at the first connection** (once, always, never). The last step: it is the costly one and the tiring one.
   First try **refuse, then ask**: the first attempt fails, the notification asks, the answer becomes a rule, the
   application retries (most do, or the user does). No queue, no resident root service. A real "hold the connection
   until the answer" needs an nfqueue and a daemon as root in the path of every new connection: only if the first form
   proves unusable, and only after `budget`. This step opens the medium and strict modes.

   **Built (2026-12-15), refuse-then-ask form.** The kernel decides with a mode entry in the rules map (key 0: ALL in
   light and medium, NONE in strict; medium flags it "announce"); an LRU map announces the first connection of each
   program once per boot. The watcher (`fili-firewall-engine watch`) turns those events into notifications with buttons
   (medium: Refuse, Local network only; strict: Allow, Local network only, Never), and the answer runs
   `fili-firewall-engine rule answer PATH all|lan|none` (origin "asked"). An interpreter is never asked about: the
   question goes to the program that runs it. The "unverified" row is built in the kernel as "the program file is not
   owned by root" (read from the inode, so a file the user built or downloaded): medium refuses and asks it. A
   root-owned file in a folder the user can write is not caught. "Allow once" is built: `fili-firewall-engine once PATH` (root,
   polkit asks as for `apply`) lists the program in `/run/fili-firewall.once`; `sync` puts it in the kernel as "all"
   while a process runs it and drops it after, and the watcher calls `refresh` when it no longer sees it. The agent row
   is built: `sync` marks the program of the agents' sessions (`/usr/bin/fili-ai-session`) with a verdict-less entry,
   and in medium what runs below it without a rule (on itself or on a parent) is refused and asked.

## Open questions

- Chromium: one rule for the browser and its helpers (they inherit), or a way to tell its "utility" processes apart?
  Probably one rule: the browser is allowed anyway.
- Containers (rootless Podman): the network goes through `pasta`/`slirp4netns`, so one entry "containers".
- Flatpak, AppImage: not used by Filigrane; an AppImage counts as a program in a folder the user can write.
- Lia and the agents: settled by the modes (tools run by an agent are asked in medium, refused in strict); which tools
  get a default rule (`git`, the agent itself) is decided with step 1.

## Limits to tell the user

- A refused application can still ask another one, the browser for instance, to open an address.
- An application that is allowed can send anything to the sites it may reach.
- A program running as root can remove the rules; root services are not filtered.
- Loopback and local sockets stay open: a local proxy is a way out.
- A refusal must be visible, or an application looks broken for no reason.

## Next (state on 2026-12-16)

Repository `filigrane-os/fili-firewall` (clone `~/Projects/fili-firewall`). **v0.1.0 released 2026-12-16** (`main` created
at develop's head ee4f2f7, CI tagged it), pinned here with `ref=v0.1.0`. Built since step 4: medium and strict with questions (Allow once, Always allow, Local network
only, Never), "unverified" and agent rows, Allow once, rules on the link of a program that updates itself
(`~/.local/bin/claude`, older version kept while it runs), engine reloads itself when its programs changed, watcher
follows a reloaded ring buffer, the language chosen in Filigrane, rule panel says "outgoing" and leads to the incoming
ports. Local package: `FILI_SRC_FILI_FIREWALL=$HOME/Projects/fili-firewall distro/build-repo.sh --app fili-firewall`.

In this order:

1. **Live test by the user**: done 2026-12-15 (bench 34/34 after a fix of the bench's own "allow once" test, `claude`
   rule on its link, strict question with "Allow once").
2. **Default rules declared by the applications**: built 2026-12-15. Contract in `docs/api.md`, "Firewall"
   (`shell/firewall/<program>.toml`: `allow`, `why`, `why_fr`, optional `program`; installed to
   `/usr/share/filigrane/shell/firewall/`); Douane (`core/src/declared.rs`, commit 89f3089) keeps only root's files for
   root's programs under `/usr`, below the user's rules, counted by the widening check, shown with their reason in
   `rule list` and the window (origin "package", a choice of the user replaces it), `declared check FILE`;
   `check-app-window.py` holds `FIREWALL` / `NO_FIREWALL`. Facteur's declaration: PR filigrane-os/fili-mail#45.
   Left:
   - ~~bench~~: passed 2026-12-15 (declared none on socat, user rule over it, outside /usr ignored), after a fix
     (commit 77cb652: a user's rule given by another path of the same file, `/usr/sbin` → `/usr/bin`, was replaced by
     the declaration);
   - ~~declarations~~: written 2026-12-15, merged on `main` of each application (they ship with its next release, then
     its version goes in `FIREWALL`). "all": Facteur, Conversations (and its two bridges), Agenda, Rolodex, Arrivage,
     Aiguillage, Synoptique (CLI and window), Baladeur (MusicBrainz), Cinema (web addresses); "lan": Casier (servers of
     the local network; gvfs connects); "none": Épreuve, Carnet, Cassette, Sismographe (CLI and window). Lia declares
     nothing (`NO_FIREWALL`): an inherited "all" on its daemon would hide its agents; Douane marks `fili-ai-daemon` as
     an agent's session too (commit eb35132).
   - A declared "none" or "lan" is its program's own, not inherited (commit fa46c75, kernel `OWN_ONLY`): the browser,
     `fili-share` or another application started by a viewer keep the network. Bench test "declared none, not
     inherited" (xargs): passed 2026-12-15.
3. **3b, chosen sites**: built 2026-12-15 (commits 0ceb838, 1ed2b3d, 1107ed5), verdict `sites` with `sites = [..]` in
   the rules, `rule add|set PROGRAM sites --site NAME…`, fourth choice of the window with the list of sites in the rule
   panel and the new rule sheet. Kernel: connections to port 53 of a resolver of `/etc/resolv.conf` (watched: a change
   refreshes the maps) are allowed and their socket marked with the program (`fw_dns`, LRU hash by socket cookie: socket storage would need BTF); a `cgroup_skb`
   ingress program (`dns`) reads the UDP answers to marked sockets, and when the question is a listed name of that
   program (`fw_names`) records its A/AAAA answers in `fw_addrs` (LRU, about 19 h); the connect hooks allow a `sites`
   program loopback and those addresses only. The outermost `sites` rule of the process chain applies, so a child
   inherits it. Not offered in declarations nor in the notification answers. Limits (README): shared CDN addresses,
   DoH/DoT and DNS over TCP not read, TTL ignored, an address resolved before the rule refused until asked again.
   Bench passed 2026-12-16 (7 "sites" tests, after two fixes: the socket storage map needed BTF, replaced by an LRU
   hash by cookie, d8e7282; the "under rule none" test aimed at an address, ff92d59). Live try 2026-12-16: `curl` with
   `sites = ["example.org"]` reaches example.org, not www.wikipedia.org; www.example.org passes too, because it has the
   same Cloudflare addresses (the CDN limit, as documented). Found on the way: commands of PATH were missing from the
   new rule sheet (commit 0d918f1).
   Then, asked live: the new rule sheet made plainer (one search field, the four verdicts with what each means, filled
   from the program's rule, 52b1159), and a refusal says why and where: one line in the terminal of the command that
   failed (the event carries the controlling terminal and the address; the address is never written down), else a
   notification (d63ea49, 02cc1f8; tried live 2026-12-16).
4. Done: **v0.1.0** released, pinned, README rows (applications and weight). Next releases: a PR `develop` → `main`.

Kit follow-up: `FiliDialog` caps its card at the window's height but does not scroll, so a tall sheet (Douane's new
rule sheet with sites, in a window under about 680 px) loses its buttons; the body should scroll when too tall.
