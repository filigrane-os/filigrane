#!/usr/bin/env bash
# Films the demo: a fresh session on a full workspace of its own, Cassette records the screen, scenario.py plays, then the
# film is cut to its 3:00 with the music itself under it (the recorded sound is the same track, encoded once more). Keep your hands off the mouse and the keyboard meanwhile.
#
# Usage: record.sh [--hidden] [--keep-home] [--keep-session] [OUT.mp4]      (default: ~/Videos/filigrane-demo.mp4)
#   --hidden         off screen and without a sound: the desktop stays usable meanwhile
#   --keep-home      do not rebuild the fake data    --keep-session   leave the demo session open at the end
# The untouched recording stays in Cassette's library. Cassette's own settings are not changed.
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
DEMO="${FILI_DEMO_DIR:-$HOME/.cache/filigrane-demo}"; RUN="$DEMO/run"
LENGTH=180; MUSIC_AT=3.5; home=1; keep=""; hidden=""; out="$HOME/Videos/filigrane-demo.mp4"
for a in "$@"; do case "$a" in --hidden) hidden=1 ;; --keep-home) home="" ;; --keep-session) keep=1 ;; -*) sed -n '5,8p' "$0"; exit 2 ;; *) out="$a" ;; esac; done
die() { echo "record.sh: $*" >&2; exit 1; }
for c in fili-recorder wf-recorder pactl ffmpeg ffprobe jq niri; do command -v "$c" > /dev/null || die "$c is missing"; done
[ -n "$hidden" ] || [ "$(fili-recorder status --json | jq .recording)" = false ] || die "Cassette is already recording"

# At the limit of inotify instances the applications no longer see a theme change
watchers() { { find /proc/[0-9]*/fd -lname 'anon_inode:inotify' 2> /dev/null || true; } | wc -l; }
used="$(watchers)"; max="$(cat /proc/sys/fs/inotify/max_user_instances)"
"$HERE/session.sh" status > /dev/null && { "$HERE/session.sh" stop; sleep 1; used="$(watchers)"; }
[ $((used + 70)) -le "$max" ] || echo "record.sh: $used of $max inotify instances are used, some windows may miss the themes (sudo sysctl fs.inotify.max_user_instances=512)" >&2

sink=""; rec=""
back=""; [ -n "$hidden" ] || back="$(niri msg -j windows | jq -r '.[] | select(.is_focused) | .id')"
finish() {
    if [ -n "$hidden" ]; then [ -z "$rec" ] || kill -INT "$rec" 2> /dev/null || true
    elif [ "$(fili-recorder status --json | jq .recording)" != false ]; then fili-recorder stop > /dev/null 2>&1 || true; fi
    [ -n "$keep" ] || "$HERE/session.sh" stop || true
    [ -z "$sink" ] || pactl unload-module "$sink" || true
    [ -z "$back" ] || niri msg action focus-window --id "$back" > /dev/null 2>&1 || true
}
trap finish EXIT

[ -z "$home" ] || "$HERE/session.sh" home > "$DEMO/home.log" 2>&1 || die "no fake data, see $DEMO/home.log"
if [ -n "$hidden" ]; then
    # A clear name and node.virtual: the shell then never offers to switch to this silent output (fili-audio-switch),
    # which otherwise stayed in the memory of WirePlumber and took the sound when a headset was turned off
    sink="$(pactl load-module module-null-sink sink_name=fili_film "sink_properties=\"device.description='Demo film (silent)' node.virtual=true\"")"
    sed -i 's/^output = .*/output = "fili_film"/' "$DEMO/home/.local/state/filigrane/fili-recorder.toml"
    FILI_DEMO_SINK=fili_film "$HERE/session.sh" start --hidden
else "$HERE/session.sh" start --focus; fi
sleep 22                                   # the daemons read their accounts, the bar settles
"$HERE/session.sh" run "fili-shell notification dismiss-all; fili-shell panel close" > /dev/null || true

if [ -n "$hidden" ]; then
    raw="$DEMO/film.mkv"
    WAYLAND_DISPLAY="$(cat "$DEMO/display")" wf-recorder -y -D -c libx264 -p preset=ultrafast -p crf=10 -r 30 -f "$raw" > "$DEMO/record.log" 2>&1 & rec=$!
    sleep 2
    "$HERE/session.sh" run "python3 ~/.filigrane/demo/scenario.py" > "$DEMO/scenario.log" 2>&1 || die "the scenario failed, see $DEMO/scenario.log"
    sleep 1.5; ended="$(date +%s.%N)"
    kill -INT "$rec"; wait "$rec" || true; rec=""
else
    # The pointer of the real session is filmed too: out of sight, in the corner
    read -r w h < <(niri msg -j focused-output | jq -r '.logical | "\(.width) \(.height)"')
    echo "move $((w - 1)) $((h - 1)) 50" | "$DEMO/target/release/fili-demo-pointer" "$w" "$h" > /dev/null

    fili-recorder start --screen screen --video-format mp4 --input none --output default > "$DEMO/record.log" 2>&1 || die "Cassette: $(tail -1 "$DEMO/record.log")"
    sleep 2
    "$HERE/session.sh" run "python3 ~/.filigrane/demo/scenario.py" > "$DEMO/scenario.log" 2>&1 || die "the scenario failed, see $DEMO/scenario.log"
    sleep 1.5; ended="$(date +%s.%N)"
    fili-recorder stop >> "$DEMO/record.log" 2>&1
    while fili-recorder status --json | jq -e '.recording or .saving' > /dev/null; do sleep 0.5; done
    raw="$(grep '\.mp4$' "$DEMO/record.log" | tail -1)"     # `stop` prints the file
    [ -s "$raw" ] || die "no video, see $DEMO/record.log"
fi

# The recording ends at `ended`: the first frame of the film is counted back from there
from="$(awk -v s="$(cat "$RUN/film-start")" -v e="$ended" -v d="$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$raw")" 'BEGIN { x = d - (e - s); print (x > 0 ? x : 0) }')"
mkdir -p "$(dirname "$out")"
# By VA-API (Cassette) wf-recorder writes BT.601 in the limited range but says "full range": read as it says, the colours are
# washed out. By libx264 it does write the full range. The hidden screen has the frame of cage around the session.
range=tv; crop=""; [ -z "$hidden" ] || { range=pc; crop="crop=2552:1568:0:0,"; }
colours="${crop}setparams=range=$range:colorspace=smpte170m,scale=in_color_matrix=bt601:in_range=$range:out_color_matrix=bt709:out_range=tv,format=yuv420p,setparams=range=tv:colorspace=bt709:color_primaries=bt709:color_trc=bt709"
# MUSIC_AT: when Baladeur starts to play. The music is mastered close to the maximum, and its peaks crackle each time it is
# encoded again: the original, 7 dB lower (-16 LUFS), encoded once
ffmpeg -v error -nostdin -y -ss "$from" -i "$raw" -i "$DEMO/music.mp3" -t "$LENGTH" -map 0:v -map 1:a -vf "$colours" -c:v libx264 -preset slow -crf 14 \
    -af "volume=-7dB,adelay=${MUSIC_AT}s:all=1,afade=t=out:st=$((LENGTH - 2)):d=2" -c:a aac -b:a 256k -movflags +faststart "$out"
echo "film: $out"; echo "recording: $raw (from $from s)"
