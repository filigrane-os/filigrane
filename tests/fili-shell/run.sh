#!/bin/sh
# Tests of the fili-shell (Quickshell): an isolated instance loads the real config (dotfiles/config/quickshell) with
# tests/fili-shell/TestShell.qml as shell.qml, without touching the session: private D-Bus bus (dbus-run-session, hence its
# own notification server), temporary runtime folder and fili-shell pipe, windows hidden and
# click commands recorded instead of run (FILI_TEST=1). Scripts of the repository first (FILI_BIN). Texts in
# English (LANG=C.UTF-8, fili-lang state in $T/state), whatever the language of the session.
# Usage: tests/fili-shell/run.sh [-v] [--changed]   (-v: full Quickshell log; --changed: only the checks that the
# uncommitted changes (git status) can affect, e.g. a fili-bt-pair change runs its own unit check only).
# Exit code 0 if everything passes.
# The applications' own suites (make test) are not run here unless the pin of an application changed (apps/<app>/upstream) or
# FILI_APP_TESTS=1: the CI of each application runs them. Here only their parity with the shell and their window anatomy.
# A running Wayland session (niri) is needed: run from the desktop, not over ssh.
set -u
VERBOSE=0; CHANGED=0
for a in "$@"; do case "$a" in -v) VERBOSE=1 ;; --changed) CHANGED=1 ;; esac; done
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# want GROUP: always true without --changed; else true if a changed path concerns the group
CHG=""
[ "$CHANGED" = 1 ] && CHG="$(git -C "$ROOT" status --porcelain --untracked-files=all | sed 's/^...//; s/.* -> //')"
want() {
    [ "$CHANGED" = 1 ] || return 0
    printf '%s\n' "$CHG" | grep -Eq "$1"
}
if [ "$CHANGED" = 1 ] && [ -z "$CHG" ]; then echo "ok - nothing changed, nothing to test"; exit 0; fi
T="$(mktemp -d "${TMPDIR:-/tmp}/fili-shell-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT INT TERM
[ -n "${WAYLAND_DISPLAY:-}" ] || { echo "pas de session Wayland (WAYLAND_DISPLAY)" >&2; exit 2; }
case "$WAYLAND_DISPLAY" in /*) wl="$WAYLAND_DISPLAY" ;; *) wl="${XDG_RUNTIME_DIR:?}/$WAYLAND_DISPLAY" ;; esac

mkdir -m 700 "$T/run" "$T/bin" "$T/state"
cp -r "$ROOT/dotfiles/config/quickshell" "$T/config"
cp "$ROOT/tests/fili-shell/TestShell.qml" "$T/config/shell.qml"
# Repo scripts, and compiled apps/ binaries (bar-stats): $FILI_APPS (build in progress), else ~/.local/bin, then /usr/bin
for f in "$ROOT"/dotfiles/home/.local/bin/*; do ln -s "$f" "$T/bin/"; done
# bar-update counts the pending xbps updates of the machine: the answer depends on the system (a stale container image has
# some), and an active indicator turns the status icon on and adds a panel to the keyboard ring. The bench has none.
rm -f "$T/bin/bar-update"
cat > "$T/bin/bar-update" <<'SH'
#!/bin/sh
[ "${1:-}" = run ] && exit 0
printf '{"text":""}\n'
SH
chmod +x "$T/bin/bar-update"
# Arrivage (fili-update), for the same reason: with updates waiting, its module joins the bar and the keyboard ring
cat > "$T/bin/fili-update" <<'SH'
#!/bin/sh
[ "${1:-}" = check ] && echo '{"count":0}'
exit 0
SH
chmod +x "$T/bin/fili-update"
# fili-sidecar (optional app) answers its status from a file the tests write; on/off/disconnect are recorded, not run
cat > "$T/bin/fili-sidecar" <<'SH'
#!/bin/sh
[ "${1:-}" = status ] && { cat "$XDG_RUNTIME_DIR/sidecar.json" 2>/dev/null || echo '{"on":false}'; }
exit 0
SH
chmod +x "$T/bin/fili-sidecar"
# Packaged tools (fili-apps) are in /usr/bin; a local build or ~/.local/bin wins when present
for n in bar-stats fili-ai-session fili-appmenu fili-recorder fili-music; do
    for d in "${FILI_APPS:-$HOME/.local/bin}" /usr/bin; do [ -e "$d/$n" ] && { ln -sf "$d/$n" "$T/bin/"; break; }; done
done

# What the pinned applications ship in their shell/ folder (bar modules, fallback menus), found as on a machine where their
# packages are installed: the modules join the bench's bar, the menus the fallback menu folder (the repository's win)
mkdir -p "$T/appmenu"
cp "$ROOT"/dotfiles/config/filigrane/appmenu/*.json "$T/appmenu/"
for pin in "$ROOT"/apps/*/upstream; do
    [ -f "$pin" ] || continue
    src="$("$ROOT/scripts/upstream-dir" "$(basename "$(dirname "$pin")")" 2>/dev/null)" || continue
    for m in "$src"/shell/fili-bar/*/; do
        { [ -f "${m}module.toml" ] && [ ! -e "$T/config/bar/modules/$(basename "$m")" ]; } && ln -s "${m%/}" "$T/config/bar/modules/$(basename "$m")"
    done
    for j in "$src"/shell/appmenu/*.json; do
        { [ -f "$j" ] && [ ! -e "$T/appmenu/$(basename "$j")" ]; } && cp "$j" "$T/appmenu/"
    done
done

if want '^dotfiles/config/quickshell/|^tests/fili-shell/TestShell.qml|^dotfiles/home/.local/bin/(bar-|fili-)|^dotfiles/config/filigrane/'; then
PATH="$T/bin:$PATH" FILI_TEST=1 FILI_APPMENU_DIR="$T/appmenu" FILI_NIRI_DIR="$ROOT/dotfiles/config/niri" LANG=C.UTF-8 LC_ALL= LC_MESSAGES= XDG_STATE_HOME="$T/state" FILI_BIN="$T/bin" FILI_EMOJI="$ROOT/dotfiles/home/.local/share/menu/emoji.txt" XDG_RUNTIME_DIR="$T/run" WAYLAND_DISPLAY="$wl" \
    dbus-run-session -- timeout 90 quickshell -p "$T/config" > "$T/log" 2>&1
rc=$?
RAN_QML=1
else RAN_QML=0; rc=0; : > "$T/log"; fi

sed 's/\x1b\[[0-9;]*m//g' "$T/log" > "$T/clean"
[ "$VERBOSE" = 1 ] && cat "$T/clean"
# TAP results, and QML errors (loading, exceptions) that count as failures
grep -oE '(not ok|ok) [0-9]+ - .*|# end: .*' "$T/clean"
errors="$(grep -E 'caused by|TypeError|ReferenceError|SyntaxError|is not a function|Cannot assign' "$T/clean" | grep -v 'TestShell' | sort -u)"
if [ -n "$errors" ]; then
    echo "not ok - erreurs QML:"; printf '%s\n' "$errors" | sed 's/^/#   /'
    exit 1
fi
# The applications live in their own repositories and run their unit suites and headless scenarios in their own CI (make test,
# make check). Here only what compares an application with the shell, whenever the shell changes: check-app-shell-parity.py (theme
# defaults, kinetic scroll) and the window anatomy against Casier. The whole suite of an application (its `make test`, `make check`
# for Casier) runs here only when its pin changes (apps/<app>/upstream), or for every application with FILI_APP_TESTS=1.
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$HOME/.cache/filigrane-apps}"
SHELL_RE='^dotfiles/config/quickshell/|^tests/fili-shell/check-app-window.py|^tests/fili-shell/check-app-shell-parity.py|^tests/fili-shell/run.sh'
app_src() { # app_src APP: the pinned sources (or FILI_SRC_<APP>), else the bench stops
    "$ROOT/scripts/upstream-dir" "$1" || { echo "not ok - source of $1 not available" >&2; exit 1; }
}
app_parity() { # app_parity APP NAME: the app follows the shell (theme.toml defaults, KineticScroll.qml, the kit's when it has none)
    src="$(app_src "$1")" || exit 1
    kit="$(app_src fili-ui)" || exit 1
    python3 -I "$ROOT/tests/fili-shell/check-app-shell-parity.py" "$src" "$2" --kit "$kit" || exit 1
}
app_anatomy() { # app_anatomy APP: the window follows the anatomy of app-window.md and takes its shared controls from the fili-ui kit
    src="$(app_src "$1")" || exit 1
    python3 -I "$ROOT/tests/fili-shell/check-app-window.py" "$src" || exit 1
}
app_suite() { # app_suite APP NAME TARGET: its own suite, when its pin changed
    { [ "${FILI_APP_TESTS:-0}" = 1 ] || { [ "$CHANGED" = 1 ] && printf '%s\n' "$CHG" | grep -Eq "^apps/$1/upstream"; }; } || return 0
    src="$(app_src "$1")" || exit 1
    (cd "$src" && QMAKE="${QMAKE:-/usr/lib/qt6/bin/qmake6}" make "$3" >/dev/null 2>&1) \
        && echo "ok - $2 passes its own suite (make $3)" || { echo "not ok - $2: cd $src && make $3"; exit 1; }
}
# The kit itself follows the shell: its default theme and its kinetic scroll
if want "^dotfiles/config/quickshell/|^tests/fili-shell/check-decor-still"; then "$ROOT/tests/fili-shell/check-decor-still.sh" || exit 1; fi
if want "$SHELL_RE|^libs/fili-ui/upstream"; then python3 -I "$ROOT/tests/fili-shell/check-app-shell-parity.py" "$(app_src fili-ui)" "fili-ui (kit)" || exit 1; fi
if want "$SHELL_RE|^apps/fili-file/upstream|^libs/fili-ui/upstream"; then app_parity fili-file Casier; fi
if want "$SHELL_RE|^apps/fili-recorder/upstream|^apps/fili-file/upstream"; then app_parity fili-recorder Cassette; app_anatomy fili-recorder; fi
if want "$SHELL_RE|^apps/fili-music/upstream|^apps/fili-file/upstream"; then app_parity fili-music Baladeur; app_anatomy fili-music; fi
if want "$SHELL_RE|^apps/fili-term/upstream|^apps/fili-file/upstream"; then app_anatomy fili-term; fi
if want "$SHELL_RE|^apps/fili-preview/upstream|^apps/fili-file/upstream"; then app_anatomy fili-preview; fi
if want "$SHELL_RE|^apps/fili-video/upstream|^apps/fili-file/upstream"; then app_parity fili-video Cinema; app_anatomy fili-video; fi
if want "$SHELL_RE|^apps/fili-branch/upstream|^apps/fili-file/upstream"; then app_parity fili-branch Aiguillage; app_anatomy fili-branch; fi
if want "$SHELL_RE|^apps/fili-stats/upstream|^apps/fili-file/upstream"; then app_parity fili-stats Sismographe; app_anatomy fili-stats; fi
if want "$SHELL_RE|^apps/fili-doctor/upstream|^apps/fili-file/upstream"; then app_parity fili-doctor Synoptique; app_anatomy fili-doctor; fi
if want "$SHELL_RE|^apps/fili-firewall/upstream|^apps/fili-file/upstream"; then app_parity fili-firewall Douane; app_anatomy fili-firewall; fi
if want "$SHELL_RE|^apps/fili-contact/upstream|^apps/fili-file/upstream"; then app_parity fili-contact Rolodex; app_anatomy fili-contact; fi
if want "$SHELL_RE|^apps/fili-notes/upstream|^apps/fili-file/upstream"; then app_parity fili-notes Carnet; app_anatomy fili-notes; fi
if want "$SHELL_RE|^apps/fili-ai/upstream|^apps/fili-file/upstream"; then app_parity fili-ai Lia; fi
if want "$SHELL_RE|^apps/fili-settings/upstream|^apps/fili-file/upstream"; then app_parity fili-settings Réglages; app_anatomy fili-settings; fi
app_suite fili-file Casier check
app_suite fili-ai Lia check
app_suite fili-term Aeroport test
app_suite fili-recorder Cassette test
app_suite fili-music Baladeur test
app_suite fili-im Conversations test
app_suite fili-mail Facteur test
app_suite fili-cal Agenda test
app_suite fili-preview Epreuve test
app_suite fili-video Cinema test
app_suite fili-branch Aiguillage test
app_suite fili-stats Sismographe test
app_suite fili-doctor Synoptique test
app_suite fili-firewall Douane test
app_suite fili-contact Rolodex test
app_suite fili-notes Carnet test
# Agenda (fili-cal), pinned in apps/fili-cal/upstream: the command line the fili-bar and Lia use (tick, list, add...)
if want 'check-app-window'; then python3 -I "$ROOT/tests/fili-shell/check-app-window-strips.py" || exit 1; fi
if want '^apps/fili-cal/|check-fili-cal'; then "$ROOT/tests/fili-shell/check-fili-cal.sh" || exit 1; fi
if want '^apps/fili-incident/'; then
# fili-incident (problems reported by the apps, in this repository): the private details removed from what leaves the machine,
# the signature in the issue, the GitHub search reply, incident ids that cannot leave their folder
(cd "$ROOT/apps/fili-incident" && cargo test --release -q --locked >/dev/null 2>&1) \
    && echo "ok - fili-incident passes its unit tests" || { echo "not ok - fili-incident: cd apps/fili-incident && cargo test"; exit 1; }
fi
if want 'fili-ai|chat|appmenu/_default.json|niri/config.kdl|^apps/fili-ai/upstream'; then
# The assistant lives in its own repository (apps/fili-ai/upstream): its menu, catalog and unit tests are checked there
# (make check); here only what ties it to the distribution
python3 -I "$ROOT/tests/fili-shell/check-fili-ai-topics.py" "$(app_src fili-ai)" "$ROOT" || exit 1
python3 -I "$ROOT/tests/fili-shell/check-fili-ai-here.py" "$(app_src fili-ai)" || exit 1
fi
if want 'fili-bar|bar/modules/'; then
# The fili-bar command (modules, plugins)
"$ROOT/tests/fili-shell/check-fili-bar-cli.sh" || exit 1
fi
if want 'shell/settings/|fili-settings-lint|check-settings-manifests|bin/fili-bar|^apps/'; then
# The panes the shell and the pinned applications declare to Réglages (docs/api.md "Settings")
"$ROOT/tests/fili-shell/check-settings-manifests.sh" || exit 1
fi
if want 'bin/fili-theme|check-fili-theme-font|fontconfig/|config/gtk-'; then
# The interface font reaches GTK and fontconfig (fili-theme font)
"$ROOT/tests/fili-shell/check-fili-theme-font.sh" || exit 1
fi
if want '^scripts/release-app.sh|check-release-app'; then
"$ROOT/tests/fili-shell/check-release-app.sh" || exit 1
fi
if want 'bin/fili-theme|check-fili-theme-named|theme-resolver|^themes/|^apps/fili-theme-resolve/|config/foot/'; then
# Named themes: the distribution's pass fili-theme check; use/next/prev/new/reset; the user's tweaks stay on top; cost
"$ROOT/tests/fili-shell/check-fili-theme-named.sh" || exit 1
fi
if want 'bin/fili-workspace|check-fili-workspace'; then
"$ROOT/tests/fili-shell/check-fili-workspace.sh" || exit 1
fi
if want 'bin/fili-arrange|check-fili-arrange'; then
# Disposition: parsing, names, history, and the moves that build a layout, against a fake niri
python3 -I "$ROOT/tests/fili-shell/check-fili-arrange.py" || exit 1
fi
if want 'bin/fili-shell$|check-fili-shell-settings|distro/distro.env'; then
"$ROOT/tests/fili-shell/check-fili-shell-settings.sh" || exit 1
fi
if want 'bin/fili-open|bin/open|check-fili-open'; then
"$ROOT/tests/fili-shell/check-fili-open.sh" || exit 1
fi
if want 'bin/fili-theme|check-fili-theme-icons'; then
# fili-theme icons theme|original: the setting, and the themed icons follow each change of mode
"$ROOT/tests/fili-shell/check-fili-theme-icons.sh" || exit 1
fi
if want 'FiliTheme\.qml|check-fili-theme-lookup|^themes/'; then
# The shell loads the file of the named theme in use and follows each switch
"$ROOT/tests/fili-shell/check-fili-theme-lookup.sh" || exit 1
fi
if want 'config/quickshell/|check-packaged-paths|^apps/'; then
"$ROOT/tests/fili-shell/check-packaged-paths.sh" || exit 1
fi
if want 'bin/fili-theme|check-fili-theme-window'; then
# Headless windows and status bars (fili-theme header|footer)
"$ROOT/tests/fili-shell/check-fili-theme-window.sh" || exit 1
fi
if want 'fili-login|SettingsLogin'; then
# The fili-login command (programs started at login)
"$ROOT/tests/fili-shell/check-fili-login.sh" || exit 1
fi
if want 'fili-firewall|SettingsFirewall|system/firewall|firewall\.toml'; then
# The fili-firewall command and the rules generated by fili-firewall-apply
"$ROOT/tests/fili-shell/check-fili-firewall.sh" || exit 1
fi
if want 'fili-about|SettingsAbout'; then
# The Filigrane version of the About card: tags of the distribution only
"$ROOT/tests/fili-shell/check-fili-about-version.sh" || exit 1
fi
if want 'fili-service-restart'; then
# fili-service-restart: panel restart buttons (wifi, bluetooth, audio), sudo then pkexec fallback
"$ROOT/tests/fili-shell/check-fili-service-restart.sh" || exit 1
fi
if want 'fili-audio-guard'; then
# fili-audio-guard: the sound stack restarted when a part of it stops, crash loop warned once (fakes, not the real stack)
"$ROOT/tests/fili-shell/check-fili-audio-guard.sh" || exit 1
fi
if want 'fili-assistant|SettingsAssistant|lib/ai-args'; then
# The fili-assistant command (agent, model, sign-in state; the login files are never opened)
"$ROOT/tests/fili-shell/check-fili-assistant.sh" || exit 1
fi
if want 'fili-power-profile|fili-power-apply|power-profile.rules'; then
# Power mode of the processor: fili-power-profile and its root helper on a fake sysfs tree
"$ROOT/tests/fili-shell/check-fili-power-profile.sh" || exit 1
fi
if want 'fili-region|fili-lang|SettingsRegion|FiliI18n'; then
# The fili-region command and what fili-lang writes for the applications (language and region formats)
"$ROOT/tests/fili-shell/check-fili-region.sh" || exit 1
fi
if want 'display-save'; then
# Display profiles: save, status, update, removal
"$ROOT/tests/fili-shell/check-display-save.sh" || exit 1
fi
if want '^apps/(bar-stats|fili-incident)/|check-oom'; then
# Applications killed for lack of memory: log reader of bar-stats, incident and notification
"$ROOT/tests/fili-shell/check-oom.sh" || exit 1
fi
if want '^apps/bar-stats/|check-bar-stats-route'; then
# Network module: a network with only an IPv6 default route is online
"$ROOT/tests/fili-shell/check-bar-stats-route.sh" || exit 1
fi
if want '^apps/(fili-stats|fili-incident)/|check-stats'; then
# Sismographe: rules on a made-up history, a warning becomes one incident
"$ROOT/tests/fili-shell/check-stats.sh" || exit 1
fi
if want '^apps/bar-stats/|check-bar-stats-units|quickshell/i18n/'; then
# Sizes and rates of bar-stats in the units of the region (octets in a French region), one unit per throughput card
"$ROOT/tests/fili-shell/check-bar-stats-units.sh" || exit 1
fi
if want 'fili-lock|bin/lock$|check-fili-lock'; then
# The lock screen (fili-lock) and ~/.local/bin/lock with its swaylock fallback
"$ROOT/tests/fili-shell/check-fili-lock.sh" || exit 1
# The sign grid follows the state while locked (failed read, new screen, suspend), in a headless niri (no window, ~20 s)
"$ROOT/tests/fili-shell/check-fili-lock-resume.sh" || exit 1
# For real in a nested niri (opens a window for a few seconds): FILI_LOCK_NESTED=1
if [ "${FILI_LOCK_NESTED:-0}" = 1 ]; then "$ROOT/tests/fili-shell/check-fili-lock-nested.sh" || exit 1; fi
fi
if want 'fili-force-quit|niri/config.kdl|bin/fili-shell$|check-fili-force-quit'; then
# Force Quit Applications (Mod+Alt+Escape): its own process, opens with no fili-shell, kills after a confirmation
"$ROOT/tests/fili-shell/check-fili-force-quit.sh" || exit 1
fi
if want 'fili-lock-auth|check-fili-lock-auth'; then
# fili-lock-auth: the sign (hash only), the password required after a restart, 5 failures or 48 hours
"$ROOT/tests/fili-shell/check-fili-lock-auth.sh" || exit 1
fi
if want 'fili-defaults|SettingsDefaults'; then
# The fili-defaults command (default applications)
"$ROOT/tests/fili-shell/check-fili-defaults.sh" || exit 1
fi
if want 'fili-restricted|bin/bar-update|bin/watch-void'; then
# fili-restricted (updates of the restricted packages built with xbps-src)
"$ROOT/tests/fili-shell/check-fili-restricted.sh" || exit 1
fi
if want 'bin/bar-update|check-bar-update'; then
# The old update indicator leaves the place to the module of Arrivage
"$ROOT/tests/fili-shell/check-bar-update.sh" || exit 1
fi
if want 'modules/(audio|network|bluetooth)/|check-bar-troubleshoot'; then
# "Troubleshoot…" in the sound, network and Bluetooth panels opens Synoptique on its page
"$ROOT/tests/fili-shell/check-bar-troubleshoot.sh" || exit 1
fi
if want 'hardware/mac-t2/(setup.sh|t2-trackpad-reset|dotfiles/config/menu)|check-t2-trackpad-reset'; then
# T2 Mac: trackpad reset (resume hook and menu entry)
"$ROOT/tests/fili-shell/check-t2-trackpad-reset.sh" || exit 1
fi
if want 'bin/menu|check-menu-screen-recording'; then
"$ROOT/tests/fili-shell/check-menu-screen-recording.sh" || exit 1
fi
if want 'bin/bar-status|check-bar-status-battery'; then
# Low battery alert: one alert, closed when the charger is plugged in
"$ROOT/tests/fili-shell/check-bar-status-battery.sh" || exit 1
fi
if want 'bin/captive-portal|check-captive-portal'; then
# captive-portal: portal noted for the bar, notified once, cleared after the sign-in
"$ROOT/tests/fili-shell/check-captive-portal.sh" || exit 1
fi
if want 'bin/cron-watch|bin/watch-void|check-cron-watch'; then
# cron-watch and watch-void: a new round as soon as the network comes back
"$ROOT/tests/fili-shell/check-cron-watch.sh" || exit 1
fi
if want 'bin/menu$|check-menu-icons'; then
# menu: the single list (Mod+Space) shows the application icons
"$ROOT/tests/fili-shell/check-menu-icons.sh" || exit 1
fi
if want 'bin/webapp-edit|check-webapp-edit\.sh'; then
# webapp-edit (name, URL and icon of a web app)
"$ROOT/tests/fili-shell/check-webapp-edit.sh" || exit 1
fi
if want 'bin/fili$|index\.d/|check-fili\.sh'; then
# The fili command (index of apps, plugins and web apps)
"$ROOT/tests/fili-shell/check-fili.sh" || exit 1
fi
if want '^distro/niri/|workflows/niri\.yml|build-repo\.sh|distro\.env|check-fili-niri'; then
"$ROOT/tests/fili-shell/check-fili-niri.sh" || exit 1
fi
if want 'fili-internal-panel|internal-panel\.toml|\.zprofile|config/niri/config\.kdl'; then
"$ROOT/tests/fili-shell/check-fili-internal-panel.sh" || exit 1
fi
if want 'fili-vulkan-check|\.zprofile|config/niri/config\.kdl'; then
"$ROOT/tests/fili-shell/check-fili-vulkan-check.sh" || exit 1
fi
if want 'fili-app-output'; then
"$ROOT/tests/fili-shell/check-fili-app-output.sh" || exit 1
fi
if want 'bar/modules/|controls/|check-panel-text-fit'; then
python3 -I "$ROOT/tests/fili-shell/check-panel-text-fit.py" "$ROOT" || exit 1
fi
if want 'bar/modules/|controls/|check-module-contract'; then
python3 -I "$ROOT/tests/fili-shell/check-module-contract.py" "$ROOT" || exit 1
fi
if want 'bin/fili-(api|event)|apps/fili-incident/|config/filigrane/incident/|docs/api.md|check-api'; then
"$ROOT/tests/fili-shell/check-api.sh" || exit 1
fi
if want 'bar/modules/power/|check-power-level'; then
python3 -I "$ROOT/tests/fili-shell/check-power-level.py" "$ROOT" || exit 1
fi
if want 'bar/modules/network/|fili-service-restart|check-network-wired'; then
sh "$ROOT/tests/fili-shell/check-network-wired.sh" || exit 1
fi
if want '^dotfiles/|^agents/lia/|^apps/.*/upstream|check-packaged-bin-paths'; then
sh "$ROOT/tests/fili-shell/check-packaged-bin-paths.sh" || exit 1
fi
if want '^dotfiles/config/quickshell/(bar/|FiliNotification|FiliTheme)|check-accent-follow'; then
python3 -I "$ROOT/tests/fili-shell/check-accent-follow.py" "$ROOT" || exit 1
fi
if want 'FiliTheme.qml|bar/modules/(appmenu|agent)/|bar/BarState.qml|check-packaged-tools'; then
python3 -I "$ROOT/tests/fili-shell/check-packaged-tools.py" "$ROOT" || exit 1
fi
if want 'FiliNotification|check-notification-buttons'; then
python3 -I "$ROOT/tests/fili-shell/check-notification-buttons.py" "$ROOT" || exit 1
fi
if want 'bootstrap.sh|check-usr-local-shadow'; then
# bootstrap.sh reports old copies under /usr/local/bin that hide the packaged programs
sh "$ROOT/tests/fili-shell/check-usr-local-shadow.sh" || exit 1
fi
if want 'bin/bar-toggle|check-night-light-state'; then
echo "# night light state (bar-toggle night get|auto)"
sh "$ROOT/tests/fili-shell/check-night-light-state.sh" || exit 1
fi
if want 'bin/bar-toggle|check-idle-auto-update'; then
# swayidle gives Arrivage its idle tick for the automatic updates
sh "$ROOT/tests/fili-shell/check-idle-auto-update.sh" || exit 1
fi
if want 'fili-share|lib/i18n/'; then
# fili-share towards the applications that declare they receive files (Share sheet)
"$ROOT/tests/fili-shell/check-fili-share-apps.sh" || exit 1
fi
if want 'bin/fili-keyboard|check-fili-keyboard|lib/i18n/'; then
# fili-keyboard (the Keyboard pane of Réglages) against a fake niri
"$ROOT/tests/fili-shell/check-fili-keyboard.sh" || exit 1
fi
if want 'fili-print|lib/i18n/'; then
"$ROOT/tests/fili-shell/check-fili-print.sh" || exit 1
fi
if want 'fili-sound|lib/i18n/'; then
# fili-sound (the Sound pane of Réglages) against a fake wpctl
"$ROOT/tests/fili-shell/check-fili-sound.sh" || exit 1
fi
if want 'bin/fili-bt$|check-fili-bt.sh|lib/i18n/'; then
# fili-bt (the Bluetooth pane of Réglages) against a fake bluetoothctl
"$ROOT/tests/fili-shell/check-fili-bt.sh" || exit 1
fi
if want 'fili-bt-pair|fili-bt-autoconnect|fili-bt-log|bluetooth|zzz.d'; then
"$ROOT/tests/fili-shell/check-fili-bt-pair.sh" || exit 1
"$ROOT/tests/fili-shell/check-fili-bt-autoconnect.sh" || exit 1
"$ROOT/tests/fili-shell/check-bt-sleep-hooks.sh" || exit 1
"$ROOT/tests/fili-shell/check-fili-bt-log.sh" || exit 1
fi
# Live config: every QML file of the repository must be linked in ~/.config/quickshell (bootstrap.sh), otherwise the session
# no longer loads the shell (type not found) while these tests, on a copy of the repository, pass
QS_DIR="$ROOT/dotfiles/config/quickshell"
missing="$(cd "$QS_DIR" && find . -name '*.qml' | while read -r f; do [ -e "$HOME/.config/quickshell/$f" ] || printf '%s ' "${f#./}"; done)"
if [ -n "$missing" ]; then
    echo "not ok - not linked in ~/.config/quickshell (run ./bootstrap.sh --dotfiles-only): $missing"
    exit 1
fi
[ "$RAN_QML" = 1 ] || exit 0
grep -q '^# end: 0 failure' "$T/clean" 2>/dev/null || grep -q '# end: 0 failure' "$T/clean" || { [ "$rc" -eq 124 ] && echo "not ok - timed out (90 s)"; exit 1; }
exit 0
