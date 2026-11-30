#!/bin/sh
# fili-share towards the applications (Share sheet): Facteur and Conversations listed with --apps only, the conversations as
# peers, a mail opened with the files attached, a file sent to a conversation. Fake fili-mail, fili-im and notify-send.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir "$T/bin"
for p in fili-mail fili-im notify-send; do
    printf '#!/bin/sh\necho "%s $*" >> "$FAKE_LOG"\n' "$p" > "$T/bin/$p"
done
cat >> "$T/bin/fili-im" <<'F'
case "$1" in
chats) echo '[{"id":21,"title":"Anna","archived":false},{"id":9,"title":"Old","archived":true}]' ;;
esac
F
chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH" FAKE_LOG="$T/log" HOME="$T" XDG_RUNTIME_DIR="$T"
S="$ROOT/dotfiles/home/.local/bin/fili-share"
fail=0
check() { if [ "$2" = ok ]; then echo "ok - $1"; else echo "not ok - $1"; fail=1; fi; }
touch "$T/a doc.pdf" "$T/b.png"

[ "$("$S" protocols | jq -c '[.[].id]')" = '["airdrop","bluetooth","localsend"]' ] && check "fili-share: protocols unchanged without --apps" ok || check "fili-share: protocols unchanged without --apps" no
[ "$("$S" protocols --apps | jq -c '[.[] | select(.available and (.id == "mail" or .id == "im")) | .id]')" = '["mail","im"]' ] &&
    [ "$("$S" protocols --apps | jq -c '[.[] | select(.direct) | .id]')" = '["mail"]' ] &&
    check "fili-share: --apps adds Facteur (direct) and Conversations" ok || check "fili-share: --apps adds Facteur (direct) and Conversations" no
[ "$("$S" peers im)" = '[{"id":"21","name":"Anna"}]' ] && check "fili-share: conversations as peers, archived left out" ok || check "fili-share: conversations as peers, archived left out" no
"$S" send-files mail - Facteur "$T/a doc.pdf" "$T/b.png" "$T"
grep -qxF "fili-mail --attach $T/a doc.pdf --attach $T/b.png" "$T/log" && check "fili-share: mail opens Facteur with the files attached" ok || check "fili-share: mail opens Facteur with the files attached" no
: > "$T/log"
"$S" send-files im 21 Anna "$T/a doc.pdf"
grep -qxF "fili-im send 21 --file $T/a doc.pdf" "$T/log" && grep -q "notify-send.*Anna" "$T/log" && check "fili-share: im sends the file to the conversation" ok || check "fili-share: im sends the file to the conversation" no
exit $fail
