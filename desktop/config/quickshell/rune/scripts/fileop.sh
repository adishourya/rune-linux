#!/bin/sh
# The file manager's paste (Files.qml): copy or move each SOURCE into DEST.
#   fileop.sh cp|mv keep|force DEST SOURCE...
# keep: a name already in DEST gets _1, _2… before its extension (as yazi does);
# force: what's there is replaced. Errors go to stderr; the exit status is 1 if any failed.
op=$1 how=$2 dest=$3
shift 3
status=0
for src; do
    name=$(basename -- "$src")
    to="$dest/$name"
    # Moving something onto itself does nothing; copying it onto itself makes a numbered copy.
    if [ "$op" = mv ] && [ "$src" -ef "$to" ]; then continue; fi
    if [ "$how" = keep ] || [ "$src" -ef "$to" ]; then
        stem=$name ext=""
        case $name in
            ?*.*) stem=${name%.*} ext=.${name##*.} ;;
        esac
        n=1
        while [ -e "$to" ] || [ -L "$to" ]; do
            to="$dest/${stem}_$n$ext"
            n=$((n + 1))
        done
    elif [ -d "$to" ] && [ ! -d "$src" ]; then
        rm -rf -- "$to"
    fi
    case $op in
        cp) cp -rT -- "$src" "$to" || status=1 ;;
        mv) mv -fT -- "$src" "$to" || status=1 ;;
    esac
done
exit $status
