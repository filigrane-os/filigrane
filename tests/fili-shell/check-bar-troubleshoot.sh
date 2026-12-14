#!/bin/sh
# The sound, network and Bluetooth panels offer "Troubleshoot…" only when Synoptique is installed, each on its own page
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
M="$ROOT/dotfiles/config/quickshell/bar/modules"
fail() { echo "not ok - $1"; exit 1; }
for x in audio/AudioPanel.qml:sound network/NetworkPanel.qml:wifi bluetooth/BluetoothPanel.qml:bluetooth; do
    f="$M/${x%%:*}"; page="${x##*:}"; dir="${x%%/*}"
    grep -q 'command -v fili-doctor-window' "$f" || fail "$f: no check that Synoptique is installed"
    grep -q 'visible: view.hasDoctor' "$f" || fail "$f: Troubleshoot shown without Synoptique"
    grep -q "fili-doctor-window --page $page\"" "$f" || fail "$f: Troubleshoot does not open the $page page"
    grep -q '"Troubleshoot…": "Dépanner…"' "$M/$dir/i18n/fr.json" || fail "$dir: Troubleshoot not translated"
done
echo "ok - bar panels: Troubleshoot opens Synoptique on the sound, Wi-Fi and Bluetooth pages"
