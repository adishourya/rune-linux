#!/bin/sh
# How big the ISO is, and which installed packages weigh the most (from the build's package list).
#   scripts/size-report.sh out/rune-linux-*.iso
set -eu
iso=${1:?usage: size-report.sh ISO}
here=$(cd "$(dirname "$0")/.." && pwd)
echo "ISO: $(du -h "$iso" | cut -f1)  $(basename "$iso")"
list="$here/work/x86_64/airootfs/var/lib/pacman/local"
if [ -d "$list" ]; then
    echo "Largest installed packages:"
    for d in "$list"/*/; do
        awk -v n="$(basename "$d")" '/^%SIZE%/{getline; printf "%10.1f MB  %s\n", $1/1048576, n}' "$d/desc"
    done | sort -rn | head -25
fi
