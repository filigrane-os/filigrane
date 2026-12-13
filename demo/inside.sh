#!/bin/bash
# First process of the demo session (started by session.sh in its sandbox): niri nested in a window of the host, and a
# small job runner so that the host can run commands inside.
export PATH="$HOME/.local/bin:$PATH"
here="$HOME/.filigrane/demo"
# A private system bus with an invented Bluetooth adapter, the mail server, a keyring without password
dbus-daemon --session --address="$DBUS_SYSTEM_BUS_ADDRESS" --nofork --nopidfile > "$XDG_RUNTIME_DIR/bus.log" 2>&1 &
( for _ in $(seq 50); do [ -S "$XDG_RUNTIME_DIR/system-bus" ] && break; sleep 0.1; done; exec "$here/services/bluez" ) > "$XDG_RUNTIME_DIR/bluez.log" 2>&1 &
"$here/services/mail-server" > "$XDG_RUNTIME_DIR/mail.log" 2>&1 &
printf "demo\n" | gnome-keyring-daemon --unlock --components=secrets > /dev/null 2>&1
niri -c "$HOME/.config/niri/config.kdl" > "$XDG_RUNTIME_DIR/niri.log" 2>&1 &
niri_pid=$!
for _ in $(seq 100); do
    sock="$(ls "$XDG_RUNTIME_DIR" | grep -m1 '^niri\.wayland-.*\.sock$')" && break
    sleep 0.1
done
export NIRI_SOCKET="$XDG_RUNTIME_DIR/$sock"
d="${sock#niri.}"; export WAYLAND_DISPLAY="${d%%.*}"
(
    exec 4<>"$XDG_RUNTIME_DIR/demo-cmd"
    touch "$XDG_RUNTIME_DIR/demo-ready"
    while read -r job <&4; do
        ( exec 4<&-; eval "$(cat "$job/cmd")" > "$job/out.tmp" 2>&1 < /dev/null; echo $? > "$job/rc"; cat "$job/out.tmp" > "$job/out" ) &
    done
) &
wait "$niri_pid"
