# Plan: Disposition, a window layout typed in one line

Status: **Disposition** (aka `fili-arrange`, `fili-shell arrange`, `Mod+G`). A0 to A5 done on 2026-12-21 (A4 and A5 on
branch `feat/arrange-a4-a5`), waiting for a live test. The views of the applications arrive with their next release.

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
| `+` | ` + ` | the next item goes in the same column, as a tab (the column is tabbed) |
| `app 60%` | `Name 60%` | the column of this item takes 60 % of the screen (on its first item) |
| `@name` | `@Name` | the layout saved under that name (its start is enough when it is the only one) |

- Arrows are the main separators because `|` and `/` need AltGr or Shift on AZERTY. The canonical text (with `|` and `/`)
  is what the modal shows when it opens, what the history stores and what the CLI takes.
- `:` needs no modifier on AZERTY, so views stay quick to type. View names never contain `/`; titles go in quotes.
- A width is between 5 and 100 %; the columns without one share what is left (equally when that would leave them less than
  a third of an equal share).

## Completion

- **Ghost text**, no list to walk: `ch` shows `ch`*rome* in grey; an arrow or Enter accepts the best match, Tab cycles to
  the next one, Shift+Tab back.
- Order: open windows first, then applications by frecency (history of this tool and of the launcher), then the rest.
- An application with several open windows: the ghost shows `Chrome · <title>`, Tab cycles through its windows, then
  "new window".
- After `:`, the views the application declares (see Views): the first one in grey, all of them listed, Tab walks them.
- An item that matches nothing is shown in red in the sketch; Enter does nothing until it is fixed.

## Behaviour

- **On open**, the line holds the current workspace's layout, selected: typing replaces it, End appends to it.
- **Empty line**: the saved layouts (by name), then 4 recent layouts ranked for now from the local history only: same hour
  of the day (±1 h counts half), share of their applications already open, number of uses, then recency. `↓` + Enter
  applies one.
- **Widths**: columns share the screen equally (2 → 1/2, 3 → 1/3) so the whole layout is visible without scrolling;
  windows of a column share its height equally. `Alt+←/→` narrows or widens the column of the name under the cursor by
  10 % (between 10 and 90 %), which writes `NN%` in the line; the sketch draws the widths.
- **Saving**: `Ctrl+S` asks a name and keeps the line under it (applications by name, without window ids, so it outlives
  the windows); `@name` then applies it, from the modal or the CLI (`fili-arrange --save NAME LAYOUT`, `--forget NAME`,
  `fili-arrange @NAME`).
- **Windows not named** move to the right of the layout, off screen. Nothing is closed, nothing moves to another workspace.
- **Missing applications** are started (on their view when one is given) and placed when their window appears.
- **Undo**: the modal keeps the previous layout of the workspace; `Ctrl+Z` in the modal restores it.
- **Escape** closes without changing anything.

## Views

An application declares the views it can open on, in its catalog `shell/ctl/<app_id>.json` (new optional key, format
owned by `fili-api-lint`):

```json
"views": [ { "name": "new", "label": "New Message", "ctl": ["action new-message"] } ]
```

`ctl` holds 1 to 4 commands of the catalog (`fili-api-lint` checks that each starts with one of its verbs and that an
`action` names a declared action). Once the window is placed, `fili-arrange` runs `<program> ctl --pid PID <command>` for
each; `~` and `xdg:DOWNLOAD` (and the other user directories) in a command are expanded. There is no separate `launch`: an
application that was just started is asked again until it answers (5 s), so the same commands serve both cases. An
application without `views` is still usable without a view. Applications outside Filigrane (Chrome, foot) have no views;
`app:"title"` covers them.

The format stays `v: 1` (the key is optional). The applications keep a copy of `fili-api-lint`;
`tests/fili-shell/fili-api-lint.previous` lists the earlier copies still accepted, so a pinned application passes until its
next release. First catalogs: Facteur (`new`, `inbox`), Baladeur (`albums`, `artists`), Agenda (`today`, `week`), Carnet
(`today`), Casier (`home`, `downloads`).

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
- **History**: `~/.local/state/filigrane/arrange.json` (canonical lines, count, last use, uses per hour of the day), capped
  at 50 entries; the saved layouts (`saved`, name → line) and the undo line live there too.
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
5. [x] **A4, views**: `views` in `fili-api-lint`, recopy into the applications, first catalogs, completion after `:`.
6. [x] **A5**: tabbed columns (`+`), widths (`Alt+←/→`, `60%`), ranking by context, saving a layout under a name.

## Settled questions

- The empty-line list stays in Disposition, not in the launcher: the launcher finds one thing, Disposition builds a layout;
  `@name` and the CLI are there for whoever wants a layout from elsewhere (a niri bind, the assistant).
- Several screens: Disposition opens on the focused output and acts on its active workspace only; windows of other
  outputs can be named and are brought over, nothing else moves there.
