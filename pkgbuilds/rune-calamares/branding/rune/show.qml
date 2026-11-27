// What's shown while rune-linux installs: a few quiet cards in runeterm's style.
import QtQuick 2.0
import calamares.slideshow 1.0

Presentation {
    id: presentation

    Timer {
        interval: 6000
        running: presentation.activatedInCalamares
        repeat: true
        onTriggered: presentation.goToNextSlide()
    }

    component Card: Slide {
        property string title
        property string body
        Rectangle { anchors.fill: parent; color: "#070708" }
        Column {
            anchors.centerIn: parent
            width: parent.width * 0.7
            spacing: 14
            Image { source: "logo.svg"; width: 72; height: 72; sourceSize: Qt.size(144, 144); anchors.horizontalCenter: parent.horizontalCenter }
            Text { text: title; color: "#eef0f3"; font.pixelSize: 22; font.weight: Font.DemiBold; anchors.horizontalCenter: parent.horizontalCenter }
            Text { text: body; color: "#8b919b"; font.pixelSize: 14; wrapMode: Text.WordWrap; width: parent.width; horizontalAlignment: Text.AlignHCenter }
        }
    }

    Card { title: "rune-linux"; body: "Hyprland, the rune bar and runeterm: dark, quiet chrome, with your session's colour as the only accent." }
    Card { title: "runeterm"; body: "Super+Return opens a terminal. Its sessions (spooky) keep running when the window closes; the bar lists them." }
    Card { title: "The bar"; body: "Super+A: apps, files, clipboard history, maths and words; Super+Y: files. Wi-Fi in the tray, Bluetooth on the rune." }
    Card { title: "Drivers"; body: "The installer kept the graphics drivers this machine needs and removed the rest." }

    function onActivate() { presentation.currentSlide = 0; }
    function onLeave() {}
}
