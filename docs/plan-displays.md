# Plan: displays (Settings > Display)

Step 5 of `plan-omarchy-ideas.md`. It is an evolution of the existing page, not a new panel.

## What exists (`SettingsDisplay.qml`, `display-save`, kanshi)

- Map of the screens: drag, snap to edges, Apply, Reset, Identify, Rescan.
- Per screen: power, resolution, refresh rate, scale, rotation, VRR. Risky changes revert after 15 s.
- Extending the desktop is niri's normal behaviour.
- Profiles saved per set of physical screens (make, model, serial), applied by kanshi on plug.

## What is missing

1. **Mirroring.** niri has none.
2. **Saved state is invisible.** Nothing says whether this set of screens has a profile or differs from it, and profiles
   cannot be listed or removed.
3. **The map.** Screens are named by connector only (`DP-3`), and it cannot be used from the keyboard.

## Steps, one at a time

### A. Map (small, done)

- Name each screen by its model, connector underneath; elide.
- Tab to a screen, arrows to move it to another side of its neighbours; Apply as today.

### B. Profiles (small, done)

- Under the map: "Saved", "Not saved" or "Changed since saved" for the connected set.
- A set that already has a profile is updated after Apply or Keep. A new set is never saved without the Save button.
- List of saved profiles (screen names), with Remove (`gio trash`).
- A file of `profiles.d` written by hand is listed, never removed; the page says when it applies to these screens.

### C. Mirroring (medium)

- Selected screen: "Show: its own desktop | a copy of <screen>".
- `wl-mirror` (Void package, 137 KB, runs only while mirroring), full screen on the target. A small `fili-mirror`
  starts and stops it; no daemon.
- Saved in the kanshi profile with `exec`, so it comes back on plug. A mirror stops when either screen goes away.
- First check on real hardware: CPU while mirroring, the scale of unequal resolutions, and that the mirror window can
  always be left from the keyboard. If it costs too much, drop C.

## Out of scope

- Brightness and night light stay in the bar panel.
- Workspaces and applications per screen keep their own page.

## Checks

Each step has its cases in `tests/fili-shell/TestShell.qml` with simulated outputs, French strings, and a live try with
a second screen.
