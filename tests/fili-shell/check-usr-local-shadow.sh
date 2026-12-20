#!/bin/sh
# bootstrap.sh warns about programs under /usr/local/bin that hide a packaged one (an old `sudo make install` kept
# Arrivage 0.1.0 running over the 0.2.0 package). Fake folders and a fake xbps-query: nothing of the system is read.
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
fail=0
ok() { echo "ok - $1"; }
ko() { echo "not ok - $1"; fail=1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/local" "$tmp/sys" "$tmp/bin"
touch "$tmp/local/fili-update" "$tmp/local/fili-power-apply" "$tmp/sys/fili-update" "$tmp/sys/fili-other"
# Only fili-update belongs to a package
printf '#!/bin/sh\ncase "$2" in */fili-update) echo "fili-update-0.2.0_1: $2";; esac\n' > "$tmp/bin/xbps-query"
chmod +x "$tmp/bin/xbps-query"
out=$(PATH="$tmp/bin:$PATH" FILI_LOCAL_BIN="$tmp/local" FILI_SYSTEM_BIN="$tmp/sys" bash -c '
    warn() { printf "W: "; printf "$@"; echo; }; note() { printf "N: "; printf "$@"; echo; }
    eval "$(sed -n "/^warn_usr_local_shadows()/,/^}/p" "$1/bootstrap.sh")"; warn_usr_local_shadows' _ "$ROOT" 2>&1)
echo "$out" | grep -q "^W: .*/local/fili-update" && ok "a hand-installed copy hiding a package is reported" || ko "shadowing copy not reported: $out"
echo "$out" | grep -q "fili-power-apply" && ko "a /usr/local tool with no package is reported" || ok "bootstrap's own /usr/local tools are not reported"
rm "$tmp/local/fili-update"
out=$(PATH="$tmp/bin:$PATH" FILI_LOCAL_BIN="$tmp/local" FILI_SYSTEM_BIN="$tmp/sys" bash -c '
    warn() { echo W; }; note() { echo N; }
    eval "$(sed -n "/^warn_usr_local_shadows()/,/^}/p" "$1/bootstrap.sh")"; warn_usr_local_shadows' _ "$ROOT" 2>&1)
[ -z "$out" ] && ok "nothing said when nothing is hidden" || ko "warning without a shadowing copy: $out"
exit $fail
