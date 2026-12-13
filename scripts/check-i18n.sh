#!/bin/bash
# Checks the translation catalogs against the English messages in the code. Exit code 1 on any problem.
#
#   scripts/check-i18n.sh
#
# Scripts (lib/i18n/*.sh): for every shell script that sources lib/i18n.sh, each English message passed to t, log,
# warn, die, say, note or item, and every quoted argument of choose (menu); for every Python script with a t() helper (display-save), each t('...'). Each catalog needs
# an entry with the same number of placeholders (%s). The niri shortcut titles (hotkey-overlay-title of
# dotfiles/config/niri/config.kdl) too: fili-hotkeys and the menu translate them.
# fili-shell (dotfiles/config/quickshell/i18n/*.json): each FiliI18n.tr("...") of the QML files and each tr("...") or
# trf("...") of bar-stats, and fili-automount (apps/*/src, tests excluded). Each catalog needs an entry with the same %1, %2...
# Both kinds also report catalog entries nothing uses any more.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Tracked files only: a local checkout also holds untracked scripts and __pycache__ that the CI never sees, and the check
# has to give the same answer in both (outside a git repository, every file)
if git rev-parse --git-dir >/dev/null 2>&1; then
    mapfile -t files < <(git ls-files)
else
    mapfile -t files < <(find . -type f -not -path './.git/*' -not -path '*/target/*' | sed 's|^\./||')
fi
mapfile -t scripts < <(printf '%s\n' "${files[@]}" | grep -v '\.md$' | xargs -d '\n' grep -lE '(^|[[:space:]])\. "\$FILI_LIB/i18n\.sh"' 2>/dev/null | sort)
[ ${#scripts[@]} -gt 0 ] || { echo "no script sources lib/i18n.sh"; exit 1; }

# English messages: the first single-quoted argument of the message functions
mapfile -t python < <(printf '%s\n' "${files[@]}" | grep '^dotfiles/' | xargs -d '\n' grep -lE '^def t\(fmt' 2>/dev/null | sort)
mapfile -t messages < <({ grep -ohP "(?<![\\w./-])(t|log|warn|die|say|note|item) '\\K[^']*(?=')" "${scripts[@]}"
    grep -hP "(?<![\\w./-])choose [\"']" "${scripts[@]}" | sed 's/.*choose //' | grep -oP "'[^']*'" | sed "s/^'//; s/'\$//"
    grep -ohP 'hotkey-overlay-title="\K[^"]*(?=")' dotfiles/config/niri/config.kdl
    [ ${#python[@]} -eq 0 ] || grep -ohP "(?<![\\w.])t\\('\\K[^']*(?=')" "${python[@]}"; } | sort -u)
scripts+=("${python[@]}")
echo "${#scripts[@]} scripts, ${#messages[@]} messages"

count() { local s="${1//%%/}"; s="${s//[^%]/}"; echo "${#s}"; }

all_messages="$(printf '%s\n' "${messages[@]}")"
rc=0
for catalog in lib/i18n/*.sh; do
    lang="$(basename "$catalog" .sh)"
    unset -f _t_lookup
    # shellcheck source=/dev/null
    . "$catalog"
    for m in "${messages[@]}"; do
        _t_fmt=""
        _t_lookup "$m"
        if [ -z "$_t_fmt" ]; then echo "$lang: missing: $m"; rc=1; continue; fi
        if [ "$(count "$m")" != "$(count "$_t_fmt")" ]; then echo "$lang: placeholders differ: $m"; rc=1; fi
    done
    while IFS= read -r key; do
        grep -qxF -- "$key" <<<"$all_messages" || { echo "$lang: unused entry: $key"; rc=1; }
    done < <(sed -n "s/^    '\\(.*\\)') _t_fmt=.*/\\1/p" "$catalog")
done
# fili-shell: JSON catalogs shared by the QML and bar-stats
python3 - <<'PY' || rc=1
import glob, json, os, re, sys
keys = set()
for f in glob.glob("dotfiles/config/quickshell/**/*.qml", recursive=True) + glob.glob("users/*/dotfiles/config/quickshell/**/*.qml", recursive=True):
    keys |= {json.loads('"' + k + '"') for k in re.findall(r'\bFili(?:I18n)?\.tr\("((?:[^"\\]|\\.)*)"', open(f).read())}
# Labels of the default fallback menu (appmenu/_default.json): translated by the bar from the same catalog
for f in glob.glob("dotfiles/config/filigrane/appmenu/_default.json"):
    keys |= set(re.findall(r'"label":\s*"((?:[^"\\]|\\.)*)"', open(f).read()))
# Texts translated through a variable (FiliSound.qml): the names of the message senders and those of the alert sounds
keys |= set(re.findall(r'(?m)^label\s*=\s*"([^"]*)"', open("dotfiles/config/quickshell/notify-senders.toml").read()))
keys |= {os.path.basename(f)[:-4].replace("-", " ").capitalize() for f in glob.glob("brand/sound/alerts/*.wav")}
for f in glob.glob("apps/bar-stats/src/*.rs") + glob.glob("apps/fili-automount/src/*.rs"):
    src = open(f).read().split("#[cfg(test)]")[0]
    keys |= {json.loads('"' + k + '"') for k in re.findall(r'\btrf?\("((?:[^"\\]|\\.)*)"', src)}
    # Unit symbols looked up as a list: ["B", "KiB", ...].map(unit)
    for units in re.findall(r'\[([^\]]*)\]\.map\(unit\)', src):
        keys |= set(re.findall(r'"([^"]+)"', units))
print(f"fili-shell: {len(keys)} messages")
ph = lambda s: sorted(re.findall(r"%[1-9]", s))
bad = False
for cat in sorted(glob.glob("dotfiles/config/quickshell/i18n/*.json")):
    lang = cat.rsplit("/", 1)[1][:-5]
    c = json.load(open(cat))
    # Bar modules (also those of a personal layer) bring their own catalog: bar/modules/<name>/i18n/<lang>.json
    own = set()
    for m in glob.glob(f"dotfiles/config/quickshell/bar/modules/*/i18n/{lang}.json") + glob.glob(f"users/*/dotfiles/config/quickshell/bar/modules/*/i18n/{lang}.json"):
        own |= set(json.load(open(m)))
    # An entry of a module catalog nothing uses any more, or whose placeholders differ from the English text
    for m in glob.glob(f"dotfiles/config/quickshell/bar/modules/*/i18n/{lang}.json") + glob.glob(f"users/*/dotfiles/config/quickshell/bar/modules/*/i18n/{lang}.json"):
        for k, v in json.load(open(m)).items():
            if k not in keys:
                print(f"{m}: unused entry: {k}"); bad = True
            elif ph(k) != ph(v):
                print(f"{m}: placeholders differ: {k}"); bad = True
    for k in sorted(keys):
        if k not in c and k not in own:
            print(f"{lang}.json: missing: {k}"); bad = True
        elif k in c and ph(k) != ph(c[k]):
            print(f"{lang}.json: placeholders differ: {k}"); bad = True
    for k in sorted(k for k in set(c) - keys if not k.startswith("@")):
        print(f"{lang}.json: unused entry: {k}"); bad = True
sys.exit(1 if bad else 0)
PY
[ "$rc" -eq 0 ] && echo "catalogs OK"
exit "$rc"
