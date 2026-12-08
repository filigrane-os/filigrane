# Plan: printing in the fili-* applications

Every application that shows a document people may want on paper gets **File > Print… (Ctrl+P)**, one print panel for
all of them, and the same paper look. Today only Épreuve prints, straight to the default printer with `lp`, without a
panel (no printer choice, copies, pages, two-sided).

## Principle: one print service, documents as files

As on Mac OS X, the applications do not each draw a print dialog nor talk to CUPS. An application writes what it
prints as a file (**HTML with a print stylesheet**, PDF or a picture) and hands it to a command contract,
`fili-print`. The panel lives in **Épreuve**, which already renders PDF, pictures and HTML with MuPDF.

Why Épreuve and not a kit component:

- **Licence**: MuPDF is AGPL. Linking it into Facteur or Carnet would make them AGPL; a separate process does not.
- **Layout without C++**: Qt's `QPdfWriter`/`QPrinter` have no Rust binding (no C++ rule). MuPDF lays out HTML+CSS into
  pages and writes a vector PDF (checked on 2026-12-06 with mupdf 1.28 of Void: text stays text, accents, lists,
  tables, embedded fonts; a missing picture becomes `[image]`).
- **One preview**: the panel shows the real pages that go to the printer, whatever the application.

## The contract: `fili-print` (docs/api.md)

```
fili-print [--title TITLE] [--app APP_ID] [--keep] FILE
```

- FILE: `.html` (laid out on the paper size, `@page` and `@media print` honoured), `.pdf`, a picture (`png`, `jpg`,
  `webp`, `svg`), `.txt`. The application writes it in `$XDG_RUNTIME_DIR/filigrane/print/`; `fili-print` removes it
  once printed or cancelled unless `--keep`.
- With Épreuve installed: runs `fili-preview print --title TITLE --app APP_ID --remove FILE` (the panel, below; the open
  window takes the job, else a window starts for it and closes once the job is sent or cancelled).
- Without Épreuve: a PDF, picture or text goes to the default printer with `lp` and a notification says so; HTML is
  refused with a notification ("Printing this document needs Épreuve"). Without CUPS (`lp` missing): a notification
  says printing needs CUPS. Filigrane keeps working without both.
- Returns once the panel has the job (exit 0), 1 when nothing can print it. The outcome (sent, saved, error) is told by
  the panel and its notification, not by the exit status. No daemon.
- Small POSIX shell in `dotfiles/home/.local/bin/fili-print` (a dispatcher; no runtime to load), test in
  `tests/fili-shell/`.

## Step 1: the print panel in Épreuve (fili-preview)

`fili-preview print FILE` opens the panel as a sheet over Épreuve's window (`PrintPanel.qml`, a kit dialog), also for
Épreuve's own Ctrl+P:

