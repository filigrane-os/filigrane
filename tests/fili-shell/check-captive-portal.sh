#!/bin/sh
# captive-portal against a fake curl / notify-send / xdg-open:
# - check notes a portal (login page in $XDG_RUNTIME_DIR/captive-portal) and notifies once with a Sign In button;
# - check clears it once the connection works, and stays quiet offline;
# - open opens the noted page; wait clears the warning as soon as the connection works.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
BIN="$ROOT/dotfiles/home/.local/bin/captive-portal"
mkdir -p "$T/bin" "$T/run"
cat > "$T/bin/curl" <<'F'
#!/bin/sh
cat "$FAKE_NET"
F
cat > "$T/bin/notify-send" <<'F'
#!/bin/sh
echo "notify $*" >> "$FAKE_LOG"
F
cat > "$T/bin/xdg-open" <<'F'
#!/bin/sh
echo "open $*" >> "$FAKE_LOG"
F
# setsid -f: run in the foreground so the test sees the result
cat > "$T/bin/setsid" <<'F'
#!/bin/sh
[ "$1" = -f ] && shift
"$@"
F
chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH" XDG_RUNTIME_DIR="$T/run" FAKE_NET="$T/net" FAKE_LOG="$T/log" CAPTIVE_WAIT_STEP=0 CAPTIVE_WAIT_TRIES=3
S="$T/run/captive-portal"
fail=0
check() { if [ "$2" = ok ]; then echo "ok - captive-portal: $1"; else echo "not ok - captive-portal: $1"; fail=1; fi; }
notes() { cat "$T/log" 2>/dev/null | grep -c '^notify'; }

echo "302 http://portal.example/login" > "$T/net"
"$BIN" check
[ "$(cat "$S" 2>/dev/null)" = "http://portal.example/login" ] && check "check notes the login page" ok || check "check notes the login page" no
grep -q -- '-A open=' "$T/log" && check "check notifies with a Sign In button" ok || check "check notifies with a Sign In button" no
"$BIN" check
[ "$(notes)" = 1 ] && check "second check: no second notification" ok || check "second check: no second notification ($(notes))" no

: > "$T/log"
"$BIN" open
grep -q '^open http://portal.example/login$' "$T/log" && check "open opens the noted page" ok || check "open opens the noted page" no
[ -e "$S" ] && check "still behind the portal: warning kept" ok || check "still behind the portal: warning kept" no

echo "204 " > "$T/net"
"$BIN" wait
[ ! -e "$S" ] && [ ! -e "$S.wait" ] && check "wait clears the warning once signed in" ok || check "wait clears the warning once signed in" no

echo "http://portal.example/login" > "$S"
echo "000 " > "$T/net"
: > "$T/log"
"$BIN" check
[ ! -e "$S" ] && [ "$(notes)" = 0 ] && check "offline: quiet, no stale warning" ok || check "offline: quiet, no stale warning" no
exit $fail
