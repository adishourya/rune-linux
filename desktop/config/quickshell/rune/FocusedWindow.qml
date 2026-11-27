import QtQuick
import Quickshell.Wayland

// The focused window, like a split header: app name bright, title dim.
Row {
    id: root
    property real maxWidth: 600
    readonly property var win: ToplevelManager.activeToplevel
    readonly property string cls: (win?.appId ?? "").replace(/^.*\./, "").toLowerCase()
    readonly property string title: win?.title ?? ""
    spacing: 9
    visible: cls !== "" || title !== ""

    Text {
        id: clsText
        anchors.verticalCenter: parent.verticalCenter
        text: root.cls
        visible: text !== ""
        font.family: Look.font; font.pixelSize: 14; font.weight: 650
        color: Look.text
    }
    Text {
        anchors.verticalCenter: parent.verticalCenter
        // Skip the title when it just repeats the app name.
        text: root.title.toLowerCase() === root.cls ? "" : root.title
        visible: text !== ""
        width: Math.min(implicitWidth, root.maxWidth - clsText.width - root.spacing)
        elide: Text.ElideRight
        font.family: Look.font; font.pixelSize: 13; font.weight: 450
        color: Look.dim
    }
}
