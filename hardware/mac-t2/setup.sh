#!/bin/bash
# Support for Intel Macs with a T2 chip (MacBook Pro/Air 2018-2020, Mac mini 2018, iMac 2020, iMac Pro, Mac Pro 2019).
# Approach inspired by Omarchy (install/hardware/apple/fix-t2.sh), adapted to Void:
# xbps + DKMS (no linux-t2 kernel), dracut, GRUB or Limine (/etc/kernel/cmdline), runit.
# ./setup.sh [--check] [--only dkms|touchbar|smc|trackpad|bluetooth|keys|boot|audio|fan|power|sleeplog|net|tools|clock]
# --check: prints whether a T2 chip is detected (code 0 = yes) then exits.
# Called automatically by bootstrap.sh when the machine is mac-t2 (detected, or forced with --machine).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"

# t2bce drivers (keyboard, trackpad, audio): successor of apple-bce, pinned for reproducibility
T2BCE_REPO="https://github.com/AdityaGarg8/t2bce"
T2BCE_REF="5733d01d5d9bf9beb1f92840bcd5ac2a89dcd36d"
T2BCE_VER="0.0+git${T2BCE_REF:0:7}"
# Out-of-tree Touch Bar drivers (hid-appletb-kbd/bl, appletbdrm), see appletb/: increment if SHA256SUMS changes
APPLETB_VER="5"
# applesmc with the T2 SMC (fans), see applesmc/: the one of the Void kernel blocks the boot
APPLESMC_VER="1"
# Trackpad multitouch (hid-apple + hid-magicmouse T2), voir trackpad/: sans lui, trackpad = simple souris
TRACKPAD_VER="2"
# bluetooth.ko with the Broadcom LE advertising fix, see bluetooth/: without it the MX Master never reconnects
BLUETOOTH_VER="1"
# Fn and left Ctrl swapped on the internal keyboard only (product 0x027e = 638; patch 9002 of trackpad/):
# an external Apple keyboard keeps its own Fn and Ctrl
HID_APPLE_OPTS="swap_fn_leftctrl=1 swap_fn_leftctrl_product=638"
# Fan daemon (GPL-3.0), built with cargo
FAN_REPO="https://github.com/GnomedDev/T2FanRD"
FAN_REF="48baf962697ec3d4d969c74cf601ee8e15b7aeaa"
# Asahi speaker DSP (asahi-audio, GPL-2.0/MIT): FIR of the MacBook Pro 13" M1 (j293), same chassis as MacBookPro16,2
ASAHI_AUDIO_REPO="https://github.com/AsahiLinux/asahi-audio"
ASAHI_AUDIO_REF="ab1b46928d056bb02bb4ad72d522dab57dc9efe1"
# Official t2linux script (MIT licence) to fetch the Wi-Fi/Bluetooth firmware
FIRMWARE_URL="https://wiki.t2linux.org/tools/firmware.sh"

# Kernel parameters (Omarchy): IOMMU, sleep with t2bce. s2idle rather than deep (S3): two S3
# sleeps never woke up (18 Oct and 15 Dec 2026, cold boot, battery full the second time).
# no_console_suspend keeps the console printing during suspend, to see where it stops.
KERNEL_PARAMS=(intel_iommu=on iommu=pt pm_async=off mem_sleep_default=s2idle no_console_suspend rd.luks.allow-discards)
# wpa_supplicant >= 2.11 breaks Broadcom Wi-Fi (t2linux): workaround on the driver side
WIFI_PARAM="brcmfmac.feature_disable=0x82000"

# Power limits of the 13" MacBook Pro (28 W chip), in watts: sustained, then bursts (see setup_power)
POWER_LONG_W="${POWER_LONG_W:-25}"
POWER_SHORT_W="${POWER_SHORT_W:-30}"

log() { printf '\n[t2] %s\n' "$*"; }
warn() { printf '[t2] WARNING: %s\n' "$*" >&2; }

