# Carnet: inserting media and things from the other applications

Asked on 2026-12-07, after the tables and the selection bar. Implemented on the `block-insert` branches (kit 0.29.0, Carnet 0.8.0), waiting for a live try before release. Every insertion keeps a Markdown form that
Obsidian reads; nothing is sent anywhere by inserting.

## Where things are

- Block editor: kit `fili-ui`, `qml/Fili/UI/FiliBlock*.qml`, `FiliSelectionBar.qml`, `src/editor.rs` (QML singleton
  `FiliMarkdown`), `src/markdown/` (parsing, export). Text processing goes in Rust, QML keeps the interface.
- Carnet: `~/Projects/fili-notes`. Links to other applications already live in `src/links.rs` (`people`, `contacts`,
  `open_person`, `open_day`, `open_contact`, `contact_of`, `remind`).
- Already working: `@` offers days and people (`updateAt`, `offerPeople`, `pickAt`; the editor gets people through its
  `people` function property); `[[` offers notes; `/` makes blocks (`FiliBlockMenu`); dropped files become links
  (`addFiles`); `message:` links to Facteur.

## Release in progress when this was written

Kit 0.28.0 (PR filigrane-os/fili-ui#26, tables + selection bar + redraw loop fix) approved by the user, being merged.
Then: Carnet branch `block-tables` (0.7.0): set `fili-ui` in `Cargo.toml` back to the git tag `v0.28.0` (the working
copy points to `../fili-ui-tables`), `cargo update -p fili-ui`, `make check`, PR to `main`, merge when green (CI tags),
pin both here (`apps/fili-notes/upstream`, `libs/fili-ui/upstream`), `tests/fili-shell/run.sh`, README (version, CPU,
RAM), then remove the worktree `~/Projects/fili-ui-tables`. Check `git ls-remote --tags` before redoing a step.

## Triggers

| Trigger | Offers |
|---|---|
| `/` | Blocks (as now), then Web Link, Image, Audio, Video, File, Event, Contact, Conversation, PDF |
| `@` | Days and people (as now), then events, conversations, files of the vault |
| `#` | Tags already used in the vault, and "new tag"; `# ` followed by a space stays the heading shortcut |
| `[[` | Notes (as now), then `[[Note#` the headings of that note |

Entries are grouped and filtered by what is typed. A source that is missing (application not installed, command
failing) offers nothing and shows no error. Slow sources are asked after a pause, never on the interface thread.

The editor stays generic: it takes the sources from its host (like `people`), so Facteur can reuse it. A host gives
`{group, label, hint, insert}` rows; Carnet implements them in Rust.

## What is written in the note

| Thing | Markdown | Opening |
|---|---|---|
| Web link | `[title](https://…)` | browser |
| Image | `![[name.png]]` | shown in the note; click opens Épreuve |
| Audio, Cassette recording | `![[name.m4a]]` | card with a play button, opens Baladeur |
| Video | `![[name.mp4]]` | card with a play button, opens Cinema |
| Any file | `[[name.ext]]` or `[name](file:…)` outside the vault | `xdg-open` |
| PDF page | `![[doc.pdf#page=3]]` | Épreuve on that page |
| Event | `[Title, day](agenda:YYYY-MM-DD#id)` | `fili-cal --goto DAY` |
| Contact | `[@Name](mailto:…)` or `(tel:…)` (as now) | Rolodex card |
| E-mail, phone, postal address of a person | plain text or link | |
| Conversation | `[Title](conversation:ID)` | `fili-im open ID` |

No playback inside the note: the session renders in software. No video thumbnail in the first version.

## Steps

Each step ends with tests and a live try by the user; one release after their OK.

1. **Web link.** Small field (address, title) from `/`, the selection bar and Ctrl+K, filled from the clipboard when it
   holds an address. Pasting an address over a selection makes a link. The bar's link button stops writing `[x]()`.
2. **Files in the vault.** Attachments folder (Obsidian's `attachmentFolderPath` from `.obsidian/app.json` when set,
   else `attachments/`). Chosen (file dialog of the session), dropped or pasted (image from the clipboard) files are
   copied there with a free name; never overwrite; a file already in the vault is only linked. Rust, with tests.
3. **Embeds.** New block kind for a line that is only `![[…]]` or `![](…)`: image (bounded to the column, `|300`
   honoured, loaded asynchronously, a card when missing), audio, video, PDF and file cards. The source shows when the
   block is edited. Local files only: a web image is not fetched without a click (privacy).
4. **`#` tags and `[[Note#heading`.** Tags from the vault index.
5. **Applications.** Events (`fili-cal list`; check its JSON output and ids first), contacts (`fili-contact suggest`,
   `show --json` for addresses), conversations (`fili-im chats`; check ids are stable), PDF pages (check how Épreuve
   takes a page). Opening goes through the editor's `openLink`, which today passes any `scheme:` link by: handle
   `agenda:` and `conversation:` in the host. Selecting the event itself in Agenda needs an option in `fili-cal`
   (`--show ID`): later, in its repository.
6. Tour `data/Welcome.md`, `i18n/fr.json`, `docs/host-contract.md` of the kit (the sources a host provides).

## Testing

- Rust unit tests for anything that reads or writes text or files.
- `make test-editor` / `test-window` of Carnet. **Drive new controls with real events** (`TestEvent` of `QtTest`, see the
  selection bar steps in `tests/Main.qml`): calling the functions directly missed a flicker and lost clicks.
- Offscreen capture (`grabToImage`) to check the rendering. Never inject keys on the user's screen.
- Tests use their own vault and runtime directory, never the real vault, address book or messages.
- Build: `QMAKE=/usr/lib/qt6/bin/qmake6 CARGO_BUILD_JOBS=3 CARGO_TARGET_DIR=~/.cache/fili-build/notes`,
  `make dev TARGET_DIR=…`; after a change in the kit, `touch build.rs`.
- QML's engine lacks recent JavaScript (`trimStart`).
