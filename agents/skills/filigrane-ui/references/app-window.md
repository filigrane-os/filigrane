# Application window anatomy

Every `fili-*` application with a window (Casier/fili-file, Facteur/fili-mail, the next ones) is built from the same parts, with the same sizes and the same behaviour, so that moving from one to the other changes the content, never the frame. Reference application: **Casier** (`fili-file/qml/Main.qml`), except the footer, whose reference is **Facteur** (`fili-mail`). All rules here are **[Filigrane]**.

An application uses only the parts it needs (no empty header, sidebar or footer by principle), but a part it has follows this page. Sizes are tokens in the application's `theme.toml` (section `[theme]`, overridable in `<app>.toml` like any theme key, read by its `FiliTheme.qml`), never literals in the QML.

```
┌─────────────────────────────────────────────────────────────────────┐
│ (‹ ›)  Title                      tools   [Search      ]   ▣  ✕   │ header 44
├──────────────┬──────────────────────────────────────────────────────┤ 1 px line
│ Sidebar      │ Content (list, reader…)                            ┃ │
│ 200          │ rows 24                                    scrollbar┃ │
│ rows 28      │                                                      │
├──────────────┴──────────────────────────────────────────────────────┤ 1 px line
│ footer 28: place left, counts, selection or progress right         │
└─────────────────────────────────────────────────────────────────────┘
```

## Sizes

| Part | Token (`theme.toml` / `FiliTheme`) | Value | Reference |
|---|---|---:|---|
| Header (toolbar) | `toolbar_height` / `toolbarHeight` | 44 | Casier |
| Sidebar width | `sidebar_width` / `sidebarWidth` | 200 | Casier |
| Sidebar row | `side_row_height` / `sideRowHeight` | 28 | Casier |
| List row | `row_height` / `rowHeight` | 24 | Casier |
| Footer (status bar) | `status_height` / `statusHeight` | 28 | Facteur |
| Separators (header, sidebar, footer) | `border_width` / `borderWidth` | 1 | Casier |
| Window margin (left of the header, sides) | `margin` | 24 | Casier |
| Sidebar section header | `side_row_height` + `space_4` | 44 | Facteur |
| Tab row / tab | `tab_bar_height` / `tab_height` | 40 / 28 | Facteur |

Other values of the header (fili-ui 0.9, "night ink" look of Facteur): back/forward arrows, two frameless 30 × 30 buttons with line chevrons (`FiliNavCapsule`); at most one main action as a filled accent button 30 high, radius 8, icon + label in `background` (`FiliButton { filled: true }`, Write in Facteur); icon buttons 28 × 24, glyph 16; view switch without a frame, the current mode in `text` (never the accent), reduced to the current mode with a ▾ and a list of the others when the header is narrow (`FiliViewSwitch { compact }`); search field (`FiliTextField { search: true }`) 30 high, radius 8, `surface` without a frame until it has the focus, a magnifier on the left, `Search` placeholder in `muted`, accent border on focus or while a search is applied, and a × on the right as soon as it holds text (it clears the search, like Esc; every search or filter field of an application has it); `space3` between the groups of tools; title in `size` + `weightAccent`, elided; with a second line (`textSecondary`, counts and states in the `mono` font) the pair is `sizeList` + `weightAccent` over `sizeSmall`, as one block centred vertically in the header (baselines `sizeList + 2` apart; centred on the same line as the back/forward capsule; `fili-ui`, `FiliHeader`).

## Header