# Through sysfs (lspci is not necessarily installed before setup_packages)
is_t2() {
    local d
    for d in /sys/bus/pci/devices/*; do
        [ "$(cat "$d/vendor" 2>/dev/null)" = 0x106b ] || continue
        case "$(cat "$d/device" 2>/dev/null)" in 0x1801|0x1802) return 0 ;; esac
    done
    return 1
}

ONLY=""
while [ $# -gt 0 ]; do
    case "$1" in
        --check)
            if is_t2; then echo "T2 chip detected"; exit 0; else echo "No T2 chip"; exit 1; fi ;;
        --only) ONLY="${2:?}"; shift 2 ;;
        -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done

[ "$(id -u)" -eq 0 ] || exec sudo "$0" "$@"
want() { [ -z "$ONLY" ] || [ "$ONLY" = "$1" ]; }

read_list() { sed -e 's/#.*//' -e 's/[[:space:]]*$//' "$1" | grep -v '^$' || true; }

# Fetches a precise revision without the full history
fetch_ref() { # fetch_ref DEPOT REF DESTINATION
    local repo="$1" ref="$2" dest="$3" tmp
    tmp="$(mktemp -d)"
    git -C "$tmp" init -q
    git -C "$tmp" remote add origin "$repo"
    git -C "$tmp" fetch -q --depth 1 origin "$ref"
    git -C "$tmp" checkout -q FETCH_HEAD
    rm -rf "$tmp/.git"
    mkdir -p "$(dirname "$dest")"
    rm -rf "$dest"
    mv "$tmp" "$dest"
}

setup_packages() {
    log "Packages (dkms, kernel headers, alsa-ucm-conf, firmware tools)"
    # Only the missing ones: the package manager reports each package already there as an "ERROR"
    local pkg todo=()
    for pkg in $(read_list "$ROOT/packages/mac-t2.txt"); do
        if xbps-query "$pkg" >/dev/null 2>&1; then echo "SKIP: $pkg already installed"; else todo+=("$pkg"); fi
    done
    [ ${#todo[@]} -eq 0 ] || xbps-install -y "${todo[@]}"
}

installed_kernels() { # versions whose headers are present
    local d
    for d in /lib/modules/*/build; do
        [ -e "$d" ] && basename "$(dirname "$d")"
    done
}

setup_dkms() {
    log "t2bce drivers via DKMS ($T2BCE_VER)"
    local src="/usr/src/t2bce-$T2BCE_VER" k
    [ -d "$src" ] || fetch_ref "$T2BCE_REPO" "$T2BCE_REF" "$src"

    # The upstream repository has no dkms.conf: we build the 4 modules in dependency order
    cat > "$src/dkms.conf" <<EOF
PACKAGE_NAME="t2bce"
PACKAGE_VERSION="$T2BCE_VER"
AUTOINSTALL="yes"
MAKE[0]="make -C t2bce_dma KVERSION=\${kernelver} && make -C t2bce_core KVERSION=\${kernelver} T2BCE_DMA_SRC=../t2bce_dma && make -C t2bce_vhci KVERSION=\${kernelver} T2BCE_CORE_SRC=../t2bce_core && make -C t2bce_audio KVERSION=\${kernelver} T2BCE_CORE_SRC=../t2bce_core"
CLEAN="make -C t2bce_audio clean; make -C t2bce_vhci clean; make -C t2bce_core clean; make -C t2bce_dma clean"
BUILT_MODULE_NAME[0]="t2bce_dma"
BUILT_MODULE_LOCATION[0]="t2bce_dma/"
DEST_MODULE_LOCATION[0]="/extra/t2bce"
BUILT_MODULE_NAME[1]="t2bce_core"
BUILT_MODULE_LOCATION[1]="t2bce_core/"
DEST_MODULE_LOCATION[1]="/extra/t2bce"
BUILT_MODULE_NAME[2]="t2bce_vhci"
BUILT_MODULE_LOCATION[2]="t2bce_vhci/"
DEST_MODULE_LOCATION[2]="/extra/t2bce"
BUILT_MODULE_NAME[3]="t2bce_audio"
BUILT_MODULE_LOCATION[3]="t2bce_audio/"
DEST_MODULE_LOCATION[3]="/extra/t2bce"
EOF

    dkms status -m t2bce -v "$T2BCE_VER" 2>/dev/null | grep -E 'added|built|installed' >/dev/null \
        || dkms add -m t2bce -v "$T2BCE_VER"
    # Upgrade: only the newest kernel gets the new driver. The older kernels keep the one they
    # boot with (the internal keyboard depends on it): they are the way back in the boot menu.
    local newest others v upgraded=""
    newest="$(installed_kernels | sort -V | tail -n 1)"
    [ -n "$newest" ] || { warn "no kernel with headers found (linux-headers package?)"; return 0; }
    for k in $(installed_kernels); do
        if dkms status -m t2bce -v "$T2BCE_VER" -k "$k" 2>/dev/null | grep -E 'installed' >/dev/null; then
            echo "t2bce already installed for $k"
            continue
        fi
        others="$(dkms status -m t2bce -k "$k" 2>/dev/null | grep 'installed' | sed -nE 's|^t2bce/([^,]+),.*|\1|p')"
        if [ -n "$others" ] && [ "$k" != "$newest" ]; then
            echo "$k keeps t2bce $others (fallback)"
            continue
        fi
        for v in $others; do
            # a single version may build itself for the next kernels
            sed -i 's/^AUTOINSTALL=.*/AUTOINSTALL="no"/' "/usr/src/t2bce-$v/dkms.conf"
            dkms uninstall -m t2bce -v "$v" -k "$k"
            upgraded="$k"
        done
        dkms install -m t2bce -v "$T2BCE_VER" -k "$k"
    done
    # the keyboard modules are in the initramfs: rebuild the one of the upgraded kernel
    if [ -n "$upgraded" ] && command -v dracut >/dev/null; then
        dracut --force --kver "$upgraded"
        if [ -x /usr/local/sbin/limine-void ]; then /usr/local/sbin/limine-void sync || warn "limine-void sync failed"; fi
        echo "t2bce $T2BCE_VER installed for $upgraded: reboot to use it"
    fi
}

cmdline_add() { # cmdline_add PARAM : adds to GRUB_CMDLINE_LINUX_DEFAULT, or replaces its value
    local p="$1" key="${1%%=*}"
    if grep -E "^GRUB_CMDLINE_LINUX_DEFAULT=.*[\" ]${key}([= \"])" /etc/default/grub >/dev/null; then
        sed -i -E "/^GRUB_CMDLINE_LINUX_DEFAULT=/s#([\" ])${key}(=[^ \"]*)?([ \"])#\1${p}\3#" /etc/default/grub
        return 0
    fi
    sed -i -E "s|^(GRUB_CMDLINE_LINUX_DEFAULT=\"[^\"]*)\"|\1 ${p}\"|" /etc/default/grub
}

kcmdline_add() { # kcmdline_add PARAM : adds to /etc/kernel/cmdline (Limine, dualboot.sh), or replaces its value
    local p="$1" key="${1%%=*}"
    if grep -E "(^| )${key}(=| |$)" /etc/kernel/cmdline >/dev/null; then
        sed -i -E "1s#(^| )${key}(=[^ ]*)?( |\$)#\1${p}\3#" /etc/kernel/cmdline
        return 0
    fi
    sed -i -E "1s|\$| ${p}|" /etc/kernel/cmdline
}

setup_boot() {
    log "Module loading, initramfs and kernel parameters"
    mkdir -p /etc/modules-load.d /etc/dracut.conf.d
    cat > /etc/modules-load.d/t2.conf <<'EOF'
# Internal keyboard/trackpad (virtual USB through t2bce) and audio.
# applesmc, hid_appletb_bl/kbd (Touch Bar) and Bluetooth are loaded by udev (ACPI/USB):
# forcing them here, before udev, blocks the boot under runit.
t2bce_vhci
t2bce_audio
EOF
    # Keyboard available from the initramfs (add_drivers: cleanly ignored if a module is missing)
    cat > /etc/dracut.conf.d/t2.conf <<'EOF'
add_drivers+=" t2bce_dma t2bce_core t2bce_vhci usbhid hid_apple hid_generic xhci_pci xhci_hcd "
EOF
    # Internal keyboard options (copied into the initramfs by dracut, hid_apple is loaded there)
    echo "options hid_apple $HID_APPLE_OPTS" > /etc/modprobe.d/hid_apple.conf

    if [ -f /etc/kernel/cmdline ]; then
        local p
        for p in "${KERNEL_PARAMS[@]}"; do kcmdline_add "$p"; done
        if [ -d /etc/sv/wpa_supplicant ] && [ -e /etc/runit/runsvdir/default/wpa_supplicant ]; then
            kcmdline_add "$WIFI_PARAM"
        fi
        cat /etc/kernel/cmdline | sed -E 's/[0-9a-fA-F]{8}-[0-9a-fA-F-]{27}/<UUID>/g'
    elif [ -f /etc/default/grub ]; then
        local p
        for p in "${KERNEL_PARAMS[@]}"; do cmdline_add "$p"; done
        if xbps-query wpa_supplicant >/dev/null 2>&1; then cmdline_add "$WIFI_PARAM"; fi
        grep GRUB_CMDLINE_LINUX_DEFAULT /etc/default/grub
        if [ -d /boot/grub ] && command -v grub-mkconfig >/dev/null; then
            grub-mkconfig -o /boot/grub/grub.cfg 2>&1 | tail -1
        fi
    else
        warn "neither /etc/kernel/cmdline nor /etc/default/grub: add ${KERNEL_PARAMS[*]} by hand"
    fi

    command -v dracut >/dev/null && dracut --force --regenerate-all 2>&1 | tail -2 || true
    # Limine dual boot: copy the regenerated initramfs onto the ESP
    if [ -x /usr/local/sbin/limine-void ]; then /usr/local/sbin/limine-void sync || warn "limine-void sync failed"; fi
}

setup_touchbar() {
    log "Touch Bar drivers via DKMS (appletb $APPLETB_VER)"
    local src="/usr/src/appletb-$APPLETB_VER" k
    # old versions removed (a single version installed per kernel)
    dkms status -m appletb 2>/dev/null | sed -nE 's|^appletb/([^,]+),.*|\1|p' | sort -u | while read -r v; do
        [ "$v" = "$APPLETB_VER" ] || dkms remove -m appletb -v "$v" --all || true
    done
    rm -rf "$src"
    cp -a "$HERE/appletb" "$src"
    dkms status -m appletb -v "$APPLETB_VER" 2>/dev/null | grep -E 'added|built|installed' >/dev/null \
        || dkms add -m appletb -v "$APPLETB_VER"
    for k in $(installed_kernels); do
        if dkms status -m appletb -v "$APPLETB_VER" -k "$k" 2>/dev/null | grep -E 'installed' >/dev/null; then
            echo "appletb already installed for $k"
        else
            # non-blocking: without a Touch Bar, the keyboard (t2bce) stays usable
            dkms install -m appletb -v "$APPLETB_VER" -k "$k" || warn "appletb not built for $k (see appletb/build.sh)"
        fi
    done
}

setup_smc() {
    log "applesmc for the T2 SMC via DKMS (applesmc-t2 $APPLESMC_VER)"
    # Never loaded by udev: the applesmc of the Void kernel blocks "waiting for devices to settle".
    # The t2fanrd service loads the DKMS version (/updates) after the boot, if it exists.
    cat > /etc/modprobe.d/t2-applesmc.conf <<'EOF'
# filigrane: applesmc loaded by the t2fanrd service (DKMS version applesmc-t2), not by udev
blacklist applesmc
EOF
    local src="/usr/src/applesmc-t2-$APPLESMC_VER" k
    rm -rf "$src"
    cp -a "$HERE/applesmc" "$src"
    dkms status -m applesmc-t2 -v "$APPLESMC_VER" 2>/dev/null | grep -E 'added|built|installed' >/dev/null \
        || dkms add -m applesmc-t2 -v "$APPLESMC_VER"
    for k in $(installed_kernels); do
        if dkms status -m applesmc-t2 -v "$APPLESMC_VER" -k "$k" 2>/dev/null | grep -E 'installed' >/dev/null; then
            echo "applesmc-t2 already installed for $k"
        else
            dkms install -m applesmc-t2 -v "$APPLESMC_VER" -k "$k" || warn "applesmc-t2 not built for $k: fans left to the T2 alone"
        fi
    done
}

setup_trackpad() {
    log "Multitouch trackpad via DKMS (t2-trackpad $TRACKPAD_VER)"
    local src="/usr/src/t2-trackpad-$TRACKPAD_VER" k
    rm -rf "$src"
    cp -a "$HERE/trackpad" "$src"
    dkms status -m t2-trackpad -v "$TRACKPAD_VER" 2>/dev/null | grep -E 'added|built|installed' >/dev/null \
        || dkms add -m t2-trackpad -v "$TRACKPAD_VER"
    # T2_TRACKPAD_KERNELS: restrict to some kernels (e.g. keep the previous one untouched for a first try)
    for k in ${T2_TRACKPAD_KERNELS:-$(installed_kernels)}; do
        if dkms status -m t2-trackpad -v "$TRACKPAD_VER" -k "$k" 2>/dev/null | grep -E 'installed' >/dev/null; then
            echo "t2-trackpad already installed for $k"
        else
            dkms install -m t2-trackpad -v "$TRACKPAD_VER" -k "$k" || warn "t2-trackpad not built for $k: trackpad in mouse mode"
        fi
    done
    # On wake the T2 re-enumerates the keyboard/trackpad, and the trackpad can stay out of multitouch mode: clicks
    # only, the pointer no longer moves (2026-12-01). Reloading hid_magicmouse sends it the multitouch switch again
    # (t2-trackpad-reset, also in the menu: "Trackpad: Reset"). In the background, once the trackpad is back (up to
    # 15 s), so that the wake is not delayed.
    install -m 0755 "$HERE/t2-trackpad-reset" /usr/local/bin/t2-trackpad-reset
    mkdir -p /etc/zzz.d/resume
    cat > /etc/zzz.d/resume/20-t2-trackpad <<'EOF'
#!/bin/sh
/usr/local/bin/t2-trackpad-reset --wait >/dev/null 2>&1 &
exit 0
EOF
    chmod 755 /etc/zzz.d/resume/20-t2-trackpad
}

setup_bluetooth() {
    log "Bluetooth LE reconnection via DKMS (t2-bluetooth $BLUETOOTH_VER)"
    local src="/usr/src/t2-bluetooth-$BLUETOOTH_VER" k newest img
    rm -rf "$src"
    cp -a "$HERE/bluetooth" "$src"
    dkms status -m t2-bluetooth -v "$BLUETOOTH_VER" 2>/dev/null | grep -E 'added|built|installed' >/dev/null \
        || dkms add -m t2-bluetooth -v "$BLUETOOTH_VER"
    # The running and the newest kernels only: the older ones keep their own module, as a way back
    # from the boot menu. AUTOINSTALL covers the next kernels.
    newest="$(installed_kernels | sort -V | tail -n 1)"
    for k in $(printf '%s\n' "$(uname -r)" "$newest" | sort -u); do
        [ -e "/lib/modules/$k/build" ] || continue
        if dkms status -m t2-bluetooth -v "$BLUETOOTH_VER" -k "$k" 2>/dev/null | grep -E 'installed' >/dev/null; then
            echo "t2-bluetooth already installed for $k"
            continue
        fi
        dkms install -m t2-bluetooth -v "$BLUETOOTH_VER" -k "$k" \
            || { warn "t2-bluetooth not built for $k: the module of the kernel stays (no LE reconnection)"; continue; }
        img="/boot/initramfs-$k.img"
        if command -v lsinitrd >/dev/null && lsinitrd "$img" 2>/dev/null | grep '/bluetooth\.ko' >/dev/null; then
            dracut --force --kver "$k"
            if [ -x /usr/local/sbin/limine-void ]; then /usr/local/sbin/limine-void sync || warn "limine-void sync failed"; fi
        fi
        echo "t2-bluetooth installed for $k: reboot to use it"
    done
}

setup_keys() {
    log "macOS-style Command key (keyd)"
    # The Touch Bar driver (appletb >= 2) listens to the virtual keyboard of keyd: Fn and wake-up stay active
    command -v keyd >/dev/null || xbps-install -y keyd
    mkdir -p /etc/keyd
    install -m 0644 "$HERE/keyd.conf" /etc/keyd/default.conf
    install -m 0644 "$HERE/keyd-external-azerty.conf" /etc/keyd/external-azerty.conf
    keyd check /etc/keyd/default.conf /etc/keyd/external-azerty.conf
    # Virtual keyboard of keyd declared internal: otherwise the trackpad dwt does not react to typing (re-read at the next niri start)
    install -d /etc/libinput
    install -m 0644 "$HERE/libinput-keyd.quirks" /etc/libinput/local-overrides.quirks
    ln -sfn /etc/sv/keyd /etc/runit/runsvdir/default/keyd
    if [ -e /var/service/keyd ]; then sv restart /var/service/keyd 2>/dev/null || true; fi

    # The kernel resets the keyboard backlight to 0 at boot: udev rule (the LED appears late, after the
    # USB enumeration of the T2, so rc.local would be too early). 3000 out of 14660 max, about 20%.
    mkdir -p /etc/udev/rules.d
    cat > /etc/udev/rules.d/71-t2-kbd-backlight.rules <<'EOF'
# filigrane: keyboard backlight on as soon as the LED appears
SUBSYSTEM=="leds", ACTION=="add", KERNEL==":white:kbd_backlight", ATTR{brightness}="3000"
EOF
}

setup_audio() {
    log "ALSA UCM profiles (speakers / headset)"
    local src="/usr/src/t2bce-$T2BCE_VER"
    [ -d "$src" ] || fetch_ref "$T2BCE_REPO" "$T2BCE_REF" "$src"
    mkdir -p /usr/share/alsa/ucm2
    cp -a "$src/t2bce_audio-alsa-ucm-conf/ucm2/." /usr/share/alsa/ucm2/
    # Headset mic on the jack, missing upstream (fresh copy above, so append once)
    local f
    for f in /usr/share/alsa/ucm2/AppleT2/HiFi-x*.conf; do
        cat "$HERE/audio/ucm-headset-mic.conf" >> "$f"
    done

    case "$(cat /sys/class/dmi/id/product_name 2>/dev/null)" in
        MacBookPro16,2) ;;
        *) return 0 ;;
    esac
    log "macOS-style speaker DSP (asahi-audio j293, bankstown, lsp-plugins)"
    local tmp
    tmp="$(mktemp -d)"
    fetch_ref "$ASAHI_AUDIO_REPO" "$ASAHI_AUDIO_REF" "$tmp/asahi-audio"
    mkdir -p /usr/share/t2-audio/j293 /usr/share/wireplumber/wireplumber.conf.d
    install -m 0644 "$tmp"/asahi-audio/firs/j293/{front,rear}-*.wav /usr/share/t2-audio/j293/
    install -m 0644 "$HERE/audio/speakers-j293.json" /usr/share/t2-audio/
    install -m 0644 "$HERE/audio/51-t2-speakers-dsp.conf" /usr/share/wireplumber/wireplumber.conf.d/
    rm -rf "$tmp"
}

setup_fan() {
    log "Fans (t2fanrd)"
    if ! command -v t2fanrd >/dev/null; then
        command -v cargo >/dev/null || { warn "cargo missing, fans not configured"; return 0; }
        local tmp
        tmp="$(mktemp -d)"
        fetch_ref "$FAN_REPO" "$FAN_REF" "$tmp/src"
        (cd "$tmp/src" && cargo build --release --locked)
        install -m 0755 "$tmp/src/target/release/t2fanrd" /usr/local/bin/t2fanrd
        rm -rf "$tmp"
    fi
    # One section per detected fan; extra sections are ignored (Omarchy values)
    if [ ! -f /etc/t2fand.conf ]; then
        cat > /etc/t2fand.conf <<'EOF'
[Fan1]
low_temp=55
high_temp=75
speed_curve=linear
always_full_speed=false

[Fan2]
low_temp=55
high_temp=75
speed_curve=linear
always_full_speed=false
EOF
    fi
    mkdir -p /etc/sv/t2fanrd
    cat > /etc/sv/t2fanrd/run <<'EOF'
#!/bin/sh
# applesmc is blacklisted for udev: load the T2 version here (DKMS, /updates) only
exec 2>&1
if ! modinfo -F filename applesmc 2>/dev/null | grep -q '/updates/'; then
    echo "applesmc-t2 missing for $(uname -r): t2fanrd stopped, fans left to the T2"
    sv down /var/service/t2fanrd
    exit 0
fi
timeout 30 modprobe applesmc || { echo "loading applesmc failed"; sleep 300; exit 1; }
exec /usr/local/bin/t2fanrd
EOF
    chmod 755 /etc/sv/t2fanrd/run
    # Journal (otherwise "Found fan: FanController {...}" is printed on the console at boot)
    mkdir -p /etc/sv/t2fanrd/log /var/log/t2fanrd
    cat > /etc/sv/t2fanrd/log/run <<'EOF'
#!/bin/sh
exec svlogd -tt /var/log/t2fanrd
EOF
    chmod 755 /etc/sv/t2fanrd/log/run
    # On wake, the SMC puts the fans back to automatic (fan*_manual=0): restart t2fanrd
    mkdir -p /etc/zzz.d/resume
    cat > /etc/zzz.d/resume/50-t2fanrd <<'EOF'
#!/bin/sh
[ -e /var/service/t2fanrd ] && sv restart /var/service/t2fanrd
exit 0
EOF
    chmod 755 /etc/zzz.d/resume/50-t2fanrd
    ln -sfn /etc/sv/t2fanrd /etc/runit/runsvdir/default/t2fanrd
}

setup_power() {
    # The Apple firmware leaves the package limits at 100 W / 125 W and lets macOS manage the power. Under
    # Linux nothing then slows a 28 W chip down before 100 °C, where the hardware cuts the clock by 17 for
    # up to 86 ms, every few seconds: longer than an audio buffer, so the sound breaks whatever its priority.
    local model
    model="$(cat /sys/class/dmi/id/product_name 2>/dev/null)"
    case "$model" in
        MacBookPro15,2|MacBookPro16,2) ;;   # 13" with a 28 W chip, the only ones the values below fit
        *) warn "no power limit known for $model, left as is"; return 0 ;;
    esac
    log "Processor power limit: ${POWER_LONG_W} W sustained, ${POWER_SHORT_W} W in bursts"
    mkdir -p /etc/udev/rules.d
    cat > /etc/udev/rules.d/73-t2-power-limit.rules <<EOF
