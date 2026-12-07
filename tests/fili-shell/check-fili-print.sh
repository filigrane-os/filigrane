#!/bin/sh
# fili-print (docs/api.md, "Printing"): hands the file to Épreuve's Print panel, removing it afterwards only when it was
# written in the print folder; without Épreuve, lp for a PDF and a refusal for HTML; without CUPS, a notification.
# Fake fili-preview, lp, notify-send and setsid.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/run/filigrane/print" "$T/docs"
for p in fili-preview lp notify-send; do
    printf '#!/bin/sh\necho "%s $*" >> "$FAKE_LOG"\n' "$p" > "$T/bin/$p"
done
printf '#!/bin/sh\n[ "$1" = -f ] && shift\nexec "$@"\n' > "$T/bin/setsid"
chmod +x "$T/bin/"*
export FAKE_LOG="$T/log" HOME="$T" XDG_RUNTIME_DIR="$T/run" FILI_LANG=en
S="$ROOT/dotfiles/home/.local/bin/fili-print"
SP="$T/run/filigrane/print"
fail=0
check() { if [ "$2" = ok ]; then echo "ok - $1"; else echo "not ok - $1"; fail=1; fi; }
# Only these tools on the PATH (plus the basics), so that the real fili-preview or lp of the machine never run
mkdir "$T/sys"; for c in sh dirname readlink basename tr rm cat printf; do ln -s "$(command -v $c)" "$T/sys/$c"; done

touch "$SP/note.html" "$T/docs/a.pdf"
PATH="$T/bin:$T/sys" "$S" --title "My note" --app fili-notes "$SP/note.html"; rc=$?
[ $rc = 0 ] && grep -qxF "fili-preview print --title My note --app fili-notes --remove $SP/note.html" "$T/log" &&
    check "fili-print: a file of the print folder goes to the panel, removed afterwards" ok || check "fili-print: a file of the print folder goes to the panel, removed afterwards" no
: > "$T/log"
PATH="$T/bin:$T/sys" "$S" "$T/docs/a.pdf"
grep -qxF "fili-preview print --title a.pdf $T/docs/a.pdf" "$T/log" &&
    check "fili-print: a document of the user is never removed, its name is the title" ok || check "fili-print: a document of the user is never removed, its name is the title" no
: > "$T/log"
PATH="$T/bin:$T/sys" "$S" --keep "$SP/note.html"
grep -qxF "fili-preview print --title note.html $SP/note.html" "$T/log" && check "fili-print: --keep keeps the file" ok || check "fili-print: --keep keeps the file" no

# Several files make one job
: > "$T/log"; touch "$SP/n2.html" "$T/docs/b.pdf"
PATH="$T/bin:$T/sys" "$S" --app fili-file "$T/docs/a.pdf" "$T/docs/b.pdf"
grep -qxF "fili-preview print --title a.pdf +1 --app fili-file $T/docs/a.pdf $T/docs/b.pdf" "$T/log" &&
    check "fili-print: several files are one job, titled by the first" ok || check "fili-print: several files are one job, titled by the first" no
: > "$T/log"
PATH="$T/bin:$T/sys" "$S" "$SP/note.html" "$SP/n2.html"
grep -qxF "fili-preview print --title note.html +1 --remove $SP/note.html $SP/n2.html" "$T/log" &&
    check "fili-print: files of the print folder are all removed afterwards" ok || check "fili-print: files of the print folder are all removed afterwards" no
: > "$T/log"
PATH="$T/bin:$T/sys" "$S" "$SP/note.html" "$T/docs/a.pdf"
grep -q -- '--remove' "$T/log" && check "fili-print: one file of the user keeps the whole job" no || check "fili-print: one file of the user keeps the whole job" ok

# Without Épreuve
rm "$T/bin/fili-preview"; : > "$T/log"; touch "$SP/p.pdf"
PATH="$T/bin:$T/sys" "$S" --title Bill "$SP/p.pdf"; rc=$?
[ $rc = 0 ] && grep -qxF "lp -t Bill -- $SP/p.pdf" "$T/log" && grep -q "notify-send.*default printer" "$T/log" && [ ! -e "$SP/p.pdf" ] &&
    check "fili-print: without Épreuve a PDF goes to the default printer" ok || check "fili-print: without Épreuve a PDF goes to the default printer" no
: > "$T/log"
PATH="$T/bin:$T/sys" "$S" "$SP/note.html"; rc=$?
[ $rc = 1 ] && ! grep -q '^lp ' "$T/log" && grep -q "notify-send.*needs Épreuve" "$T/log" && [ -e "$SP/note.html" ] &&
    check "fili-print: without Épreuve HTML is refused" ok || check "fili-print: without Épreuve HTML is refused" no
# Without CUPS
rm "$T/bin/lp"; : > "$T/log"
PATH="$T/bin:$T/sys" "$S" "$T/docs/a.pdf"; rc=$?
[ $rc = 1 ] && grep -q "notify-send.*needs CUPS" "$T/log" && check "fili-print: without CUPS a notification says so" ok || check "fili-print: without CUPS a notification says so" no
# Usage
PATH="$T/bin:$T/sys" "$S" 2>/dev/null; [ $? = 2 ] && check "fili-print: usage error without a file" ok || check "fili-print: usage error without a file" no
PATH="$T/bin:$T/sys" "$S" "$T/missing.pdf" 2>/dev/null; [ $? = 1 ] && check "fili-print: a missing file fails" ok || check "fili-print: a missing file fails" no
exit $fail
