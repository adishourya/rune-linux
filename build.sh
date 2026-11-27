#!/usr/bin/env bash
# Builds the rune-linux ISO: pkgbuilds/ → the local [rune] repo → mkarchiso → out/rune-linux-*.iso.
# Run as root (mkarchiso needs it): `sudo ./build.sh`. Packages are built as $SUDO_USER (or
# $BUILD_USER), since makepkg won't run as root. Already-built package versions are reused.
#
#   sudo ./build.sh            build packages that changed, then the ISO
#   sudo ./build.sh packages   only the packages (repo/)
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo="$here/repo"
work="$here/work"
out="$here/out"
user=${BUILD_USER:-${SUDO_USER:-}}
# build order: each one's own [rune] dependencies come first
pkgs=(ttf-martian-mono runeterm ckbcomp calamares rune-desktop rune-plymouth rune-calamares)

[ "$(id -u)" = 0 ] || { echo "run as root: sudo $0" >&2; exit 1; }
[ -n "$user" ] && [ "$user" != root ] || { echo "set BUILD_USER (or run through sudo) to build packages as a normal user" >&2; exit 1; }
[ -d "$here/desktop/config/hypr" ] || { echo "desktop/ is empty: run scripts/sync-desktop.sh first" >&2; exit 1; }

as_user() { runuser -u "$user" -- "$@"; }

# ---- tools, and what the packages need to build ----
our_names=$(for p in "${pkgs[@]}"; do (source "$here/pkgbuilds/$p/PKGBUILD"; echo "$pkgname"; printf '%s\n' "${provides[@]:-}"); done | sort -u)
# makedepends, plus depends of the compiled packages (their libraries are needed to build). The
# arch=any packages' depends are the desktop itself: not installed on the build machine.
needed=$(for p in "${pkgs[@]}"; do (source "$here/pkgbuilds/$p/PKGBUILD"; printf '%s\n' "${makedepends[@]:-}"
          [ "${arch[0]}" = any ] || printf '%s\n' "${depends[@]:-}"); done \
    | sed 's/[<>=].*//' | sort -u | grep -vxF "$our_names" || true)
pacman -Syu --needed --noconfirm archiso base-devel git $needed

# ---- packages → repo/ ----
install -d -o "$user" "$repo"
for p in "${pkgs[@]}"; do
    dir="$here/pkgbuilds/$p"
    chown -R "$user" "$dir"
    # skip a version that's already in repo/ (runeterm-git's version comes from the latest commit)
    if [ "$p" = runeterm ]; then as_user bash -c "cd '$dir' && makepkg -od --noconfirm >/dev/null"; fi
    files=$(as_user bash -c "cd '$dir' && PKGDEST='$repo' makepkg --packagelist")
    if [ -n "$files" ] && ls $files >/dev/null 2>&1; then
        echo "==> $p: up to date"
        continue
    fi
    echo "==> building $p"
    as_user bash -c "cd '$dir' && PKGDEST='$repo' makepkg -fd --noconfirm --cleanbuild"
done
rm -f "$repo"/rune.db* "$repo"/rune.files*
as_user repo-add -q -n -R "$repo/rune.db.tar.gz" "$repo"/*.pkg.tar.zst
[ "${1:-}" = packages ] && exit 0

# ---- the ISO ----
rm -rf "$work" "$here/.profile"
profile="$here/.profile"
cp -a "$here/profile" "$profile"
sed -i "s|@RUNE_REPO@|$repo|" "$profile/pacman.conf"
mkarchiso -v -w "$work" -o "$out" "$profile"
rm -rf "$profile"
chown -R "$user" "$out"

"$here/scripts/size-report.sh" "$(ls -t "$out"/rune-linux-*.iso | head -1)" || true
rm -rf "$work"
