# Plan: ideas taken from Omarchy

Written 2026-12-07 from the Omarchy [4.5](https://omarchy.org/news/2026/11/omarchy-4-5) and
[4.6](https://omarchy.org/news/2026/12/omarchy-4-6) announcements. Steps 1 and 2 are done. Each step is independent.

## Done from the same source

- Column view in Casier (1.30.x), with the horizontal scroll bar in the kit (`FiliHScrollBar`).
- Search filters in Casier (1.31.0): `type:`, `size:`, `modified:`, also from the column headers.

Already in Filigrane before: captive Wi-Fi portal, battery health and cycles, disk usage map.

## To do, in order

### 1. Quiet notifications while a window is fullscreen (done)

- Today: "do not disturb" is manual (`dnd` in `dotfiles/config/quickshell/FiliNotification.qml`).
- First check how to detect it: `niri msg -j windows` (niri 26.04) has no fullscreen field. Look at `layout` (window size
  against output size) and the event stream; a maximized window must not count. If niri cannot tell, stop and report
  (a change in the `fili-niri` fork is a separate decision).
- Behaviour: no popup while the focused window is fullscreen, the notification still goes to the center; critical urgency
  still shows. A setting turns it off.
- No polling and no new daemon: follow the niri event stream the shell already uses, if it does.
- Check: a test next to the notification tests, `tests/fili-shell/run.sh`, then a live try.

### 2. Say when an application is killed for lack of memory (done)

- Today: nothing found.
- First check how Void reports it without systemd (kernel log permissions, `/proc/vmstat` `oom_kill` counter, cgroup
  events). Choose the cheapest that needs no root helper and no resident process.
- Report through `fili-incident` (`docs/api.md`): application name and a notification; nothing is sent anywhere without
  the user's agreement.
- Check: parser or detector tested on a sample, then one provoked case in a memory-limited process.

### 3. Timeline previews and chapter ticks in Cinema (`filigrane-os/fili-video`)

- libmpv is already there. First check whether subtitles and audio tracks by language are already handled.
- Preview images must not slow playback; generate them on demand.

### 4. Video hover scrubbing in Casier's icon view (`filigrane-os/fili-file`) (done, 1.35.0)

- The video under the pointer steps through frames taken over its whole length. Thumbnails cached, generated only on
  hover.

### 5. Displays panel (large)

- Monitor map to drag, rotate, extend or mirror, saved per physical monitor. First list what the fili-shell already
  offers; write its own plan before code.
- Plan: `plan-displays.md` (most of it already exists in Settings > Display).

## Set aside

- **Battery charge limit**: the main machine exposes no `charge_control_end_threshold`; only worth it for hardware that
  does.
- Local models for Lia, a dock on every workspace, icon sets separate from themes, boot snapshots and Secure Boot:
  proposed on 2026-12-07 and not wanted for now.
