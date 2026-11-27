import QtQuick

// The current session as runeterm's sidebar shows it: its badge, then its name. The other
// sessions follow as small badges in their own colours, dimmed; click one to reattach it.
Row {
    id: root
    spacing: 10

    // Current session
    Row {
        visible: Spooky.current !== null
        spacing: 9
        anchors.verticalCenter: parent.verticalCenter

        Badge {
            id: cur
            animal: Spooky.current?.animal ?? ""
            size: 34
            anchors.verticalCenter: parent.verticalCenter

            // every so often the animal hops (spooky's idle wiggle)
            SequentialAnimation {
                running: true
                loops: Animation.Infinite
                PauseAnimation { duration: 6000 }
                NumberAnimation { target: cur.face; property: "rotation"; to: -16; duration: 140; easing.type: Easing.OutQuad }
                NumberAnimation { target: cur.face; property: "rotation"; to: 12;  duration: 140 }
                NumberAnimation { target: cur.face; property: "rotation"; to: -6;  duration: 140 }
                NumberAnimation { target: cur.face; property: "rotation"; to: 0;   duration: 180; easing.type: Easing.OutBack }
            }
        }

        Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 0
            Text {
                text: "SESSION"
                font.family: Look.font; font.pixelSize: 10; font.weight: 650
                font.letterSpacing: 0.6
                color: Look.accent
            }
            Text {
                text: Spooky.current?.name ?? ""
                font.family: Look.font; font.pixelSize: 14; font.weight: 650
                color: Look.text
            }
        }
    }

    // Other sessions: small badges in their own colours, dimmed. Hovering one lights it and
    // slides its name out beside it; clicking reattaches it.
    Row {
        spacing: 4
        anchors.verticalCenter: parent.verticalCenter
        Repeater {
            model: Spooky.sessions.filter(s => s !== Spooky.current)
            delegate: Rectangle {
                id: other
                required property var modelData
                readonly property color hue: Spooky.colorOf(modelData.name)
                readonly property bool hovered: hover.hovered

                anchors.verticalCenter: parent.verticalCenter
                height: 30
                width: row.implicitWidth + (hovered ? 12 : 4)
                radius: 10
                color: hovered ? Look.tint(hue, 0.08) : "transparent"
                border.width: 1
                border.color: hovered ? Look.tint(hue, 0.20) : "transparent"
                Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 160 } }

                Row {
                    id: row
                    anchors { left: parent.left; leftMargin: 2; verticalCenter: parent.verticalCenter }
                    spacing: other.hovered ? 7 : 0

                    Badge {
                        animal: other.modelData.animal
                        hue: other.hue
                        size: 26
                        lit: other.hovered
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    // The name: width animates from 0, so it slides out of the badge.
                    Item {
                        anchors.verticalCenter: parent.verticalCenter
                        height: name.implicitHeight
                        width: other.hovered ? name.implicitWidth : 0
                        clip: true
                        Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                        Text {
                            id: name
                            text: other.modelData.name
                            font.family: Look.font; font.pixelSize: 13; font.weight: 600
                            color: other.hue
                            opacity: other.hovered ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: 180 } }
                        }
                    }
                }

                HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: Spooky.attach(other.modelData.name) }
            }
        }
    }
}
