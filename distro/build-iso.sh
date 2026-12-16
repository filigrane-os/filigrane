#!/bin/bash
# Live ISO of the distribution (x86_64, UEFI and BIOS) with void-mklive, the official Void tool.
# ISO_KIND=desktop (default): the Filigrane desktop itself, configured by bootstrap.sh in the image (distro/live/postsetup.sh):
#   autologin into niri, fili-shell, applications, Chromium, and an "Install Filigrane" launcher. Nothing is saved.
# ISO_KIND=console: Void console with the installer only (smaller).
# Both carry the embedded repository (distro/out/repo), a generic copy of the git repository (without users/) and the
# <distro>-install installer. The installation downloads the rest from the Void mirrors (no offline copy of the packages).
# distro/build-repo.sh (or the published repository downloaded into distro/out/repo), then distro/build-iso.sh as root
# Host tools (mklive.sh does not check them): kmod lzo liblz4 dosfstools e2fsprogs squashfs-tools xorriso
# SERIAL=1: console and login on the serial port as well, and a probe that reports the desktop session there
# (boot test in QEMU, CI).
# XBPS_CACHE=/var/cache/xbps: reuse the package cache of the host (a local build then downloads only what is missing).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=distro/distro.env
source "$ROOT/distro/distro.env"
[ "$(id -u)" -eq 0 ] || { echo "Run as root (void-mklive mounts and chroots)" >&2; exit 1; }
ARCH="${ARCH:-x86_64}"
ISO_KIND="${ISO_KIND:-desktop}"
case "$ISO_KIND" in desktop|console) ;; *) echo "ISO_KIND: desktop or console" >&2; exit 1 ;; esac
OUT="$ROOT/distro/out"
REPO="$OUT/repo"
[ -f "$REPO/$ARCH-repodata" ] || { echo "Repository missing: run distro/build-repo.sh first" >&2; exit 1; }

MK="$OUT/void-mklive"
[ -d "$MK/.git" ] || git clone -q "$MKLIVE_GIT" "$MK"
git -C "$MK" fetch -q origin "$MKLIVE_REF"
git -C "$MK" checkout -q FETCH_HEAD
echo "void-mklive $(git -C "$MK" rev-parse --short HEAD)"

INC="$(mktemp -d)"
trap 'rm -rf "$INC"' EXIT
SRC="$INC/usr/share/$DISTRO/filigrane"
mkdir -p "$SRC" "$INC/usr/bin" "$INC/etc"
# Files tracked by git (local changes included), without the personal layers
(cd "$ROOT" && git ls-files -z --cached --others --exclude-standard | grep -zv '^users/' | tar --null -T - -cf -) | tar -xf - -C "$SRC"
mkdir -p "$SRC/distro/out"
cp -a "$REPO" "$SRC/distro/out/repo"
sed "s|^SRC=.*|SRC=\"\${SRC:-/usr/share/$DISTRO/filigrane}\"|" "$ROOT/distro/live/install" > "$INC/usr/bin/$DISTRO-install"
chmod 755 "$INC/usr/bin/$DISTRO-install"
cat > "$INC/etc/motd" <<EOF

  $DISTRO_TITLE, live session.
  Install on a disk: $DISTRO-install (network required)
  Resource budget of the live session: budget

EOF

