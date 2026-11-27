#!/bin/sh
# The launcher's clipboard tab (Launcher.qml).
#   clip.sh list DIR     cliphist's history ("id<TAB>preview" per line), after decoding its images
#                        into DIR/<id> for thumbnails (and dropping those no longer in the history)
#   clip.sh copy ID      puts entry ID back on the clipboard (wl-copy works out an image's type)
#   clip.sh show ID      prints entry ID (a text one), its first 20 KB, for the preview
#   clip.sh delete ID    removes entry ID from the history
case "$1" in
    list)
        dir=$2
        mkdir -p "$dir"
        list=$(cliphist list)
        printf '%s\n' "$list" | grep -E '^[0-9]+	\[\[ binary data .* (png|jpeg|jpg|bmp|webp|gif) ' | cut -f1 |
            while read -r id; do
                [ -s "$dir/$id" ] || printf '%s\t\n' "$id" | cliphist decode > "$dir/$id"
            done
        for f in "$dir"/*; do
            [ -e "$f" ] || continue
            printf '%s\n' "$list" | grep -q "^${f##*/}	" || rm -f "$f"
        done
        printf '%s\n' "$list" ;;
    copy)   printf '%s\t\n' "$2" | cliphist decode | wl-copy ;;
    show)   printf '%s\t\n' "$2" | cliphist decode | head -c 20000 ;;
    delete) printf '%s\t\n' "$2" | cliphist delete ;;
    *) echo "usage: $0 list DIR | copy ID | show ID | delete ID" >&2; exit 2 ;;
esac