- Background `background`, 1 px `border` line below. Left to right: the sidebar toggle (when there is a sidebar), back/forward arrows (when the application has a history), the main action (filled button, optional; no other text button before the title, such as "Today"), title, tools of the view, search, then the window buttons.
- **Ask Lia button** (`FiliLiaButton` of the `fili-ui` kit, no local copy): a drawn speech bubble, 28 × 24 like the window buttons, `space1` to the left of the window button (the search field and the tools stay to its left); it calls `Fili.askLia()` (spawns `fili-ai here`) and shows only where `fili-ai` is installed (`Fili.hasTool("fili-ai")`). It shows the small floating field of Lia (`FiliAsk.qml` of the fili-shell: Enter sends and opens the chat on the new session, Shift+Enter sends without opening it) for Lia's session scoped to the application; the menu entry is the generic « Ask Lia… » of the bar (Mod+Ctrl+Y), so the button is never the only way. Have it: Casier, Cassette, Baladeur, Conversations, Facteur, Aéroport. What Lia must know about the application (its `ctl` commands, what it must never do on its own) goes in `agents/lia/<app_id>.md` of this repository.
- **Window buttons at the far right of the header**: close (`WindowGlyph` `close`, red `danger` on hover, white glyph) at `(toolbarHeight - 24) / 2` from the right edge, the window control `FiliWindowButton` `space1` to its left: two 28 wide segments, Minimize (`WindowGlyph` `dash`, kit 0.24.0; under niri `windowAction("minimize")` runs `fili-window minimize`) and Window (`WindowGlyph` `window`, opens `WindowPanel`: niri actions, or fullscreen/maximize/minimize outside niri). Names for accessibility: "Close window", "Minimize", "Window".
- They can be hidden: entry "Show Window Buttons" of the bar menu (`ctl action toggle-window-buttons`), choice kept in the state file (`window_buttons=0|1`, `~/.local/state/filigrane/`); Casier also reads a default `window_buttons = false` in `fili-file.toml`. The search field then takes `margin` from the edge. "Window Actions…" (Ctrl+Shift+W) and "Close" (Ctrl+W) stay in the menu either way.
- No title bar, no menu bar drawn in the window: the window title lives in the fili-bar.
- **Headless windows.** The whole header can be left out: Settings > Appearance, `fili-theme header off`, `[window] header = false` in the shared `~/.config/filigrane/theme.toml` (or in `<app>.toml`, which wins), or `--no-header` / `--header` for one window (the flag wins over both). Every application follows the change **live**, with no relaunch (it watches `~/.config/filigrane/`). Nothing may be reachable only from the header: each tool has a shortcut and an entry in the bar menu. The search (Ctrl+F) shows the header while it is used, Esc hides it again. The bar menu entry "Show Header" (`ctl action toggle-header`) changes it for one window only.

## Sidebar

- Width `sidebarWidth`, recessed background `backgroundDeep` (like the footer), 1 px `border` line on its right, top padding `space3`.
- Rows `sideRowHeight + 4` (`FiliSidebarRow`), a line icon in `textSecondary` at `margin` (`text` on the selected row), text `size`; selected row on the `selection` wash (a lighter tone of the theme, never the accent), rounded and inset, hover `hoverFill`; a count (unread, items) on the right in `mono` `sizeSmall` + `textSecondary`.
- An action tied to the sidebar (add an account, connect a server) sits at its bottom, just above the footer (`FiliSidebar.actions`), with the identity it acts on under it if useful (Facteur: the address of the current account, `mono` `sizeSmall` `muted`).
- Empty view (nothing selected, an empty folder): `FiliEmptyState`, the faint Filigrane mark over what to do, centred.

### Folded to a rail

Kit: `FiliSidebar { folded }`, `FiliSidebarState`, `FiliSidebarToggle` (fili-ui 0.18). An application writes its rows once; the kit draws their folded form.

- The first control of the header is `FiliSidebarToggle`. Action `toggle-sidebar`, `Ctrl+B` (disabled while typing or under a dialog), bar menu *View > Fold Sidebar to Icons*.
- With no choice made the sidebar folds below 900 px of window width; a choice wins over the width and is kept (`side_folded`).
- The rail is 72 px wide (`side_folded_width`). A row is its icon in the accent colour with its name under it, one word per line, two at most (`railLabel` for a shorter one). No counts (they are in the tooltip), a dot of the accent for unread. The chosen row is a vertical tab: the `selection` wash and a 1 px accent line. A section title becomes a gap and a line.
- **A rail must still say something.** Marks that are all alike (coloured squares, the same icon twice) are not enough: name them. Keep only what is worth a glance; when there are too many rows, show the essential ones and a "More" entry whose menu lists the others, with their icons (Facteur). What has no row form gets one of its own (Agenda: the day, with a dot per event) or is hidden while folded (`visible: !side.folded`).
- An action of the bottom of the sidebar stays on the rail as an icon row (`+`, "Add").

### Section headers (foldable)

