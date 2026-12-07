# Plan: Carnet (fili-notes), the notes of Filigrane

Status: P0 accepted on 2026-12-03; P1 complete the same day (`~/Projects/fili-notes` up to 019aee2, version 0.1.0,
installed locally), waiting for the live test: window, links and backlinks, daily note, templates, pins, links updated on
rename, capture (`fili-notes capture`). At publication: pin the application in the distribution, bind a niri key to the
capture, add "Add to Note" with the selection to the default bar menu (the latter may come with P2).

P2 (2026-12-03, same day), in Carnet alone: properties edited as fields; `@` for days and people of Rolodex; days open
Agenda; reminder from a dated line (explicit, one way: nothing is synchronised back); files dropped become links.
Left of P2: mails of Facteur (Facteur needs a way to open one message from a command, and to copy its link), "Add to
Note" in the default bar menu (with the publication). The public repository is created at the end, when Thomas says so.

P4 (2026-12-04): the editor is `FiliBlockEditor` in fili-ui (feature `editor`, model `fili_ui::markdown`), local branch
`block-editor` (worktree `~/Projects/fili-ui-editor`); Carnet uses it on its local branch `kit-editor` through a path
dependency. Left: live test, kit v0.19.0 (PR), then pin the tag in Carnet and merge `kit-editor`. Facteur does not use
it yet.
Added the same day, for Facteur: the editor also works on text in memory, and the output format is a conversion at the
end (`fili_ui::markdown::export`: HTML with inline styles, plain text, images to attach). Markdown stays the source.
Facteur integration is a later, separate piece of work (quoted mail and signature appended untouched, current composer
kept as a fallback).
Kit v0.19.0 is published (fili-ui PR 13) and Carnet's main pins it. Next: the public repository of Carnet.
Published on 2026-12-04: filigrane-os/fili-notes v0.1.0, pinned here, Mod+Shift+N for the capture. Next, in this order:
"Add to Note" in the default bar menu (needs a command taking the selection of fili-context), links to mails of Facteur,
composing in Facteur with FiliBlockEditor, IMAP notes (P3), tables edited as blocks.

## What it is

A notes application whose notes are plain Markdown files in a folder (a "vault", `~/Notes` by default), edited as blocks
like Notion (a handle and a `+` beside the block under the mouse, a `/` menu, Markdown shortcuts turned into blocks as
you type), and readable by Obsidian (same conventions), so the vault stays usable on a Mac or a phone.

What it brings over a plain notes app:

- **Files, not a database**: grep, git, Casier, Neovim, any sync (NAS, Syncthing, iCloud through rclone) work on them.
- **Obsidian vault compatibility**: `[[links]]`, `![[embeds]]`, `#tags`, front matter properties, callouts `> [!note]`.
  Carnet opens an Obsidian vault and Obsidian opens Carnet's.
- **Links and backlinks**: `[[` completes note names, a "Mentioned in" panel under each note. Scan of the vault at
  start (no daemon, no database); a cache in `~/.local/state/filigrane/fili-notes/` only if a vault proves slow.
- **Daily note and templates**.
- **Filigrane links** (P2): `@` mentions a person of Rolodex, a date links to Agenda, a dated checkbox becomes a
  reminder, a file dropped from Casier, a mail of Facteur. All written as ordinary Markdown links (Obsidian shows them
  as links).
