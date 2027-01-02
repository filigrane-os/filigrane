# Filigrane: Void Linux + niri

Declarative machine config (packages, services, dotfiles) and Filigrane OS distribution. Launched via `fili-ai` (`Mod+Y`, `FILI_AI` selects Claude Code / Codex / opencode); `CLAUDE.md` imports this file. Dotfiles in `~` and `~/.config` symlink to `dotfiles/` (`bootstrap.sh`).

## References & Skills (read on demand, do not preload)
- System, packages, niri, resources: skill `filigrane` (`agents/skills/filigrane/`)
- Visual brand: `agents/skills/filigrane/references/brand.md` (masters in `brand/`)
- UI / `fili-shell` / `fili-*` apps / themes: skill `filigrane-ui` (`agents/skills/filigrane-ui/references/hig.md` & `app-window.md`)
- Contracts (`ctl`, incidents, events, share): `docs/api.md`
- Bar modules (`fili-bar`): `docs/bar.md`
- File transactions (`fili-tx`): `agents/skills/filigrane/references/files.md`

## Hard Rules
- **OS tools**: Package manager is `xbps` (never apt/pacman/dnf/brew/nix/flatpak). Init is `runit` (never systemctl/journalctl). Root via `sudo`.
- **Diagnosis**: Read-only first -> state root cause in 1–2 sentences -> apply fix.
- **niri**: Always run `niri validate` before reloading config.
- **Active context**: `Mod+Y` records active app in `~/.local/state/filigrane/context.json` (`$FILI_CONTEXT_FILE`). When user says "this", "these files", or "here", read `selection`, `location`, and `about` from it first. Trash via `gio trash`.
- **File operations**: Any user-requested file mutation (rename, move, delete, copy, create, batch) MUST use `fili-tx` (`mv`, `mv -`, `trash`, `mkdir`, `cp`, `made`), never raw `mv`/`rm`/`cp`. Always end with "`fili-tx undo` pour annuler", and undo via `fili-tx undo`.
- **Shell tests**: After editing `fili-shell` (`dotfiles/config/quickshell/`, `bar-*`, `fili-*`), run `tests/fili-shell/run.sh` before committing (`--changed` during dev; 1 fix = 1 test wired via `want`). Never run `git stash` (parallel sessions).
- **Standalone OS**: Filigrane must work without `fili-ai`. Apps, shell, and assistant communicate strictly via file/CLI contracts (`fili-context`, `shell/ctl/<app_id>.json` validated by `python3 -I scripts/fili-api-lint --app . --write`, `fili-incident`, `fili-event`).
- **Separate app repos (`fili-*` & `fili-ui`)**: Apps (`~/Projects/fili-*`) and kit (`~/Projects/fili-ui`) live in their own repos and are pinned here under `apps/<app>/upstream` or `libs/fili-ui/upstream`. Read `skills/filigrane-ui/references/app-window.md` before modifying any app. Never tag manually (CI tags on `main` when `Cargo.toml` + `CHANGELOG.md` bump version); always deploy locally and live-test with the user before merging a version bump to `main`.

## Declarative Layers
Place every durable change in the right layer, then run `./bootstrap.sh` and show `git diff`:
- **Distribution** (generic): `packages/`, `services/`, `config.env`, `dotfiles/`, `apps/`
- **Hardware**: `hardware/<machine>/`
- **Personal** (accounts, third-party services, user prefs, `/home/<login>` paths): `users/<login>/` (active layer in `.user-layer`; niri overrides in `users/<login>/dotfiles/config/niri/local.kdl`). When in doubt, use personal.

## Resources & Context Hygiene
- Keep OS footprint minimal (native Void packages, Rust binaries in `apps/`, no resident Electron/JVM/Node, no extra niri shaders). Warn before installing heavy packages/services and measure with `budget save avant` / `budget diff avant`.
- Keep tool outputs small: search with `rg -n`, read ~100-line slices (never `cat` huge files), bound noisy logs (`--oneline -n`, `tail`, `set -o pipefail`).

## Git & Forbidden Actions
- **Public repo**: Before every commit, scan staged diff for secrets/tokens/emails/IPs and show the scan result. Never add AI attribution. Commits (once verified) and pushes to non-`main` branches need no confirmation; never push to `main` or force-push without explicit approval.
- **Strictly forbidden**: `install-void.sh`, `mkfs`, `wipefs`, `parted`, `dd` on disks; editing `/etc/sudoers*`, `~/.ssh`, or agent auth files (`~/.claude/.credentials.json`, `~/.codex/auth.json`, `~/.local/share/opencode/auth.json`).
- **No confirmation needed**: `xbps-install <pkg>` (warn if heavy), non-critical `xbps-remove`, `rm` inside repo/scratchpad, verified commits.
- **Ask before**: system upgrades (`xbps-install -u/-Su`), `sv restart/stop`, `rm` outside repo, editing `/etc`, bootloader, reboot, push to `main`. (In opencode, print `sudo` commands for the user instead of running them.)
- **Design choices**: Pick the sensible default, state it in one line, don't ask. Clean up replaced packages/configs once validated.

## Language & Style
- **Conversation**: Always respond to the user in **French** (short, factual: what was done, verified, or untested).
- **Repository**: Everything written to files or git MUST be in **English** (code, comments, config comments in `.toml`/`.kdl`/`.conf`, CLI strings, docs, commit messages; UI translations go in `i18n/`). Translate touched files to English as you go.
