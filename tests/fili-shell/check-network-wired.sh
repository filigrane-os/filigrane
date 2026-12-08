#!/bin/sh
# Network panel without a Wi-Fi device (a desktop on a cable, a VM): it speaks of the network, not of Wi-Fi, and its
# restart button restarts dhcpcd (the wired address), not iwd
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
P="$ROOT/dotfiles/config/quickshell/bar/modules/network/NetworkPanel.qml"
R="$ROOT/dotfiles/home/.local/bin/fili-service-restart"
fail=0
check() { if eval "$2"; then echo "ok - network panel: $1"; else echo "not ok - network panel: $1"; fail=1; fi; }
check "wired when there is no Wi-Fi device" 'grep -q "readonly property bool wired: wifi.device === \"\"" "$P"'
check "title Network on a cable" 'grep -q "view.wired ? FiliI18n.tr(\"Network\") : \"Wi-Fi\"" "$P"'
check "restart the network on a cable" 'grep -q "service: view.wired ? \"network\" : \"wifi\"" "$P" && grep -q "Restart the network" "$P"'
check "impala (Wi-Fi only) hidden on a cable" 'grep -B1 -A1 "Advanced networks (impala)" "$P" | grep -q "visible: !view.wired"'
check "fili-service-restart network restarts dhcpcd" 'grep -q "network) name=.*sv_restart dhcpcd" "$R"'
exit $fail
