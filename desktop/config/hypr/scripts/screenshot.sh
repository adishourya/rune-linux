#!/bin/sh
# Screenshots like niri's: saved to ~/Pictures/Screenshots and copied to the clipboard.
#   screenshot.sh region | screen | window
dir="$HOME/Pictures/Screenshots"
mkdir -p "$dir"
file="$dir/Screenshot from $(date '+%Y-%m-%d %H-%M-%S').png"

case "${1:-region}" in
    region) geom=$(slurp -d) || exit 0; grim -g "$geom" "$file" ;;
    screen) grim "$file" ;;
    window)
        # The focused window's rectangle, from whichever compositor this is.
        if [ -n "$SWAYSOCK" ]; then
            geom=$(swaymsg -t get_tree | jq -r '.. | select(.focused? == true) | .rect | "\(.x),\(.y) \(.width)x\(.height)"' | head -n 1)
        else
            geom=$(hyprctl activewindow -j | python3 -c 'import json,sys; w=json.load(sys.stdin); print("%d,%d %dx%d" % (*w["at"], *w["size"]))')
        fi
        [ -n "$geom" ] || exit 1
        grim -g "$geom" "$file" ;;
    *) echo "usage: $0 region|screen|window" >&2; exit 2 ;;
esac || exit 1

wl-copy --type image/png < "$file"
notify-send -a Screenshot -i "$file" "Screenshot saved" "$(basename "$file")" 2>/dev/null
