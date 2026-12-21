# Plan: Disposition, a window layout typed in one line

Status: **Disposition** (aka `fili-arrange`, `fili-shell arrange`, `Mod+G`). A0 to A3 done on 2026-12-21 (branch
`feat/arrange`), waiting for a live test; A4 and A5 to do.

## The problem

Putting three windows side by side in niri means finding each one (launcher, switcher, overview), then moving it with
column and window shortcuts nobody remembers. The launcher already finds **one** window; nothing builds a **layout**.

## The idea

A modal (free key: `Mod+G`) with one line of text and a live sketch below it. You type the layout, Enter applies it on the
current workspace:

```
ch → aig ↓ fa:n          is shown as      Chrome | Aiguillage / Facteur:new
```

```
┌───────────────────────────────────────────┐
│ ch → aig ↓ fa:n▏                          │
├───────────────────────────────────────────┤
│ ┌───────────┐ ┌───────────┐               │
│ │           │ │ Aiguillage│               │
│ │  Chrome   │ ├───────────┤               │
│ │           │ │ Facteur   │               │
│ │           │ │ new  ＋   │               │
│ └───────────┘ └───────────┘               │
│ ＋ = will be opened   · Enter to apply     │
└───────────────────────────────────────────┘
```

Target: a full layout in fewer than 10 keys, and no shortcut to learn besides the one that opens the modal.

## Grammar

It follows niri's model on purpose: a workspace is a row of columns, a column is a stack of windows. Two levels, no nesting.

| Typed | Canonical text | Meaning |
|---|---|---|
| `→` (or `\|`) | ` \| ` | the next item starts a new column on the right |
| `↓` (or `/`) | ` / ` | the next item goes below, in the same column |
| `app` | `Name` | a window of this application |
| `app:view` | `Name:view` | this application on one of its declared views |
| `app:"title"` | `Name:"title"` | an open window whose title matches |

- Arrows are the main separators because `|` and `/` need AltGr or Shift on AZERTY. The canonical text (with `|` and `/`)
  is what the modal shows when it opens, what the history stores and what the CLI takes.
- `:` needs no modifier on AZERTY, so views stay quick to type. View names never contain `/`; titles go in quotes.
- Later, not in v1: `+` for a tabbed column (`Baladeur + Chrome`), a width suffix (`Chrome 60%`).

## Completion

- **Ghost text**, no list to walk: `ch` shows `ch`*rome* in grey; an arrow or Enter accepts the best match, Tab cycles to
  the next one, Shift+Tab back.
- Order: open windows first, then applications by frecency (history of this tool and of the launcher), then the rest.
- An application with several open windows: the ghost shows `Chrome · <title>`, Tab cycles through its windows, then
  "new window".
- After `:`, the views the application declares (see Views).
- An item that matches nothing is shown in red in the sketch; Enter does nothing until it is fixed.

## Behaviour

- **On open**, the line holds the current workspace's layout, selected: typing replaces it, End appends to it.
- **Empty line**: the last 4 distinct layouts (most recent first), `↓` + Enter applies one. Later: rank them by context
  (time of day, applications already open), from the local history only.
- **Widths**: columns share the screen equally (2 → 1/2, 3 → 1/3) so the whole layout is visible without scrolling;
  windows of a column share its height equally. In the sketch, `Alt+←/→` widens or narrows the selected column before Enter.
- **Windows not named** move to the right of the layout, off screen. Nothing is closed, nothing moves to another workspace.
- **Missing applications** are started (on their view when one is given) and placed when their window appears.
- **Undo**: the modal keeps the previous layout of the workspace; `Ctrl+Z` in the modal restores it.
- **Escape** closes without changing anything.

## Views

An application declares the views it can open on, in its catalog `shell/ctl/<app_id>.json` (new optional key, format
owned by `fili-api-lint`):

```json
"views": [ { "name": "new", "label": "New Message", "action": "compose", "launch": "fili-mail --view new" } ]
```

`action` is run through `ctl` when the window is already open, `launch` starts the application on that view. An application
without `views` is still usable without a view. Applications outside Filigrane (Chrome, foot) have no views; `app:"title"`
covers them.

Adding the key means changing `fili-api-lint` here, recopying it into every application (each one fails its check until then)
and adding `views` to the ones that have obvious views first: Facteur (`new`, `inbox`), Baladeur (`albums`, `artists`),
Agenda (`today`, `week`), Carnet (`today`), Casier (`home`, `downloads`).

## Architecture

- **`fili-arrange`** (`dotfiles/home/.local/bin/`, Python 3, run with `-I`): parses the canonical text, reads
  `niri msg -j windows / workspaces`, computes the moves and applies them with niri actions (`move-window-to-workspace
  --window-id --focus false`, `move-column-to-index`, `consume-window-into-column`, `expel-window-from-column`,
  `set-column-width`, `set-window-height`). For missing applications it starts them and waits on `niri msg -j event-stream`
  for their window (timeout 10 s, then it places what is there and says what is missing). As built: it polls the window
  list every 0.15 s instead of the event stream, and refuses the whole line (moves nothing) when a name matches nothing. Usable without the modal, from
  a script, a niri bind or the assistant: `fili-arrange 'Chrome | Aiguillage / Facteur:new'`, `fili-arrange --current`
  (prints the current layout), `fili-arrange --dry-run` (prints the actions).
- **`FiliArrange.qml`** in `fili-shell`: the modal, the ghost completion and the sketch. Completion reads `Niri.qml`'s
  window list, the launcher's application list and the catalogs; it never waits on a process while typing. Enter runs
  `fili-arrange`.
- **History**: `~/.local/state/filigrane/arrange.json` (canonical lines, count, last use), capped at 50 entries.
- Standalone OS: no dependency on `fili-ai`; the assistant can call `fili-arrange` like any user.

## Steps

1. [x] **A0, `fili-arrange` with open windows only**: parser (canonical text, `|`, `/`, `app`, `app:"title"`), `--current`,
   `--dry-run`, apply with equal widths, windows not named pushed right. Tests on the parser and on the action list
   computed from saved `niri msg -j` outputs (no live niri needed). Done in `tests/fili-shell/check-fili-arrange.py`, against a fake niri whose semantics were
   checked in a nested niri 26.04 (`ConsumeOrExpelWindowLeft` puts the window at the bottom of the left column,
   `ExpelWindowFromColumn` keeps the column index, `MoveColumnToIndex` is 1-based, `SetProportion` is a percentage).
2. [x] **A1, the modal**: line + sketch, arrows as separators, ghost completion on open windows and applications, current
   layout on open, Escape, `Mod+G` in `config.kdl` (`niri validate` first). Tests in `tests/fili-shell/`.
3. [x] **A2, missing applications**: start, wait on the event stream, place; `＋` marker in the sketch.
4. [x] **A3, history and undo**: empty-line list, frecency in the ranking, `Ctrl+Z`.
5. [ ] **A4, views**: `views` in `fili-api-lint`, recopy into the applications, first catalogs, completion after `:`.
6. [ ] **A5, later**: tabbed columns (`+`), widths (`Alt+←/→`, `60%`), ranking by context, saving a layout under a name.

## Open questions

- Whether the empty-line list should also be shown in the launcher.
- Several screens: v1 acts on the focused output only.
