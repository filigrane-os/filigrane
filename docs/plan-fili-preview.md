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
   **Phase 0 result (2026-11-28)**: choice **(b), hand-written FFI against Void's `mupdf-devel`**. Measured on this machine
   (8 cores), `release` profile with thin LTO, same test files (20-page vector PDF, a real 3-page PDF, a small EPUB):

   | | (a) `mupdf` crate 0.8 (vendored MuPDF 1.27.2) | (b) own FFI + `mupdf-devel` 1.28 |
   |---|---|---|
   | Clean build | 1 min 40 s (500 s CPU; MuPDF rebuilt at every clean build) | 6 s |
   | Build needs | `libclang` + clang headers (`BINDGEN_EXTRA_CLANG_ARGS`), a C++ compiler (harfbuzz) | `mupdf-devel` (static `libmupdf.a`, `libmupdf-third.a`) |
   | Binary (stripped) | 8.3 MB (base14 + SIL fonts only) | 41 MB (all MuPDF fonts, 24 MB of them CJK Source Han Serif) |
   | Runtime libs | libc only | `libjpeg` (everything else is in `libmupdf-third.a`) |
   | A4 page at 2× | 22-31 ms; first page of the real PDF 67 ms | same (same engine) |
   | EPUB | opens (needs the `bundled-fonts-sil` feature) | opens |
   | Max RSS of the test | 40 MB | 40 MB |

   Why (b): a 6 s build instead of minutes in every CI run and xbps build, no libclang/bindgen nor C++ toolchain, MuPDF follows
   Void (1.28, security fixes by rebuilding), and the extra 38 MB are disk only (font data is mapped on demand, never resident) and
   give CJK documents out of the box. What (b) costs: our own bindings. MuPDF reports errors by `longjmp` (`fz_try`/`fz_catch`),
   which Rust cannot cross, so the backend is a small **C shim** (`src/doc/mupdf_shim.c`, compiled by the `cc` crate; C, not C++)
   where every call that can throw runs in `fz_try`, copies `fz_caught_message` to a thread-local buffer and calls
   `fz_ignore_error` (since 1.24 a catch that neither reports nor ignores prints "UNHANDLED EXCEPTION" when the context is dropped);
   Rust declares the shim with `extern "C"` and wraps it in safe types. Link: `static=mupdf`, `static=mupdf-third`, then `jpeg`,
   `openjp2`, `jbig2dec`, `m`. `fz_new_context` is a macro (call it from the shim). Reflowable documents (EPUB, FB2) need
   `fz_layout_document` before `fz_count_pages`. CI: add `mupdf-devel` to the `xbps-install` line; package: `makedepends` gets
   `mupdf-devel`, `DEPENDS` gets `libjpeg-turbo`. The first page of a document is slower (fonts loaded): render on the worker and
   show the thumbnail-scale page first. The spike lives in the scratchpad only (not kept).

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

## v2, shipped as 1.x versions (decided on 2026-11-28)