- **Capture from anywhere**: a shortcut shows a small floating field (like Lia's), and "Add to Note" in the bar menu of
  every application keeps the selection and its source (`fili-context`).
- **Lia** reads and writes notes through `ctl` commands; nothing requires the assistant.
- **IMAP notes** (P3): notes stored as mails in the "Notes" folder (iOS/macOS Notes for IMAP accounts, Gmail label
  "Notes"), read through Facteur (`fili-mail notes`, a provider contract like Contacts). Not possible: modern iCloud
  notes (CloudKit, no public API), Google Keep (no API for personal accounts).

## Rule that reconciles Notion and Obsidian

A block exists only if it has a Markdown form that Obsidian reads. No columns, no canvas, no private format. Presentation
(widths, margins, backgrounds, merged table cells, floats) goes in Fili Layout annotations (`filigrane-os/fili-layout`, `SPEC.md`),
invisible to other readers.

Blocks: paragraph, heading 1-3, bullet list item, numbered item, checkbox, quote, callout, code (language), divider,
image/embed, table (later). Inline: bold, italic, strike, code, link, `[[wikilink]]`, `#tag`.

## Technology

Not Lexical: it is JavaScript and needs a web engine (QtWebEngine = Chromium, 150 MB+ per window, GPU), against the
resource rules and the software-rendered session.

- **Model in Rust**: a document is a list of blocks. Markdown is parsed with **comrak** (GFM, task lists, tables,
  front matter, wikilinks extension) and written back by our own serializer, which keeps the source text of each block
  it did not change (a note opened and saved without edits is byte-identical).
- **View in QML**: a `ListView` of blocks, one `TextEdit` per text block, inline Markdown shown as rich text while
  editing (the source marks hidden), the block handle following the mouse.
- **Reusable**: once proven, the editor moves into the kit (`FiliBlockEditor` in fili-ui) so that Facteur composes mails
  with it (comrak renders the HTML part and the text part), and Agenda, Rolodex, Lia can use it.

## Hard points (what P0 must prove)

1. Selection across blocks (drag and Shift+arrows from one `TextEdit` to the next), copy and delete of it.
2. Undo/redo over the whole document (block splits, merges, moves, conversions), not per `TextEdit`.
3. Enter splits a block, Backspace at the start merges, arrows cross blocks keeping the column.
4. Paste of Markdown and of HTML from elsewhere becomes blocks.
5. Round trip: parse then write gives back the file unchanged; edits change only the edited blocks.
6. Memory: one window with a 2000-line note stays near the other fili-* windows (measure).
7. IME and French keyboard (dead keys) in a block.

## Phases

| Phase | Content |
|---|---|
| P0 | Prototype of the editor: the hard points above, a bare window opening one file. Decide go/no-go. |
| P1 | The application: vault folder, sidebar (folders, tags, pinned), list, search, `[[links]]` and backlinks, daily note, templates, capture field, full window anatomy, bar menu, `ctl`, Lia brief. |
| P2 | Filigrane links: `@` Rolodex, dates Agenda, reminders, Casier files, Facteur mails. |
| P3 | IMAP notes through Facteur, read then write. |
| P4 | The editor moves into fili-ui; Facteur's composer uses it. |

## Defaults

- Name: Carnet (program `fili-notes`, alias `carnet`).
- Vault: `~/Notes`, changed with `vault = "..."` in `~/.config/filigrane/fili-notes.toml`.
- Deleting a note goes to the trash (`gio trash`, through `fili-tx` from the CLI).

## P1 steps (design decided 2026-12-03)

State when P1 started: `src/{ctl,logs,i18n,state,window}.rs` copied from Rolodex with the names changed, not wired yet
(`logs.rs` needs `env_logger` and `log` in Cargo.toml, like fili-contact). Rolodex (`~/Projects/fili-contact`) is the
model for everything below (`src/bridge.rs` Fili object, `qml/Main.qml` anatomy, `actions` map, `shell/`, `scripts/`).

1. Wire the infrastructure: Fili object of Rolodex (header/footer/attention, window buttons, ui state, about rows, logs,
   Lia, settings, publishContext, ctl `command`/`reply`) in place of the prototype's; `startUid` becomes `startFile`.
2. `src/vault.rs`: vault path (`vault = "..."` in fili-notes.toml, default `~/Notes`); scan `.md` recursively (skip dot
   folders: `.obsidian`, `.trash`); per note: relative path, title (file stem), folder, modified, tags (front matter
   `tags:` and inline `#tags`), `[[links]]`, excerpt. Search reads the files on demand (no content kept in memory, no
   index). Backlinks: notes whose `[[link]]` resolves to the note's stem, case-insensitive, any folder (Obsidian's rule).
   New note "Untitled.md" / "Untitled 1.md" in the current folder; daily note `YYYY-MM-DD.md` (folder `daily_folder`,
   default the vault root); trash with `gio trash`; rename = file rename (link update later). Unit tests.
3. `Vault` QML object: `notes` (JSON of the view), `folders`, `tags`, `setView(query, filter)`, `refresh()`, `create`,
   `daily`, `trash`, `rename`, `backlinks(path)`, `resolve(target)` (creates the note when missing, like Obsidian),
   `titles()` for completion. Rescan on window activation and after own operations (no recursive inotify yet).
