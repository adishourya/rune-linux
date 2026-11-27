#!/bin/sh
# Compiles the wallpaper's shader for Qt (needs qsb, from qt6-shadertools). The .qsb is
# committed, so this is only needed after changing shapes.frag.
set -e
cd "$(dirname "$0")"
QSB=$(command -v qsb || echo /usr/lib/qt6/bin/qsb)
"$QSB" --qt6 -o shapes.frag.qsb shapes.frag
echo "built shapes.frag.qsb"