The user chose to bring the v2 scope into the 1.x line, one release per piece, in this order (each one ends with `make check`,
a capture, and the user's live test before its version):

1. **Compare two versions** (Tools > Compare With…, the current tab against another tab or a file; PDF and pictures): a full
   window sheet with three modes. *Changes*: the words removed and added over the whole document (word diff of the page texts,
   crate `similar`), each change listed with its pages, a click shows it. *Overlay*: one page of each rendered at the same scale,
   unchanged ink faded, ink only in the old version red, only in the new one green, the share of changed pixels per page, and
   Previous / Next Change. *Side by side*: both pages at the same zoom. Rendering and diff on a thread of their own, never on the
   interface thread.
2. **Tables and fonts**: CSV / TSV shown as a table (separator guessed, sortable columns, read only, first lines at once for big
   files); TTF / OTF / WOFF as a specimen (alphabet, sizes, the user's sentence, glyph count, licence from the name table).
3. **Light table**: a folder of photos in a grid, keep (P) or reject (X) from the keyboard, the result applied through one
   `fili-tx` transaction (rejected to the Trash, `fili-tx undo` brings them back); RAW files (CR2, NEF, ARW, DNG...) previewed from
   their embedded JPEG, no libraw.
4. **OCR on demand**: *Recognise Text* on a scanned PDF or a picture runs `tesseract` (optional package, warned before install:
   engine and language data, no daemon) page by page on a thread, and writes a copy with an invisible text layer (searchable,
   selectable) through `fili-tx made`. Nothing runs unless asked.

## Pitfalls known from the other apps

- Read `tokens.md` before any QML (spacing 4/8/12); text never overflows (size menus and cards on their content, elide).
- A component missing from `Fili.UI` is added to the kit first (its CI tags it), never copied into the app.
- `MenuBar` of Qt Quick Controls does not export its entries: the menu fallback is the way.
- Tests with `--no-default-features` overwrite the GUI binary linked in `~/.local/bin`: use a separate `CARGO_TARGET_DIR`.
- Never inject keys with `wtype` on the user's screen; drive the app through its ctl commands (`make test` can use them).
- Big images and high zoom in software rendering: always tiles, never one huge texture.
- Everything written in the repository is in English; the French goes to `i18n/fr.json`.

## State

- 2026-11-28: phase 0 done (result in *Phase 0 result* above): hand-written FFI against Void's static `libmupdf.a`.
- 2026-11-28: phases 1 to 7 done. Épreuve **1.0.1** released (`filigrane-os/fili-preview`, tags `v1.0.0` and `v1.0.1` made by its CI; 1.0.1 fixes the package dependencies), on the
  kit `fili-ui` **0.8.0** (16 icons, `FiliSidebar.flick`). Pinned here (`apps/fili-preview/upstream`), default application of
  PDF, EPUB, comics and pictures (`dotfiles/config/mimeapps.list`), niri `Mod+Shift+6` / `Shift+Print` = `fili-preview --shot`.
  After the user's live test: text typed in place (font, size, alignment, a block opens again), responsive Markup bar.
- 2026-11-28: *Reduce File Size…* on `develop` of fili-preview (not released): PDF through MuPDF's image rewriter on a ladder
  (lossless clean-up, then 300 to 72 dpi and JPEG quality 85 to 40, fonts subset) in its own context and thread; picture as a
  lighter JPEG, then smaller (PNG kept with transparency); `fili-preview --reduce MB FILE [DEST]` without a window. Waits for
  the user's live test. A PDF whose weight is text and fonts stops at its floor (a real 3 MB lease: 1.5 MB), the dialog says so.
- 2026-11-28, also on `develop`, not released: long documents (a 1,520-page PDF: under 1 s of CPU and 170 MB instead of
  15 s+ and 520 MB; thumbnails made only near the view, a queued render dropped when its thumbnail leaves, page sizes from
  the page tree), the selection that grows while the view scrolls, a text block opened again in one Undo step (none when
  unchanged).
- 2026-11-28: *Open in Épreuve* in Casier's Quick Look: pull request filigrane-os/fili-file#6 (not merged: live test first).
- 2026-11-29: the four pieces of *v2, shipped as 1.x versions* done on `develop` of fili-preview, not released (waiting for the
  user's live test, then one version): Compare With (changes as a GitHub-style line diff, side by side; the overlay was dropped by the user, not precise enough), CSV/TSV tables
  and font specimens, Light Table (F7) with RAW previews from their embedded JPEG, Recognise Text (tesseract, optional; installed
  on this machine on 2026-11-29: tesseract-ocr, -fra, -eng, about 55 MB, no daemon). Test verbs: `ctl action compare FILE`,
  `ctl compare MODE [PAGE]`, `ctl light keep|reject|none|big [N]`, `ctl action ocr LANGUAGES`. A picture's text is also
  selectable in place (Live Text, tesseract word boxes).
- 2026-11-29: version bump to **1.1.0** on `develop` of fili-preview (all of the above, redaction at once, Reduce File Size),
  tested live by the user; released when `develop` is merged to `main` (its CI tags `v1.1.0`), then pinned here. WOFF fonts
  are not read (ttf-parser does not decompress them).
- Later: any installed font on a PDF (embedded subset and our own appearance stream), left aside by the user on 2026-11-28.
- After validated use: remove `imv` (`packages/desktop.txt`, `quicklook`) and `pdfcraft` from the default PDF application.

### Where the build differs from the plan above

- Single instance through the existing `ctl` socket of the window (`$XDG_RUNTIME_DIR/fili-preview.<pid>.sock`, verb `open`), not
  a separate `preview.sock`; `--new-window` for a tab moved out.
- Pages are `PageView` items painted from Rust (`QQuickPaintedItem`, like PhotoCraft's canvas), not an image provider: no C++,
  a ring of slots follows the scroll, tiles at big zooms, a frame cache of 96 MB.
- Pictures are drawn by Qt's `Image` (decoded at the size shown, `sourceSize`), their operations by the `image` crate; markup of a
  picture stays vector in QML until it is grabbed at full size for save, copy or export.
- Undo / Redo through MuPDF's journal (`pdf_begin_operation`), so page operations and annotations undo in one step.
- Redaction (v1.x) came with the Markup bar: a box or the selected words are removed at once, checked, and a page MuPDF 1.28
  would get wrong (text drawn with `TL` and `T*`) is redacted as a 300 dpi picture; *Apply Redactions* stays for boxes made
  by other programs. "Reduce under N MB" is *Reduce File Size…*.
- `kf6-kimageformats` (HEIC, AVIF, JPEG XL) is optional: it pulls libraw, OpenEXR, libheif, libjxl and the KF6 base.
- Weight of the develop build: 81 MB empty, 152 MB with an A4 PDF at 146 %, 0 % CPU idle.
