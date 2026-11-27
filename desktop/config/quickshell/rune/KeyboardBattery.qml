import QtQuick
import Quickshell.Bluetooth

// Battery of each connected Bluetooth keyboard (the Piantor), next to the 3w6 in the middle of
// the bar. BlueZ reads it from the keyboard's GATT Battery Service (org.bluez.Battery1); for a
// split ZMK board that is the left (central) half. Hidden when no wireless keyboard is connected.
Row {
    id: root
    spacing: 12

    Repeater {
        model: Bluetooth.devices
        Row {
            id: kb
            required property var modelData
            readonly property int level: Math.round(modelData.battery * 100)
            readonly property bool low: level <= 15
            visible: modelData.connected && modelData.batteryAvailable && modelData.icon === "input-keyboard"
            spacing: 7
            anchors.verticalCenter: parent.verticalCenter

            Dot {
                anchors.verticalCenter: parent.verticalCenter
                visible: kb.low
                color: Look.attention
                pulse: true
            }

            Item {
                width: 22; height: 11
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                    width: 19; height: 11; radius: 3.5
                    color: "transparent"
                    border.width: 1
                    border.color: Look.ink(0.28)
                    Rectangle {
                        x: 2; y: 2; height: 7; radius: 1.5
                        width: Math.max(1.5, 15 * kb.level / 100)
                        color: kb.low ? Look.attention : Look.dim
                        Behavior on width { NumberAnimation { duration: 300 } }
                    }
                }
                Rectangle { x: 20; y: 3.5; width: 1.5; height: 4; radius: 1; color: Look.ink(0.28) }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: kb.level + "%"
                font.family: Look.font; font.pixelSize: 12; font.weight: 450
                font.features: { "tnum": 1 }
                color: kb.low ? Look.attention : Look.dim
            }
        }
    }
}
