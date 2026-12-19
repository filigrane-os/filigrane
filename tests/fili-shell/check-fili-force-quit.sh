#!/bin/sh
# fili-force-quit (Mod+Alt+Escape) is its own process, independent of the fili-shell, in a headless niri (no window):
# - the niri shortcut starts ~/.local/bin/fili-force-quit itself (not the fili-shell's pipe) and is not inhibited;
#   `fili-shell forcequit` hands over to it;
# - with no fili-shell running at all, the window opens on the overlay layer and takes the keyboard;
# - it runs at the highest best-effort I/O priority, and at nice -10 when RLIMIT_NICE allows it;
# - one row per process owning windows (sorted), the fili-shell last; Enter asks, Escape leaves the confirmation,
#   Enter twice kills the process (SIGKILL) and the window quits;
# - a second press closes it;
# - every string has its French translation.
# niri msg windows, pgrep and kill are fakes (in PATH of the window only); the config is a copy with a probe that logs
# the rows and drives the keys' functions.
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
DIR="$ROOT/dotfiles/config/fili-force-quit"
BIN="$ROOT/dotfiles/home/.local/bin"
fail=0
ok() { echo "ok - fili-force-quit: $1"; }
ko() { echo "not ok - fili-force-quit: $1"; fail=1; }

grep -Eq '^ *Mod\+Alt\+Escape allow-inhibiting=false .*spawn-sh "\$HOME/\.local/bin/fili-force-quit"' "$ROOT/dotfiles/config/niri/config.kdl" \
    && ok "Mod+Alt+Escape starts fili-force-quit, not inhibited" || ko "Mod+Alt+Escape does not start fili-force-quit directly"
grep -q '"forcequit "\*) exec "$(dirname "$0")/fili-force-quit"' "$BIN/fili-shell" \
    && ok "fili-shell forcequit hands over to fili-force-quit" || ko "fili-shell forcequit still goes through the shell"
