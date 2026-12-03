# Plan: named themes

The user picks a whole look (colours, accents, font, radii, terminal palette, window borders, wallpaper) by its name,
from one file, and switches to another in one click or one command. **It must cost nothing at run time**: a theme is a
file of values read when it changes, never a style engine, a daemon or an effect.

## What exists today

- `~/.config/filigrane/theme.toml` (global) over the defaults, and `~/.config/filigrane/<app>.toml` over both, with
  sections `[theme]`, `[theme.dark]`, `[theme.light]`, `[theme.accents]`, `[window]`.
- The defaults are copied **ten times** (`<app>/theme.toml` embedded in each app, plus the values written in
  `dotfiles/config/quickshell/FiliTheme.qml`), kept equal by `tests/fili-shell/check-app-shell-parity.py`.
- The reader is copied **ten times** too (`src/theme.rs` or `src/gui/theme.rs`, about 280 lines each, plus
  `fili-file/src/config.rs`), plus a JavaScript parser in the shell's `FiliTheme.qml` and some awk in `fili-theme`.
- `fili-theme` switches the mode (dark or light) and the accent, and generates what does not read the TOML: GTK 3/4,
  foot, niri (`theme.kdl`), fontconfig, gsettings, and the wallpaper.
- Readers reload when the file changes (inotify or `FileView.watchChanges`), never per frame.

What is missing: a **named set of values** that can be swapped as a whole, while the user's own changes stay on top.

## Design

### A theme is a file

The format is `theme.toml` plus a few optional sections. Every key is optional: a missing key falls back to the
default theme.

```toml
[meta]
name = "Graphite"
description = "Neutral greys, blue accent"
author = "Filigrane"
modes = ["dark", "light"]      # modes the theme draws; the other one falls back to the default theme
accent = "ardoise"             # accent used while the user has not picked one

[theme]          # shared tokens: font, mono, sizes, weights, radius_*, spacing
[theme.dark]     # colours of the dark mode (background, surface, text, accent, warning, ...)
[theme.light]
[theme.accents]  # extra or replaced accents: name = [dark, dark bright, light, light bright]

[terminal.dark]  # 16-colour palette, foreground, background, cursor: foot and fili-term
[terminal.light]
[niri]           # whitelist only: border width, gaps, focus-ring width; colours come from the tokens
[wallpaper]      # dark = "wallpaper-dark.png", light = "..." (relative to the theme folder; absent = Filigrane's)
```

The rules:

- **Only values.** A theme has no expressions, no scripts and no imports of other themes. A key the reader does not
  know is ignored, and `fili-theme check` reports it.
- **Only tokens.** A theme changes how things look, never their layout: the window anatomy, the HIG, the spacing scale
  and the control sizes stay fixed. A radius or a font can change; header height 44 cannot.
- **Folder or single file.** A theme is `themes/<id>.toml`, or `themes/<id>/theme.toml` when it ships a wallpaper.

### Where themes live

| Layer | Path | Content |
|---|---|---|
| Distribution | `themes/` in this repository, installed to `$XDG_DATA_HOME/filigrane/themes/` by `bootstrap.sh` | `filigrane` (the current look, the reference), plus 2 or 3 others |
| User | `~/.config/filigrane/themes/` | the user's own themes, with the same `<id>` winning over a distribution theme |

The theme in use is a single key in the global file, `[theme] base = "<id>"`. Because every reader already watches
that file, a switch reaches the shell and every open app with no new mechanism.

### Resolution order

From the strongest layer to the weakest. Each layer tries its mode section first, then its `[theme]` section:

```
<app>.toml  >  theme.toml (user's tweaks)  >  themes/<base>  >  defaults (= themes/filigrane, embedded)
```

So the user's tweaks survive a change of theme. The Appearance page says so, and offers to clear them ("Reset my
changes").

Mode (dark or light) and accent stay independent of the theme: `fili-theme toggle` and `fili-theme accent` work the
same with every theme.

### One reader instead of eleven

The `base` layer cannot be added to ten copies. The reader moves into the **`fili-ui` crate**, which every app
already pins by tag, as `fili_ui::theme`:

- `resolve(app_id, mode, accent) -> Theme` returns the merged values with their types already checked.
- `watch_paths()` returns the files to watch (global, app, current theme).
- The embedded defaults are a single `themes/filigrane.toml`, kept in `fili-ui`, so the ten copies of `theme.toml` go away.

It stays plain Rust with no new dependency (the current hand-written parser).

**About 2,800 duplicated lines are removed**, and the parity test checks a single file.

The shell (QML, no Rust) keeps its parser and adds one `FileView` for the current theme file. Its hard-coded values
stay as the last fallback and are compared with `filigrane.toml` by the parity test.

For the scripts, `fili-theme` gains a small native resolver: `fili-theme resolve [--json|--sh]` (Rust, in `apps/`,
built on `fili_ui::theme`). The generators of GTK, foot and niri use it instead of awk, so they see exactly the same
values as the apps.

## Switching themes

Every path writes `[theme] base` and runs the generators once. The shell and the apps follow by themselves:

1. **The Appearance panel of the bar** (the displays fili-panel, where the dark/light switch and the accent dots
   already are): one row with the themes as small swatches (background, surface, text, accent), and arrows to step
   through them. This is the quick switch, two clicks from anywhere.
2. **Settings > Appearance**: a grid of cards, each a miniature window drawn from the theme's own values (header,
   sidebar, a selected row, a button), with no screenshot and no image to maintain. Below the grid are "Customize…",
   which opens `theme.toml` with `xdg-open`, "Reset my changes", and "Open themes folder".