4. Window (Main.qml): header (FiliSidebarToggle, title + count, New filled button, the blocks/source FiliViewSwitch,
   search, Lia, window buttons), sidebar (All notes, Today, Folders section, Tags section), list pane (title, excerpt,
   date), editor pane. Footer (folder · count, Saved/Edited, notices). Debug panel, About card (alias Carnet, aka
   fili-notes), Window panel. Before switching note: `editor.saveNow()`; BlockEditor reloads on path change and clears
   its undo stacks.
5. Editor additions: inline title at the top of the note (Obsidian-like, edits the file name); `[[` completion popup
   (like SlashMenu, titles from the vault, inserts `Name]]`); a click on a wikilink of a block opens or creates the
   note (`openLink(target)` signal; web links open in the browser as now); "Mentioned in" backlinks in the list footer.
6. Actions map + shortcuts: new-note Ctrl+N, today Ctrl+T, search Ctrl+F, toggle-sidebar Ctrl+B, toggle-source
   Ctrl+Shift+E, trash-note, rename-note F2, debug Ctrl+Shift+L, about, settings, window actions, close Ctrl+W.
7. Shell files: `shell/appmenu/fili-notes.json`, `shell/ctl/fili-notes.json` (`python3 -I scripts/fili-api-lint --app .
   --write`), `shell/lia/fili-notes.md`, `scripts/` copied from Rolodex, `data/fili-notes.desktop`, icon, Makefile
   install targets, i18n/fr.json filled, `make check` green.
Then: Thomas tests live; ask before creating the public repo filigrane-os/fili-notes.
Links to mails of Facteur (2026-12-04), done locally, waiting for the live test: `message:%3CMessage-ID%3E` links (no `//`: Qt reads those as empty),
"Copy Message Link" and "Add to Note" in Facteur 1.14.0 (branch `message-links`), the click opened by the editor of the
kit 0.19.1 (branch `message-links`), Carnet 0.2.0 (branch `mail-links`, on top of `add-to-note`, kit by local path).
Release order after the test: kit, then Carnet pins the tag, then Carnet and Facteur, then the pins and the "Add to
Note" entry of the default bar menu.

