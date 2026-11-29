# Plan: fili-video (Projecteur)

A video player of Filigrane in its own repository, `filigrane-os/fili-video`, displayed name **Projecteur** (proposed). Épreuve
shows fixed pages; video needs another engine and is not added to it.

## Why another player

mpv already plays everything. fili-video is worth its weight only with what mpv alone does not give:

- the Filigrane window: header, footer, menu in the bar, `ctl`, Lia, playback resumed where it stopped;
- trim without re-encoding, saved as a copy through `fili-tx made` (QuickTime's *Trim*);
- export of a frame, of a short clip or GIF;
- a copy under N MB, like *Reduce File Size* in Épreuve.

## Stack

- Rust + cxx-qt + Qt Quick + kit `Fili.UI` pinned by tag. No C++.
- Engine: **libmpv** (Void package `mpv`), a hand-written FFI of the few calls of `client.h` and `render_gl.h`, linked with
  `libmpv.so.2` (no `mpv-devel`, which pulls the whole development stack of mpv).
- **This window only renders on the GPU**: the session sets `QT_QUICK_BACKEND=software`; the program removes it and sets
  `QSG_RHI_BACKEND=opengl` before creating the application. Every other application stays as it is.
- Video drawn under the Qt Quick scene: `QQuickWindow::beforeRenderPassRecording` (direct connection, render thread),
  `frameSwapped` reported to mpv, the update callback queued to the interface thread.
- Hardware decoding: `hwdec=vaapi` (`intel-media-driver`, already installed here); a `wl_display` passed to mpv gives zero-copy.
- Licence GPL-3.0-or-later.

## Phase 0: done on 2026-11-29

Prototype in Rust (libmpv under a Qt Quick scene with an overlay), on the Iris Plus G7 (Ice Lake) of the T2 MacBook.
H.264 test videos generated for the test, no audio, CPU in % of one core over 15 s.

| Video | mpv alone, software | mpv alone, VA-API | Prototype, software | Prototype, VA-API |
|---|---|---|---|---|
| 1080p60 | 69 %, 175 MB | 20 %, 159 MB | 74 %, 274 MB | **13 %, 207 MB** (60.2 frames/s, 1 dropped) |
| 4K30 | 88 %, 264 MB | 11 %, 216 MB | 93 %, 498 MB | **10 %, 264 MB** (30.2 frames/s, 1 dropped) |

- `vaapi` (not `vaapi-copy`) is used: zero-copy.
- The overlay composites over the video; no C++ was needed.
- The two players do not have the same window size or renderer, so read the columns as "the same order", not as a race.
- A window hidden by niri gets no frame callback: mpv drops video frames until it shows again. Expected, to be checked with
  sound in phase 1 (the audio must not stutter).
- Not tested: sound, HEVC / AV1 / VP9, fractional scaling, resizing, a second screen, full screen.

Decision: **go**.

## Phases

1. **Player**: window anatomy (`app-window.md`), open (argument, File > Open, drag and drop), play / pause, seek bar with time,
   volume, full screen (the controls hide), keyboard (Space, arrows, F, M, comma / period frame by frame), audio and subtitle
   tracks, speed, chapters, position remembered per file in the state folder; `shell/appmenu`, `shell/ctl`, `shell/lia`; logs and
   Debug panel. Checks: sound, other codecs, scaling, a machine without VA-API (software decoding, said in the footer).
2. **Trim without re-encoding**: in and out points on the seek bar, a copy written with mpv's `dump-cache` (stream copy, so the
   cut starts on a keyframe: said before saving), through `fili-tx made`. No `ffmpeg` binary needed.
3. **Export**: the frame shown (PNG), a range as a clip or GIF, a copy under N MB (mpv's encoder, VA-API when it can).
4. **Distribution**: package, icon, default application for `video/*` after validated use; Casier's Quick Look keeps mpv.

Each phase ends with `make check`, a capture and the user's live test before a version.

## Weight to watch

207 MB with a 1080p video against 159 MB for mpv alone (Qt Quick and its GPU context). Measured on each release in the README.
