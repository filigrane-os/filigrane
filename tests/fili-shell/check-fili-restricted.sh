#!/bin/sh
# fili-restricted against fake curl/xbps-query/xbps-src/sudo: outdated detection, cache, layer list, update path.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
BIN="$ROOT/dotfiles/home/.local/bin/fili-restricted"
mkdir -p "$T/bin" "$T/root/packages" "$T/root/users/me/packages" "$T/vp/hostdir/binpkgs/master/nonfree/x86_64-repodata"
echo 'pkg-a  # comment' > "$T/root/packages/restricted.txt"
printf 'pkg-b\npkg-c\n' > "$T/root/users/me/packages/restricted.txt"
echo me > "$T/root/.user-layer"
cat > "$T/bin/curl" <<'F'
#!/bin/sh
echo "curl $*" >> "$FAKE_LOG"
[ "$FAKE_NET" = off ] && exit 7
case "$*" in
  */pkg-a/template) printf 'pkgname=pkg-a\nversion=2.0\nrevision=1\n' ;;
  */pkg-b/template) printf 'version=1.0\nrevision=1\n' ;;
  */pkg-c/template) printf 'version=${_v}\nrevision=1\n' ;;
esac
F
cat > "$T/bin/xbps-query" <<'F'
#!/bin/sh
case "$3" in pkg-a) echo pkg-a-1.0_1 ;; pkg-b) echo pkg-b-1.0_1 ;; pkg-c) echo pkg-c-0.1_1 ;; *) exit 2 ;; esac
F
cat > "$T/bin/xbps-uhelper" <<'F'
#!/bin/sh
[ "$2" = "$3" ] && exit 0
[ "$(printf '%s\n%s\n' "$2" "$3" | sort -V | head -1)" = "$2" ] && exit 255 || exit 1
F
cat > "$T/bin/sudo" <<'F'
#!/bin/sh
echo "sudo $*" >> "$FAKE_LOG"
F
cat > "$T/bin/git" <<'F'
#!/bin/sh
echo "git $*" >> "$FAKE_LOG"
F
cat > "$T/vp/xbps-src" <<'F'
#!/bin/sh
echo "xbps-src $*" >> "$FAKE_LOG"
F
chmod +x "$T/bin/"* "$T/vp/xbps-src"
export PATH="$T/bin:$PATH" FILI_ROOT="$T/root" VOID_PACKAGES="$T/vp" XDG_CACHE_HOME="$T/cache" FAKE_LOG="$T/log" FILI_LANG=en
fail=0
check() { if [ "$2" = ok ]; then echo "ok - $1"; else echo "not ok - $1"; fail=1; fi; }

out="$("$BIN" check)"
[ "$out" = "pkg-a 1.0_1 -> 2.0_1" ] && check "fili-restricted: lists the outdated package only (layer read, non-literal version skipped)" ok \
    || check "fili-restricted: lists the outdated package only (got: $out)" no
: > "$T/log"
out="$(FAKE_NET=off "$BIN" check)"
[ "$out" = "pkg-a 1.0_1 -> 2.0_1" ] && ! grep -q "pkg-a/template" "$T/log" && check "fili-restricted: cached answer, no request" ok || check "fili-restricted: cached answer, no request" no
out="$(FAKE_NET=off "$BIN" check --refresh)"
[ "$out" = "pkg-a 1.0_1 -> 2.0_1" ] && check "fili-restricted: offline keeps the cached version" ok || check "fili-restricted: offline keeps the cached version" no
: > "$T/log"
"$BIN" update >/dev/null
grep -q '^git fetch' "$T/log" && grep -q '^xbps-src pkg pkg-a$' "$T/log" && ! grep -q 'xbps-src pkg pkg-b' "$T/log" \
    && grep -q "^sudo xbps-install -yu --repository=$T/vp/hostdir/binpkgs/master/nonfree pkg-a$" "$T/log" \
    && check "fili-restricted: update rebuilds and installs the outdated package" ok || check "fili-restricted: update rebuilds and installs" no
: > "$T/log"
FILI_RESTRICTED_INSTALL="sudo /helper local" "$BIN" update >/dev/null
grep -q "^sudo /helper local --repository=$T/vp/hostdir/binpkgs/master/nonfree pkg-a$" "$T/log" \
    && check "fili-restricted: the install command can be replaced" ok || check "fili-restricted: the install command can be replaced" no
"$BIN" bogus 2>/dev/null; [ $? = 2 ] && check "fili-restricted: unknown command refused" ok || check "fili-restricted: unknown command refused" no
exit $fail
