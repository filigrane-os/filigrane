# Plan: Arrivage (fili-update), the updates of Filigrane

Status: v1 scope accepted on 2026-12-08. P1 done the same day (`~/Projects/fili-update`, local only, not published):
`fili-update check [--refresh] [--json]`. P2 done too (`apply`, `status`, root helper), tested with fake programs
only; first real upgrade made the same day (3 packages, snapshot taken). P3 (the window) written, checked off screen
with fake programs, waiting for a live test. P4 bar module written, same live test.

## What it is

One window that lists everything that can be updated on the machine and installs it, with a snapshot taken first. It
replaces the floating terminal of `bar-update`. Searching, installing and removing software is v2, not in this plan.

## Sources

| Source | Read | Apply |
|---|---|---|
| Void and Filigrane packages (`fili-*` included) | `xbps-install -un` (`-Mun` to refresh: no root, nothing written) and the package database | root helper |
| Restricted packages | `fili-restricted check` | build as the user, install through the root helper |
| Distribution (git clone) | `git fetch`, then `git log HEAD..@{u}` | `git pull --ff-only`, then `bootstrap.sh` in a terminal |
| Codex, opencode | installed release in `~/.local/opt` against the latest on GitHub | `fili-ai update` (as the user) |

Claude Code updates itself and is not listed. A source that is absent (no agent, no git clone) is not shown. A distribution clone with local changes or
diverged commits is shown with the reason and is not pulled.

## Features

- One list grouped by source: current and new version, download size, change of disk usage.
- Release notes for `fili-*` applications (GitHub releases), upstream page for the others.
- "Update All": progress per package, foldable log. No per-package selection for Void packages (partial upgrades break
  a rolling release). `xbps` itself goes first when it has an update.
- Disk space checked before starting. No cancel button while packages are being installed.
- Snapper snapshot before and after when a `root` snapper configuration exists (what `void-update` does); the window
  says so when there is none.
- Reboot needed (kernel, glibc, niri) is announced, never triggered.
- Errors in plain words (dependency conflict, mirror down, disk full, xbps locked) and an incident (`fili-incident`).
- Bar module with the count, and the notification of `watch-void`.

## Rollback

v1 shows the snapshot number and the restore steps. It does not restore by itself: on the T2 layout the root subvolume
is restored while not mounted (`hardware/mac-t2/README.md`), and there is no boot entry per snapshot. One-click rollback
needs that boot entry first.

## Technology

- Own repository `filigrane-os/fili-update`, Rust + Qt Quick with `Fili.UI`, standard window anatomy, bar menu, `ctl`
  catalogue, Lia brief, `NO_SHARE`. No daemon.
- `fili-update check|apply|status` without a window; the window and the bar module use the same output.
- Root helper called through `pkexec` (fili-shell asks for the password), policy `org.filigrane.update`:
  - `upgrade`: administrator password. Fixed verbs only, no free xbps arguments.
- No new sudoers rule.

## Steps

1. P1: command line `check` for the four sources, with tests on recorded outputs.
2. P2: root helper, polkit policy, `apply` with snapshots and reboot detection.
3. P3: window.
4. P4: bar module (shipped by the application, written; `bar-update` steps aside while it is linked). `bar-update` is
   removed when the application is pinned; `watch-void` keeps refreshing both.
5. P5: live test, then publication, pin here, README weight.
