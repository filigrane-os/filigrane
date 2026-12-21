#!/bin/sh
# fili-keyboard against a fake niri and a small evdev.lst: the layouts and variants offered, `set` writes keyboard.kdl
# (options kept) and the XKB_* of the personal config.env (form of the line kept), niri validates before it reloads, a
# refused layout puts the old file back, bad input runs nothing.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cat > "$T/evdev.lst" <<'F'
! model
  pc105           Generic 105-key PC

! layout
  us              English (US)
  fr              French
  au              English (Australia)

! variant
  bepo_afnor      fr: French (BEPO, AFNOR)
  oss             fr: French (alt.)
  dvorak          us: English (Dvorak)
  us              fr: French (US)

! option
  compose:caps    Caps Lock
F
cat > "$T/niri" <<'F'
#!/bin/sh
echo "$*" >> "$FAKE_LOG"
case "$1" in
  validate) grep -q 'layout "au"' "$XDG_CONFIG_HOME/niri/keyboard.kdl" && [ -n "$FAKE_REFUSE" ] && exit 1; exit 0 ;;
  msg) exit 0 ;;
esac
F
chmod +x "$T/niri"
mkdir -p "$T/config/niri"
printf '// old\ninput {\n    keyboard {\n        xkb {\n            layout "us"\n            variant ""\n            options "compose:caps"\n        }\n    }\n}\n' > "$T/config/niri/keyboard.kdl"
printf 'KEYMAP="${KEYMAP:-us}"\nXKB_LAYOUT="${XKB_LAYOUT:-us}"\nXKB_OPTIONS="compose:caps"\n' > "$T/config.env"
export FILI_NIRI="$T/niri" FILI_XKB_RULES="$T/evdev.lst" FILI_LAYER_ENV="$T/config.env" XDG_CONFIG_HOME="$T/config" FAKE_LOG="$T/log" FILI_LANG=en
K="$ROOT/dotfiles/home/.local/bin/fili-keyboard"
kdl="$T/config/niri/keyboard.kdl"
fail=0
check() { if [ "$2" = ok ]; then echo "ok - $1"; else echo "not ok - $1"; fail=1; fi; }

[ "$("$K" get --json)" = '{"layout":"us","variant":"","options":"compose:caps"}' ] && check "fili-keyboard: get reads keyboard.kdl" ok || check "fili-keyboard: get reads keyboard.kdl" no
[ "$("$K" layouts | jq -c '[.[].id]')" = '["us","fr","au"]' ] && check "fili-keyboard: the layouts of evdev.lst" ok || check "fili-keyboard: the layouts of evdev.lst" no
[ "$("$K" variants fr | jq -c .)" = '[{"id":"bepo_afnor","name":"French (BEPO, AFNOR)"},{"id":"oss","name":"French (alt.)"},{"id":"us","name":"French (US)"}]' ] && check "fili-keyboard: the variants of a layout, without the layout prefix" ok || check "fili-keyboard: the variants of a layout, without the layout prefix" no

"$K" set fr,us bepo_afnor,
[ "$("$K" get --json)" = '{"layout":"fr,us","variant":"bepo_afnor,","options":"compose:caps"}' ] && check "fili-keyboard: set writes keyboard.kdl, options kept" ok || check "fili-keyboard: set writes keyboard.kdl, options kept" no
grep -qx 'XKB_LAYOUT="${XKB_LAYOUT:-fr,us}"' "$T/config.env" && grep -qx 'XKB_VARIANT="${XKB_VARIANT:-bepo_afnor,}"' "$T/config.env" && grep -qx 'XKB_OPTIONS="compose:caps"' "$T/config.env" && check "fili-keyboard: the personal config.env follows, in the form of its lines" ok || check "fili-keyboard: the personal config.env follows, in the form of its lines" no
[ "$(tr '\n' ';' < "$T/log")" = 'validate;msg action load-config-file;' ] && check "fili-keyboard: niri validates, then reloads" ok || check "fili-keyboard: niri validates, then reloads" no

: > "$T/log"; cp "$kdl" "$T/before"
FAKE_REFUSE=1 "$K" set au 2>/dev/null; rc=$?
[ $rc = 1 ] && cmp -s "$kdl" "$T/before" && grep -q 'fr,us' "$T/config.env" && ! grep -q '^msg' "$T/log" && check "fili-keyboard: niri refuses, the old file is back, nothing reloaded" ok || check "fili-keyboard: niri refuses, the old file is back, nothing reloaded" no

: > "$T/log"
"$K" set de 2>/dev/null; a=$?
"$K" set fr dvorak 2>/dev/null; b=$?
"$K" set 'fr;x' 2>/dev/null; c=$?
"$K" set fr oss,us 2>/dev/null; d=$?
"$K" set 2>/dev/null; e=$?
[ "$a$b$c$d$e" = 22222 ] && [ ! -s "$T/log" ] && cmp -s "$kdl" "$T/before" && check "fili-keyboard: unknown layout or variant, bad characters, too many variants refused" ok || check "fili-keyboard: unknown layout or variant, bad characters, too many variants refused" no
exit $fail
