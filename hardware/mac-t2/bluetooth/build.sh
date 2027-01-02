#!/bin/sh
# Rebuilds bluetooth.ko of the running series with the Broadcom fix (0001-broadcom-adv-type.patch).
# Without it the BCM4364 of the T2 Macs never reconnects Bluetooth LE devices (MX Master mouse).
# Called by DKMS:  ./build.sh <kernelver> <kernel_source_dir>
# Sources of net/bluetooth taken at the stable tag v<version> of the kernel on git.kernel.org. They are
# not pinned by checksum: they change with most point releases, and a pin would break the mouse at
# almost every update. The file list comes from the upstream Makefile.
# If the build fails (offline, patch no longer applying, fix merged upstream), the module of the kernel
# stays in place. $T2_BT_CACHE overrides the download cache.
set -eu
kver="$1" ksrc="$2"
base="${kver%%_*}"                       # 6.18.57_1 -> 6.18.57
case "$base" in *.*.0) tag="v${base%.0}" ;; *) tag="v$base" ;; esac
url=https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/bluetooth
cache="${T2_BT_CACHE:-/var/cache/t2-bluetooth}/$tag"
mkdir -p "$cache"

get() { # get NAME
    [ -s "$cache/$1" ] || { curl -fsSL "$url/$1?h=$tag" -o "$cache/$1.tmp" && mv "$cache/$1.tmp" "$cache/$1"; }
    cp "$cache/$1" "./$1"
}

get Makefile
mv Makefile Makefile.upstream
# Only the main module: rfcomm, bnep, hidp and 6lowpan stay those of the kernel
awk '/\\$/ { sub(/\\$/, ""); printf "%s", $0; next } { print }' Makefile.upstream \
    | grep -E '^bluetooth-(y|\$\(CONFIG_[A-Z0-9_]+\))[[:space:]]*[:+]=' > Kbuild.objects
files=$(grep -oE '[a-z0-9_]+\.o' Kbuild.objects | sed 's/o$/c/' | sort -u)
for f in $files; do get "$f"; done
# Local headers of net/bluetooth, followed until none is missing
while :; do
    missing=
    for h in $(sed -nE 's/^#include "([a-z0-9_]+\.h)".*/\1/p' ./*.c ./*.h 2>/dev/null | sort -u); do
        [ -e "$h" ] || missing="$missing $h"
    done
    [ -n "$missing" ] || break
    for h in $missing; do get "$h"; done
done

git apply --directory=. -p3 0001-broadcom-adv-type.patch
{ echo 'obj-m += bluetooth.o'; cat Kbuild.objects; } > Kbuild

make -C "$ksrc" M="$PWD" modules
