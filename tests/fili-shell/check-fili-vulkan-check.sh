#!/bin/sh
# fili-vulkan-check: Vulkan only with a render node of a hardware GPU driver and a probe that succeeds in time
# (Qt has no fallback when QSG_RHI_BACKEND=vulkan fails), wired in ~/.zprofile and nowhere static in niri
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
FV="$ROOT/dotfiles/home/.local/bin/fili-vulkan-check"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export FILI_DRM_DIR="$T/drm" FILI_VULKAN_TIMEOUT=1
fail=0
check() { if eval "$2"; then echo "ok - fili-vulkan-check: $1"; else echo "not ok - fili-vulkan-check: $1"; fail=1; fi; }
# node NAME DRIVER: a fake /sys/class/drm/NAME whose device/driver links to a directory named DRIVER
node() { mkdir -p "$T/drivers/$2" "$FILI_DRM_DIR/$1/device"; ln -sfn "$T/drivers/$2" "$FILI_DRM_DIR/$1/device/driver"; }
yes() { "$FV" 2>"$T/err"; }
reset() { rm -rf "$FILI_DRM_DIR"; mkdir -p "$FILI_DRM_DIR"; }

reset
FILI_VULKAN_PROBE=true; export FILI_VULKAN_PROBE
check "no render node (simple framebuffer, VM without 3D): OpenGL, probe not even run" '! yes'
node card0 i915
check "a card without a render node is not enough" '! yes'
reset; node renderD128 virtio_gpu
check "virtio-gpu render node (VM): OpenGL even if the probe would pass" '! yes && grep -q "virtio_gpu not trusted" "$T/err"'
reset; node renderD128 vmwgfx
check "vmwgfx (VMware/VirtualBox): OpenGL" '! yes'
reset; node renderD128 radeon
check "radeon kernel driver (no RADV): OpenGL" '! yes'
reset; node renderD128 i915
check "i915 and a passing probe: Vulkan" 'yes'
FILI_VULKAN_PROBE=false
check "i915 but the probe fails (no ICD, lavapipe only, no device): OpenGL" '! yes'
FILI_VULKAN_PROBE='sleep 5'
check "a probe stuck in the driver is cut by the timeout: OpenGL" '! yes && grep -q "timed out" "$T/err"'
FILI_VULKAN_PROBE='exit 3'
check "any probe error means OpenGL" '! yes'
reset; node renderD128 virtio_gpu; node renderD129 amdgpu; FILI_VULKAN_PROBE=true
check "a hardware GPU next to a virtual one: Vulkan when the probe passes" 'yes'
for d in xe nvidia nouveau; do reset; node renderD128 $d; check "$d is a hardware Vulkan driver" 'yes'; done
reset; node renderD128 i915; unset FILI_VULKAN_PROBE
PATH="$T/bin:$PATH"; mkdir -p "$T/bin"; printf '#!/bin/sh\necho "fili-vulkan-check: fake python" >&2\nexit 1\n' > "$T/bin/python3"; chmod +x "$T/bin/python3"
check "built-in probe failing (python3 says no): OpenGL" '! yes && grep -q "fake python" "$T/err"'

Z="$ROOT/dotfiles/home/.zprofile"; K="$ROOT/dotfiles/config/niri/config.kdl"
check "~/.zprofile exports QSG_RHI_BACKEND=vulkan only after fili-vulkan-check succeeds, before niri" \
    'awk "/fili-vulkan-check/{c=NR} /export QSG_RHI_BACKEND=vulkan/{e=NR} /dbus-run-session niri/{n=NR} END{exit !(c && e>c && n>e)}" "$Z"'
check "niri config never sets QSG_RHI_BACKEND statically" '! grep -Eq "^[[:space:]]*QSG_RHI_BACKEND" "$K"'
exit $fail
