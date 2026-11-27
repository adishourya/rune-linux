import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris

// Media keys without playerctl: `qs -c rune ipc call media playPause|next|previous`.
// Acts on the player that's playing, else the first one.
Scope {
    id: root
    function player() {
        const ps = Mpris.players.values;
        return ps.find(p => p.isPlaying) ?? ps[0] ?? null;
    }

    IpcHandler {
        target: "media"
        function playPause(): void { const p = root.player(); if (p && p.canTogglePlaying) p.togglePlaying(); }
        function next(): void      { const p = root.player(); if (p && p.canGoNext) p.next(); }
        function previous(): void  { const p = root.player(); if (p && p.canGoPrevious) p.previous(); }
    }
}
