#!/bin/sh
# Copies the desktop's configs into desktop/, which the rune-desktop package installs as every new
# user's defaults (/etc/skel). The source is the hyprland-rune dotfiles (Hyprland only, no sway) and
# the Firefox styles from a profile; files the bar writes at runtime (the session colour) are left out.
#   scripts/sync-desktop.sh [DOTFILES] [FIREFOX_PROFILE]
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
src=${1:-$HOME/code/hyprland-rune}
ff=${2:-}
out="$here/desktop"

if [ -z "$ff" ]; then
    # the default Firefox profile: [Install…] Default= in profiles.ini
    for d in "$HOME/.config/mozilla/firefox" "$HOME/.mozilla/firefox"; do
        [ -f "$d/profiles.ini" ] || continue
        p=$(sed -n '/^\[Install/,/^\[/s/^Default=//p' "$d/profiles.ini" | head -1)
        [ -n "$p" ] && ff="$d/$p" && break
    done
fi

rm -rf "$out"
mkdir -p "$out/config" "$out/system" "$out/firefox"
cp -r "$src/hypr" "$src/dunst" "$out/config/"
mkdir -p "$out/config/quickshell"
cp -r "$src/quickshell/rune" "$out/config/quickshell/"
cp -r "$src/system/." "$out/system/"

# written at runtime by the bar; dms/ is an unused leftover
rm -rf "$out/config/hypr/accent.lua" "$out/config/dunst/dunstrc.d/50-rune-accent.conf" "$out/config/hypr/dms"
find "$out" -name '__pycache__' -type d -prune -exec rm -rf {} +

# no place names in a public repo
sed -i 's/ (UMnet has many)//' "$out/system/NetworkManager/conf.d/wifi-backend.conf"

if [ -n "$ff" ] && [ -d "$ff/chrome" ]; then
    cp "$ff/chrome/userChrome.css" "$ff/chrome/userContent.css" "$out/firefox/"
else
    echo "warning: no Firefox profile with chrome/ styles found; desktop/firefox left empty" >&2
fi

echo "desktop/ synced from $src${ff:+ and $ff}"
(cd "$out" && find . -type f | wc -l | xargs echo "files:")