3. **Command line**:
   - `fili-theme use <id>` switches to a theme, and `fili-theme list` shows the themes with the current one marked.
   - `fili-theme next|prev` steps through the themes.
   - `fili-theme current` prints the theme in use.
   - `fili-theme new <id> [--from <id>]` copies a theme into `~/.config/filigrane/themes/` to edit it.
   - `fili-theme check <file>` validates a theme (see below).
4. **Launcher**: an entry for each theme ("Theme: Graphite"), produced by `fili-theme list --launcher` (same mechanism
   as the other launcher entries).
5. **Lia and other clients**: a `ctl` verb in the shell's catalogue (`theme.use`, `theme.list`). `fili-theme use`
   emits `fili-event emit theme.changed {"theme","mode","accent"}`, so any client can react without polling.
6. **Keyboard**: there is no shortcut by default (they are scarce). The docs show the line to put in
   `local.kdl`: `Mod+Shift+T { spawn "fili-theme" "next"; }`.

**Live preview**: in Settings, moving the keyboard focus over a card shows that theme in Settings only (its values
are applied to that window, not written). Enter writes the theme. Escape leaves the theme as it was. The rest of the
OS changes only once the choice is made.

## Cost (the condition for doing it)

- **At rest: nothing.** No process, no timer, and no binding re-parses anything: the JSON of the theme is parsed when
  `settingsRev` changes, as it is today.
- **When an app starts**: up to four small files are read instead of three. The budget is under 1 ms, and a test checks it.
- **When the theme changes**: the generators run once (well under 100 ms), then each open window reloads its
  tokens once. Running windows are not restarted. A font change still needs a restart for GTK and Chrome, as today.
- **No effect**: no shader, no transition animation between themes (the session renders in software).
- Measured with `budget save avant` / `budget diff avant` around the work.
- `tests/fili-shell/check-fili-theme-perf.sh` times `fili-theme resolve` and the shell's reload against a limit.

## Validation

`fili-theme check` (also run on the distribution's themes by `run.sh`):

- syntax, known keys, colour and integer formats;
- **contrast**: text over background, secondary text, text over the accent, and selected rows must pass WCAG AA (4.5:1
  for text, 3:1 for large text and marks) in each mode the theme declares;
- a declared mode that defines no background is an error;
- the wallpaper file exists and is not too large.

When an app finds an invalid value, it ignores that key and keeps the next layer's value, as it does today. A theme that
cannot be found falls back to `filigrane`, and the Appearance page says so.

## Phases

| # | Content | Where | Done when |
|---|---|---|---|
| P0 | Format written down (`docs/themes.md`), `themes/filigrane.toml` made from the current defaults (no visible change) | here, fili-ui | parity test passes against the new file |
| P1 | `fili_ui::theme` (shared reader with the `base` layer, `watch_paths`, unit tests on the resolution order) and a fili-ui tag | fili-ui | `make check` of fili-ui |
| P2 | Shell: `base` layer in `FiliTheme.qml`; `fili-theme use/list/current/next/prev/new/check/resolve`; generators on `resolve`; `theme.changed` event; tests | here | `tests/fili-shell/run.sh` |
| P3 | Apps move to `fili_ui::theme` and drop their `theme.rs` and `theme.toml`, one app per PR (`bump-kit` pattern), Casier first as reference | each app | `make check` of each app, live test, one version each |
| P4 | Appearance panel row, Settings cards with preview, launcher entries, `ctl` verbs | here | live test by the user |
| P5 | Shipped themes: `filigrane`, `contraste` (high contrast, accessibility), `graphite` (neutral greys), plus a commented template; each one passes `check` | here | `fili-theme check themes/*` |
| P6 (later) | Automatic dark/light by time of day (`cron-watch`), and `fili-theme install <file>` for a theme someone sends | here | (separate plan) |

During P3, an app that has not moved yet ignores `base` and keeps the default look. The theme switch therefore stays
hidden from Settings and the panel (it is still reachable from `fili-theme`) until all the apps have moved. The rest
can be released as each phase is ready.

## Open points

- **GTK**: for now only the accent and the light/dark Adwaita are generated. A theme could generate the full GTK 3
  palette (`@define-color` of the backgrounds and text), but libadwaita (GTK 4) only accepts a limited set of
  variables. P2 keeps the accent only, and the rest is judged after a live test.
- **Chrome** follows the colour scheme only (light or dark). The theme colours do not reach it, and that is accepted.
- The icon theme (`Filigrane-Icons`) stays the same: no theme may change it in v1.

## Progress

- **P0, P1** (2026-12-01): format in `docs/themes.md`; `themes/filigrane.toml` and `fili_ui::theme` on the `theme-reader`
  branch of fili-ui (0.11.0, not merged yet: merging it creates the tag). Feature `qml` (default): without it the crate
  is the reader alone, without Qt.
- **P2** (2026-12-01): `FiliTheme.qml` reads the theme in use; `fili-theme use|next|prev|current|list|new|check|resolve|reset`;
  `apps/fili-theme-resolve` (pinned to the fili-ui branch until the tag); foot, niri, GTK and the wallpaper are generated
  from it (foot's colours moved from `foot.ini` to the generated `theme.ini`); event `theme.changed`; tests
  `check-fili-theme-named.sh` and the named-theme cases of `TestShell.qml`.
- **P5** (2026-12-01, early): `graphite`, `contraste` and `_template.toml.example`; both pass `fili-theme check`.
- **P3**: pilot on Baladeur (branch `theme/fili-ui-reader` of fili-music); Casier was busy on another branch.
- Left: tag fili-ui 0.11.0 after a live test, move `apps/fili-theme-resolve` and the apps to the tag, P3 for the other
  apps, P4 (Appearance panel row, Settings cards with preview, launcher entries, `ctl` verbs), the `filigrane-ui`
  skill's paragraph on theme files (it still describes one `theme.toml` per application).
