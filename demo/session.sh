#!/bin/bash
# Filigrane demo session: a complete Filigrane desktop (niri, fili-shell, applications) in a window of the current session,
# with an invented user, invented data and no network. Nothing of the real home, accounts, buses or processes is visible
# inside. See demo/README.md.
#
#   demo/session.sh home            (re)creates the demo home with its data
#   demo/session.sh start [--focus]  starts the session, full screen on a workspace of its own (--focus: go there)
#   demo/session.sh run CMD...      runs a command inside and prints its output
#   demo/session.sh shot FILE       picture of the session
#   demo/session.sh stop | status
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEMO="${FILI_DEMO_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/filigrane-demo}"
NAME=camille
IN="/home/$NAME"                  # home seen inside
RT="/run/user/$(id -u)"           # runtime directory, inside and outside
RUN="$DEMO/run"                   # the demo one, on the host
die() { echo "demo: $*" >&2; exit 1; }
running() { [ -f "$DEMO/pid" ] && kill -0 "$(cat "$DEMO/pid")" 2>/dev/null; }

power() {
    local b="$DEMO/power/BAT0" k v
    mkdir -p "$b" "$DEMO/power/ADP1"; echo 0 > "$DEMO/power/ADP1/online"; echo Mains > "$DEMO/power/ADP1/type"
    while read -r k v; do
        echo "$v" > "$b/$k"; echo "POWER_SUPPLY_${k^^}=$v"
    done > "$b/uevent" <<< "type Battery
status Discharging
present 1
technology Li-ion
cycle_count 120
voltage_min_design 11440000
voltage_now 11900000
current_now 700000
current_avg 700000
charge_full_design 5088000
charge_full 4900000
charge_now 4116000
capacity 84"
}

inside() {
    local kit apps args=()
    kit="$(readlink -f "$HOME/.local/share/fili-ui")"
    printf '%s:x:%s:%s:Camille Moreau:%s:/bin/bash\n' "$NAME" "$(id -u)" "$(id -g)" "$IN" > "$DEMO/passwd"
    printf '%s:x:%s:\n' "$NAME" "$(id -g)" > "$DEMO/group"
    echo filigrane > "$DEMO/hostname"
    local env
    args=(--ro-bind / / --dev-bind /dev /dev --proc /proc --tmpfs /tmp --tmpfs /home --tmpfs /run --tmpfs /root --tmpfs /mnt --tmpfs /media
        --bind "$DEMO/home" "$IN"
        --ro-bind "$ROOT" "$IN/.filigrane"
        --ro-bind "$kit" "$IN/.local/share/fili-ui"
        --ro-bind "$ROOT/dotfiles/home/.local/share/fonts" "$IN/.local/share/fonts"
        --ro-bind "$HOME/.local/share/icons/Filigrane-Icons" "$IN/.local/share/icons/Filigrane-Icons"
        --dir "$RT" --bind "$RUN" "$RT"
        --ro-bind "$DEMO/passwd" /etc/passwd --ro-bind "$DEMO/group" /etc/group --ro-bind "$DEMO/hostname" /etc/hostname
        --unshare-pid --unshare-net --unshare-uts --unshare-ipc --hostname filigrane
        --clearenv --chdir "$IN")
    # The personal layers and git are masked (in a worktree there is no users/ and .git is a file)
    [ -d "$ROOT/users" ] && args+=(--tmpfs "$IN/.filigrane/users")
    if [ -d "$ROOT/.git" ]; then args+=(--tmpfs "$IN/.filigrane/.git"); elif [ -e "$ROOT/.git" ]; then args+=(--ro-bind /dev/null "$IN/.filigrane/.git"); fi
    # What git ignores in brand/ is the user's (calendar, contacts...): masked
    while read -r d; do args+=(--tmpfs "$IN/.filigrane/${d%/}"); done < <(cd "$ROOT" && git ls-files -oi --exclude-standard --directory brand | grep '/$')
    # Stand-ins at the place of the real programs
    for p in whatsapp gmessages; do [ -e "/usr/bin/fili-im-$p" ] && args+=(--ro-bind "$ROOT/demo/services/im-connector" "/usr/bin/fili-im-$p"); done
    args+=(--ro-bind "$ROOT/demo/bin/xbps-install" /usr/bin/xbps-install)
    # A quiet battery: the real one would show its level and raise its alerts in the film
    power; args+=(--ro-bind "$DEMO/power" /sys/class/power_supply)
    # An application built from a working copy: link its binary in $DEMO/apps, it replaces the installed one
    for p in "$DEMO"/apps/*; do for d in /usr/bin /usr/local/bin; do
        [ -x "$p" ] && [ -x "$d/${p##*/}" ] && args+=(--ro-bind "$(readlink -f "$p")" "$d/${p##*/}")
    done; done
    [ -f "$ROOT/.user-layer" ] && { echo none > "$DEMO/user-layer"; args+=(--ro-bind "$DEMO/user-layer" "$IN/.filigrane/.user-layer"); }
    # Sound and the host compositor: the only two things shared with the real session
    for s in pipewire-0 pipewire-0-manager pulse/native; do
        [ -S "$RT/$s" ] && args+=(--ro-bind "$RT/$s" "$RT/$s")
    done
    args+=(--ro-bind "$RT/$WAYLAND_DISPLAY" "$RT/host-wayland")
    env=(HOME="$IN" USER="$NAME" LOGNAME="$NAME" SHELL=/bin/bash TERM=xterm-256color XDG_RUNTIME_DIR="$RT"
        PATH="$IN/.local/bin:/usr/local/bin:/usr/bin:/bin" WAYLAND_DISPLAY=host-wayland
        XDG_CURRENT_DESKTOP=niri XDG_SESSION_TYPE=wayland XDG_DATA_DIRS=/usr/local/share:/usr/share
        LANG=en_US.utf8 TZ=Europe/Paris
        XCURSOR_THEME=Adwaita XCURSOR_SIZE=24 FILI_DEMO=1 DBUS_SYSTEM_BUS_ADDRESS="unix:path=$RT/system-bus")
    # The sound can go to another output, for instance a null sink while pictures are taken off screen
    [ -z "${FILI_DEMO_SINK:-}" ] || env+=(PULSE_SINK="$FILI_DEMO_SINK" PIPEWIRE_NODE="$FILI_DEMO_SINK")
    exec bwrap "${args[@]}" env -i "${env[@]}" dbus-run-session -- "$IN/.filigrane/demo/inside.sh"
}

