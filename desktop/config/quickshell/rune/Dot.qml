import QtQuick

// runeterm's status dot: 7px, glowing; pulses when it needs attention.
Rectangle {
    id: dot
    property bool pulse: false
    width: 7; height: 7; radius: 3.5

    Rectangle {
        anchors.centerIn: parent
        width: 15; height: 15; radius: 7.5
        color: Look.tint(dot.color, 0.22)
        z: -1
    }

    SequentialAnimation on opacity {
        running: dot.pulse
        loops: Animation.Infinite
        NumberAnimation { to: 0.35; duration: 700; easing.type: Easing.InOutSine }
        NumberAnimation { to: 1.0;  duration: 700; easing.type: Easing.InOutSine }
        onStopped: dot.opacity = 1
    }
}