# filigrane (hardware/mac-t2/setup.sh --only power): stay below the thermal cut-off, which breaks the sound
SUBSYSTEM=="powercap", KERNEL=="intel-rapl:0", ATTR{constraint_0_power_limit_uw}="${POWER_LONG_W}000000", ATTR{constraint_1_power_limit_uw}="${POWER_SHORT_W}000000"
EOF
    udevadm control --reload
    udevadm trigger --action=change --subsystem-match=powercap --sysname-match=intel-rapl:0   # eudev: no --settle
    udevadm settle --timeout=10
    cat /sys/class/powercap/intel-rapl:0/constraint_[01]_power_limit_uw
}

setup_sleeplog() {
    log "Suspend log (battery before/after, in the socklog log)"
    local ev
    for ev in suspend resume; do
        mkdir -p "/etc/zzz.d/$ev"
        cat > "/etc/zzz.d/$ev/10-sleeplog" <<EOF
#!/bin/sh
# Battery level on entering and leaving sleep: tells a drained battery from a crash on wake
b=/sys/class/power_supply/BAT0
logger -t sleeplog "$ev mode=\$(grep -o '\\[[a-z0-9]*\\]' /sys/power/mem_sleep) batterie=\$(cat \$b/capacity)% etat=\$(cat \$b/status) charge=\$(cat \$b/charge_now)/\$(cat \$b/charge_full)"
# Flush the log to disk: after a crash in sleep, the lines still in the page cache are lost
if [ "$ev" = suspend ]; then sleep 0.5; sync; fi
exit 0
EOF
        chmod 755 "/etc/zzz.d/$ev/10-sleeplog"
    done

    # The elogind relay to /etc/zzz.d is installed by bootstrap.sh (system/elogind/system-sleep)

    log "Secondary cores offline during suspend"
    # On S3 wake, the kernel turns cores 1-7 back on in 10 to 35 s (Apple firmware): black screen,
    # the lid seems not to wake the machine. Stopped before sleep, turned back on after: a few ms.
    cat > /etc/zzz.d/suspend/90-cpu-offline <<'EOF'
#!/bin/sh
# Only S3 hotplugs the cores; s2idle keeps them (and they would not come back slowly)
grep -q '\[deep\]' /sys/power/mem_sleep || exit 0
for c in /sys/devices/system/cpu/cpu[1-9]*/online; do echo 0 > "$c"; done
exit 0
EOF
    cat > /etc/zzz.d/resume/05-cpu-online <<'EOF'
#!/bin/sh
# Turn them back on whatever the mode (harmless when already online)
for c in /sys/devices/system/cpu/cpu[1-9]*/online; do echo 1 > "$c"; done
logger -t sleeplog "resume cpus=$(cat /sys/devices/system/cpu/online)"
exit 0
EOF
    chmod 755 /etc/zzz.d/suspend/90-cpu-offline /etc/zzz.d/resume/05-cpu-online
}

