# Plan: Synoptique (fili-doctor), the system as live diagrams with repair actions

Status: P1 to P6 done. P1 to P3 released as v0.1.0, P4 (incidents, "Recently", "Troubleshoot…"), P5 (Wi-Fi) and P6
(Bluetooth) tested live and released as v0.2.0 on 2026-12-14 (filigrane-os/fili-doctor), pinned here in
apps/fili-doctor/upstream; "Troubleshoot…" in the sound, network and Bluetooth panels of the bar. v0.3.0 released and
pinned on 2026-12-14: "Recently" for the Wi-Fi and the Bluetooth (iwd, bluetoothd and kernel logs from socklog), an
Internet box, link speed, channel, IPv6, Bluetooth kinds, profiles and an idle sound box. v0.4.0 released and pinned
on 2026-12-15: Power & heat (power source, limits, processor, heat, fans), Printing (CUPS: jobs, queue, driver,
connection, printer) and Calls (camera, microphone, screen sharing) diagrams, with their findings, repairs and "Recently".
Next: new domains, to choose (displays, disks, updates).
Display name **Synoptique** (chosen by
Thomas on 2026-12-14), program `fili-doctor`. A synoptic panel is the wall diagram of a control room (power plant,
railway): the whole installation at a glance, with the faulty part lit up. That is what this app is.

## Why

On 2026-12-14 the sound of Chrome stopped. The cause took many commands to find: a second WirePlumber had taken the sound
cards, the session's WirePlumber recreated its nodes under new names (`…Speaker__sink.9`), the speaker DSP rule no
longer matched them, the speaker loopback pointed at a sink that no longer existed, and WirePlumber itself was stuck. The
same day, the default output had silently become a muted virtual sink left by the demo recording. None of this was
visible anywhere: the bar showed a sound output, Chrome showed it was playing.

Sound, Wi-Fi and Bluetooth are chains of pieces. When one link breaks, the user sees only "no sound" or "no network".
The doctor shows the chain as a diagram, marks the broken link in plain words, and offers the action that repairs it.

## Principles

1. **The flowchart is the interface.** Each domain is one diagram, read left to right, from what the user uses to the
   hardware: Applications → Routing → Effects → Output → Sound card → Speakers. Not a force-directed graph: fixed
   columns, one per layer, so the same picture comes back every time and anyone can follow the arrow. A healthy link is
   a thin line; a broken one is red, dashed, with a word on it ("no destination", "stuck", "muted").
2. **Plain words first, technical names on demand.** A node says "MacBook speakers", "Chrome", "Sound effects of the
   speakers"; the PipeWire name, id, driver and properties are in its detail panel. Every state is also a word and an
   icon, never colour alone (HIG).
3. **One finding = one cause sentence + one action.** "Chrome plays to an output that no longer exists. → Send Chrome
   to the MacBook speakers." The action is a button on the node, also in the list of findings under the diagram.
4. **Read-only until the user clicks.** Opening the window changes nothing. Each action says what it will interrupt
   ("all sound stops for 2 seconds") before it runs, and is reversible when possible (previous default output kept).
5. **CLI first.** Every check and action is a `fili-doctor` command and a `ctl` verb, so Lia, `fili-incident`
   handlers, `fili-audio-guard` and scripts use the same code as the window.
6. **Costs nothing when closed.** No resident daemon. Checks run on demand; while the window is open it follows
   changes (PipeWire registry events, iwd/bluez D-Bus signals) instead of polling.

## What already exists (reuse)

| Piece | Where | Reused for |
|---|---|---|
| History of every program (CPU, memory, network, events) | Sismographe (`fili-stats`) | "what happened before": a timeline under the diagram |
| Sound stack watchdog, restart, log | `fili-audio-guard`, `~/.local/state/filigrane/logs/audio-guard.log` | the "restart" action, the recent errors of the stack |
| Mac T2 sound knowledge (DSP rule, Speaker loopback) | `hardware/mac-t2/audio/`, `setup.sh --only audio` | hardware-specific checks, loaded only on that machine |
| Output switch prompt and its memory | `FiliAudioSwitch.qml`, `~/.local/state/filigrane/audio-switch.json` | "forget this output" action |
| Incidents, `ctl` catalogue, events | `docs/api.md`, `fili-incident`, `fili-api` | findings become incidents; actions are `ctl` verbs |
| Window, header, sidebar, footer, panels, buttons | `Fili.UI` kit | the window (the diagram view is new, added to the kit only if a second app needs it) |

## The diagrams

### Sound (first domain)

