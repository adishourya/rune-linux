import QtQuick
import Quickshell
import Quickshell.Wayland

// The wallpaper: the session's colour, softly deep, tiled with PlayStation's four shapes
// (triangle, circle, cross, square) as thin outlines in a soft white, on a
// staggered grid, fading from the top-right corner towards the bottom-left: the quiet pattern
// product pages put behind their content (shaders/shapes.frag, built with shaders/build.sh).
// Changing a session's colour re-tints the ground, easing with the bar. It only redraws when
// something changes. To use an image instead, set `image`.
//
// (The per-session fractal wallpaper is kept on the `wallpaper-fractals` branch.)
PanelWindow {
    id: wall
    required property var modelData
    screen: modelData
    property string image: ""

    // The look: one shape per `cell`-px cell, `radius` px, outlines `stroke` px wide; `alpha`,
    // how strongly they show; `fade`, how much weaker they get towards the bottom-left (0: even);
    // `depth`, how bright the ground is (the session's colour darkened to that brightness, the
    // same for every session, so a pale colour doesn't give a paler wallpaper); and the shapes' white.
    property real cell: 72
    property real radius: 10
    property real stroke: 1.25
    property real alpha: 0.35
    property real fade: 0.6
    property real depth: 0.025
    readonly property color ground: {
        const c = Look.accent;
        const brightness = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;
        return Look.deep(c, Math.min(1, depth / Math.max(brightness, 0.01)));
    }
    property color ink: "#eef0f3"   // Look.text

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.namespace: "rune-wallpaper"
    color: ground

    ShaderEffect {
        anchors.fill: parent
        visible: wall.image === ""
        fragmentShader: Qt.resolvedUrl("shaders/shapes.frag.qsb")
        readonly property vector2d resolution: Qt.vector2d(width, height)
        readonly property real cell: wall.cell
        readonly property real radius: wall.radius
        readonly property real stroke: wall.stroke
        readonly property real alpha: wall.alpha
        readonly property real fade: wall.fade
        readonly property color ground: wall.ground
        readonly property color ink: wall.ink
    }

    Image {
        anchors.fill: parent
        visible: wall.image !== ""
        source: wall.image
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }
}
