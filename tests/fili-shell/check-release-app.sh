#!/bin/sh
# scripts/release-app.sh --prepare: the version of Cargo.toml and the new section of CHANGELOG.md, in the style of the one
# below (with a "v", with a date). The rest of the script talks to GitHub and is not run here.
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fail() { echo "not ok - release-app: $1"; exit 1; }

fixture() {
    printf '[package]\nname = "x"\nversion = "1.2.0"\n\n[dependencies]\nserde = { version = "1.0.0" }\n' > "$T/Cargo.toml"
    printf '# Changelog\n\n%s\n\n- before\n' "$1" > "$T/CHANGELOG.md"
    printf -- '- a new thing\n' > "$T/notes"
}

fixture '## v1.2.0 (2020-01-01)'
"$ROOT/scripts/release-app.sh" --prepare "$T" 1.3.0 "$T/notes" || fail "prepare failed"
grep -qx 'version = "1.3.0"' "$T/Cargo.toml" || fail "Cargo.toml keeps its version"
grep -q 'serde = { version = "1.0.0" }' "$T/Cargo.toml" || fail "a dependency was rewritten"
[ "$(sed -n 3p "$T/CHANGELOG.md")" = "## v1.3.0 ($(date +%F))" ] || fail "heading: $(sed -n 3p "$T/CHANGELOG.md")"
[ "$(sed -n 5p "$T/CHANGELOG.md")" = "- a new thing" ] || fail "the notes are not under the heading"
grep -qx '## v1.2.0 (2020-01-01)' "$T/CHANGELOG.md" || fail "the old section is gone"

fixture '## 1.2.0'
"$ROOT/scripts/release-app.sh" --prepare "$T" 1.2.1 "$T/notes" || fail "prepare failed"
[ "$(sed -n 3p "$T/CHANGELOG.md")" = "## 1.2.1" ] || fail "plain heading: $(sed -n 3p "$T/CHANGELOG.md")"

: > "$T/notes"
"$ROOT/scripts/release-app.sh" --prepare "$T" 1.4.0 "$T/notes" 2>/dev/null && fail "empty notes are accepted"
echo "ok - release-app: version and changelog section"
