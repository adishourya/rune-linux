import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// Laptop keyboard on/off, for resting an external keyboard (the 3w6) on top of the laptop.
// Click to toggle. The icon is a 3w6: lit in the session colour while the laptop keyboard is off.
//   - Only turns the laptop keyboard off while some external keyboard is plugged in.
//   - Turns it back on by itself if the last external keyboard disappears, so you can't end
//     up with no keyboard.
//   - `qs -c rune ipc call kbd toggle` does the same from a key binding.
// The Legion's keyboard is two input devices: the PS/2 one (most keys) and an internal
// ITE USB controller (some Fn keys), so both are switched together.
// Under sway it asks swaymsg. Under Hyprland it uses `hyprctl devices` and
// `hyprctl eval 'hl.device({ name, enabled })'`. Hyprland doesn't report whether a device is
// enabled, so there the widget keeps track itself. It turns the laptop keyboard on when it
// starts, so the two agree, and switches it off again after a config reload, which clears
// devices set with eval.
Item {
    id: root
    implicitWidth: icon.width
    implicitHeight: icon.height

    // Built-in keyboards, by sway input identifier / Hyprland device name. Hyprland lists the
    // ITE chip's pointer half as a mouse "…-keyboard-1"; that one goes off with it, as in sway.
    readonly property var internalMatch: Wm.sway
        ? [/^1:1:AT_Translated_Set_2_keyboard$/, /^1165:51585:ITE_Tech\._Inc\._ITE_Device\(8176\)_Keyboard$/]
        : [/^at-translated-set-2-keyboard$/, /^ite-tech\.-inc\.-ite-device\(8176\)-keyboard(-1)?$/]
    // Devices sway lists as "keyboard" that aren't typing keyboards (power/lid buttons,
    // media-key and system-control interfaces, mice with extra buttons, laptop hotkey chips).
    readonly property var notATypingKeyboard: /power button|sleep button|lid switch|video bus|extra buttons|wireless radio|consumer control|system control|mouse|touchpad|headphone|hdmi|ite device/i

    property var internalIds: []
    property bool laptopOff: false     // every built-in keyboard has events disabled
    property bool external: false      // an external keyboard is connected
    property bool busy: false

    function isInternal(id) { return internalMatch.some(re => re.test(id)) }

    function parse(text) {
        if (!Wm.sway) return parseHyprland(text);
        let inputs;
        try { inputs = JSON.parse(text) } catch (e) { return }
        const kb = inputs.filter(d => d.type === "keyboard");
        const internal = kb.filter(d => isInternal(d.identifier));
        internalIds = [...new Set(internal.map(d => d.identifier))];
        laptopOff = internal.length > 0 && internal.every(d => d.libinput?.send_events === "disabled");
        external = kb.some(d => !isInternal(d.identifier) && !notATypingKeyboard.test(d.name));
        // Safety net: never leave the laptop without a keyboard.
        if (laptopOff && !external) setLaptop(true);
    }

    function parseHyprland(text) {
        let devices;
        try { devices = JSON.parse(text) } catch (e) { return }
        const all = [...(devices.keyboards ?? []), ...(devices.mice ?? [])].map(d => d.name);
        internalIds = [...new Set(all.filter(isInternal))];
        // Hyprland names are dashed ("power-button"); the filter is written with spaces.
        external = (devices.keyboards ?? []).some(d => !isInternal(d.name)
                                                     && !notATypingKeyboard.test(d.name.replace(/-/g, " ")));
        if (laptopOff && !external) setLaptop(true);
    }

    function hyprSet(on) {
        for (const id of internalIds)
            Quickshell.execDetached(["hyprctl", "eval",
                                     "hl.device({ name = " + JSON.stringify(id) + ", enabled = " + on + " })"]);
    }

    function refresh() { if (!query.running) query.running = true }

    function setLaptop(on) {
        if (!on && !external) return;           // keep it on unless another keyboard is there
        busy = true;
        if (Wm.sway) {
            for (const id of internalIds)
                Quickshell.execDetached(["swaymsg", "input", id, "events", on ? "enabled" : "disabled"]);
        } else {
            hyprSet(on);
            laptopOff = !on;
        }
        settle.restart();
    }

    function toggle() { setLaptop(laptopOff) }

    Process {
        id: query
        command: Wm.sway ? ["swaymsg", "-t", "get_inputs", "-r"] : ["hyprctl", "devices", "-j"]
        stdout: StdioCollector { onStreamFinished: root.parse(text) }
    }
    // swaymsg runs detached; read the result back shortly after.
    Timer { id: settle; interval: 250; onTriggered: { root.busy = false; root.refresh() } }
    Timer { interval: 2000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refresh() }

    // Hyprland: start from a known state, and redo "off" after a config reload.
    Process {
        id: hyprInit
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector { onStreamFinished: { root.parseHyprland(text); root.hyprSet(true) } }
    }
    Component.onCompleted: if (!Wm.sway) hyprInit.running = true
    Connections {
        target: Hyprland
        enabled: !Wm.sway
        function onRawEvent(event) {
            if (event.name === "configreloaded" && root.laptopOff) root.hyprSet(false);
        }
    }

    IpcHandler {
        target: "kbd"
        function toggle(): void { root.toggle() }
        function laptopOn(): void { root.setLaptop(true) }
        function laptopOff(): void { root.setLaptop(false) }
    }

    // ---- the icon: a 3w6, drawn from its real layout (keebart/3w6_rgb keyboard.json) ----
    Item {
        id: icon
        readonly property real u: 3.5                    // one key unit, px
        readonly property real split: 1.6                // extra gap between the halves, units
        width: (13 + split) * u; height: 4.8 * u
        anchors.verticalCenter: parent.verticalCenter

        property color keyColor: !root.external ? Look.ink(0.12)
                                         : root.laptopOff ? Look.accent
                                         : area.containsMouse ? Look.ink(0.62) : Look.ink(0.34)
        Behavior on keyColor { ColorAnimation { duration: 220 } }

        // Column stagger of each half (y offset per column), then the thumb keys.
        readonly property var keys: {
            const out = [];
            const left = [0.8, 0.2, 0, 0.2, 0.4], right = [0.4, 0.2, 0, 0.2, 0.8];
            for (let r = 0; r < 3; r++)
                for (let c = 0; c < 5; c++) {
                    out.push([c, left[c] + r]);
                    out.push([8 + split + c, right[c] + r]);
                }
            return out.concat([[3.2, 3.6], [4.2, 3.6], [5.2, 3.8],
                               [6.8 + split, 3.8], [7.8 + split, 3.6], [8.8 + split, 3.6]]);
        }

        // soft glow behind it while active
        Rectangle {
            anchors.centerIn: parent
            width: parent.width + 12; height: parent.height + 10
            radius: height / 2
            color: Look.tint(Look.accent, root.laptopOff && root.external ? 0.12 : 0)
            Behavior on color { ColorAnimation { duration: 300 } }
        }

        Repeater {
            model: icon.keys
            Rectangle {
                required property var modelData
                x: modelData[0] * icon.u + 0.1 * icon.u
                y: modelData[1] * icon.u + 0.1 * icon.u
                width: icon.u * 0.8; height: icon.u * 0.8
                radius: icon.u * 0.22
                color: icon.keyColor
            }
        }

        // small status dot: the laptop keyboard is off
        Dot {
            visible: root.laptopOff && root.external
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.bottom; topMargin: 5 }
            width: 5; height: 5; radius: 2.5
            color: Look.accent
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        anchors.margins: -6
        hoverEnabled: true
        cursorShape: root.external || root.laptopOff ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (!root.busy) root.toggle()
    }
}
