import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// Volume, microphone and brightness, styled like the stats (CAPS label, value, thin meter).
//   Volume:     scroll to change (5%), click to mute.
//   Mic:        click to mute, scroll to change its level. A live mic shows a green dot.
//   Brightness: scroll to change (Brightness.qml, through the brightness script and logind).
Row {
    id: root
    spacing: 16

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource
    PwObjectTracker { objects: [root.sink, root.source] }

    function nudge(node, steps) {
        if (!node?.audio) return;
        node.audio.muted = false;
        node.audio.volume = Math.max(0, Math.min(1, node.audio.volume + steps * 0.05));
    }

    component Control: Item {
        id: c
        property string label
        property string value
        property real level: 0
        property bool off: false
        property bool live: false          // green dot (mic in use)
        signal clicked()
        signal scrolled(int steps)

        implicitWidth: row.implicitWidth
        implicitHeight: row.implicitHeight
        anchors.verticalCenter: parent.verticalCenter

        Row {
            id: row
            spacing: 7
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: c.label
                font.family: Look.font; font.pixelSize: 10; font.weight: 650
                font.letterSpacing: 0.6
                color: Look.faint
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3
                Row {
                    spacing: 5
                    Text {
                        text: c.value
                        font.family: Look.font; font.pixelSize: 12; font.weight: 500
                        font.features: { "tnum": 1 }
                        color: c.off ? Look.faint : area.containsMouse ? Look.text : Look.dim
                    }
                    Dot {
                        visible: c.live
                        anchors.verticalCenter: parent.verticalCenter
                        color: Look.busy
                        width: 5; height: 5; radius: 2.5
                    }
                }
                Rectangle {
                    width: 34; height: 3; radius: 1.5
                    color: Look.ink(0.08)
                    Rectangle {
                        height: parent.height; radius: parent.radius
                        width: Math.max(2, parent.width * Math.max(0, Math.min(1, c.level)))
                        color: c.off ? Look.ink(0.12) : area.containsMouse ? Look.ink(0.6) : Look.ink(0.38)
                        Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    }
                }
            }
        }

        MouseArea {
            id: area
            anchors.fill: parent
            anchors.margins: -4
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: c.clicked()
            onWheel: (w) => c.scrolled(w.angleDelta.y > 0 ? 1 : -1)
        }
    }

    Control {
        readonly property var a: root.sink?.audio ?? null
        visible: a !== null
        label: "VOL"
        off: a?.muted ?? false
        value: off ? "muted" : Math.round((a?.volume ?? 0) * 100) + "%"
        level: off ? 0 : (a?.volume ?? 0)
        onClicked: if (a) a.muted = !a.muted
        onScrolled: (steps) => root.nudge(root.sink, steps)
    }

    Control {
        readonly property var a: root.source?.audio ?? null
        visible: a !== null
        label: "MIC"
        off: a?.muted ?? true
        live: !off
        value: off ? "off" : Math.round((a?.volume ?? 0) * 100) + "%"
        level: off ? 0 : (a?.volume ?? 0)
        onClicked: if (a) a.muted = !a.muted
        onScrolled: (steps) => root.nudge(root.source, steps)
    }

    Control {
        visible: Brightness.level >= 0
        label: "BRI"
        value: Math.round(Brightness.level * 100) + "%"
        level: Brightness.level
        onScrolled: (steps) => Brightness.step(steps > 0)
    }
}
