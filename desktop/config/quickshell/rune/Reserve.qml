import QtQuick
import Quickshell

// An invisible strip that reserves space on one edge, so windows stay inside the frame.
PanelWindow {
    required property var modelData
    property string edge: "top"
    property int size: 0
    screen: modelData

    anchors {
        top: edge !== "bottom"
        bottom: edge !== "top"
        left: edge !== "right"
        right: edge !== "left"
    }
    implicitHeight: size
    implicitWidth: size
    exclusiveZone: size
    color: "transparent"
    mask: Region {}
}
