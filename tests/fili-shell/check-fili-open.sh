#!/bin/sh
# fili-open / open: one `gio open` per target, the current folder by default, a missing file or no application is an error.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
fail() { echo "not ok - fili-open: $1"; exit 1; }
printf '#!/bin/sh\necho "$3" >> "%s/calls"\ncase "$3" in *.none) exit 1 ;; esac\n' "$tmp" > "$tmp/gio"
chmod +x "$tmp/gio"
PATH="$tmp:$PATH"
cd "$tmp" || exit 1
: > "a b.txt"
: > x.none
cp "$ROOT/dotfiles/home/.local/bin/fili-open" "$ROOT/dotfiles/home/.local/bin/open" "$tmp/" && chmod +x "$tmp/fili-open"
ROOT_OPEN="$tmp/open"
"$ROOT_OPEN" || fail "no argument fails"
"$ROOT_OPEN" "a b.txt" https://example.org || fail "two targets fail"
[ "$(cat calls)" = "$(printf '.\na b.txt\nhttps://example.org')" ] || fail "wrong targets: $(cat calls)"
"$ROOT_OPEN" missing 2>/dev/null && fail "a missing file is accepted"
"$ROOT_OPEN" x.none 2>/dev/null && fail "no application is not reported"
echo "ok - fili-open (default application, several targets, errors)"
