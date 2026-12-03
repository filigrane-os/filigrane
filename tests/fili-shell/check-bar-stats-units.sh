#!/bin/sh
# bar-stats writes sizes and rates the way of the region (Settings > Region, fili-region), even when the interface
# stays in English: a French region gives octets (Kio/s, Mio/s) and a decimal comma; without a region, the language.
# The throughput card (`info traffic`, network tooltip) uses one unit for all its rows, never B/s.
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
fail=0
ok() { echo "ok - bar-stats units: $1"; }
ko() { echo "not ok - bar-stats units: $1"; fail=1; }

bin=
for d in "${FILI_APPS:-$HOME/.local/bin}" /usr/bin; do [ -x "$d/bar-stats" ] && { bin="$d/bar-stats"; break; }; done
[ -n "$bin" ] || { echo "ok - bar-stats units: skipped (bar-stats not built)"; exit 0; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/fr/filigrane" "$tmp/en/filigrane"
echo fr_FR.UTF-8 > "$tmp/fr/filigrane/region"

card() { # card STATE_DIR: units of the throughput card
    XDG_STATE_HOME="$1" FILI_LANG=en FILI_I18N="$ROOT/dotfiles/config/quickshell/i18n" "$bin" info traffic
}
fr=$(card "$tmp/fr")
en=$(card "$tmp/en")
case "$fr" in *Offline*) ok "skipped (offline)"; exit 0 ;; esac
echo "$fr" | grep -q 'io/s' && ! echo "$fr" | grep -q 'iB/s' && ok "French region: octets" || ko "French region not in octets: $fr"
echo "$fr" | grep -Eq '[0-9],[0-9] [KMG]io/s' && ok "French region: decimal comma" || ko "no decimal comma: $fr"
echo "$en" | grep -q 'iB/s' && ok "no region: units of the language (English)" || ko "English units missing: $en"
units=$(echo "$en" | grep -o '[KMG]iB/s\| B/s' | sort -u | wc -l)
[ "$units" -eq 1 ] && ok "one unit for every row, never B/s" || ko "mixed units: $en"
exit $fail
