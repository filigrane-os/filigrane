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

## 4. `demo/record.sh`: not run from end to end

- The final cut was made by hand after an error now fixed in the script. Run it once in full, and after step 1.
- For the next take: plug the computer in (the bar shows 83 % on battery), name the sound output of the demo (Cassette
  shows the one of the machine), show the six pages of Settings left out if time allows.

## 5. Music of the film

- The film uses "Play to Win" by Bensound. Before publishing it **with sound**: find the page of the track, check that it is
  in the free section, keep the attribution text of the download (one text per video), or buy the licence of the track.
- Until then the README shows the film without sound (`docs/img/film.webp`).
- Alternative without any condition: a CC0 track, set with `FILI_DEMO_MUSIC`, and a new take.