# Installer tools, in both kinds
pkgs="git curl parted dosfstools e2fsprogs"
services=""
cmdline="live.autologin"
postsetup=()
if [ "$ISO_KIND" = desktop ]; then
    # The meta-packages of packages/*.txt (build-repo.sh): what bootstrap.sh installs on a physical machine, with the free
    # firmware and drivers of the common GPUs (microcode and NVIDIA need the nonfree repository: left to the installation)
    pkgs="$pkgs $DISTRO-base $DISTRO-desktop $DISTRO-baremetal $DISTRO-gpu-intel $DISTRO-gpu-amd $DISTRO-niri $DISTRO-apps chromium"
    # From packages/dev.txt, the shell and the command-line tools only (no compilers, headers or containers)
    pkgs="$pkgs zsh zsh-autosuggestions zsh-syntax-highlighting eza fd fzf ripgrep zoxide bat nerd-fonts-symbols-ttf wl-clipboard"
    # Services, autologin, user and dotfiles: bootstrap.sh, run in the image
    postsetup=(-x "$ROOT/distro/live/postsetup.sh")
    export DISTRO
    # Launcher of the installer: a terminal that stays open at the end, so that its last message can be read
    install -d "$INC/usr/share/applications" "$INC/usr/libexec/$DISTRO"
    printf '#!/bin/sh\n%s-install\nprintf "\\nPress Enter to close this window. "\nread -r _\n' "$DISTRO" > "$INC/usr/libexec/$DISTRO/install-window"
    chmod 755 "$INC/usr/libexec/$DISTRO/install-window"
    cat > "$INC/usr/share/applications/$DISTRO-install.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Install Filigrane
Comment=Install $DISTRO_TITLE on a disk (the whole disk is erased)
Exec=foot -T "Install Filigrane" /usr/libexec/$DISTRO/install-window
Icon=system-software-install
Categories=System;
EOF
else
    pkgs="$pkgs wpa_supplicant $DISTRO-apps"
    services="dhcpcd wpa_supplicant"
fi
if [ "${SERIAL:-0}" = 1 ]; then
    services="$services agetty-ttyS0"
    cmdline="$cmdline console=tty0 console=ttyS0,115200"
    if [ "$ISO_KIND" = desktop ]; then
        # Probe for the boot test: says on the console (the serial port) when niri and the fili-shell run
        install -d "$INC/etc/sv/$DISTRO-live-probe"
        cat > "$INC/etc/sv/$DISTRO-live-probe/run" <<'EOF'
#!/bin/sh
# Boot test of the live ISO (SERIAL=1 builds only): reports the desktop session on the console, once
n=0
until pgrep -x niri >/dev/null && pgrep -x quickshell >/dev/null; do
    n=$((n+1)); [ "$n" -ge 300 ] && { echo "LIVE-PROBE: no desktop session after 300 s" >/dev/console; exec sleep infinity; }
    sleep 1
done
echo "LIVE-PROBE: desktop session running (niri, quickshell)" >/dev/console
exec sleep infinity
EOF
        chmod 755 "$INC/etc/sv/$DISTRO-live-probe/run"
        # Enabled by its link: mklive -S checks /etc/sv before the include directory is copied
        install -d "$INC/etc/runit/runsvdir/default"
        ln -s "/etc/sv/$DISTRO-live-probe" "$INC/etc/runit/runsvdir/default/$DISTRO-live-probe"
    fi
fi
# A release asset must stay under 2 GiB: larger squashfs blocks and the x86 filter make the image smaller than
# with the settings of mklive.sh, which has no option for them
grep -q -- '-b 1M -Xbcj x86' "$MK/mklive.sh" ||
    sed -i 's|-comp "${SQUASHFS_COMPRESSION}"|& -b 1M -Xbcj x86|' "$MK/mklive.sh"
grep -q -- '-b 1M -Xbcj x86' "$MK/mklive.sh" || { echo "mklive.sh: squashfs command not found" >&2; exit 1; }
iso="$OUT/$DISTRO-live-$ISO_KIND-$ARCH-$(date +%Y%m%d).iso"
# shellcheck disable=SC2086
(cd "$MK" && ./mklive.sh -a "$ARCH" -r "$REPO" -r "$VOID_REPO" -p "$pkgs" -I "$INC" ${services:+-S "$services"} \
    ${XBPS_CACHE:+-c "$XBPS_CACHE"} \
    "${postsetup[@]}" -C "$cmdline" -T "$DISTRO_TITLE" -o "$iso")
echo "ISO: $iso ($(du -h "$iso" | cut -f1))"
