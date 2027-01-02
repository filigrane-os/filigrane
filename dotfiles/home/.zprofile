# Starts niri automatically on tty1 (no login manager, 0 MB more).
# No `exec`: if niri exits or crashes, we fall back to a shell instead of looping.
# Disable: touch ~/.no-niri (or log in on tty2 to tty6 to troubleshoot).
if [[ -z "$WAYLAND_DISPLAY" && -z "$SSH_CONNECTION" && "$(tty)" == /dev/tty1 && ! -e ~/.no-niri ]]; then
    mkdir -p ~/.local/state
    # Internal panel off from the start when a dock brings three displays (frees its graphics pipe), see fili-internal-panel
    ~/.local/bin/fili-internal-panel
    # Qt Quick draws through Vulkan only where a hardware Vulkan device really works (Mesa's OpenGL loads Gallium and
    # LLVM, about 60 MB more per window); elsewhere (VMs, old GPUs, no driver) Qt keeps OpenGL, see fili-vulkan-check
    if [[ -z "$QSG_RHI_BACKEND" ]] && ~/.local/bin/fili-vulkan-check 2>~/.local/state/fili-vulkan-check.log; then
        export QSG_RHI_BACKEND=vulkan
    fi
    dbus-run-session niri >~/.local/state/niri.log 2>&1
    # What niri started (pipewire, wa-daemon...) outlives it without systemd: it is stopped here, before any new session
    # (at login, stopping an old pipewire would delete the socket of the new one)
    ~/.local/bin/session-reap
fi