- Left: page preview (thumbnails, current page large), page count.
- Right: **Printer** (`lpstat -e`, default `lpstat -d`, state idle/stopped/offline shown next to the name), **Copies**,
  **Pages** (all / range `1-3,5`), **Paper** (A4, Letter, A5; default from the printer's `lpoptions`), **Orientation**,
  **Two-sided** (off / long edge / short edge, only when the printer has `sides`), **Colour** (colour / grey, only when
  the printer has `print-color-mode`).
- Buttons: **Save as PDF…** (file chooser; the same file Épreuve would send), **Open in Épreuve**, Cancel, **Print**
  (default button, Return).
- HTML is laid out again when the paper size or orientation changes (`fz_layout_document`), then written as a PDF in
  the runtime folder; this PDF is what goes to `lp -d PRINTER -n N -P RANGE -o sides=… -o print-color-mode=… -o media=…`.
- After sending: notification with the job id ("Sent to Dell 1350cnw"), `lp` error shown in the panel's footer.
- The panel remembers the last printer and options per application (`~/.local/state/filigrane/fili-preview/print.json`).
- Menu and ctl: `print` already exists (it now opens the panel); `ctl print FILE` for Lia and scripts. Brief updated.
- Shim: `epreuve_html_to_pdf(path, width, height, margin, out)` in `mupdf_shim.c` (open, layout, PDF writer).

## Step 2: the shared print look and helper (fili-ui kit)

- `fili_ui::print`: `print_html(app_id, title, html, base_dir)` writes the file in the runtime folder and spawns
  `fili-print` without waiting (the panel is another window); `print_file(path)` for a file already on disk.
- `fili_ui::print::STYLE`: one print stylesheet so every application prints alike: A4 margins 18 mm, Jost if
  installed (`@font-face` on the system file) else MuPDF's sans, 10.5 pt body, headings of the brand scale, black text,
  links shown as text with their URL in small print, code in a grey box, no page break inside a table row or a picture.
  MuPDF supports CSS 2 (blocks, tables, floats), not flexbox nor grid: the stylesheet and the applications' HTML stick
  to that.
- `fili_ui::markdown::export::print_page(markdown, base_dir, title)`: the standalone page of the existing export with
  the print stylesheet instead of the screen one (local pictures embedded, task boxes drawn as ☐/☑).
- Kit release (CI tag from `Cargo.toml` + `CHANGELOG.md`).

## Step 3: the applications

Each one: **File > Print… Ctrl+P** in its bar menu fallback (`shell/appmenu/<app_id>.json`), a `print` action in
`ctl` (catalogue relinted with `fili-api-lint --write`), one line in its Lia brief, a test that the HTML it builds uses
no flexbox/grid and that the action is in the menu. Live test by the user, then one release per application.

| Application | What prints | How |
|---|---|---|
| Carnet (fili-notes) | the open note (title on top, properties left out like the export) | `markdown::export::print_page` |
| Facteur (fili-mail) | the selected message: header block (From, To, Cc, Date, Subject), body HTML as the reader shows it (sanitised, remote pictures blocked unless allowed for this sender, `cid:` pictures embedded) or plain text in a `pre`; attachments listed by name | HTML built in Rust; later: whole thread |
| Agenda (fili-cal) | the visible day/week as an agenda list, the month as a table grid | HTML table, no grid CSS |
| Casier (fili-file) | the selected PDF, pictures, text files | the whole selection as one job (`fili-print FILE...`) |
| PhotoCraft | the flattened picture, fit to the page | PNG export then `print_file` |
| Épreuve | the current document, through the panel (step 1) | |
| Rolodex | a card or the list, when the application exists | |

Not concerned: Aéroport, Baladeur, Cassette, Cinema, Conversations (a conversation printout can come later, same way).

## Order and releases

1. Épreuve panel + HTML layout: done, fili-preview v1.6.0 (2026-12-06).
2. `fili-print` + section of `docs/api.md`: done; kit helper and stylesheet: done, fili-ui v0.23.0 (2026-12-06).
3. Applications (pins bumped by the PRs « Pin <app> to <tag> »; the last three were released without a live test, at
   the user's request):
   - Carnet v0.3.0: done (2026-12-06), tested live.
   - Facteur v1.16.0: done (2026-12-07): the open message (header, body, attachments listed).
   - Facteur v1.18.0: done (2026-12-07): the whole conversation (Gmail, JMAP; other accounts print the open message and say so); the missing sender line is fixed.
   - Agenda v0.5.0: done (2026-12-07): the view shown (month table or agenda list).
   - Casier v1.27.0: done (2026-12-07): the selected files, one panel each, 8 at most, folders skipped.
   - Épreuve v1.8.0 and Casier v1.29.0: done (2026-12-07): the whole selection is one job and one panel.
   - PhotoCraft: to do. It has no tag, package or pin yet and depends on the kit by a local path; wire printing when
     its first version is published.

## Risks

- Mail HTML built for browsers (flex, grid, absolute positioning) degrades under MuPDF: readable, not faithful. If
  too poor, Facteur can fall back to the plain-text part of the message.
- MuPDF does not fetch remote pictures: consistent with the privacy rule of the reader; Facteur inlines the pictures it
  already shows.
- Printer options differ per driver: the panel shows only what `lpoptions -p PRINTER -l` lists.
- No printer set up: the panel says so and offers Save as PDF; setting up a printer stays CUPS's web page for now
  (a Settings pane can come later).
