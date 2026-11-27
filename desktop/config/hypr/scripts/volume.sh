#!/bin/sh
# Speaker volume and mute, with a popup.   volume.sh up | down | mute
sink=@DEFAULT_AUDIO_SINK@
case "$1" in
    up)   wpctl set-mute "$sink" 0; wpctl set-volume -l 1 "$sink" 5%+ ;;
    down) wpctl set-volume "$sink" 5%- ;;
    mute) wpctl set-mute "$sink" toggle ;;
    *) echo "usage: $0 up|down|mute" >&2; exit 2 ;;
esac
out=$(wpctl get-volume "$sink")                      # "Volume: 0.62 [MUTED]"
pct=$(echo "$out" | awk '{ printf "%d", $2 * 100 + 0.5 }')
case "$out" in
    *MUTED*) exec "$(dirname "$0")/osd.sh" volume audio-volume-muted Volume "Muted" 0 ;;
esac
if   [ "$pct" -ge 66 ]; then icon=audio-volume-high
elif [ "$pct" -ge 33 ]; then icon=audio-volume-medium
else icon=audio-volume-low; fi
exec "$(dirname "$0")/osd.sh" volume "$icon" Volume "$pct%" "$pct"
