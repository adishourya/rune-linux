import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets

// The applet well: a recessed pill (runeterm's tile surface, hairline border) that holds
// StatusNotifier tray items. Always there; when nothing is running it shows a faint
// placeholder so the space reads as "applets go here".
// Left click activates (or opens the menu for menu-only items), right click opens the menu,
// middle click is the secondary action, scroll is passed on.
Rectangle {
    id: root
    required property var window
    readonly property int count: SystemTray.items.values.length

    height: 34
    width: count > 0 ? items.implicitWidth + 8 : 50
    radius: 12
    color: Look.ink(0.025)
    border.width: 1
    border.color: Look.ink(0.06)
    Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutBack } }

    // Empty: three faint dots.
    Row {
        visible: root.count === 0
        anchors.centerIn: parent
        spacing: 4
        Repeater {
            model: 3
            Rectangle { width: 4; height: 4; radius: 2; color: Look.faint; opacity: 0.6 }
        }
    }

    Row {
        id: items
        anchors.centerIn: parent
        spacing: 1

        Repeater {
            model: SystemTray.items

            delegate: Rectangle {
                id: slot
                required property var modelData
                width: 30; height: 28; radius: 9
                color: area.containsMouse ? Look.ink(0.08) : "transparent"
                Behavior on color { ColorAnimation { duration: 120 } }

                IconImage {
                    anchors.centerIn: parent
                    implicitSize: 18
                    source: slot.modelData.icon
                    opacity: area.containsMouse ? 1 : 0.8
                }

                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: (m) => {
                        const item = slot.modelData;
                        if (m.button === Qt.MiddleButton) { item.secondaryActivate(); return; }
                        if (m.button === Qt.RightButton || item.onlyMenu) {
                            if (item.hasMenu) {
                                const p = slot.mapToItem(null, 0, slot.height + 8);
                                item.display(root.window, p.x, p.y);
                            }
                            return;
                        }
                        item.activate();
                    }
                    onWheel: (w) => slot.modelData.scroll(w.angleDelta.y / 120, false)
                }
            }
        }
    }
}
