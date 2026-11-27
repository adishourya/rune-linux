pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.I3

// The compositor the bar runs under, Hyprland or sway, and the little the bar asks of it: the
// focused screen, each screen's workspaces, switching workspace. Everything else in the bar is
// plain Wayland (layer-shell, foreign-toplevel), the same on both.
Singleton {
    id: root

    readonly property bool sway: (Quickshell.env("SWAYSOCK") ?? "") !== ""

    // The output with the keyboard focus (the launcher opens there).
    readonly property string focusedScreen: sway ? (I3.focusedMonitor?.name ?? "")
                                                 : (Hyprland.focusedMonitor?.name ?? "")

    // `screen`'s workspaces, by number: [{ id, active, urgent }], active = the one it shows.
    function workspaces(screen) {
        if (sway) {
            return I3.workspaces.values
                .filter(w => w.num > 0 && w.monitor?.name === screen)
                .map(w => ({ id: w.num, active: w.active, urgent: w.urgent }))
                .sort((a, b) => a.id - b.id);
        }
        const monitor = Hyprland.monitors.values.find(m => m.name === screen);
        return Hyprland.workspaces.values
            .filter(w => w.id > 0 && w.monitor?.name === screen)
            .map(w => ({ id: w.id, active: monitor?.activeWorkspace?.id === w.id, urgent: w.urgent }))
            .sort((a, b) => a.id - b.id);
    }

    function focusWorkspace(id) {
        if (sway) I3.dispatch("workspace number " + id);
        else Hyprland.dispatch("hl.dsp.focus({ workspace = " + id + " })");
    }
}