missing=$(grep -oh 'tr("[^"]*"' "$DIR"/*.qml | sed 's/^tr("//; s/"$//' | sort -u | while IFS= read -r s; do
    python3 -I -c 'import json,sys; sys.exit(0 if sys.argv[2] in json.load(open(sys.argv[1])) else 1)' "$DIR/i18n/fr.json" "$s" || echo "$s"
done)
[ -z "$missing" ] && ok "French catalog covers the window" || ko "untranslated: $missing"

if ! command -v niri >/dev/null || ! command -v quickshell >/dev/null; then
    echo "ok - fili-force-quit: skipped the window (no niri or quickshell)"
    exit $fail
fi
NIRI=$(command -v niri)
tmp=$(mktemp -d)
nest=
cleanup() {
    [ -n "$nest" ] && kill "$nest" 2>/dev/null
    pkill -f "quickshell -p $tmp/" 2>/dev/null
    rm -rf "$tmp"
}
trap cleanup EXIT

H=$tmp/home
mkdir -p "$H/.config" "$H/run" "$H/state" "$tmp/bin"
chmod 700 "$H/run"
cp -r "$DIR" "$H/.config/fili-force-quit"
python3 -I - "$H" <<'EOF'
import sys
p = sys.argv[1] + "/.config/fili-force-quit/shell.qml"
s = open(p).read()
probe = """    Timer {
        interval: 2500
        running: true
        onTriggered: {
            console.warn("PROBE apps", JSON.stringify(fq.apps.map(a => [a.pid, a.name, a.detail, a.shell])));
            fq.move(1);
            fq.enter();
            console.warn("PROBE asked", fq.confirming ? fq.confirming.pid : 0);
            fq.back();
            console.warn("PROBE back", fq.confirming === null);
            fq.move(-1);
            fq.enter();
            fq.enter();
        }
    }
"""
anchor = "    PanelWindow {\n"
assert anchor in s
s = s.replace(anchor, probe + anchor, 1)
open(p, "w").write(s)
EOF
cat > "$tmp/bin/niri" <<'EOF'
#!/bin/sh
[ "$*" = "msg --json windows" ] || exit 1
echo '[{"id":1,"pid":300,"app_id":"zz.app","title":"z"},{"id":2,"pid":100,"app_id":"aa.app","title":"a1"},{"id":3,"pid":100,"app_id":"aa.app","title":"a2"},{"id":4,"pid":4242,"app_id":"org.quickshell","title":"Settings"}]'
EOF
printf '#!/bin/sh\necho 4242\n' > "$tmp/bin/pgrep"
printf '#!/bin/sh\necho "$*" >> "%s/killed"\n' "$tmp" > "$tmp/bin/kill"
chmod +x "$tmp/bin/"*

printf 'hotkey-overlay { skip-at-startup; }\n' > "$tmp/niri.kdl"
NIRI_BACKEND=headless "$NIRI" -c "$tmp/niri.kdl" > "$tmp/niri.log" 2>&1 &
nest=$!
i=0
while [ $i -lt 50 ]; do
    sock=$(ls "$XDG_RUNTIME_DIR" 2>/dev/null | grep "^niri\.wayland-[0-9]*\.$nest\.sock$")
    [ -n "$sock" ] && break
    sleep 0.1; i=$((i + 1))
done
[ -n "$sock" ] || { ko "headless niri did not start"; exit 1; }
disp=$(echo "$sock" | sed 's/^niri\.\(wayland-[0-9]*\)\..*/\1/')
export WAYLAND_DISPLAY="$XDG_RUNTIME_DIR/$disp" NIRI_SOCKET="$XDG_RUNTIME_DIR/$sock"

launch() {
    HOME="$H" XDG_RUNTIME_DIR="$H/run" XDG_STATE_HOME="$H/state" FILI_LANG=en PATH="$tmp/bin:$PATH" \
        sh "$BIN/fili-force-quit"
}
layer() { "$NIRI" msg --json layers | python3 -I -c 'import json,sys; print(" ".join(l["layer"] + "/" + l["keyboard_interactivity"] for l in json.load(sys.stdin) if l["namespace"] == "fili-force-quit"))'; }
wait_layer() { # wait_layer WANT: until the layers of fili-force-quit read WANT (3 s)
    j=0
    while [ "$(layer)" != "$1" ] && [ $j -lt 30 ]; do sleep 0.1; j=$((j + 1)); done
    [ "$(layer)" = "$1" ]
}

# 1. Opens with no fili-shell, on top, with the keyboard; then the probe drives it to a kill
launch
wait_layer "Overlay/Exclusive" && ok "opens with no fili-shell, overlay layer, keyboard taken" || ko "no overlay window: $(layer)"
pid=$(cat "$H/run/fili-force-quit.pid" 2>/dev/null)
if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    cls=$(ionice -p "$pid" 2>/dev/null)
    [ "$cls" = "best-effort: prio 0" ] && ok "highest best-effort I/O priority" || ko "I/O priority: $cls"
    want=0
    prlimit --nice --output SOFT --noheadings 2>/dev/null | awk '{ exit !($1 >= 30) }' && want=-10
    ni=$(ps -o ni= -p "$pid" | tr -d ' ')
    [ "$ni" = "$want" ] && ok "nice $ni" || ko "nice $ni, wanted $want"
else
    ko "no fili-force-quit process"
fi
j=0
while [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && [ $j -lt 50 ]; do sleep 0.1; j=$((j + 1)); done
log=$(ls -d "$H/run/quickshell/by-id/"*/log.qslog 2>/dev/null | head -1)
probes=$(quickshell log "$log" 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | grep -o 'PROBE .*')
echo "$probes" | grep -qF 'PROBE apps [[100,"aa.app","2 windows",false],[300,"zz.app","",false],[4242,"Filigrane shell","restarts by itself",true]]' \
    && ok "one row per process, sorted, fili-shell last, window count" || ko "rows: $(echo "$probes" | grep 'PROBE apps')"
echo "$probes" | grep -qx 'PROBE asked 300' && ok "Enter on a row asks to confirm" || ko "no confirmation asked"
echo "$probes" | grep -qx 'PROBE back true' && ok "Escape leaves the confirmation" || ko "Escape did not leave the confirmation"
[ "$(cat "$tmp/killed" 2>/dev/null)" = "-KILL 100" ] && ok "Enter twice kills the process (SIGKILL)" || ko "killed: $(cat "$tmp/killed" 2>/dev/null)"
[ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null && ok "the window quits after the kill" || ko "still running after the kill"

# 2. A second press closes it
sed -i 's/interval: 2500/interval: 600000/' "$H/.config/fili-force-quit/shell.qml"
launch
wait_layer "Overlay/Exclusive" || ko "no window the second time"
launch
wait_layer "" && [ ! -f "$H/run/fili-force-quit.pid" ] && ok "a second press closes it" || ko "a second press did not close it"

exit $fail
