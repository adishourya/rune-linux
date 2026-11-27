#!/bin/sh
# Backlight up/down by 5% through logind (no root, no brightnessctl), like glass did,
# with a popup.
#   brightness.sh up | down
dev=$(ls /sys/class/backlight | head -1)
[ -n "$dev" ] || exit 1
cur=$(cat "/sys/class/backlight/$dev/brightness")
max=$(cat "/sys/class/backlight/$dev/max_brightness")
step=$(( max * 5 / 100 )); [ "$step" -lt 1 ] && step=1
case "$1" in
    up)   new=$(( cur + step )) ;;
    down) new=$(( cur - step )) ;;
    *) echo "usage: $0 up|down" >&2; exit 2 ;;
esac
[ "$new" -gt "$max" ] && new=$max
[ "$new" -lt 1 ] && new=1
busctl call org.freedesktop.login1 /org/freedesktop/login1/session/auto \
    org.freedesktop.login1.Session SetBrightness ssu backlight "$dev" "$new"

# Tell the bar right away (sysfs has no change events for this).
qs -c rune ipc call brightness changed >/dev/null 2>&1 &

pct=$(( new * 100 / max ))
exec "$(dirname "$0")/osd.sh" brightness display-brightness Brightness "$pct%" "$pct"
