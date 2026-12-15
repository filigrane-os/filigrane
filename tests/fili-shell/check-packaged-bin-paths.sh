#!/bin/sh
# The pinned applications (apps/<name>/upstream) install as packages into /usr/bin: the distribution calls them by name
# (a fallback after `command -v <app>` is fine)
# (PATH, or FiliTheme.tool in QML), never through ~/.local/bin, where only a development build of one machine lives
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
fail=0
for d in "$ROOT"/apps/*/upstream; do
    app=$(basename "$(dirname "$d")")
    # A command of the distribution named like the package (fili-firewall, the firewall script) lives in ~/.local/bin
    [ -e "$ROOT/dotfiles/home/.local/bin/$app" ] && continue
    hits=$(rg -n -e "\.local/bin/$app\b" -e "bin \+ \"/$app[ \"]" "$ROOT/dotfiles" "$ROOT/agents/lia" 2>/dev/null | grep -v "command -v $app")
    if [ -n "$hits" ]; then
        echo "not ok - packaged $app called through ~/.local/bin:"; echo "$hits" | sed 's/^/    /'; fail=1
    fi
done
[ $fail = 0 ] && echo "ok - packaged applications are called by name, not through ~/.local/bin"
exit $fail
