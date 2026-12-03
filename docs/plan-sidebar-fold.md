# Plan: the folded sidebar in the fili-ui kit, for every application

**Done 2026-12-03** (fili-ui 0.18.0; Rolodex, Conversations, Cassette, Baladeur, Facteur, Casier, Agenda). What was built
differs from the first design below after live use: the rail is 72 px and names its rows, counts are in the tooltips,
Facteur keeps the essential boxes and a "More" menu, Agenda shows the day with a dot per event. Épreuve keeps its F9,
Aéroport has no rail (its sidebar is a tree, in integrated mode only). The current rule is in
`agents/skills/filigrane-ui/references/app-window.md`, "Folded to a rail".

Written 2026-12-02, from the work on Rolodex (`fili-contact`). The goal: every `fili-*` window that has a sidebar can fold it
to a rail of icons and counts, with the same look, the same button, the same shortcut and the same menu entry. Today only
Rolodex does it, with code of its own in its `qml/Main.qml`. Following the rule of the kit ("one copy, in `fili-ui`"), the
behaviour moves into the kit and the applications use it.

## The behaviour (as built and accepted in Rolodex)

Reference implementation: `~/Projects/fili-contact`, branch `carddav`, commits `592b967` (button, tab look), `790c6c5` (1 px
line), `c68e1f5` (groups), `65bf99b` (icons and counts); code in `qml/Main.qml`: `folded`, `sideChoice`, `toggleSidebar()`,
`compactItems`, the `mini` rows of the sidebar, `sidebarButton` of the header.

- **Folded rail**: 60 px wide (instead of `sidebarWidth` 200), same background, same border line. One entry per row of the full
  sidebar: its icon (18 px, `textSecondary`, `text` when chosen) with its count under it (`mono`, `sizeSmall`,
  `textSecondary`), 50 px high. Nothing is written but the count; the name shows in the tooltip (`showTip` of the window,
  after the usual delay).
- **Chosen entry looks like a vertical tab**: the `selection` wash fills the whole width of the rail, and a **1 px accent line**
  (`FiliTheme.accentColor`) runs on the whole height of the entry along the left edge, like the mark of the focused window in the
  taskbar (`FiliTaskbar.qml`). Hover: `hoverFill`. No rounded corners.
- **Group titles are not written**: the title of a section ("Sources", "Labels"…) becomes a 24 px gap with a 1 px `divider` line
  (inset `space3` on both sides) between the groups. The first group (no title) has neither.
- **The button**: the first control of the header, left of the title: `FiliIconButton { name: "sidebar" }` (28 x 24), `toggled`
  while the sidebar is unfolded, tooltip "Fold the sidebar to icons" / "Show the sidebar" with the hint `Ctrl+B`. Menu entry
  *View > Fold Sidebar to Icons* (`action toggle-sidebar`, `Ctrl+B`).
- **Automatic**: with no choice made, the sidebar folds below 900 px of window width and unfolds above. A click on the button is an
  explicit choice (kept in the state file, key `side_folded` = `1` or `0`, `Fili.uiState` / `setUiState`) that wins over the width.
- The header tightens when the window is narrow (search field 200 px at most, the main action keeps only its icon below 780 px).
  That part stays the application's.
- What cannot fold (mini month of Agenda, page thumbnails of Épreuve) is hidden while folded, or the application says it cannot
  fold at all (see Open questions).

## Design in the kit

Keep the rows and sections the applications already write: they must not need a second description of the sidebar.

- `FiliSidebar`: `property bool folded` (set by the application, which owns the choice and the width rule), `foldedWidth` (token
  `sideFoldedWidth`, 60). When folded it switches its children to their folded form and takes `foldedWidth`.
- `FiliSidebarRow`: already has `iconName`, `glyph`, `iconSource`, `dotColor`, `count`, `selected`, `label`. In folded form it draws
  the icon (or the colour dot) centred with the count under it, the tab look when `selected`, and calls the window's
  `showTip(item, label)` / `hideTip(item)` (host contract of the kit). A row with neither icon nor dot shows the first letter
  of its label in a 18 px disc so that it never disappears.
- `FiliSidebarSection`: folded, its rows stay (never folded away) and its header becomes the gap and the line; `title` is only
  read by the accessibility tree. Its fold arrow and `trailing` button are hidden.
- Children that do not fold: `property bool foldable: true` on any item put in the sidebar; the sidebar hides those with
  `foldable: false` while folded (a plain `Item` can set `visible: !FiliSidebar.folded` through an attached property
  `FiliSidebar.folded`).
- New `FiliSidebarToggle` (the button above, with the tooltip texts and the hint) so that no application draws it.
- Tokens in `themes/filigrane.toml`: `side_folded_width = 60`, `side_folded_row_height = 50`, `side_group_gap = 24`
  (`[theme]`, overridable like the others); `FiliTheme` exposes them.
