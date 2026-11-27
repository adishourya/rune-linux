#!/bin/sh
# The launcher's and the file manager's preview (Launcher.qml, Files.qml): what PATH is, and
# what to show of it.
#   preview.sh PATH CACHEDIR KEY
# Prints the mime type, the size (bytes, empty for a folder), the modified time (epoch), a
# thumbnail (a PDF's first page or a frame of a video, rendered once into CACHEDIR/KEY.png; else
# empty), the permissions (ls -l style), a line "---", then the body: for a folder, its item
# count and then its listing (ls -Ap, folders first); for a text file, its first lines.
path=$1 cache=$2 key=$3

mime=$(file -b --mime-type -- "$path" 2>/dev/null)
if [ -d "$path" ]; then size=""; else size=$(stat -c %s -- "$path" 2>/dev/null); fi
modified=$(stat -c %Y -- "$path" 2>/dev/null)

thumb=""
if [ "$mime" = application/pdf ]; then
    mkdir -p "$cache"
    thumb="$cache/$key.png"
    [ "$thumb" -nt "$path" ] ||
        pdftoppm -png -f 1 -l 1 -scale-to 720 -singlefile -- "$path" "$cache/$key" 2>/dev/null ||
        thumb=""
elif [ "${mime#video/}" != "$mime" ]; then
    mkdir -p "$cache"
    thumb="$cache/$key.png"
    # A frame a few seconds in (the first is often black), else the first.
    [ "$thumb" -nt "$path" ] || {
        ffmpeg -v error -y -ss 3 -i "$path" -frames:v 1 -vf scale=720:-2 "$thumb" </dev/null 2>/dev/null &&
            [ -s "$thumb" ] ||
        ffmpeg -v error -y -i "$path" -frames:v 1 -vf scale=720:-2 "$thumb" </dev/null 2>/dev/null
    } || thumb=""
fi
perms=$(stat -c %A -- "$path" 2>/dev/null)

printf '%s\n%s\n%s\n%s\n%s\n---\n' "$mime" "$size" "$modified" "$thumb" "$perms"

if [ -d "$path" ]; then
    ls -A -- "$path" 2>/dev/null | wc -l
    ls -Ap --group-directories-first -- "$path" 2>/dev/null | head -n 200
else
    case "$mime" in
        text/* | application/json | application/xml | application/javascript | application/x-shellscript | \
        application/toml | application/x-yaml | inode/x-empty)
            head -n 60 -- "$path" | cut -c 1-200 ;;
    esac
fi