# The session fills the screen of a workspace of its own, the empty one at the end of the output; --focus goes there
place() {
    local id ws
    for _ in $(seq 50); do
        id="$(niri msg -j windows | jq -r '[.[] | select(.app_id == "niri")] | last | .id // empty')"; [ -n "$id" ] && break; sleep 0.1
    done
    [ -n "$id" ] || die "no window of the session on the host"
    ws="$(niri msg -j workspaces | jq -r '([.[] | select(.is_focused)][0].output) as $o | [.[] | select(.output == $o) | .idx] | max')"
    niri msg action move-window-to-workspace --window-id "$id" --focus false "$ws"
    niri msg action fullscreen-window --id "$id"
    if [ "${1:-}" = --focus ]; then niri msg action focus-window --id "$id"; fi
}

case "${1:-}" in
home)
    CARGO_TARGET_DIR="$DEMO/target" cargo build --release --quiet --manifest-path "$ROOT/demo/pointer/Cargo.toml"
    python3 -I "$ROOT/demo/home.py" "$DEMO" "$ROOT" "${@:2}" ;;
start)
    running && die "already running"
    [ -d "$DEMO/home" ] || "$0" home
    if [ "${2:-}" = --hidden ]; then      # off screen, in a headless cage: to prepare the film without taking the screen
        command -v cage > /dev/null || die "--hidden needs the package cage"
        WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=1 WLR_LIBINPUT_NO_DEVICES=1 setsid cage -- sh -c 'echo "$WAYLAND_DISPLAY" > "$1"; exec sleep infinity' - "$DEMO/display" > "$DEMO/cage.log" 2>&1 < /dev/null &
        echo $! > "$DEMO/cage.pid"; rm -f "$DEMO/display"
        for _ in $(seq 50); do [ -s "$DEMO/display" ] && break; sleep 0.1; done
        WAYLAND_DISPLAY="$(cat "$DEMO/display")"; export WAYLAND_DISPLAY
        wlr-randr --output HEADLESS-1 --custom-mode 2568x1632      # 2560x1600 for the session, once the frame cage gives it is taken off || true
    fi
    # An audio device plugged in meanwhile would open a question in the middle of the screen: answered in advance
    pactl -f json list cards 2> /dev/null | jq -c '[.[].properties | (."api.bluez5.address", ."device.name") // empty | {(.): "keep"}] | add // {}' \
        > "$DEMO/home/.local/state/filigrane/audio-switch.json" || true
    rm -rf "$RUN"; mkdir -p "$RUN/pulse"; chmod 700 "$RUN"
    mkfifo "$RUN/demo-cmd"
    ( trap "" HUP; inside ) > "$DEMO/session.log" 2>&1 < /dev/null &
    echo $! > "$DEMO/pid"
    for _ in $(seq 100); do [ -e "$RUN/demo-ready" ] && break; sleep 0.1; done
    [ -e "$RUN/demo-ready" ] || die "the session did not start, see $DEMO/session.log"
    [ "${2:-}" = --hidden ] || place "${2:-}" ;;
run)
    shift; running || die "not running"
    r="$(mktemp -d "$RUN/job.XXXX")"; b="$RT/${r##*/}"
    mkfifo "$r/out"
    # One argument is shell text, several are a command and its arguments
    if [ $# = 1 ]; then printf '%s\n' "$1"; else printf '%q ' "$@"; fi > "$r/cmd"
    echo "$b" > "$RUN/demo-cmd"
    cat "$r/out"; rc="$(cat "$r/rc")"; rm -rf "$r"; exit "$rc" ;;
shot)
    running || die "not running"; rm -f "$RUN/shot.png"
    "$0" run "niri msg action screenshot-screen --write-to-disk true --show-pointer false --path $RT/shot.png" > /dev/null
    for _ in $(seq 50); do [ -s "$RUN/shot.png" ] && break; sleep 0.1; done
    sleep 0.2; cp "$RUN/shot.png" "${2:?shot FILE}" ;;
stop)
    # The first process of the sandbox is the init of its own pid namespace: it ignores TERM, KILL ends everything inside
    if running; then
        p="$(cat "$DEMO/pid")"; all="$p"; kids="$p"
        while kids="$(for k in $kids; do pgrep -P "$k" || true; done)" && [ -n "$kids" ]; do all="$all $kids"; done
        # shellcheck disable=SC2086
        kill -KILL $all 2> /dev/null || true
    fi
    # cage waits for its program when it gets TERM: both are killed
    if [ -f "$DEMO/cage.pid" ]; then c="$(cat "$DEMO/cage.pid")"; pkill -KILL -P "$c" || true; kill -KILL "$c" 2> /dev/null || true; fi
    rm -f "$DEMO/pid" "$DEMO/cage.pid" ;;
status) running && echo running || { echo stopped; exit 1; } ;;
*) sed -n '6,10p' "$0"; exit 2 ;;
esac
