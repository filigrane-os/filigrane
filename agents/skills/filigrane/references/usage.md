# Everyday use

Paths are relative to `$FILIGRANE_DIR`. `<layer>` is `users/<login>/` from `.user-layer`; if it is `none` and the change is personal, create `users/<login>/` and run `./bootstrap.sh --user-layer <login>` once.

## Packages

- Search `xbps-query -Rs <word>`, details `xbps-query -R <pkg>`, files `xbps-query -f <pkg>`, who needs it `xbps-query -X <pkg>`.
- Install: resource check first (SKILL.md), `sudo xbps-install <pkg>`, then add it to a list so `bootstrap.sh` replays it: `<layer>/packages/<name>.txt` (personal) or `packages/*.txt` (distribution: `base`, `desktop`, `dev`...).
- Remove: `sudo xbps-remove <pkg>` (never `-R`/`-f` without asking) and delete it from its list. Orphans: `sudo xbps-remove -o`, cache: `sudo xbps-remove -O`.
- Not in Void (`restricted`, e.g. proprietary): `<layer>/packages/restricted.txt`, built by `bootstrap.sh` with xbps-src, updated by `fili-restricted update` (run by the system update of the bar and of the menu; `fili-restricted check` lists the outdated ones). Anything else downloaded: in `<layer>/layer.sh` (`layer_system`), with a pinned version and checksum.
- GUI menu: `Mod+Space` › Packages.

## Services (runit)

- State: `sudo sv status /var/service/*`. Enable: name in `services/*.txt` or `<layer>/services/*.txt`, then `./bootstrap.sh --system-only` (links `/etc/sv/<svc>` into `/var/service`). Disable: remove it from the list and `sudo rm /var/service/<svc>` (ask first).
- Logs: `/var/log/socklog/<facility>/current` (`daemon`, `kernel`, `messages`...). No journalctl, no cron daemon (`references/system.md`).

## Settings

`config.env` holds the distribution defaults; `<layer>/config.env` overrides them with the same `VAR="${VAR:-value}"` form; an environment variable beats both. Then `./bootstrap.sh`.

| Variable | Role |
|---|---|
| `KEYMAP`, `XKB_LAYOUT`, `XKB_VARIANT`, `XKB_OPTIONS` | console keymap, niri keyboard (generated `~/.config/niri/keyboard.kdl`; `fili-keyboard set LAYOUT [VARIANT]` changes it and the `XKB_*` of the personal layer, Réglages > Keyboard) |
| `TIMEZONE`, `LOCALE`, `LOCALES` | time zone, system language, glibc locales generated for `fili-lang` (switch the session language live: `fili-lang set fr\|en\|system`) |
| `AUTOLOGIN` | `1`/`0`/`auto` (auto = VM only) |
| `USER_GROUPS` | groups added to the user |
| `FILI_AI`, `FILI_AI_MODEL`, `FILI_AI_WORKDIR`, `FILI_AI_ARGS_<AGENT>` (per agent) | AI agent (below) |

Desktop: niri `<layer>/dotfiles/config/niri/local.kdl` (included last), bar/notifications/menu (Quickshell), menu entries `~/.config/menu/entries`: `references/niri.md`.

## Updating

- **Void packages**: `sudo xbps-install -Su` (ask first; `watch-void` notifies when updates exist), then `fili-restricted update` for the packages built with xbps-src (`google-chrome`…). Mac T2: `void-update` instead (snapshots), kernels per `hardware/mac-t2/README.md`. After a kernel update, mention the reboot.
- **Filigrane** (repo): if `$FILIGRANE_DIR/.git` exists: `git -C "$FILIGRANE_DIR" status` (local changes must be committed or belong in `users/`), `git -C "$FILIGRANE_DIR" pull --ff-only`, summarise `git log --oneline ORIG_HEAD..`, then `./bootstrap.sh`. No `.git` (copy installed from the ISO): offer to turn it into a clone of `DISTRO_GIT` (`distro/distro.env`), asking first since distribution files edited in place are overwritten (`users/` survives): `git init -q && git remote add origin <DISTRO_GIT> && git fetch -q origin && git checkout -f -B main origin/main`.
- **AI agent**: `fili-ai update` (Claude Code also updates itself).

## AI agent (`fili-ai`, `fili-ai`)

