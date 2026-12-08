#!/bin/bash
# Tries the live ISO in a QEMU virtual machine (UEFI, like the installer requires), with a window.
#
#   scripts/try-iso.sh [--fresh] [ISO]   boot the ISO (live session, then "Install Filigrane" onto the virtual disk)
#   scripts/try-iso.sh --disk            boot the virtual disk (the system installed from the ISO)
#   scripts/try-iso.sh --fetch [RUN_ID]  download the ISO of the last successful CI run (.github/workflows/distro.yml)
#
# Without ISO: the newest one in $FILI_VM_DIR (downloaded by --fetch) or distro/out (built by distro/build-iso.sh).
# --fresh: new empty virtual disk and UEFI variables. VM files: $FILI_VM_DIR (default ~/.local/share/filigrane/vm).
# Needs: qemu-system-amd64, qemu-img, edk2-ovmf, the kvm group (else very slow), gh for --fetch.
# Settings: FILI_VM_RAM (MiB, default 4096), FILI_VM_CPUS (default 2), FILI_VM_DISK (default 30G), FILI_VM_GL (1: 3D).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=distro/distro.env
source "$ROOT/distro/distro.env"
VM="${FILI_VM_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/filigrane/vm}"
RAM="${FILI_VM_RAM:-4096}"
CPUS="${FILI_VM_CPUS:-2}"
SIZE="${FILI_VM_DISK:-30G}"
OVMF_DIR=/usr/share/edk2/x64
REPO_SLUG="${DISTRO_GIT#https://github.com/}"

die() { echo "try-iso: $*" >&2; exit 1; }

args=("$@")
mode=iso fresh=0 iso="" run=""
while [ $# -gt 0 ]; do
    case "$1" in
        --disk) mode=disk; shift ;;
        --fresh) fresh=1; shift ;;
        --fetch) mode=fetch; shift; [ $# -gt 0 ] && [[ "$1" =~ ^[0-9]+$ ]] && { run="$1"; shift; } ;;
        -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
        -*) die "unknown option: $1" ;;
        *) iso="$1"; shift ;;
    esac
done
mkdir -p "$VM"

if [ "$mode" = fetch ]; then
    command -v gh >/dev/null || die "gh is required for --fetch"
    if [ -z "$run" ]; then
        run="$(gh run list -R "$REPO_SLUG" -w distro.yml -s success -L 1 --json databaseId --jq '.[0].databaseId')"
        [ -n "$run" ] || die "no successful run of distro.yml"
    fi
    echo "Downloading the ISO of run $run (about 2 GB)..."
    rm -rf "$VM/fetch" && mkdir -p "$VM/fetch"
    gh run download "$run" -R "$REPO_SLUG" -D "$VM/fetch"
    found="$(find "$VM/fetch" -name '*.iso' | head -1)"
    [ -n "$found" ] || die "no ISO in the artifacts of run $run"
    rm -f "$VM"/*.iso
    mv "$found" "$VM/"
    find "$VM/fetch" -name screen.png -exec mv {} "$VM/screen.png" \;
    rm -rf "$VM/fetch"
    echo "ISO: $VM/$(basename "$found")"
    exit 0
fi

command -v qemu-system-x86_64 >/dev/null || die "qemu-system-x86_64 missing: xbps-install qemu-system-amd64 qemu-img edk2-ovmf"
command -v qemu-img >/dev/null || die "qemu-img missing: xbps-install qemu-img"
[ -f "$OVMF_DIR/OVMF_CODE.4m.fd" ] || die "UEFI firmware missing: xbps-install edk2-ovmf"
# Member of the kvm group since the last login only: rerun through sg, which opens the group without a new session
if [ -e /dev/kvm ] && ! [ -w /dev/kvm ] && [ -z "${TRY_ISO_SG:-}" ] && grep -qw kvm <<< "$(id -nG "$(id -un)")"; then
    exec env TRY_ISO_SG=1 sg kvm -c "$(printf '%q ' "$0" "${args[@]}")"
fi
accel=(-accel tcg)
if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then accel=(-accel kvm -cpu host)
else echo "try-iso: no access to /dev/kvm (kvm group), the VM will be very slow" >&2; fi

disk="$VM/disk.qcow2" vars="$VM/OVMF_VARS.4m.fd"
if [ "$fresh" = 1 ]; then rm -f "$disk" "$vars"; fi
[ -f "$disk" ] || qemu-img create -q -f qcow2 "$disk" "$SIZE"
[ -f "$vars" ] || cp "$OVMF_DIR/OVMF_VARS.4m.fd" "$vars"

boot=()
if [ "$mode" = iso ]; then
    if [ -z "$iso" ]; then
        iso="$(ls -t "$VM"/*.iso "$ROOT"/distro/out/*.iso 2>/dev/null | head -1 || true)"
        [ -n "$iso" ] || die "no ISO: scripts/try-iso.sh --fetch, or distro/build-iso.sh"
    fi
    [ -f "$iso" ] || die "not found: $iso"
    echo "ISO: $iso"
    boot=(-drive "file=$iso,media=cdrom,readonly=on" -boot order=d)
fi

gpu=(-vga none -device virtio-vga-gl -display "gtk,gl=on")
[ "${FILI_VM_GL:-1}" = 0 ] && gpu=(-vga virtio -display "gtk,gl=off")
# virtio-vga-gl: a virtual GPU with 3D (virgl, rendered by the host GPU); niri cannot drive a virtio GPU without 3D
# ("no allocator available"), FILI_VM_GL=0 tries it anyway. The disk is a virtio
# disk (/dev/vda in the guest), the network is user-mode NAT (no setup on the host). The QEMU monitor listens on
# $VM/monitor.sock, to drive the VM from the host (sendkey, mouse_move, e.g. with socat); with virtio-vga-gl its screendump
# has no surface: capture inside the guest with `niri msg action screenshot-screen`.
exec qemu-system-x86_64 "${accel[@]}" -machine q35 -m "$RAM" -smp "$CPUS" \
    -monitor "unix:$VM/monitor.sock,server,nowait" \
    -drive "if=pflash,format=raw,readonly=on,file=$OVMF_DIR/OVMF_CODE.4m.fd" \
    -drive "if=pflash,format=raw,file=$vars" \
    -drive "file=$disk,if=virtio,format=qcow2" "${boot[@]}" \
    "${gpu[@]}" -device qemu-xhci -device usb-tablet \
    -audiodev pipewire,id=snd -device intel-hda -device hda-duplex,audiodev=snd \
    -nic user,model=virtio-net-pci -name "$DISTRO_TITLE"