setup_net() {
    log "Internal T2 USB interface (cdc_ncm) ignored by dhcpcd"
    # Same MAC address on all the T2 Macs: fixed name, then exclusion from dhcpcd
    # (otherwise a 169.254.x.x address and a stray default route before the Wi-Fi)
    mkdir -p /etc/udev/rules.d
    cat > /etc/udev/rules.d/70-t2-ncm.rules <<'EOF'
# filigrane: internal USB Ethernet interface of the T2 chip (not a real network)
SUBSYSTEM=="net", ACTION=="add", ATTR{address}=="ac:de:48:00:11:22", NAME="t2ncm0"
EOF
    if [ -f /etc/dhcpcd.conf ] && ! grep -qE '^denyinterfaces.*t2ncm0' /etc/dhcpcd.conf; then
        printf '\n# filigrane: internal T2 interface\ndenyinterfaces t2ncm0\n' >> /etc/dhcpcd.conf
    fi

    log "Broadcom Wi-Fi: power save off while a Bluetooth audio device is connected"
    # The Wi-Fi and the Bluetooth share the BCM4364 radio: with Wi-Fi power save on, the sound of a
    # Bluetooth headset skipped (macOS does not suffer from it). Power save is kept the rest of the time.
    # A Bluetooth link appearing or going away runs a short script (no daemon).
    mkdir -p /usr/local/libexec
    cat > /usr/local/libexec/t2-bt-audio-wifi <<'EOF'
#!/bin/sh
# Wi-Fi power save off while a Bluetooth audio sink (headset, speaker) is connected, on otherwise.
# Started by /etc/udev/rules.d/74-t2-bt-audio-wifi.rules; DRY=1 prints the decision only.
[ -n "${DRY:-}" ] || sleep 4   # let bluetoothd update the connected devices
mode=on
for d in $(timeout 5 bluetoothctl devices Connected | cut -d' ' -f2); do
    timeout 5 bluetoothctl info "$d" | grep -q 'UUID: Audio Sink' && mode=off
done
for w in /sys/class/net/*/wireless; do
    i="${w%/wireless}"; i="${i##*/}"
    [ "$(basename "$(readlink -f "/sys/class/net/$i/device/driver")")" = brcmfmac ] || continue
    if [ -n "${DRY:-}" ]; then echo "$i: power_save $mode"; continue; fi
    iw dev "$i" set power_save "$mode" && logger -t t2-bt-audio-wifi "$i power_save $mode"
