#!/usr/bin/env bash
# Films the demo: a fresh session on a full workspace of its own, Cassette records the screen and the sound that comes out,
# scenario.py plays, then the film is cut to its 3:00. Keep your hands off the mouse and the keyboard meanwhile.
#
# Usage: record.sh [--keep-home] [--keep-session] [OUT.mp4]      (default: ~/Videos/filigrane-demo.mp4)
#   --keep-home      do not rebuild the fake data    --keep-session   leave the demo session open at the end
# The untouched recording stays in Cassette's library. Cassette's own settings are not changed.
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
DEMO="${FILI_DEMO_DIR:-$HOME/.cache/filigrane-demo}"; RUN="$DEMO/run"
LENGTH=180; home=1; keep=""; out="$HOME/Videos/filigrane-demo.mp4"
for a in "$@"; do case "$a" in --keep-home) home="" ;; --keep-session) keep=1 ;; -*) sed -n '5,7p' "$0"; exit 2 ;; *) out="$a" ;; esac; done
die() { echo "record.sh: $*" >&2; exit 1; }
for c in fili-recorder ffmpeg ffprobe jq niri; do command -v "$c" > /dev/null || die "$c is missing"; done
[ "$(fili-recorder status --json | jq .recording)" = false ] || die "Cassette is already recording"

# At the limit of inotify instances the applications no longer see a theme change
watchers() { { find /proc/[0-9]*/fd -lname 'anon_inode:inotify' 2> /dev/null || true; } | wc -l; }
used="$(watchers)"; max="$(cat /proc/sys/fs/inotify/max_user_instances)"
"$HERE/session.sh" status > /dev/null && { "$HERE/session.sh" stop; sleep 1; used="$(watchers)"; }
[ $((used + 70)) -le "$max" ] || echo "record.sh: $used of $max inotify instances are used, some windows may miss the themes (sudo sysctl fs.inotify.max_user_instances=512)" >&2

back="$(niri msg -j windows | jq -r '.[] | select(.is_focused) | .id')"
finish() {
    [ "$(fili-recorder status --json | jq .recording)" = false ] || fili-recorder stop > /dev/null 2>&1 || true
    [ -n "$keep" ] || "$HERE/session.sh" stop || true
    [ -z "$back" ] || niri msg action focus-window --id "$back" > /dev/null 2>&1 || true
}
trap finish EXIT

[ -z "$home" ] || "$HERE/session.sh" home > "$DEMO/home.log" 2>&1 || die "no fake data, see $DEMO/home.log"
"$HERE/session.sh" start --focus
sleep 22                                   # the daemons read their accounts, the bar settles
"$HERE/session.sh" run "fili-shell notification dismiss-all; fili-shell panel close" > /dev/null || true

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

# The image and the sound end together at `ended`: the first frame of the film is counted back from there
from="$(awk -v s="$(cat "$RUN/film-start")" -v e="$ended" -v d="$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$raw")" 'BEGIN { x = d - (e - s); print (x > 0 ? x : 0) }')"
mkdir -p "$(dirname "$out")"
# wf-recorder writes BT.601 in the limited range but says "full range": read as it says, the colours are washed out
colours="setparams=range=tv:colorspace=smpte170m,scale=in_color_matrix=bt601:in_range=tv:out_color_matrix=bt709:out_range=tv,format=yuv420p,setparams=range=tv:colorspace=bt709:color_primaries=bt709:color_trc=bt709"
# The music is mastered close to the maximum: once encoded again its peaks pass 0 dB and crackle, hence 5 dB less (-14 LUFS)
ffmpeg -v error -nostdin -y -ss "$from" -i "$raw" -t "$LENGTH" -vf "$colours" -c:v libx264 -preset slow -crf 14 \
    -af "volume=-5dB,afade=t=out:st=$((LENGTH - 2)):d=2" -c:a aac -b:a 256k -movflags +faststart "$out"
echo "film: $out"; echo "recording: $raw (from $from s)"
