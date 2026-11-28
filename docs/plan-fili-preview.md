# Plan: Épreuve (`fili-preview`), the document and image viewer

Written on 2026-11-28 to resume in a clean conversation. Read `AGENTS.md`, the skill `filigrane-ui` (`references/hig.md`,
`references/tokens.md`, `references/app-window.md`) and this file. Reference applications: Cassette (`~/Projects/fili-recorder`,
the newest and smallest skeleton), Casier (`~/Projects/fili-file`, window anatomy, Quick Look `qml/PdfView.qml`), Baladeur
(`~/Projects/fili-music/src/logs.rs`, debug panel), Facteur (footer, tabs).

## Decisions already taken (by the user)

- A viewer in the spirit of macOS Preview that **does more** than Preview. It becomes the default opener of PDFs and images,
  between Casier's Quick Look (a glance) and PhotoCraft (real image editing). It replaces `imv` and `pdfcraft` once validated.
- **Display name: « Épreuve »** (a printer's proof: the copy you check and annotate before the final print). Program, repository,
  commands and app-id stay `fili-preview`; the About card says "also known as fili-preview". Never call it « Aperçu ».
- **MuPDF from v1** (rendering and editing of PDF, plus EPUB, CBZ, XPS, FB2, SVG for free). MuPDF is AGPL-3.0: the repository
  is licensed **AGPL-3.0-or-later** (compatible with the GPL-3.0 of the other apps; nothing else embeds MuPDF).
- Same stack as the other apps: Rust + cxx-qt + Qt Quick + kit `Fili.UI` pinned by tag. **No C++** (MuPDF is C: plain FFI).
  No resident daemon, no shader effect (software rendering).

## Scope

| Version | Content |
|---|---|
| **v1** | Viewing: PDF, EPUB, CBZ, XPS, images (PNG, JPEG, GIF animated, WebP, AVIF, HEIC, JXL, SVG, TIFF, BMP, ICO), text and code (highlighted), Markdown (rendered). Thumbnails, outline, search, text selection and copy, links. **Live reload**. **Screenshot annotation** (clipboard in, clipboard out). PDF annotations, signature, forms. **Page operations** (rotate, delete, reorder, insert, extract, merge by drag between tabs). Image crop / rotate / resize / export. **Inspector** with metadata warnings and *Export without metadata*. ctl catalog, menu in the bar, Lia brief, context for Mod+Y. |
| **v1.x** | Cheap with MuPDF, after the first release: **true redaction** (content under the box is removed), **"Reduce under N MB"** (PDF and image, size shown before saving). |
| **v2** | OCR on demand (tesseract, launched only when asked), **compare two versions** (text diff + visual overlay of two PDFs or images), **light table** (open a folder, keep/reject photos from the keyboard, apply through `fili-tx`), CSV/TSV table, fonts (TTF/OTF specimen), RAW previews. |
| Out | Office documents (LibreOffice is too heavy), video (Casier and mpv), 3D. |

## Architecture

- **One instance, tabs** (Facteur's tab bar from the kit: a tab moves, closes and detaches). A second `fili-preview FILE` hands the
  file to the running instance through `$XDG_RUNTIME_DIR/fili/preview.sock` and exits (target: window visible < 150 ms cold).
- **Document trait** in Rust (`src/doc/mod.rs`): `page_count`, `page_size(i)`, `render(i, scale, rect) -> RGBA`, `text(i)` (chars
  with boxes), `search`, `outline`, `links`, `metadata`. Backends:
  - `mupdf.rs`: PDF, EPUB, CBZ, XPS, FB2, SVG. One `fz_context` per worker thread (cloned with locks); rendering never on the GUI thread.
  - `image.rs`: Qt `QImageReader` (via cxx-qt-lib) with `qt6-imageformats` (WebP, TIFF) and `kf6-kimageformats` (HEIC, AVIF, JXL,
    RAW, EXR). Big images are decoded scaled (`setScaledSize`) and tiled; animated GIF/WebP through `AnimatedImage`.
  - `text.rs`: text and code (`syntect`, built-in syntaxes only), Markdown (Qt `TextEdit` with `textFormat: MarkdownText`, no crate).
- **Pages to QML** through an async `QQuickImageProvider` (`image://epreuve/<doc>/<page>/<scale>/<tile>`), cache by visible range.
  Continuous scroll in `KineticScroll` + `FiliScrollBar`; selection and search highlights drawn in QML from the char boxes.
- **Edits** are a Rust model (annotations, page operations, image operations) applied by MuPDF (PDF) or by the image pipeline on save.
- **Saving through `fili-tx`** (so `fili-tx undo` restores the original): write to a temporary file in the same folder, then one
  transaction `fili-tx trash ORIGINAL` + `fili-tx mv TMP ORIGINAL`. *Save As…* = new file + `fili-tx made`. *Revert to Saved* in the
  File menu runs `fili-tx undo` on that transaction. Unsaved changes: dot in the tab and confirmation on close.
- **Live reload**: watch the open file (`notify` crate, also handles atomic replace by rename), debounce 200 ms, keep page, zoom and
  scroll position; a small footer notice "Reloaded". Paused while the document has unsaved edits (footer shows "Changed on disk").
- **Printing** without C++: PDF sent to `lp` (CUPS); an image is first turned into a one-page PDF by MuPDF.

## Window (anatomy of `app-window.md`)

- Header 44: open, sidebar toggle, zoom, rotate, *Markup* toggle (shows the annotation toolbar), search field, Inspector, Lia button,
  Window and Close buttons on the right.
- Sidebar 200, collapsible sections: *Thumbnails* (drag to reorder, drag to another tab to merge), *Contents* (outline), *Annotations*,
  *Bookmarks*. For an image: the other images of the folder (Left/Right goes to the previous/next one).
- Footer 28 on `backgroundDeep`: page N / M, zoom, size and format, notices (reload, saved, errors). Header and footer follow the
  appearance settings live.
- Inspector (Ctrl+I): panel with file, document and EXIF data (`kamadak-exif`). Warnings for GPS position, author, software, serial
  numbers; action *Export without metadata…*.
- Slideshow (F5): fullscreen, Left/Right, Space.
- Debug panel (Ctrl+Shift+L, `FiliDebugPanel`), incidents (`fili-incident`), About card (`about`), *Settings…* opens
  `~/.config/filigrane/fili-preview.toml` (only real settings: default zoom, sidebar open, continuous vs single page, signature path).
  Usage state (recent files, last page per document, signatures) in `~/.local/state/filigrane/fili-preview/`.

## Screenshot flow

- `fili-preview --clipboard` opens the image on the clipboard (`wl-paste`) directly in Markup mode.
- Tools: arrow, rectangle, ellipse, line, highlighter, text, numbered steps, blur, pixelate, crop. Ctrl+C copies the result
  (`wl-copy`), Ctrl+S saves to the screenshots folder of niri (`screenshot-path` in the niri config).
- Distribution: a niri binding that takes a screenshot then opens it in Épreuve (check free keys in `dotfiles/config/niri/` first,
  `niri validate` before reloading).

## Contracts with the shell and Lia

- `shell/ctl/fili-preview.json`: verbs `open`, `state` (tabs, document, page, zoom, selection), `page`, `zoom`, `rotate`, `export`,
  `about`, and every menu action (`action NAME`). `python3 -I scripts/fili-api-lint --app . --write`.
- `shell/appmenu/fili-preview.json`: full menu (File, Edit, View, Go, Markup, Tools, Window, Help) with shortcuts, `%pid` commands;
  `scripts/check-shell-menu.py` keeps it equal to the window.
- `shell/lia/fili-preview.md`: brief (ctl commands, `fili-tx`, forbidden actions). Context for Mod+Y: `location` (file), `page`,
  `selection` (selected text), so "summarise pages 3 to 5" or "this table in CSV" work, without the app depending on AI.

## Phases

Each phase ends with `make check` green, a commit (scan of the staged diff first), and a capture with niri's screenshot to check
the rendering. **No version bump, no tag** until the user tested live (then one version: commit raising `version` + `CHANGELOG.md`
section, merged to `main`, the CI tags).

0. **MuPDF spike** (half a day, in the scratchpad). Compare (a) the `mupdf` crate (vendored source, built by `cc`) and (b) a small
   hand-written FFI against Void's `mupdf-devel` 1.28. Criteria: build time in the Void CI container, binary size, one A4 page
   rendered at 2× in < 50 ms, EPUB opens. Pick one, write the result here.
1. **Repository and skeleton**. Ask the user before `gh repo create filigrane-os/fili-preview --public`. Copy Cassette's skeleton:
   `Cargo.toml` (kit `fili-ui` at its latest tag, profiles `release` and `fast`), `build.rs`, `Makefile` (`build test check install
   install-data dev run`), `.github/workflows/ci.yml` and `bump-kit.yml`, `package.env` (DEPENDS: `qt6-declarative qt6-svg qt6-wayland
   qt6-imageformats kf6-kimageformats wl-clipboard glib xdg-utils cups-client`, plus `mupdf` libs if linked dynamically;
   `ALIASES="epreuve"`), `theme.toml`, `LICENSE` (AGPL-3.0), `licenses/` (MuPDF notice), `i18n/fr.json`, icon (sources in
   `~/Projects/filigrane-sources`), `README.md`. Empty window with the full anatomy, tabs, single instance, debug panel, About card,
   menu fallback, ctl catalog, Lia brief. Here: `apps/fili-preview/upstream` (`ref=develop` until the first tag,
   `FILI_SRC_FILI_PREVIEW=~/Projects/fili-preview`), `./bootstrap.sh --apps`, `tests/fili-shell/check-app-window.py --ref <casier> fili-preview`.
2. **Viewing**: document trait, MuPDF and image backends, image provider with tiles, continuous / single / two pages, fit width /
   fit page / 1:1, pinch and Ctrl+wheel zoom, thumbnails, outline, links, search with highlights, text selection and copy, text and
   Markdown views, animated images, folder navigation for images, slideshow, printing.
3. **Live reload and Inspector** (metadata warnings, *Export without metadata*).
4. **Page operations**: rotate, delete, reorder, insert from file, extract to new PDF, merge by dragging thumbnails between tabs.
   Save through `fili-tx` (the save model of *Architecture*), *Revert to Saved*.
5. **Markup**: PDF annotations written by MuPDF (highlight / underline / strike from the selection, note, free text, ink, shapes,
   arrows), signature (drawn once, kept in the state folder, stamped as ink), form filling. Images: same tools rasterised on export,
   plus blur, pixelate, numbered steps; crop, rotate, flip, resize, export (PNG, JPEG, WebP, AVIF, PDF).
6. **Screenshot flow** (`--clipboard`, niri binding in the distribution).
7. **Distribution**: default applications (`dotfiles/home/.local/bin/fili-defaults` and `SettingsDefaults.qml`: `image/*`,
   `application/pdf`, `application/epub+zip`, `application/vnd.comicbook+zip`, `image/svg+xml`, `text/markdown`), Casier's Quick Look
   gets *Open in Épreuve* (in `~/Projects/fili-file`), `budget save avant` / `budget diff avant` (warn the user before
   `kf6-kimageformats`: it pulls kf6-karchive, OpenEXR, libraw), README of the app with version, CPU and RAM. **Live test by the
   user**, then the release. After validated use: remove `imv` from `packages/desktop.txt` and the old MIME defaults.
8. **v1.x**: redaction, "Reduce under N MB". Then v2 in its own plan section.

## Pitfalls known from the other apps

- Read `tokens.md` before any QML (spacing 4/8/12); text never overflows (size menus and cards on their content, elide).
- A component missing from `Fili.UI` is added to the kit first (its CI tags it), never copied into the app.
- `MenuBar` of Qt Quick Controls does not export its entries: the menu fallback is the way.
- Tests with `--no-default-features` overwrite the GUI binary linked in `~/.local/bin`: use a separate `CARGO_TARGET_DIR`.
- Never inject keys with `wtype` on the user's screen; drive the app through its ctl commands (`make test` can use them).
- Big images and high zoom in software rendering: always tiles, never one huge texture.
- Everything written in the repository is in English; the French goes to `i18n/fr.json`.

## State

Nothing done yet (2026-11-28): this plan only.
