#!/bin/sh
# Runs a command in a terminal window, for the launcher's terminal apps and Files' "yazi here".
# runeterm has no way to run a given command, so: Ghostty if it's installed, else foot.
#   term.sh CMD [ARGS...]
if command -v ghostty >/dev/null 2>&1; then exec ghostty -e "$@"; fi
if [ -x "$HOME/.local/bin/ghostty" ]; then exec "$HOME/.local/bin/ghostty" -e "$@"; fi
exec foot "$@"
