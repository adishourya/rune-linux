import QtQuick
import Quickshell
import Quickshell.Io

// Battery (from /sys, like runeterm's status.rs), date and time.
Row {
    id: root
    spacing: 14

    SystemClock { id: clock; precision: SystemClock.Minutes }

    readonly property string batDir: "/sys/class/power_supply/BAT1"
    FileView { id: capacity; path: root.batDir + "/capacity" }
    FileView { id: batStatus; path: root.batDir + "/status" }
    FileView { id: ac; path: "/sys/class/power_supply/ACAD/online" }
    Timer {
        interval: 20000; running: true; repeat: true
        onTriggered: { capacity.reload(); batStatus.reload(); ac.reload() }
    }

    readonly property bool hasBattery: capacity.text().trim() !== ""
    readonly property int level: parseInt(capacity.text()) || 0
    readonly property bool charging: batStatus.text().trim() === "Charging" || ac.text().trim() === "1"
    readonly property bool low: level <= 15 && !charging

    Row {
        visible: root.hasBattery
        spacing: 7
        anchors.verticalCenter: parent.verticalCenter

        Dot {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.charging || root.low
            color: root.charging ? Look.busy : Look.attention
            pulse: root.low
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
                    width: Math.max(1.5, 15 * root.level / 100)
                    color: root.low ? Look.attention : root.charging ? Look.busy : Look.dim
                    Behavior on width { NumberAnimation { duration: 300 } }
                }
            }
            Rectangle { x: 20; y: 3.5; width: 1.5; height: 4; radius: 1; color: Look.ink(0.28) }
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.level + "%"
            font.family: Look.font; font.pixelSize: 12; font.weight: 450
            color: Look.dim
        }
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: Qt.formatDateTime(clock.date, "ddd d MMM")
        font.family: Look.font; font.pixelSize: 13; font.weight: 420
        color: Look.dim
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: Qt.formatDateTime(clock.date, "HH:mm")
        font.family: Look.font; font.pixelSize: 14; font.weight: 650
        font.features: { "tnum": 1 }
        color: Look.text
    }
}