done
exit 0
EOF
    chmod 755 /usr/local/libexec/t2-bt-audio-wifi
    cat > /etc/udev/rules.d/74-t2-bt-audio-wifi.rules <<'EOF'
# filigrane (hardware/mac-t2/setup.sh --only net): Wi-Fi power save off while a Bluetooth headset is connected
SUBSYSTEM=="bluetooth", ENV{DEVTYPE}=="link", ACTION=="add|remove", RUN+="/bin/sh -c 'setsid /usr/local/libexec/t2-bt-audio-wifi </dev/null >/dev/null 2>&1 &'"
EOF
    udevadm control --reload
    setsid /usr/local/libexec/t2-bt-audio-wifi </dev/null >/dev/null 2>&1 &   # current state

    log "Broadcom Wi-Fi: no wake from suspend"
    # With the lid closed, the machine woke up by itself ~35 s after going to sleep (ARPT in
    # /proc/acpi/wakeup). The lid (LID0) and the keyboard (T2) always wake the machine.
    cat > /etc/udev/rules.d/72-t2-wifi-nowake.rules <<'EOF'
# filigrane: the Broadcom Wi-Fi card (ARPT) does not wake the machine from sleep
SUBSYSTEM=="pci", ACTION=="add", ATTR{vendor}=="0x14e4", ATTR{class}=="0x028000", ATTR{power/wakeup}="disabled"
EOF
}

