import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland

// The whole screen edge as one piece: the bar flush along the top, a thin border down the
// sides and bottom, and a rounded cut-out where the windows live. Plain black; the session's
// colour shows only in the session badge and the active workspace. Only the bar takes input.
PanelWindow {
    id: win
    required property var modelData
    screen: modelData

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "rune-frame"
    color: "transparent"
    mask: Region { item: bar }

    readonly property real cutX: Look.frame
    readonly property real cutY: Look.barHeight
    readonly property real cutW: width - 2 * Look.frame
    readonly property real cutH: height - Look.barHeight - Look.frame

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        // The frame: the screen minus a rounded rectangle.
        ShapePath {
            fillColor: Look.chrome
            strokeColor: "transparent"
            fillRule: ShapePath.OddEvenFill
            PathRectangle { x: 0; y: 0; width: win.width; height: win.height }
            PathRectangle { x: win.cutX; y: win.cutY; width: win.cutW; height: win.cutH; radius: Look.innerRadius }
        }
    }

    Item {
        id: bar
        anchors { top: parent.top; left: parent.left; right: parent.right }
        height: Look.barHeight

        Row {
            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
            spacing: 14
            Sessions { anchors.verticalCenter: parent.verticalCenter }
            Rectangle { width: 1; height: 22; color: Look.ink(0.08); anchors.verticalCenter: parent.verticalCenter }
            Workspaces { screenName: win.screen?.name ?? ""; anchors.verticalCenter: parent.verticalCenter }
        }

        // Laptop keyboard toggle, drawn as a 3w6.
        InternalKeyboard { id: kbd; anchors.centerIn: parent }
        // Its battery, when it's connected over Bluetooth.
        KeyboardBattery { anchors { left: kbd.right; leftMargin: 16; verticalCenter: parent.verticalCenter } }

        Row {
            anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
            spacing: 14
            Controls { anchors.verticalCenter: parent.verticalCenter }
            Rectangle { width: 1; height: 22; color: Look.ink(0.08); anchors.verticalCenter: parent.verticalCenter }
            Stats { anchors.verticalCenter: parent.verticalCenter }
            BluetoothMenu { window: win; anchors.verticalCenter: parent.verticalCenter }
            Tray { window: win; anchors.verticalCenter: parent.verticalCenter }
            Status { anchors.verticalCenter: parent.verticalCenter }
        }
    }
}
