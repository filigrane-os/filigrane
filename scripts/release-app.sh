#!/usr/bin/env bash
# Release an application that was tried and accepted, from its branch to the package, without anything else to do by hand.
#
#   scripts/release-app.sh [--patch|--major] [--notes FILE] [--no-pin] APP [DIR]
#
# APP: fili-file, fili-mail... DIR: the working copy whose HEAD is released (default $FILI_PROJECTS/APP, committed).
# The next minor version (--patch, --major) takes FILE as its CHANGELOG.md section, else the subjects of the commits since
# the last tag. Then: pull request, merged when its CI is green; the CI of main tags and releases; the pin of this
# repository moves on `develop`, which publishes the package. Stops at the first thing that fails, with nothing forced.
#
#   scripts/release-app.sh --prepare DIR VERSION NOTES    only writes VERSION and its section in DIR (used by the test)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ORG="${FILI_ORG:-filigrane-os}"
die() { echo "release-app: $*" >&2; exit 1; }
version_of() { sed -n 's/^version = "\([0-9][^"]*\)"/\1/p' "$1/Cargo.toml" | head -1; }

# VERSION in Cargo.toml and its section on top of CHANGELOG.md, in the style of the section below
prepare() {
    local dir="$1" new="$2" notes="$3"
    python3 -I - "$dir" "$new" "$notes" <<'PY'
import datetime, pathlib, re, sys
root, new, notes = pathlib.Path(sys.argv[1]), sys.argv[2], pathlib.Path(sys.argv[3]).read_text().strip()
if not notes:
    sys.exit("release-app: empty notes")
toml = root / "Cargo.toml"
text, n = re.subn(r'(?m)^version = "[0-9][^"]*"', f'version = "{new}"', toml.read_text(), count=1)
if not n:
    sys.exit("release-app: no version in Cargo.toml")
toml.write_text(text)
log = root / "CHANGELOG.md"
text = log.read_text()
first = re.search(r"(?m)^## (v?)([0-9]+\.[0-9]+\.[0-9]+)(.*)$", text)
if first:
    v, rest = first.group(1), first.group(3)
    # The same decoration as the section below, with today's date when it has one
    heading = f"## {v}{new}" + re.sub(r"\d{4}-\d{2}-\d{2}", datetime.date.today().isoformat(), rest)
    at = first.start()
else:
    heading, at = f"## {new}", len(text)
log.write_text(text[:at] + f"{heading}\n\n{notes}\n\n" + text[at:])
PY
}

if [ "${1:-}" = --prepare ]; then
    prepare "$2" "$3" "$4"
    exit 0
fi

part='minor' notes="" pin=1
while [ $# -gt 0 ]; do
    case "$1" in
        --patch) part='patch' ;;
        --major) part='major' ;;
        --notes) notes="$(readlink -f "$2")"; shift ;;
        --no-pin) pin=0 ;;
        -*) die "unknown option $1" ;;
        *) break ;;
    esac
    shift
done
app="${1:?usage: release-app.sh [--patch|--major] [--notes FILE] [--no-pin] APP [DIR]}"
dir="$(cd "${2:-${FILI_PROJECTS:-$HOME/Projects}/$app}" && pwd)"
[ -z "$(git -C "$dir" status --porcelain --untracked-files=no)" ] || die "$dir has uncommitted changes"

work="$(mktemp -d)"
# Without a pin there is no second worktree: a removal that finds nothing must not become the exit status
trap 'git -C "$dir" worktree remove --force "$work/app" 2>/dev/null || true; git -C "$ROOT" worktree remove --force "$work/pin" 2>/dev/null || true; rm -rf "$work"' EXIT
git -C "$dir" fetch -q --tags origin
git -C "$dir" worktree add -q --detach "$work/app" HEAD
cd "$work/app"
git merge -q --no-edit origin/main || die "origin/main does not merge into this branch: resolve it there first"

old="$(version_of .)"
if git rev-parse -q --verify "refs/tags/v$old" >/dev/null; then
    IFS=. read -r major minor patch <<<"$old"
    case $part in
        major) new="$((major + 1)).0.0" ;;
        minor) new="$major.$((minor + 1)).0" ;;
        patch) new="$major.$minor.$((patch + 1))" ;;
    esac
    git diff --quiet "v$old" HEAD && die "nothing since v$old"
else
    new="$old"
fi
if [ -z "$notes" ]; then
    notes="$work/notes.md"
    last="$(git describe --tags --abbrev=0 2>/dev/null || true)"
    git log --no-merges --reverse --format='- %s' ${last:+"$last..HEAD"} | grep -vE '^- (CI:|i18n:|Merge|Pin |Version )' >"$notes" || true
fi
if [ "$new" != "$old" ] || ! grep -qE "^## v?${new//./\\.}( |$)" CHANGELOG.md; then
    prepare . "$new" "$notes"
    cargo update --workspace --offline -q 2>/dev/null || cargo update --workspace -q
    git commit -qam "Version $new"
fi

# Public repositories: nothing that looks like a key or a token leaves
if git diff origin/main HEAD | grep -E '^\+' | grep -qE 'BEGIN [A-Z ]*PRIVATE KEY|ghp_[A-Za-z0-9]{30}|github_pat_[A-Za-z0-9_]{30}|AKIA[0-9A-Z]{16}|sk-[A-Za-z0-9_-]{30}'; then
    die "the diff holds what looks like a key or a token"
fi

branch="release/v$new"
git push -q origin "HEAD:refs/heads/$branch"
gh pr create -R "$ORG/$app" --base main --head "$branch" --title "Version $new" --body "See CHANGELOG.md." >/dev/null
echo "$app $new: pull request open, waiting for the CI"
sleep 30
gh pr checks "$branch" -R "$ORG/$app" --watch --fail-fast --interval 60 >/dev/null || die "the CI of $branch failed: gh pr checks $branch -R $ORG/$app"
gh pr merge "$branch" -R "$ORG/$app" --merge --delete-branch >/dev/null

echo "$app $new: merged, waiting for the release"
for _ in $(seq 90); do
    gh release view "v$new" -R "$ORG/$app" >/dev/null 2>&1 && break
    sleep 60
done
gh release view "v$new" -R "$ORG/$app" >/dev/null 2>&1 || die "no release v$new: see the CI of main"

if [ "$pin" = 1 ] && [ -f "$ROOT/apps/$app/upstream" ]; then
    git -C "$ROOT" fetch -q origin develop
    git -C "$ROOT" worktree add -q --detach "$work/pin" origin/develop
    cd "$work/pin"
    scripts/bump-app-pins.sh --apply "$app" >/dev/null
    if ! git diff --quiet; then
        git commit -qam "Pin $app to v$new"
        git push -q origin HEAD:develop
        echo "$app $new: pinned, waiting for the package"
        sleep 30
        run="$(gh run list -R "$ORG/filigrane" -w repo.yml -b develop -L 1 --json databaseId -q '.[0].databaseId')"
        gh run watch "$run" -R "$ORG/filigrane" --exit-status --interval 60 >/dev/null || die "the package was not published (run $run)"
    fi
    command -v notify-send >/dev/null && notify-send -a Filigrane "$app $new" "The update is in the repository." || true
fi
echo "$app $new: released. To note in its README: version, RAM and CPU."