setup_tools() {
    log "Wi-Fi/Bluetooth firmware tool (t2-wifi-firmware)"
    cat > /usr/local/bin/t2-wifi-firmware <<EOF
#!/bin/sh
# Downloads and runs the official t2linux script (MIT) that fetches the Broadcom firmware.
# Method 5 = without macOS (downloads the Apple recovery image). Dependencies: curl, dmg2img, python3.
set -e
tmp=\$(mktemp)
trap 'rm -f "\$tmp"' EXIT
curl -fsSL "$FIRMWARE_URL" -o "\$tmp"
echo "Script fetched from: $FIRMWARE_URL"
exec bash "\$tmp"
EOF
    chmod 755 /usr/local/bin/t2-wifi-firmware
}

if ! is_t2 && [ -z "${T2_FORCE:-}" ]; then
    echo "No T2 chip detected (T2_FORCE=1 to force)."
    exit 0
fi

[ -z "$ONLY" ] && setup_packages  # with --only: dkms and linux-headers must already be installed
# The hardware clock (RTC) of the T2 sometimes restarts from 1 January 1970 at boot: the system lives in 1970
# until the NTP sync (TLS certificates "not yet valid"). chronyd -s then sets the time back to that of
# its last shutdown (date of the drift file) at boot, before the network.
setup_clock() {
    log "Time at boot: chronyd -s (T2 RTC sometimes reset to 1970)"
    printf '%s\n' '# filigrane (hardware/mac-t2): unreliable T2 RTC, restore the time of the last shutdown' 'OPTS="-s"' > /etc/sv/chronyd/conf
}

want dkms && setup_dkms
want touchbar && setup_touchbar
want smc && setup_smc
want trackpad && setup_trackpad
want bluetooth && setup_bluetooth
want keys && setup_keys
want audio && setup_audio
want boot && setup_boot
want fan && setup_fan
want power && setup_power
want sleeplog && setup_sleeplog
want net && setup_net
want tools && setup_tools
want clock && setup_clock
log "Done. Reboot, then run t2-wifi-firmware for Wi-Fi/Bluetooth."
