#!/bin/sh
# Microphone mute, with a popup.   mic.sh mute
src=@DEFAULT_AUDIO_SOURCE@
wpctl set-mute "$src" toggle
case "$(wpctl get-volume "$src")" in
    *MUTED*) exec "$(dirname "$0")/osd.sh" mic microphone-sensitivity-muted Microphone "Muted" ;;
    *)       exec "$(dirname "$0")/osd.sh" mic audio-input-microphone Microphone "On" ;;
esac