Columns: **Applications** (streams: Chrome, Baladeur…) → **Routing** (default output, WirePlumber) → **Effects**
(filter chains: T2 speaker DSP, loopbacks) → **Outputs** (sinks: speakers, headphones, HDMI screen, Bluetooth headset,
USB interface) → **Cards** (ALSA cards and profiles, Bluetooth devices) → the device itself. Inputs (microphones) are a
second, smaller diagram in the same view. WirePlumber, PipeWire and pipewire-pulse are shown as a band above the
diagram with their state (running, stuck, restarting).

Source: one `pw-dump` (JSON) for the graph, the registry subscription while open; `/proc` for process states;
`fili-audio-guard status` and the end of its log.

Findings, from real cases first:

| Finding | Detection | Action |
|---|---|---|
| WirePlumber stuck | no answer to `wpctl status` within 2 s, or SIGTERM pending in `/proc/PID/status` | Restart the sound service (KILL, the guard restarts it) |
| Default output is virtual or silent | default sink has `node.virtual`, is a null sink, or is muted/volume 0 | Choose this output (list of real outputs) |
| Speaker effects missing | a speaker sink exists without its expected filter chain (machine rule) | Restart the sound service; if it comes back, show the cause (renamed node) |
| Link to nothing | a loopback or stream targets a node that does not exist | Send to the default output |
| Card busy | "Device or resource busy" in the log within the last minutes; holder process if readable | Show who holds it; restart the sound service |
| Card profile off | card with profile `off` while it has outputs | Turn on (best profile) |
| Bluetooth headset in call mode | headset on HFP/HSP while nothing records | Switch to music quality (A2DP) |
| Remembered output gone | WirePlumber `default-nodes` names a sink that no longer exists | Forget it |

### Wi-Fi (second domain)

Applications → DNS → Route / gateway → IP address (lease) → Wi-Fi network (iwd) → Wi-Fi card (driver, power save,
rfkill). Sources: `iwctl`/iwd D-Bus, `ip -j`, `/etc/resolv.conf`, one ping to the gateway and one DNS query only when
asked. Findings: blocked radio, no IP or stale lease (the Wi-Fi switch case of 2026-10-26), no gateway answer, DNS
failing while the gateway answers, power save on with a Bluetooth headset (Mac T2). Actions: reconnect, renew,
forget and rejoin, restart iwd (root, confirmation).

### Bluetooth (third domain)

Applications (sound streams) → Device (headset, mouse…: connected, profile, codec, battery) → Controller (powered,
rfkill, firmware) → bluetoothd. Findings: controller off or blocked, device paired but not connected, transport errors
in the audio log (the 11:41 and 12:21 cases of 2026-12-14), factory firmware. Actions: reconnect, switch profile,
power-cycle the controller, restart bluetoothd (root, confirmation).

Later domains, same model: displays, power and heat (from Sismographe: throttling), disks, runit services.

## Root actions

`sv restart iwd|bluetoothd` already runs without a password (`sudo sv`). The doctor asks in the window with the exact
command shown, and never runs a root action from the CLI without `--yes`. Nothing outside `sv` needs root in the first
three domains.

## Program

- Rust binary in its own repository `filigrane-os/fili-doctor` (same CI, tags and pin rules as the other apps), window in
  Qt Quick with `Fili.UI`, like Sismographe.
- `fili-doctor check [sound|wifi|bluetooth] [--json]`: findings, exit status 0 healthy, 1 finding.
- `fili-doctor graph sound --json`: the diagram (nodes, columns, links, states) that the window draws.
- `fili-doctor fix <finding-id> [--yes]` and named actions (`set-default`, `restart-sound`, `forget-output`…), each
  logged to `~/.local/state/filigrane/fili-doctor/actions.log` with what it changed and how to undo it.
- `ctl` catalogue `shell/ctl/fili-doctor.json`; incident handler so a Sismographe or audio-guard finding opens the doctor
  on the right diagram; Lia brief `shell/lia/fili-doctor.md`.
- Bar: no module of its own; the sound, network and Bluetooth panels get a "Troubleshoot…" entry that opens the
  matching diagram.

## Phases

1. **P1, sound check in CLI**: `pw-dump` parser, the eight findings above, tests with recorded dumps (today's broken
   graph kept as a fixture). No window.
2. **P2, sound diagram**: the window with the fixed-column flowchart, plain names, detail panel, findings list.
3. **P3, sound actions**: buttons, confirmation text, actions log, undo of the default output. Live test by Thomas,
   then v0.1.0.
4. **P4, links**: "Troubleshoot…" in the bar panels, incident handler, Sismographe timeline under the diagram, Lia
   brief.
5. **P5, Wi-Fi** diagram, findings, actions.
6. **P6, Bluetooth**.

## Open choices

- ~~Whether the audio guard should run `fili-doctor check sound` after each restart and notify with the finding.~~
  Yes (P4): 10 s after a restart, `fili-doctor check sound --incident`; one notification per finding and hour at most.
