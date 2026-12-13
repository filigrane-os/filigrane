#!/bin/bash
# Accounts and libraries of the demo, made once by the real programs (session.sh start runs it inside, the first time).
done="$HOME/.local/share/demo/ready"; [ -e "$done" ] && exit 0
for _ in $(seq 50); do (exec 3<>/dev/tcp/127.0.0.1/1143) 2> /dev/null && break; sleep 0.2; done
echo -n demo | fili-mail accounts add-imap --email camille@northlight.example --bridge --password-stdin --label Northlight
pgrep -x fili-im > /dev/null || { fili-im daemon > /dev/null 2>&1 & }
for _ in $(seq 50); do fili-im status > /dev/null 2>&1 && break; sleep 0.2; done
for p in whatsapp gmessages; do fili-im add "$p"; done

# Rolodex: the vCards, then the people and pictures of the other applications
for _ in $(seq 50); do [ "$(fili-mail list 2> /dev/null | wc -l)" -ge 10 ] && break; sleep 0.2; done
for f in "$HOME"/.local/share/demo/contacts/*.vcf; do fili-contact import "$f" > /dev/null; done
fili-contact refresh > /dev/null

# Baladeur: read ~/Music once with the window open, give the records their covers, start quiet next time
fili-music > /dev/null 2>&1 & player=$!
for _ in $(seq 50); do fili-music ctl action scan "$HOME/Music" > /dev/null 2>&1 && break; sleep 0.2; done
for _ in $(seq 100); do [ "$(sqlite3 "$HOME/.config/tornade/library.db" 'select count(*) from albums' 2> /dev/null)" = 9 ] && break; sleep 0.2; done
sleep 1; kill "$player"; sqlite3 "$HOME/.config/tornade/library.db" < "$HOME/.local/share/demo/covers.sql"
printf 'welcomed=1\nscan_dir=%s\nview=albums\n' "$HOME/Music" > "$HOME/.local/state/filigrane/fili-music-ui"
touch "$done"