Reference: Facteur (`fili-mail/qml/Sidebar.qml`, on the kit's `FiliSidebarSection`). Every section header of a sidebar (accounts, Labels, Favorites, Devices…) can be folded.

- Height `sideRowHeight + space4`: the extra `space4` is room above the header, its content sits on the bottom `sideRowHeight`.
- The title in small capitals, tracked out (letter spacing 1.4): `sizeLabel` + `weightAccent`, `muted`, aligned on the icons of the rows (`margin`), elided. **[Règle Filigrane]**: headings only, never a label or a button in capitals.
- Fold arrow on the right, `▸` while folded (or the count of the folded section, unread for an account), `▾` only under the pointer or the keyboard cursor, `sizeSmall` + `muted`.
- Optional button on the right (`FiliIconButton`, `+` "New label"), `space2` from the edge.
- Hover: the whole header `hoverFill`.
- Click on a header folds or unfolds it; a header is not a choice (an account is chosen by one of its mailboxes). Right click: the context menu of the item (edit, remove).
- Folded rows are hidden, not disabled; the folded state is kept per section key (`account:<id>`, `labels:<id>`) for the session. Remembering it across launches (`~/.local/state/filigrane/<app>.toml`) is a **[À valider]** improvement, Facteur does not yet.

## Tabs

Every tab row (view filters, categories, Casier's folder tabs, Facteur's pinned folders, Conversations' open chats, Aéroport's terminals) is the `fili-ui` component `FiliTabBar` (`~/Projects/fili-ui`, `qml/Fili/UI/FiliTabBar.qml`), so that they all look and behave the same. An application does not draw its own.

- A band 40 high, full width of the content it filters (never above the sidebar), background `background`, 1 px `divider` line below, shown only when there are tabs (Casier: from two open tabs).
- Tabs in a row from `margin`, the full height of the band (down to its line, never a pill), square, a 1 px `divider` between them, equal widths between 80 and 180 (they shrink to 80 before the row overflows), label `sizeList` elided with `space4` of padding; an optional muted `count` after the label (unread messages).
- Current tab on `selection` (a lighter tone of the theme, never the accent), `text` colour; other tabs transparent, `textSecondary`; hover `hoverFill`. No underline, no accent, no icon unless the tab is a document.
- **A tab can always be moved, closed and detached, the same way in every application** (an application may only switch a behaviour off with `closable: false` / `detachable: false` when it makes no sense there):
  - **Move**: drag the tab sideways; it follows the pointer and the others make room; the new order is given on release (`reordered(from, to)`, the application reorders its model and keeps the order). Keyboard: Ctrl+Shift+Left / Right on a tab.
  - **Close**: the `×` that shows on hover and on the current tab, a middle click, or Delete on a focused tab (`closeRequested`).
  - **Detach**: drag the tab far from the bar (above it, well below it, or out of the window): it turns half transparent and becomes a window on release (`detachRequested`). The menu of the bar also has "Move Tab to New Window".
- Right click `contextRequested(index, x, y)` (the application shows its menu: change icon, remove…). The `+` button (`addable`, `addRequested`) ends a row of tabs the user can choose.
- Files dragged over a tab can be dropped on it (`tabDropped`); resting on a tab for 700 ms selects it, so the target can be chosen in the view (Casier).
- Keyboard: Tab, Left / Right and Return / Space choose a tab; next / previous tab are in the bar menu with their shortcuts (Casier: Ctrl+Tab / Ctrl+Shift+Tab).
- Sizes are tokens: `tab_bar_height = 40` (the tabs fill it); `tab_height = 28` stays for the tab groups of docks (`theme.toml` of each application with tabs).

## Footer

- Reference: Facteur's footer. Height `statusHeight` (28), full width, recessed background `backgroundDeep`, 1 px `border` line above. Left, from `margin`: where we are (place, path, search); right, `margin` from the edge: counts, selection, "Loading more…", in `sizeSmall` + `textSecondary`, elided; an error or notice there in `danger`.
- **Status bar off.** Like the header, the footer can be left out: Settings > Appearance, `fili-theme footer off`, `[window] footer = false` (shared file, or `<app>.toml`), `--no-footer` / `--footer`; followed live. It is independent of the header. It still appears for as long as it has something to say: an operation in progress, an error, a notice, an inline confirmation, a typed path, search results. Bar menu entry "Show Status Bar" (`ctl action toggle-footer`) for one window only.
- An error, a notice or an operation in progress takes the whole footer for its duration (Casier); an inline confirmation ("Delete the label…?") uses the same band, with the action as the default button on the right and Cancel to its left.

## Attention (the app waits for the user)

Reference: Cassette (`fili-recorder/qml/Main.qml`, `attend()`). When an application needs the user (Conversations: a new message, Facteur: a new mail, Aéroport: a question from the assistant, Cassette: a recording that failed or ended), its header **and** footer take the accent colour (`accentColor`) until the user comes back.

- Only while the window is **not** the active one: an event in the window the user is looking at does not colour anything.
- The footer shows the reason (`sizeSmall` + `weightAccent`, centred, elided) and reappears even when the status bar is off. The header keeps its place; only its colours change.
- Text and glyphs on the accent use `onAccent` (dark or white by luminance of the accent). Controls of the header (capsule, search field, window buttons) drop their usual surfaces for a tint of `onAccent` (fills 0.12, hover 0.2, border 0.3, placeholder 0.6).
- Compositor: `attend()` also calls `win.alert(0)` (only when the setting is on and the window is not active). niri then marks the window urgent, and its icon in the fili-taskbar takes the accent. Only the focus clears that mark.
- Lowered by: the window becoming active, a click on either band, or the application itself (`attention-clear`).
- Setting: `[window] attention` (default on) in `theme.toml` or `<app>.toml`, `fili-theme attention on|off|default`, switch "Highlight apps that need me" in Settings > Appearance, `--attention` / `--no-attention` for one window; followed live like the header and footer.
- Ctl hooks for tests: `ctl action attention` and `attention-clear` (outside the menu, `without_menu` in the menu check).

## Scrolling

- Every scrollable view uses the same pair: `KineticScroll {}` inside the `Flickable`/`ListView` (wheel, touchpad, inertia) and `FiliScrollBar` on its edge. No `ScrollBar` from Qt Quick Controls, no `ScrollView` default bars, no other behaviour.
- `FiliScrollBar`, `KineticScroll`, `WindowGlyph` and `FiliWindowPanel` come from the `fili-ui` kit: there is one copy, in `~/Projects/fili-ui`. An application never carries its own (`check-app-window.py` fails on a local `KineticScroll.qml`, `DebugPanel.qml`, `FiliTheme.qml`…). Change the kit first, release it (its CI tags `vX.Y.Z`), then bump the pin of the application.

## Menu, About, settings, theme, assistant

- Shared menu with the fili-bar (`hig.md` §7): every command and its shortcut, through a fallback `shell/appmenu/<app_id>.json` of the application (installed with its package, linked by `fili-bar link-system`) that calls `<app> ctl --pid %pid action NAME`; nothing important only in a button or a context menu.
- First entry "About <Name>" (About card), "Settings…" when `<app>.toml` exists, a "Window" menu with "Show Window Buttons", "Window Actions…".
- Theme and options in `~/.config/filigrane/<app>.toml` above `theme.toml` and the defaults of the repository (`hig.md` §7); state of use in `~/.local/state/filigrane/`.
- Context for the assistant (`assistant.md`).

## Debug panel and incidents

Every application keeps a log and shows it on demand; a real bug reaches Lia. Model: Baladeur (`fili-music/src/logs.rs`); the panel is the kit's `FiliDebugPanel`. Have it: Baladeur, Casier (1.13.0), Cassette, Conversations (its daemon logs to `fili-im-daemon.log`, without the panel; `logs.rs` keeps the Qt handler behind the `gui` feature), Aéroport (same split, `fili-term-daemon.log`; the daemon includes `logs.rs` by path; the chord is in its keymap, `keys.rs`).

- **Log** (`logs.rs`, copy it and give `init` the application name, its GitHub repository, its version and the `[debug] incidents` setting): the `log` crate, the messages of Qt (QML errors, `console.log`, installed from Rust: no C++ in this project) and panics go to stderr, a ring buffer and `~/.local/state/filigrane/logs/<app>.log`. The Rust side gives the QML `Fili.logs(since)`, `Fili.logFile()`, `Fili.clearLogs()`, `Fili.reportProblem(text)` (and the `copyText` and `openPath` every application has).
- **Panel** (`FiliDebugPanel` of the kit): a band above the footer, the height dragged from its top edge and kept (`debug_height`), selectable text, filter All / Warnings / Errors, Ask Lia, Copy, Clear, Open file. Menu entry **View > Debug Logs** (`action debug`, Ctrl+Shift+L) in the fallback menu and in the window actions.
- **Incidents**: a panic, a QML error (TypeError, ReferenceError, binding loop...) or the user's "Ask Lia" writes `~/.local/state/filigrane/incidents/<id>.json` (signature, last 200 log lines, version, system) and starts `fili-incident notify ID`: a notification with the buttons Ask Lia, Copy (the error), Report… and Ignore. One per signature a day, three a run, off with `[debug] incidents = "off"`.
- **Lia** reads the incident (`fili-incident show`), finds the cause, checks GitHub for the same problem (`fili-incident check`, by signature, no account needed), and proposes a fix. The user decides what is sent: `fili-incident issue` shows the text (private details removed), `fili-incident submit --yes` creates the issue or adds a 👍 with `gh`; without `gh` or an account the prefilled issue form opens in the browser and the report is in the clipboard. When the fix works, Lia can also propose it as a pull request on the application's repository: `fili-incident pr ID --dir CLONE --body-file FILE` shows the text and the changed files, `--yes` pushes the branch (to the user's fork without write access) and opens the PR linked to the issue (needs `gh`). The machine of each reporter does the first draft; a maintainer reviews. Lia's instructions are in `agents/chat-prompt.md`.

