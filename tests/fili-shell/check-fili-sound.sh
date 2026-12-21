#!/bin/sh
# fili-sound against a fake wpctl (never a test PipeWire: it takes the sound cards of the session): the outputs and inputs
# of `wpctl status`, the speaker DSP filter counted as an output, the default ones, volumes, and the changes it runs.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cat > "$T/status" <<'F'
PipeWire 'pipewire-0' [1.6.12, fili@void, cookie:1]
 └─ Clients:
        33. pipewire                            [1.6.12, fili@void, pid:1688]

Audio
 ├─ Devices:
 │      49. Apple Audio Device                  [alsa]
 │
 ├─ Sinks:
 │      34. Apple Audio Device Headphones       [vol: 1.00]
 │  *   47. USB Headset                         [vol: 0.40 MUTED]
 │
 ├─ Sources:
 │  *   45. Apple Audio Device Internal Microphone [vol: 0.80]
 │
 ├─ Filters:
 │    - loopback-1685-18
 │      58. alsa_output.split       [Stream/Output/Audio/Internal]
 │    - filter-chain-1685-19
 │      75. audio_effect.t2-speakers                                     [Audio/Sink]
 │      76. effect_output.t2-speakers                                    [Stream/Output/Audio]
 │
 └─ Streams:
       115. PipeWire ALSA [fili-music]
            117. output_FL       > Speakers:playback_FL	[active]

Video
 ├─ Sinks:
 │      90. Camera sink                         [vol: 1.00]
 ├─ Sources:
 │  *  112. FaceTime HD Camera (Built-in) (V4L2)
F
cat > "$T/wpctl" <<'F'
#!/bin/sh
echo "$*" >> "$FAKE_LOG"
case "$1" in
  status) [ -n "$FAKE_DOWN" ] && exit 1; cat "$FAKE_STATUS" ;;
  inspect)
    case "$2" in
      75) printf '  * node.description = "MacBook Pro Speakers"\n  * node.name = "audio_effect.t2-speakers"\n' ;;
      34) printf '  * node.description = "Apple Audio Device Headphones"\n  * node.nick = "Codec Output"\n  * node.name = "alsa_output.hp"\n' ;;
      47) printf '  * node.nick = "USB Headset"\n  * node.name = "alsa_output.usb"\n' ;;
      45) printf '  * node.name = "alsa_input.mic"\n' ;;
    esac ;;
  get-volume)
    case "$2" in 47) echo "Volume: 0.40 [MUTED]" ;; 75) echo "Volume: 0.30" ;; 45) echo "Volume: 0.80" ;; *) echo "Volume: 1.00" ;; esac ;;
  set-default|set-volume|set-mute) : ;;
  *) exit 1 ;;
esac
F
chmod +x "$T/wpctl"
export FILI_WPCTL="$T/wpctl" FAKE_LOG="$T/log" FAKE_STATUS="$T/status" FILI_LANG=en
S="$ROOT/dotfiles/home/.local/bin/fili-sound"
fail=0
check() { if [ "$2" = ok ]; then echo "ok - $1"; else echo "not ok - $1"; fail=1; fi; }

j="$("$S" status --json)"
[ "$(printf '%s' "$j" | jq -c '[.outputs[].id]')" = '[34,47,75]' ] && check "fili-sound: sinks and the DSP filter are outputs, not streams nor video" ok || check "fili-sound: sinks and the DSP filter are outputs, not streams nor video" no
[ "$(printf '%s' "$j" | jq -c '.outputs[] | select(.id == 47) | [.default, .volume, .muted, .name]')" = '[true,40,true,"USB Headset"]' ] && check "fili-sound: default, volume, mute, nick when there is no description" ok || check "fili-sound: default, volume, mute, nick when there is no description" no
[ "$(printf '%s' "$j" | jq -r '.outputs[] | select(.id == 75) | .name')" = "MacBook Pro Speakers" ] && check "fili-sound: a filter is named by its description" ok || check "fili-sound: a filter is named by its description" no
[ "$(printf '%s' "$j" | jq -c '[.inputs[] | [.id, .default, .volume, .name]]')" = '[[45,true,80,"alsa_input.mic"]]' ] && check "fili-sound: inputs, the node name as a last resort" ok || check "fili-sound: inputs, the node name as a last resort" no
[ "$(FAKE_DOWN=1 "$S" status --json)" = '{"available":false,"outputs":[],"inputs":[]}' ] && check "fili-sound: no PipeWire, nothing available" ok || check "fili-sound: no PipeWire, nothing available" no

: > "$T/log"
"$S" default 75 && "$S" volume 34 55 && "$S" volume output 120 && "$S" mute input toggle && "$S" mute 47 off
[ "$(grep '^set' "$T/log" | tr '\n' ';')" = 'set-default 75;set-volume 34 55%;set-volume @DEFAULT_AUDIO_SINK@ 120%;set-mute @DEFAULT_AUDIO_SOURCE@ toggle;set-mute 47 0;' ] && check "fili-sound: default, volume and mute run wpctl" ok || check "fili-sound: default, volume and mute run wpctl" no

: > "$T/log"
"$S" default 999 2>/dev/null; a=$?
"$S" default 115 2>/dev/null; b=$?
"$S" volume 34 151 2>/dev/null; c=$?
"$S" volume 34 '5;x' 2>/dev/null; d=$?
"$S" mute 34 maybe 2>/dev/null; e=$?
"$S" default output 2>/dev/null; f=$?
[ "$a$b$c$d$e$f" = 222222 ] && ! grep -q '^set' "$T/log" && check "fili-sound: unknown device, stream, bad volume or state refused, nothing run" ok || check "fili-sound: unknown device, stream, bad volume or state refused, nothing run" no
exit $fail
