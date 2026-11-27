import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Quickshell.Hyprland

// Bluetooth in the bar: the rune, and a panel that drops from it (Quickshell.Bluetooth, i.e.
// BlueZ over D-Bus; no applet).
//   Icon:  faint when the adapter is off, lit in the session colour while a device is
//          connected (with a dot under it). Click opens the panel; only its switch turns the
//          adapter off. `qs -c rune ipc call bluetooth toggle` opens it from a key binding.
//   Panel: the adapter switch; your devices (click: connect / disconnect, × forgets);
//          named devices nearby (click: pair, then trust and connect). Scans while open.
//          Devices that only advertise an address (BLE beacons, phones nearby) are left out.
Item {
    id: root
    required property var window

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool on: adapter?.enabled ?? false

    // Device properties change without the model changing; `tick` re-reads them.
    property int tick: 0
    readonly property var devices: { tick; return Bluetooth.devices.values }
    readonly property var connected: devices.filter(d => d.connected)
    readonly property var mine: devices.filter(d => d.paired || d.bonded || d.connected)
        .sort((a, b) => (b.connected - a.connected) || a.name.localeCompare(b.name))
    readonly property var nearby: devices.filter(d => !(d.paired || d.bonded || d.connected) && root.named(d))
        .sort((a, b) => a.name.localeCompare(b.name))

    function named(d) {
        const n = (d.name ?? "").trim();
        // not just its address, nor a run of hex digits and dashes ("789573180719142-----")
        return n !== "" && n !== d.address.replace(/:/g, "-") && !/^[0-9A-F\-_:. ]{8,}$/i.test(n);
    }
    // BlueZ's icon name, said plainly
    readonly property var kinds: ({
        "audio-card": "audio", "audio-headset": "headset", "audio-headphones": "headphones",
        "audio-input-microphone": "microphone", "input-keyboard": "keyboard", "input-mouse": "mouse",
        "input-tablet": "tablet", "input-gaming": "controller", "phone": "phone",
        "computer": "computer", "video-display": "display", "camera-video": "camera",
        "camera-photo": "camera", "printer": "printer", "network-wireless": "network"
    })
    function kind(d) { return kinds[d.icon ?? ""] ?? "" }

    property var pairing: null          // the device we asked to pair; trusted + connected once paired
    property bool weScan: false         // we started discovery, so we stop it

    function open() {
        if (popup.visible) return;
        tick++;
        popup.visible = true;
        if (on && !adapter.discovering) { adapter.discovering = true; weScan = true; }
    }
    function close() { popup.visible = false }
    function toggle() { popup.visible ? close() : open() }

    Timer { interval: 1000; running: popup.visible || root.pairing !== null; repeat: true; onTriggered: root.tick++ }

    Connections {
        target: popup
        function onVisibleChanged() {
            if (!popup.visible && root.weScan && root.adapter) { root.adapter.discovering = false; root.weScan = false; }
        }
    }
    // Turning the adapter on while the panel is open starts a scan.
    Connections {
        target: root.adapter
        function onEnabledChanged() {
            if (root.adapter.enabled && popup.visible && !root.adapter.discovering) {
                root.adapter.discovering = true; root.weScan = true;
            }
        }
    }

    IpcHandler {
        target: "bluetooth"
        function toggle(): void { root.toggle() }
        function power(): void { if (root.adapter) root.adapter.enabled = !root.adapter.enabled }
        function isOpen(): bool { return popup.visible }
    }

    implicitWidth: 24
    implicitHeight: 28

    // ---- the icon: the Bluetooth rune ----
    Item {
        id: icon
        anchors.centerIn: parent
        width: 10; height: 16

        readonly property bool lit: root.on && root.connected.length > 0
        property color ink: !root.on ? Look.ink(0.14)
                          : lit ? Look.accent
                          : area.containsMouse || popup.visible ? Look.ink(0.62) : Look.ink(0.34)
        Behavior on ink { ColorAnimation { duration: 220 } }

        Rectangle {
            anchors.centerIn: parent
            width: 26; height: 26; radius: 13
            color: Look.tint(Look.accent, icon.lit ? 0.12 : 0)
            Behavior on color { ColorAnimation { duration: 300 } }
        }

        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: icon.ink
                strokeWidth: 1.6
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                startX: 0.5; startY: 4.5
                PathLine { x: 9.5; y: 11.8 }
                PathLine { x: 5;   y: 15.5 }
                PathLine { x: 5;   y: 0.5 }
                PathLine { x: 9.5; y: 4.2 }
                PathLine { x: 0.5; y: 11.5 }
            }
        }

        Dot {
            visible: icon.lit
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.bottom; topMargin: 4 }
            width: 4; height: 4; radius: 2
            color: Look.accent
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        anchors.margins: -4
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggle()
    }

    // ---- the panel ----
    PopupWindow {
        id: popup
        visible: false
        // A click anywhere else closes it. sway: an xdg-popup grab, which needs the click that
        // opened it, so there it opens from the icon only. Hyprland: its focus-grab protocol,
        // which works from a key binding too; the bar is in the grab so the icon still toggles.
        grabFocus: Wm.sway
        color: "transparent"
        anchor.window: root.window
        anchor.item: root
        anchor.rect.width: root.width
        anchor.rect.height: root.height + 16
        anchor.edges: Edges.Bottom
        anchor.gravity: Edges.Bottom
        implicitWidth: 330
        implicitHeight: card.implicitHeight

        Rectangle {
            id: card
            width: parent.width
            implicitHeight: body.implicitHeight + 28
            radius: Look.windowRadius
            color: Look.surface0
            border.width: 1
            border.color: Look.ink(0.07)
            focus: true
            Keys.onEscapePressed: root.close()

            Column {
                id: body
                x: 14; y: 14
                width: parent.width - 28
                spacing: 12

                // header: title, adapter, switch
                Item {
                    width: parent.width
                    height: 34
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        Text {
                            text: "BLUETOOTH"
                            font.family: Look.font; font.pixelSize: 10; font.weight: 650
                            font.letterSpacing: 0.6
                            color: root.on ? Look.accent : Look.faint
                        }
                        Text {
                            text: !root.adapter ? "no adapter"
                                : !root.on ? "off"
                                : root.connected.length === 0 ? "on"
                                : root.connected.length === 1 ? root.connected[0].name
                                : root.connected.length + " connected"
                            font.family: Look.font; font.pixelSize: 14; font.weight: 650
                            color: Look.text
                            elide: Text.ElideRight
                            width: body.width - 60
                        }
                    }
                    Switch {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        checked: root.on
                        enabled: root.adapter !== null
                        onToggled: root.adapter.enabled = !root.on
                    }
                }

                Rectangle { width: parent.width; height: 1; color: Look.ink(0.06); visible: root.on }

                Flickable {
                    visible: root.on
                    width: parent.width
                    height: Math.min(lists.implicitHeight, 380)
                    contentHeight: lists.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Column {
                        id: lists
                        width: parent.width
                        spacing: 4

                        Section { text: "MY DEVICES"; visible: root.mine.length > 0 }
                        Repeater { model: root.mine; delegate: DeviceRow { menu: root } }

                        Item { width: 1; height: 6; visible: root.mine.length > 0 }

                        Section { text: "NEARBY"; scanning: root.adapter?.discovering ?? false }
                        Repeater { model: root.nearby; delegate: DeviceRow { menu: root } }
                        Text {
                            visible: root.nearby.length === 0
                            leftPadding: 4
                            text: (root.adapter?.discovering ?? false) ? "looking…" : "nothing nearby"
                            font.family: Look.font; font.pixelSize: 12
                            color: Look.faint
                        }
                    }
                }
            }
        }
    }

    HyprlandFocusGrab {
        active: popup.visible && !Wm.sway
        windows: [popup, root.window]
        onCleared: root.close()
    }

    // ---- pieces ----

    component Section: Row {
        property alias text: label.text
        property bool scanning: false
        spacing: 7
        leftPadding: 4
        height: 20
        Text {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            font.family: Look.font; font.pixelSize: 10; font.weight: 650
            font.letterSpacing: 0.6
            color: Look.faint
        }
        Dot {
            visible: parent.scanning
            anchors.verticalCenter: parent.verticalCenter
            width: 5; height: 5; radius: 2.5
            color: Look.accent
            pulse: true
        }
    }

    component Switch: Rectangle {
        id: sw
        property bool checked
        signal toggled()
        width: 36; height: 20; radius: 10
        color: checked ? Look.tint(Look.accent, 0.35) : Look.ink(0.08)
        border.width: 1
        border.color: checked ? Look.tint(Look.accent, 0.55) : Look.ink(0.08)
        opacity: enabled ? 1 : 0.4
        Behavior on color { ColorAnimation { duration: 180 } }
        Rectangle {
            width: 14; height: 14; radius: 7
            y: 3
            x: sw.checked ? sw.width - width - 3 : 3
            color: sw.checked ? Look.text : Look.dim
            Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: sw.toggled()
        }
    }

    component DeviceRow: Rectangle {
        id: row
        required property var modelData
        required property var menu
        readonly property var d: modelData
        readonly property bool mine: d.paired || d.bonded || d.connected
        readonly property bool busy: d.pairing || d.state === BluetoothDeviceState.Connecting
                                   || d.state === BluetoothDeviceState.Disconnecting
        readonly property bool hovered: rowArea.containsMouse

        width: parent ? parent.width : 0
        height: 46
        radius: 11
        color: hovered ? Look.ink(0.05) : "transparent"
        Behavior on color { ColorAnimation { duration: 120 } }

        // once a pairing we asked for goes through: trust it and connect
        Connections {
            target: row.d
            function onPairedChanged() {
                if (row.d.paired && row.menu.pairing === row.d) {
                    row.d.trusted = true;
                    row.d.connect();
                    row.menu.pairing = null;
                }
            }
        }

        // monogram tile, lit while connected
        Rectangle {
            id: tile
            anchors { left: parent.left; leftMargin: 6; verticalCenter: parent.verticalCenter }
            width: 32; height: 32; radius: 10
            color: row.d.connected ? Look.tint(Look.accent, 0.16) : Look.surface3
            border.width: 1
            border.color: row.d.connected ? Look.tint(Look.accent, 0.45) : Look.ink(0.06)
            Text {
                anchors.centerIn: parent
                text: (row.d.name ?? "?").trim().charAt(0).toUpperCase()
                font.family: Look.font; font.pixelSize: 14; font.weight: 650
                color: row.d.connected ? Look.text : Look.dim
            }
        }

        Column {
            anchors { left: tile.right; leftMargin: 11; right: action.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            spacing: 1
            Text {
                width: parent.width
                text: row.d.name
                elide: Text.ElideRight
                font.family: Look.font; font.pixelSize: 13; font.weight: 550
                color: row.d.connected || row.hovered ? Look.text : Look.dim
            }
            Row {
                spacing: 6
                Text {
                    text: row.d.pairing ? "pairing…"
                        : row.d.state === BluetoothDeviceState.Connecting ? "connecting…"
                        : row.d.state === BluetoothDeviceState.Disconnecting ? "disconnecting…"
                        : row.d.connected ? "connected"
                        : row.menu.kind(row.d) || (row.mine ? "paired" : "new")
                    font.family: Look.font; font.pixelSize: 11
                    color: row.d.connected ? Look.accent : Look.faint
                }
                Text {
                    visible: row.d.batteryAvailable
                    text: "· " + Math.round(row.d.battery * 100) + "%"
                    font.family: Look.font; font.pixelSize: 11
                    font.features: { "tnum": 1 }
                    color: row.d.battery <= 0.15 ? Look.attention : Look.faint
                }
            }
        }

        // hover action on the right: what a click does; × forgets a paired device
        Row {
            id: action
            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            spacing: 4
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: row.hovered && !row.busy
                text: !row.mine ? "pair" : row.d.connected ? "disconnect" : "connect"
                font.family: Look.font; font.pixelSize: 11; font.weight: 550
                color: Look.dim
            }
            Rectangle {
                visible: row.mine && row.hovered && !row.busy
                anchors.verticalCenter: parent.verticalCenter
                width: 22; height: 22; radius: 7
                color: forget.containsMouse ? Look.tint(Look.attention, 0.18) : "transparent"
                Text {
                    anchors.centerIn: parent
                    text: "×"
                    font.family: Look.font; font.pixelSize: 15
                    color: forget.containsMouse ? Look.attention : Look.faint
                }
                MouseArea {
                    id: forget
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: row.d.forget()
                }
                z: 2
            }
        }

        MouseArea {
            id: rowArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: row.busy ? Qt.BusyCursor : Qt.PointingHandCursor
            z: -1
            onClicked: {
                if (row.busy) {
                    if (row.d.pairing) { row.d.cancelPair(); row.menu.pairing = null; }
                    return;
                }
                if (!row.mine) { row.menu.pairing = row.d; row.d.pair(); }
                else if (row.d.connected) row.d.disconnect();
                else row.d.connect();
            }
        }
    }
}