## Process names

- **A service of an application never carries the window's name.** The window keeps the program name (`fili-mail`), every
  other long-running mode names itself `<app>-<role>` at start (`prctl(PR_SET_NAME)`, module `process_name.rs` of Casier,
  Conversations and Facteur): `fili-mail-daemon`, `fili-mail-backend`, `fili-im-daemon`, `fili-file-portal`, like the separate
  binaries `fili-term-daemon` and `fili-ai-daemon`. Otherwise `pgrep -x fili-mail` finds a "window" when only the daemon runs
  and `pkill fili-mail` closes both. The kernel keeps 15 bytes (`fili-mail-daemo` in `top`); the command line is unchanged, so
  launchers, services and niri rules stay as they are. A spare window prepared in advance (`fili-file --spare`) is a window and
  keeps the name.

## Check

`tests/fili-shell/check-app-window.py SRC_DIR [SRC_DIR…]` checks an application source tree against this page: sizes in `theme.toml`, no local copy of a shared kit component (`FiliTheme`, scroll, window glyph, panels, Lia button, buttons), the `fili-ui` dependency in `Cargo.toml`, `toolbarHeight`/`statusHeight`/`sidebarWidth` used instead of literals, window buttons present, `KineticScroll` + `FiliScrollBar` and no Qt `ScrollBar`, fallback menu with About, foldable sidebar headers, tab tokens when the application has tabs. For the applications listed in its `DEBUG_PANEL` (each one joins when it gets the panel, with its chord): `src/logs.rs`, `logs::init` and `logs::capture_qt` called, the four invokables, `FiliDebugPanel` instantiated in `Main.qml` with its shortcut, View > Debug Logs on the same chord in the fallback menu.

