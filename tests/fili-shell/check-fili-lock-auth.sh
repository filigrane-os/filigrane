#!/bin/sh
# fili-lock-auth (apps/fili-lock-auth), the other ways to unlock fili-lock than the password:
# - a sign is kept as a hash only, in files readable by the user alone, and taken from FILI_LOCK_SIGN or stdin;
# - the password is required after a restart (other boot id), after 5 failures and 48 hours after it was typed;
# - a right sign resets the failures, password-ok resets everything, a sign is never accepted while switched off.
# Built from the repository (cargo, target in ~/.cache/filigrane-apps); skipped without cargo.
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
fail=0
ok() { echo "ok - fili-lock-auth: $1"; }
ko() { echo "not ok - fili-lock-auth: $1"; fail=1; }

command -v cargo >/dev/null || { echo "ok - fili-lock-auth: skipped (no cargo)"; exit 0; }
target="${CARGO_TARGET_DIR:-$HOME/.cache/filigrane-apps}"
CARGO_TARGET_DIR="$target" cargo build -q --release --locked --manifest-path "$ROOT/apps/fili-lock-auth/Cargo.toml" || { ko "build"; exit 1; }
CARGO_TARGET_DIR="$target" cargo test -q --release --locked --manifest-path "$ROOT/apps/fili-lock-auth/Cargo.toml" >/dev/null 2>&1 && ok "unit tests" || ko "unit tests"
bin="$target/release/fili-lock-auth"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export XDG_CONFIG_HOME="$tmp/config" XDG_STATE_HOME="$tmp/state" FILI_LOCK_BOOT_ID=boot-1 FILI_LOCK_NOW=1000000
unset FILI_LOCK_SIGN
a() { "$bin" "$@"; }
st() { a status | python3 -I -c 'import json,sys; d=json.load(sys.stdin); print(d["sign"]["enabled"], d["sign"]["set"], d["password"] or "-", d["failures"])'; }
check() { FILI_LOCK_SIGN="$1" a sign check >/dev/null; echo $?; }

[ "$(st)" = "False False restart 0" ] && ok "nothing set: password required since the restart" || ko "fresh status: $(st)"
a enable sign 2>/dev/null && ko "sign enabled without a sign" || ok "no sign, cannot be enabled"
echo 12 | a sign set 2>/dev/null && ko "sign of 2 dots accepted" || ok "a sign of 2 dots is refused"
echo 1-1-2-3 | a sign set 2>/dev/null && ko "sign with a repeated dot accepted" || ok "a repeated dot is refused"
echo 1478 | a sign set && [ "$(st)" = "True True restart 0" ] && ok "sign set from stdin and switched on" || ko "sign set: $(st)"
grep -q 1478 "$tmp/state/filigrane/lock/sign" && ko "the sign is stored in clear" || ok "only a hash is stored"
perms="$(stat -c %a "$tmp/state/filigrane/lock") $(stat -c %a "$tmp/state/filigrane/lock/sign")"
[ "$perms" = "700 600" ] && ok "state readable by the user alone" || ko "permissions $perms"
[ "$(check 1478)" = 3 ] && ok "after a restart the sign is refused (password required)" || ko "sign accepted before the first password"
a password-ok
[ "$(check 1478)" = 0 ] && ok "right sign through FILI_LOCK_SIGN" || ko "right sign refused"
[ "$(check 1234)" = 1 ] && [ "$(st)" = "True True - 1" ] && ok "wrong sign counts one failure" || ko "wrong sign: $(st)"
[ "$(check 1478)" = 0 ] && [ "$(st)" = "True True - 0" ] && ok "a right sign resets the failures" || ko "reset: $(st)"
for i in 1 2 3 4; do check 9876 >/dev/null; done
[ "$(check 9876)" = 3 ] && [ "$(check 1478)" = 3 ] && ok "after 5 failures only the password works" || ko "5 failures: $(st)"
a password-ok
[ "$(st)" = "True True - 0" ] && ok "the password resets the failures" || ko "password-ok: $(st)"
a failed; a fingerprint-ok
[ "$(st)" = "True True - 0" ] && ok "a fingerprint resets the failures" || ko "fingerprint-ok: $(st)"
[ "$(FILI_LOCK_NOW=$((1000000 + 48 * 3600 + 1)) check 1478)" = 3 ] && ok "48 hours after the password, the sign is refused" || ko "sign accepted after 48 h"
[ "$(FILI_LOCK_BOOT_ID=boot-2 check 1478)" = 3 ] && ok "after a restart, the sign is refused" || ko "sign accepted after a restart"
a disable sign
[ "$(check 1478)" = 3 ] && ok "switched off, the sign is refused" || ko "sign accepted while off"
a enable fingerprint && grep -q '^fingerprint = true' "$tmp/config/filigrane/lock.toml" && ok "fingerprint switched on in lock.toml" || ko "enable fingerprint"
a sign clear && [ ! -e "$tmp/state/filigrane/lock/sign" ] && [ "$(st)" = "False False - 0" ] && ok "sign cleared" || ko "sign clear: $(st)"
exit $fail
