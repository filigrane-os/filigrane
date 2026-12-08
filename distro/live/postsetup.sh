#!/bin/bash
# Postsetup of the desktop live ISO (void-mklive -x, run as root on the build machine with the root of the image as $1,
# /dev, /proc and /sys already bound): the live user is created in the image, then bootstrap.sh configures it in a
# chroot exactly as on an installed machine (IMAGE=1: the packages are already there, nothing touches the build machine).
# The initramfs of the live (vmklive) finds the user at boot: it only removes the password, adds sudo and the autologin.
# Environment: DISTRO (distro.env), LIVE_USER (default anon, the name vmklive expects without live.user=).
set -euo pipefail

ROOTFS="${1:?usage: postsetup.sh ROOTFS}"
: "${DISTRO:?DISTRO not set (build-iso.sh exports it)}"
LIVE_USER="${LIVE_USER:-anon}"
SRC="/usr/share/$DISTRO/filigrane"
[ -x "$ROOTFS$SRC/bootstrap.sh" ] || { echo "postsetup: $SRC/bootstrap.sh missing in the image" >&2; exit 1; }

# DNS for the chroot (the fili-ui kit is cloned at its pinned tag); removed afterwards, resolvconf writes it at boot
resolv="$ROOTFS/etc/resolv.conf"
had_resolv=0
if [ -e "$resolv" ] || [ -L "$resolv" ]; then mv "$resolv" "$resolv.postsetup"; had_resolv=1; fi
restore_resolv() {
    rm -f "$resolv"
    if [ "$had_resolv" = 1 ]; then mv "$resolv.postsetup" "$resolv"; fi
}
trap restore_resolv EXIT
cp -L /etc/resolv.conf "$resolv"

if ! chroot "$ROOTFS" getent passwd "$LIVE_USER" >/dev/null; then
    chroot "$ROOTFS" useradd -m -u 1000 -c "$LIVE_USER" -s /bin/zsh -G wheel "$LIVE_USER"
fi

# The desktop of an installed machine: services of a physical machine, autologin on tty1 into niri, distribution only.
# The CPU, GPU and machine choices only pick package lists, already installed by build-iso.sh.
chroot "$ROOTFS" env IMAGE=1 TARGET_USER="$LIVE_USER" PROFILE=baremetal MACHINE=generic CPU_VENDOR=other GPU_VENDORS=none \
    AUTOLOGIN=1 TARGET_ARCH="$(uname -m)" "$SRC/bootstrap.sh" --user-layer none

# Live session: a notice at login pointing to the installer (niri includes local.kdl, the personal settings file,
# which a live user has none of)
home="$(chroot "$ROOTFS" getent passwd "$LIVE_USER" | cut -d: -f6)"
install -d -o 1000 -g 1000 "$ROOTFS$home/.config/niri"
cat > "$ROOTFS$home/.config/niri/local.kdl" <<EOF
// Live session of the ISO (distro/live/postsetup.sh)
spawn-at-startup "sh" "-c" "sleep 3; notify-send -a Filigrane 'Live session' 'Nothing is saved. To install Filigrane, open the launcher and run Install Filigrane.'"
EOF
chown 1000:1000 "$ROOTFS$home/.config/niri/local.kdl"

# No automatic lock in the live session: its user has no password the visitor knows (Settings > Power can still set one)
install -d -o 1000 -g 1000 "$ROOTFS$home/.config/filigrane"
printf '# Live session (distro/live/postsetup.sh): never lock on idle\n[idle]\nlock = 0\nscreen_off = 600\nsleep = 0\n\n[battery]\nlock = 0\nscreen_off = 300\nsleep = 0\n' \
    > "$ROOTFS$home/.config/filigrane/power.toml"
chown 1000:1000 "$ROOTFS$home/.config/filigrane/power.toml"
