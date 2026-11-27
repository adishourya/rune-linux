import QtQuick

// Workspaces as runeterm's tab numbers: 20px tiles, radius 6, CAPS numbers. The active one
// is the active tab group: the session's colour as a wash and a border.
Row {
    id: root
    spacing: 3
    // Only this screen's workspaces; the highlighted one is what this screen shows. (Hyprland's
    // or sway's: Wm.qml.)
    required property string screenName

    Repeater {
        model: Wm.workspaces(root.screenName)

        delegate: Rectangle {
            id: tile
            required property var modelData
            readonly property bool active: modelData.active
            readonly property bool urgent: modelData.urgent && !active

            anchors.verticalCenter: parent.verticalCenter
            height: 28
            width: active ? 42 : 28
            radius: 9
            color: active ? Look.tint(Look.accent, 0.06)
                 : hover.hovered ? Look.ink(0.06) : Look.ink(0.03)
            border.width: 1
            border.color: active ? Look.tint(Look.accent, 0.20) : "transparent"
            Behavior on width { NumberAnimation { duration: 260; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }
            Behavior on color { ColorAnimation { duration: 160 } }

            Text {
                anchors.centerIn: parent
                text: tile.modelData.id
                font.family: Look.font; font.pixelSize: 12; font.weight: 650
                color: tile.urgent ? Look.attention : tile.active ? Look.text : Look.dim
            }

            Dot {
                visible: tile.urgent
                pulse: visible
                color: Look.attention
                width: 5; height: 5; radius: 2.5
                anchors { top: parent.top; right: parent.right; margins: 2 }
            }

            HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
            TapHandler {
                onTapped: Wm.focusWorkspace(tile.modelData.id)
            }
        }
    }
}