## Separate repositories, CI & pinning

- **Repos & pins**: Applications (`fili-file`, `fili-term`, `fili-mail`, `fili-im`, `fili-music`, `fili-recorder`, `fili-preview`, `fili-video`, `fili-ai`) and `fili-ui` live in their own `filigrane-os/<repo>` repositories (local clones in `~/Projects/<repo>`), pinned in the distro repository at `apps/<app>/upstream` and `libs/fili-ui/upstream`.
- **Release workflow**: Develop in `~/Projects/<app>` and pass `make check` (including `scripts/check-shell-menu.py` and `python3 -I scripts/fili-api-lint --app . --write` whenever a `ctl` verb/action is added). **Before merging a version bump to `main`**, deploy locally and have the user live-test (cut a single release after approval). Merging a `Cargo.toml` + `CHANGELOG.md` version bump to `main` triggers `.github/workflows/ci.yml` to build in a Void container and auto-create the `vX.Y.Z` tag and GitHub release—**never tag manually**.
- **Distro sync**: `.github/workflows/bump-app-pins.yml` opens a `"Pin <app> to <tag>"` PR on `develop` (or run `scripts/bump-app-pins.sh [--apply]`). Verify with `tests/fili-shell/run.sh` (use `FILI_SRC_<APP>=~/Projects/<app>` to test an untagged clone, or `FILI_APP_TESTS=1`), then deploy via `./bootstrap.sh --apps`.
- **Lia (`fili-ai`) specifics**: Provides `fili-ai-daemon`, `fili-ai-session`, `fili-ai-window` (single-instance `layer-shell-qt` drawer controlled via `fili-ai toggle|show|here|act NAME`), `agent` bar module, and incident handler (`shell/incident/lia.toml`). While untagged, pin `develop` (`FILI_SRC_FILI_AI=~/Projects/fili-ai`).
- **Rendering**: Never use shader effects (`MultiEffect`, etc.); sessions use software rendering.
