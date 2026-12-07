#!/bin/sh
# fili-share towards the applications (docs/api.md, "Share"): destinations come from declaration files only, listed with
# --apps; peers, accepted extensions, the user's own files, and the files handed over. Fake programs and declarations.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
D="$T/data/filigrane/shell/share"; U="$T/config/filigrane/share"
mkdir -p "$T/bin" "$D" "$U"
for p in chat post paint notify-send; do
    printf '#!/bin/sh\necho "%s $*" >> "$FAKE_LOG"\n' "$p" > "$T/bin/$p"
done
cat >> "$T/bin/chat" <<'F'
if [ "$1" = chats ]; then echo '[{"id":21,"title":"Anna","archived":false},{"id":9,"title":"Old","archived":true},{"id":"-x","name":"Dash"}]'; fi
F
chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH" FAKE_LOG="$T/log" HOME="$T" XDG_RUNTIME_DIR="$T" XDG_DATA_HOME="$T/data" XDG_DATA_DIRS="$T/none" XDG_CONFIG_HOME="$T/config" FILI_LANG=fr
printf 'name = "Chat"\nsend = "chat open %%peer --file %%f"\npeers = "chat chats"\nhint = "Pick one."\nhint_fr = "Choisir."\n' > "$D/chat.toml"
printf 'name = "Post"\nsend = "post --attach %%f"\n' > "$D/post.toml"
printf 'name = "Gone"\nsend = "not-installed %%F"\n' > "$D/gone.toml"
printf 'name = "Broken"\nsend = "post"\n' > "$D/broken.toml"
printf 'name = "Paint"\nsend = "paint %%F"\naccepts = ["png"]\n' > "$U/paint.toml"
S="$ROOT/dotfiles/home/.local/bin/fili-share"
fail=0
check() { if eval "$2"; then echo "ok - fili-share: $1"; else echo "not ok - fili-share: $1"; fail=1; fi; }
touch "$T/a doc.pdf" "$T/b.png"
apps() { "$S" protocols --apps 2>/dev/null | jq -c "$1"; }

check "protocols unchanged without --apps" '[ "$("$S" protocols | jq -c "[.[].id]")" = "[\"airdrop\",\"bluetooth\",\"localsend\"]" ]'
check "--apps adds the installed, valid declarations only" '[ "$(apps "[.[] | select(.draft) | .id]")" = "[\"chat\",\"paint\",\"post\"]" ]'
check "no peers command means direct" '[ "$(apps "[.[] | select(.direct) | .id]")" = "[\"paint\",\"post\"]" ]'
check "translated hint and accepted extensions" '[ "$(apps "[(.[] | select(.id == \"chat\") | .hint), (.[] | select(.id == \"paint\") | .accepts)]")" = "[\"Choisir.\",[\"png\"]]" ]'
check "peers from the declared command, archived left out" '[ "$("$S" peers chat | jq -c "[.[] | .name]")" = "[\"Anna\",\"Dash\"]" ]'
: > "$T/log"; "$S" send-files post - Post "$T/a doc.pdf" "$T/b.png" "$T"
check "%f repeats the option for each file" 'grep -qxF "post --attach $T/a doc.pdf --attach $T/b.png" "$T/log"'
: > "$T/log"; "$S" send-files chat 21 Anna "$T/a doc.pdf" "$T/b.png"
check "peer and files handed over, nothing notified as sent" 'grep -qxF "chat open 21 --file $T/a doc.pdf --file $T/b.png" "$T/log" && ! grep -q "^notify-send" "$T/log"'
: > "$T/log"; "$S" send-files chat -x Dash "$T/b.png"
check "a peer id is never read as an option" '! grep -q "^chat open" "$T/log" && grep -q "^notify-send" "$T/log"'
: > "$T/log"; "$S" send-files paint - Paint "$T/a doc.pdf"
check "an extension that is not accepted is refused" '! grep -q "^paint" "$T/log"'
: > "$T/log"; "$S" send-files paint - Paint "$T/b.png"
check "%F gives the files, from the user's own declaration" 'grep -qxF "paint $T/b.png" "$T/log"'
printf 'name = "Mine"\nsend = "post %%F"\n' > "$U/post.toml"
check "the user's file wins over a shipped one" '[ "$(apps "[.[] | select(.id == \"post\") | .label]")" = "[\"Mine\"]" ]'
exit $fail
