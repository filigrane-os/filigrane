# Plan: what the presentation film brought to light

Found on 2026-12-13 while filming the demo session (`demo/README.md`). In order: the first three are visible to every user.

## 1. Cassette: washed-out screen recordings

- **Cause**: wf-recorder writes BT.601 limited-range video but tags it full range (`yuvj420p`, `pc`), so players do not
  expand it: blacks turn grey. Seen with `h264_vaapi`; the `libx264` fallback is to be checked.
- **Fix** (fili-recorder, `src/screen.rs`): correct the tags when the video and the sound are joined, without
  re-encoding: `-bsf:v h264_metadata=video_full_range_flag=0:matrix_coefficients=6:colour_primaries=1:transfer_characteristics=1`
  for mp4 and mkv. WebM is re-encoded: declare the input range there instead. Tried on one real recording: a background
  pixel goes from 36,41,48 to 24,29,37 (21,27,35 in the corrected film).
- **Status (2026-12-13)**: done on branch `fix-video-range` of fili-recorder (worktree `~/Projects/fili-recorder-tags`, 0.10.1, commit 977524b; tests pass). Checked with ffmpeg on a swatch: mp4 and webm come out right (mkv uses the same copy path as mp4). Left: live test, pull request, pin here.
- **Check**: a test on the arguments; a swatch of a known colour filmed in mp4, mkv and webm, by VA-API and by libx264.
- Afterwards, `demo/record.sh` drops its own correction, otherwise it would be applied twice.

## 2. Rolodex: named themes ignored

- **Cause**: `src/theme.rs` is an old copy of the theme reader, from before the named themes.
- **Fix**: done on the local branch `follow-named-theme` of fili-contact (reader of the kit, tests pass, checked in the
  demo session). Left: live test, pull request, version, pin here.
- PhotoCraft had the same old reader: migrated to the kit (v0.34.0) on branch `follow-named-theme` of fili-photocraft (commit 642e11d, tests pass). Left: live test, pull request.

## 3. Inotify instances: theme changes missed without a word

- **Cause**: the kernel allows 128 instances per user. Measured: 60 in an ordinary session, of which 29 for the shell;
  each window adds 2 to 5. A container, an editor or a second session is enough to reach the limit, and a watcher that
  cannot be created fails silently.
- **Fix, system** (done, `system/sysctl/90-limits.conf`, installed by `bootstrap.sh`; run `./bootstrap.sh` to apply): `fs.inotify.max_user_instances = 512` in `system/sysctl/`, a file of its own
  (`90-limits.conf`, the other one is about hardening), installed by `bootstrap.sh`. An instance costs about 1 KB.
- **Fix, shell**: 29 instances come from one watcher per file; see whether the 24 `watchChanges` can share a few.
- **Fix, kit**: when the watcher cannot be created, write it to the journal of the application.

## 4. About cards and small things seen in the 3:00 film

- **Kit, `FiliAboutCard.qml`** (fixed in fili-ui 0.35.1): the line under the name had no width, so a long one left the card
  (Baladeur, Rolodex). It takes the width of the card and wraps.
- **Épreuve** (fixed in fili-ui 0.35.1, `FiliDialog.qml`): Escape did not close the About card, because the window has a
  shortcut on Escape and Qt gives the key to the shortcut first. An open dialog now claims Escape and Enter.
- Both reach the applications with their next version on that kit.
- **Settings** (fixed): the About page said "Réglages" in an English session; the name is now translated.
- **Arrivage**: the release notes open the browser, which is slow and takes the screen on its first start.
- Local builds show a version such as `v0.2.0-4-g...-dirty` in their card: build from a tag before filming.

## 5. Film: done

- `demo/record.sh` ran from end to end; the film lasts 3:00.
- Music: "arbitrary" by sdacfn, CC0, free for any use: the film can be published with its sound.
- Sound (fixed): the music is mastered close to the maximum and its peaks passed 0 dB once encoded again, which crackled;
  `demo/record.sh` now puts the original file under the picture once, 7 dB lower (-16 LUFS, peaks at -6 dB).

## 6. Seen while filming the website

- The launcher finds Proton Mail Bridge, not Facteur, when "mail" is typed: Facteur needs the keyword in its launcher.