- A helper for the choice, so that nobody repeats it: `FiliSidebarState { id; app: Fili; autoBelow: 900 }` with `folded`,
  `toggle()`, reading and writing `side_folded` through `FiliHost.backend.uiState`. Applications then write
  `FiliSidebar { folded: sidebarState.folded }` and `onClicked: sidebarState.toggle()`.
- Documented in `docs/inventory.md` and `docs/host-contract.md` (no new member of the backend: `uiState`, `setUiState`, `tr`,
  `showTip` / `hideTip` of the window are enough).
- No shader effects (the session renders in software): the line and the wash are plain rectangles.

## Rollout

0. **Kit state first.** The kit's `main` is at 0.9.1 (tag), while 0.10.0 (Share sheet) and 0.11.0 (shared theme reader) are on
   branches, never tagged; the applications pin `v0.9.1`. Decide the base: merge those branches and tag, then add this as the
   next minor. The kit's CI creates the tag from `Cargo.toml` + `CHANGELOG.md`, never by hand; `bump-kit.yml` of each application
   then opens its pin PR.
1. **Kit change**: the components above, a demo page, `scripts/run-tests.sh` (no shader), CHANGELOG entry.
2. **Rolodex first** (the reference): replace its local `mini` rows, `compactItems`, `sidebarButton` and `folded` logic by the kit's;
   the result must be pixel-identical to today's (compare with `--shot` at 730 and 1040 px).
3. **Applications**, simplest first. For each: pin bump, `FiliSidebarToggle` in the header's `leading`, `toggle-sidebar` action +
   `Ctrl+B` (see Open questions) + entry in `shell/appmenu/<app_id>.json`, `fili-api-lint --app . --write` (the catalog), texts in
   `i18n/fr.json`, `check-shell-menu.py`, live test by Thomas, then one release (version, CHANGELOG).

   | Application | Sidebar today | Folded form |
   |---|---|---|
   | Conversations (`fili-im`) | 4 rows, 2 sections | icons of the views, platforms as coloured discs |
   | Facteur (`fili-mail`) | own `Sidebar.qml`: accounts, mailboxes, labels, keyboard cursor | the mailboxes of the current account; labels as dots; the cursor and `Tab` order keep working |
   | Casier (`fili-file`) | Favorites, Devices… (glyph icons) | icons of the places |
   | Agenda (`fili-cal`) | mini month, calendars (colour boxes), coming up | calendars as dots with their check box; mini month and coming up hidden |
   | Épreuve (`fili-preview`) | page thumbnails, outline | thumbnails cannot fold: `foldable: false`, the sidebar hides or keeps its width (decide) |
   | Aéroport, Cassette, Baladeur | one section each | check each: fold only if the section is a list of choices |
   | Cinema, PhotoCraft (docks) | none / docks of panels | out of scope (a dock is not a sidebar) |

4. **Distribution**: `agents/skills/filigrane-ui/references/app-window.md` (Sidebar section: folded form, the button, the
   shortcut, the 900 px rule) and `hig.md`; `tests/fili-shell/check-app-window.py`: an application that has a sidebar has the
   toggle button and the action `toggle-sidebar`, and carries no local copy of the folded rows; pin PRs
   (`scripts/bump-app-pins.sh`), then `tests/fili-shell/run.sh`.

## Checks, for the kit and for each application

- `--shot` at 1040 and at 730 px, folded and unfolded; the chosen entry has the 1 px line on its whole height.
- Keyboard: `Ctrl+B`, `Tab` reaches the button and the rail, `Return` on a rail entry chooses it; the focus ring is visible.
- The tooltip appears on a rail entry, never a Qt `ToolTip` (3 MB per window).
- `side_folded` survives a restart; with no value the window width decides; resizing across 900 px does not undo an explicit choice.
- French and English texts; text never overflows (counts of 4+ digits: `1 234` must not touch the edges: format as `1,2k` above 9,999).

## Open questions

- **Shortcut**: `Ctrl+B` in Rolodex. Facteur's composer uses it for bold, others may too: the shortcut must be active only outside
  text fields (`enabled: !typing`), or the kit picks another (`Ctrl+Shift+B`). Recommendation: `Ctrl+B` outside text fields.
- **Which entries fold in Facteur** (many labels, several accounts): all rows, or the current account only?
- **Épreuve and other non-list sidebars**: hide the sidebar when folded, or keep its width?
- **Width rule** (900 px) in the kit or in each application: recommendation, in the kit's `FiliSidebarState` with an
  `autoBelow` the application can change.
- **Counts over 9,999** and badges (unread, attention colour): how the accent band of an application waiting for the user
  (`attention`) colours the rail.
