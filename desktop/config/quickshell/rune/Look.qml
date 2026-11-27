pragma Singleton
import QtQuick
import Quickshell

// runeterm's `look` (~/code/rune_ghostty/crates/runeterm/src/ui.rs), dark, with the accent
// taken from the current spooky session.
Singleton {
    // The session's colour; eases over when the session changes.
    property color accent: Spooky.accent
    Behavior on accent { ColorAnimation { duration: 600; easing.type: Easing.InOutCubic } }

    readonly property color window:    "#070708"
    readonly property color text:      "#eef0f3"
    readonly property color dim:       "#8b919b"
    readonly property color faint:     "#565c66"
    readonly property color busy:      "#3ccf6c"
    readonly property color attention: "#ff9a3c"
    readonly property color surface0:  "#0b0b0d"   // the open sidebar
    readonly property color chrome:    "#000000"   // the bar and frame

    readonly property color surface1:  "#121317"   // cards
    readonly property color surface3:  "#16171a"   // tiles and pills

    function ink(a) { return Qt.rgba(1, 1, 1, a) }
    function tint(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
    // c mixed toward black: k = how much of c is left.
    function deep(c, k) { return Qt.rgba(c.r * k, c.g * k, c.b * k, 1) }

    // Geometry. Windows sit `gap` inside the frame with `windowRadius` corners, so the frame's
    // inner radius is windowRadius + gap: the curves are concentric and everything nests.
    readonly property int barHeight: 52
    readonly property int frame: 8
    readonly property int gap: 8            // Hyprland gaps_out
    readonly property int windowRadius: 14  // Hyprland rounding (runeterm RADIUS)
    readonly property int innerRadius: windowRadius + gap

    readonly property string font: "Inter"
    readonly property string emoji: "Noto Color Emoji"
}