Feedback from use (2026-12-05), done locally on the same branches (kit 0.21.0, Carnet 0.2.0), waiting for the live test:
folders (New Folder, Move to Folder), Turn Into on selected blocks, property types shown, multi-block delete and paste
into a callout fixed, export (HTML, Markdown, text) and share. 
Second round, same day: right click menu on text and blocks, Turn Into merges the selected blocks first, a property's type
changes with a click, and a "Views" section of the sidebar (Thomas's choice): tables of the notes of all, a folder or a
tag, saved as `.base` files (the subset of Obsidian Bases that is read: `file.inFolder`, `file.hasTag`, column order).
Views, steps 1-5 done the same day (Thomas's go): dialog choosing folders (any), tags (any) and property filters (all),
view edited; cells edited in place; a new note of a view is filed and filled as its filters ask; columns chosen and
moved; sort kept in the file. A file holding anything Carnet does not write is read only. `.base` kept (not `.table`).
Next: charts as another presentation of a view (not a `.graph` file; check what Obsidian does with an unknown view
type), later a board by status. Not verified: that Obsidian reads the files written.

Third feedback round (2026-12-06), local, waiting for the live test: right click menus on every sidebar row (folder
rename, new view, open in Casier, to the trash; Trash: Empty, Delete Permanently), columns of a view moved by dragging
and kept, "Filter" on a column adds a condition to a Notion-like bar above the table (operators: is, is not, contains,
does not contain, starts with, ends with, empty, not empty), coloured values, and property types (text, number, select,
multi-select, status, date, checkbox, URL, e-mail, phone, person, files) kept in `.carnet/properties.json` of the vault so
the notes stay plain Markdown. Kit 0.22.0. Left out: relation, rollup, formula, button, ID, place, created time, created
by, last edited by.

Fourth feedback round (2026-12-06), local, waiting for the live test: a value must suit its type (a number has no letter, a date
is a real day with an optional hour, e-mail, phone and URL are checked); the date of a property is an event of the calendar
"Carnet" of Agenda (made, moved or removed with it, its note says which note and property); an e-mail or phone is searched
in Rolodex while typed, with a button to make a contact of it (then to open it); a status starts with To do, In progress, Done.
Options of a select are made from its picker ("Search or create…"), never listed beforehand.

Fifth step (2026-12-06), tested live and published as Carnet 0.3.0 (kit 0.23.1, icon `bar-chart`); also the file dates as columns
("Created At", "Updated At", `file.ctime` and `file.mtime`) and a table/chart switch in the header: a view can be shown as a
chart (button "Chart"/"Table" in the header): bars counting the notes by one property (status or select first, any other
from the button on top), kept in the state of use, nothing written in the `.base` file (so Obsidian is unaffected, and the
foreign view type question goes away). Left: a board by status, tables edited as blocks, composing in Facteur with
FiliBlockEditor, IMAP notes (P3).

Sixth step (2026-12-06), local on fili-notes branch `view-chart` (0.4.0), waiting for the live test: a "Board" presentation next to table
and chart: one column per status (or select) value, a card per note, drag a card to another column to write the value in the
note, click to open; property chosen from the button on top, kept in the state of use, nothing written in the `.base` file.
Left: tables edited as blocks, composing in Facteur with FiliBlockEditor, IMAP notes (P3).

Seventh step (2026-12-07), tables edited as blocks, local and not published:
- Kit `fili-ui`, worktree `~/Projects/fili-ui-tables`, branch `block-tables` (0.25.0, commits 892c67e, ef68b18, not
  pushed): `FiliBlockTable.qml` (grid; select cells by drag or keys; merge, split, backgrounds, align, move, sort,
  insert and delete rows and columns, copy and paste as tabs; menu by right click and on the row and column handles),
  "Table" in the `/` menu and the right-click menu of `FiliBlockEditor`, `src/markdown/doc.rs` keeps the table's comment
  with it, tests in `tests/tst_block_table.qml` (113 kit tests pass).
- Carnet `~/Projects/fili-notes`, branch `block-tables` (0.5.0, commits d7140f5, 0a288cc): "Insert Table" action (menu,
  `ctl` catalogue, French, tour, window test). `Cargo.toml` points at `path = "../fili-ui-tables"` (not committed, with
  `Cargo.lock`): switch to the kit tag before release.
- Fili Layout library 0.1.0 (`filigrane-os/fili-layout`, branch `lib`, PR #2, CI green, not merged on purpose: merging
  tags v0.1.0): parse, styles, byte-preserving rewrite (`with_block_items`), `fili-layout check|json|html`.

Tables moved to the Fili Layout format (2026-12-07, kit 3539e50, Carnet 659023f): a leading
`<!-- fili: … merge=… fill.<colour>=… -->`, other keys kept, `cols` following its columns. Read and written by the kit's
QML and `doc.rs` themselves, not by the crate (the QML tests run without Rust). `make check` of both passes.

Left, in order:
1. Thomas tests Carnet live (`make dev`, then `make run`).
2. Publish: merge fili-layout PR #2 (tags v0.1.0) when convenient (the kit does not use the crate), kit 0.25.0 (push
   `block-tables`, PR, CI tags), Carnet 0.5.0 on the kit tag, pin in the distribution (`apps/fili-notes/upstream`,
   `libs/fili-ui/upstream`), README version/CPU/RAM.
3. Later in Fili Layout: `inline`, C interface, front matter rewriting; then screen rendering of block keys in the
   editor (spans, width, margin, padding, fill, border, float, pin, regions) as listed in SPEC.md, "Implementation".
Also left: composing in Facteur with FiliBlockEditor, IMAP notes (P3).

## Next step: inserting media and things from the other applications

Asked on 2026-12-07, after 0.7.0. Every insertion keeps a Markdown form Obsidian reads.

1. Media: "/" menu entries Web Link, Image, Audio, Video, File; paste of an image or an address; files copied into the
   attachments folder of the vault and written `![[name.ext]]`; images shown, audio and video as a card opening Baladeur
   or Cinema (no playback in the note: software rendering).
2. Applications:
   - Agenda event: a link with its day and id; opens Agenda on the day (`fili-cal --goto`), selecting the event itself
     needs a change in Agenda.
   - Rolodex contact: the existing `[@Name](mailto:…|tel:…)` mention opens the card (`fili-contact lookup`, `--show`);
     insert an e-mail, phone or postal address of a person.
   - Conversations: a link to a conversation (`fili-im open`).
   - Épreuve: a PDF, or one of its pages (`![[doc.pdf#page=3]]`).
   - Cassette recordings: the audio card above. Facteur mails (`message:` links) and Casier files already work.
