import QtQuick
import QtQuick.Shapes

// runeterm's session badge: the animal on a tile lit from the top by the session's colour
// (radial glow, coloured border, soft coloured shadow).
Item {
    id: badge
    property string animal: ""
    property color hue: Look.accent
    property real size: 28
    property bool lit: true
    width: size; height: size

    // soft coloured shadow
    Rectangle {
        anchors.centerIn: parent
        width: parent.width + 10; height: parent.height + 10
        radius: width * 0.36
        color: Look.tint(badge.hue, badge.lit ? 0.13 : 0)
        Behavior on color { ColorAnimation { duration: 300 } }
    }

    Rectangle {
        id: tile
        anchors.fill: parent
        radius: badge.size * 0.32
        color: Look.surface3
        border.width: 1
        border.color: Look.tint(badge.hue, badge.lit ? 0.45 : 0.18)
        clip: true
        Behavior on border.color { ColorAnimation { duration: 300 } }

        Shape {
            anchors.fill: parent
            opacity: badge.lit ? 1 : 0.35
            Behavior on opacity { NumberAnimation { duration: 300 } }
            ShapePath {
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: tile.width / 2; centerY: 0
                    centerRadius: tile.width * 1.1
                    focalX: centerX; focalY: centerY
                    GradientStop { position: 0.0;  color: Look.tint(badge.hue, 0.42) }
                    GradientStop { position: 0.65; color: Look.tint(badge.hue, 0.12) }
                    GradientStop { position: 1.0;  color: Look.tint(badge.hue, 0.04) }
                }
                PathRectangle { x: 0; y: 0; width: tile.width; height: tile.height; radius: tile.radius }
            }
        }

        Text {
            id: face
            anchors.centerIn: parent
            text: badge.animal
            font.family: Look.emoji
            font.pixelSize: Math.round(badge.size * 0.54)
            opacity: badge.lit ? 1 : 0.6
        }
    }

    property alias face: face
}