- `Mod+Y` shows/hides the chat drawer (`fili-ai`, `FiliAi.qml`, daemon `apps/fili-ai-daemon`): Claude Code in stream mode, sessions and history kept while the drawer is hidden (`~/.local/state/filigrane/chat/`), prompt `agents/chat-prompt.md`. Clicking the AI icon of the bar toggles it too (ASK/DONE on the icon). Sessions are linked to applications (`follow` in `fili-ai.toml`: `app` default, `window`, `off`): opening the drawer resumes the session of the active application. The bar menu (Chat, Session, View) shows while the drawer has the keyboard focus; View = dock beside windows (default, windows shrink) or float above them, width; actions are `fili-shell ai ACTION`, defaults in `~/.config/filigrane/fili-ai.toml`. Permissions the agent asks for appear as Allow/Deny cards in the drawer (`fili-ai mcp`, the `--permission-prompt-tool`). `Mod+Shift+Y` is the terminal agent below. Daemon down or stuck: `pkill -f 'fili-ai daemon'`, the drawer restarts it.
- `fili-ai` (`Mod+Shift+Y`, menu › AI) starts the chosen agent in its work dir (`~/work` by default, `FILI_AI_WORKDIR`), with `FILIGRANE_DIR` exported and the repo writable.
- Agents run side by side: `fili-ai <agent>` starts one (downloaded the first time), `fili-ai open` chooses it in the launcher (`Mod+Ctrl+Shift+Y`), `fili-ai prompt [--agent <agent>] TEXT` asks unattended. `fili-ai use <agent>` only picks the default (`Mod+Shift+Y`), downloading nothing: `claude` (Anthropic, Claude Code), `codex` (OpenAI, Codex CLI), `ollama` (local models: Codex CLI on Ollama, nothing leaves the machine), `opencode` (other providers: Mistral, Gemini, OpenRouter, DeepSeek...), `none` (the default: no agent is installed until one is chosen). The choice lives in `~/.config/filigrane/ai.env`; to make it durable put `FILI_AI` in `<layer>/config.env` (a layer value wins at the next `bootstrap.sh`).
- `fili-ai status`, `fili-ai update`, `fili-ai install <agent>`. Binaries in `~/.local/opt/<agent>-<version>`, linked in `~/.local/bin`.
- Sign in: Claude Code `/login`, Codex `codex login`, opencode `/connect` (or `opencode auth login`). Never read or copy the credential files.
- Model: `FILI_AI_MODEL` (empty = agent default). Local models need RAM: the Codex default `gpt-oss:20b` wants ~16 GB; with less, a smaller model (`FILI_AI_MODEL=qwen3:8b`, ~6 GB). Models live in `~/.ollama/models`; `ollama list`, `ollama rm <model>`. Ollama only runs while `fili-ai` does (no service).
- Safety: Claude Code and Codex get passwordless `sudo` for `sv` and `xbps-*` only (`/etc/sudoers.d/zz-agent`, written by `bootstrap.sh` from `FILI_AI`); the confirmation comes from the agent (Claude Code permissions + `~/.claude/hooks/guard-destructive.sh`, Codex sandbox + `~/.codex/rules/filigrane.rules`). opencode asks before every shell command (`~/.config/opencode/opencode.json`) and sudo keeps its password.

## Help for the user

- Keys: `Mod+K` shows them; `Mod+Space` menu (search everything), `Mod+D` apps, `Mod+Return` terminal, `Mod+Y` AI chat, `Mod+Shift+Y` AI agent in a terminal.
- Resource use: `budget` (system vs user work), `budget check`.
- Docs: `README.md` (desktop), `distro/README.md` (ISO, xbps repo), `hardware/<machine>/README.md`.

## Sound recorder and player (`fili-recorder`, Cassette)

- Cassette (aka `fili-recorder`, k7; launcher "Cassette", own repository `~/Projects/fili-recorder`, pinned by `apps/fili-recorder/upstream`, Qt Quick + Rust like Casier, same window anatomy) records an input (microphone) and an output (what the speakers play), each one optional, so a call or a meeting is recorded whole (the voices of the others and yours), and plays the recordings back. It only listens, the sound itself is never touched. The window has two modes (`Ctrl+1` / `Ctrl+2`): **Recordings** (list by date and kind, search, play / pause, previous / next, seek 10 s, rename with F2, trash, show in Casier) and **Record** (choose the input and the output, one mixed file or one per source, start / stop). Its whole menu is in the fili-bar (`shell/appmenu/fili-recorder.json` of the application, commands `fili-recorder ctl --pid PID action NAME`, `fili-recorder ctl actions` lists them, `ctl state` gives the state). A second launch brings the open window to the front.
- The bar module `recorder` (`shell/fili-bar/recorder/` of the application) sits in the drawer at rest and shows `REC` in the bar while recording. Click: a small panel (sources, start / stop, folder, Open Cassette). Middle click: start / stop with the chosen sources.
- Command line: `fili-recorder start [--input X] [--output Y] | stop | toggle | status [--json|--bar] | set input|output X | set mode mix|separate | folder`. Files go to `~/Music/Recordings` (`dir` in `~/.config/filigrane/fili-recorder.toml`): one mixed stereo file by default, saved as Opus (about 29 MB an hour, the default), MP3 (about 43 MB) or WAV (about 690 MB) as chosen in the Record view (`format`, `fili-recorder set format opus|mp3|wav`; the recorder works in WAV and compresses at the end with GStreamer's `opusenc` or `lame`, keeping the WAV if that fails; the player decodes Opus and MP3 once into `~/.cache/filigrane/cassette/`) (each track is brought to a comparable level first, since a microphone is far quieter than what the speakers play, then a soft limiter keeps it from clipping), `separate` for one file per source, without any level change. The choices of sources and mode are kept in `~/.local/state/filigrane/fili-recorder.toml`, which wins over the options file.
- Playback is its own: the WAV files are read by the application and fed to `pw-cat` through a one-page pipe (exact pause and seek, no other player). No resident process: `start` leaves two `pw-record` captures running (named "Cassette" in the mixers), `stop` ends them and writes the final file; a leftover session (crash) is finished by the next `fili-recorder stop`.
- Icons: the application icon is a Walkman cassette in the Filigrane colours (`icons/fili-recorder.svg` of the application), the bar shows the same cassette in one colour (Fili Icons glyph U+F2F10, Lucide `cassette-tape`; the transport glyphs U+F2F11 to U+F2F17 are in `scripts/fili-icons.py` too).
- Local test build: `cd ~/Projects/fili-recorder && QMAKE=/usr/lib/qt6/bin/qmake6 CARGO_TARGET_DIR=~/.cache/filigrane-apps cargo build --release`, then `ln -sfn ~/.cache/filigrane-apps/release/fili-recorder ~/.local/bin/fili-recorder` (`bootstrap.sh --apps` skips the build while the `fili-apps` package is installed).
