#!/bin/sh
# A replaceable dunst popup with a meter, for volume / mic / brightness changes.
#   osd.sh TAG ICON TITLE TEXT [PERCENT]
tag=$1 icon=$2 title=$3 text=$4 value=$5
set -- -a "$title" -c osd -u low -i "$icon" -t 1500 \
    -h "string:x-dunst-stack-tag:$tag" -h "string:synchronous:$tag"
[ -n "$value" ] && set -- "$@" -h "int:value:$value"
notify-send "$@" "$title" "$text"
