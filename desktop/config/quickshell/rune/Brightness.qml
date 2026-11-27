pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The backlight level (0–1, or -1 if there's none), shared by every screen's bar.
// sysfs sends no change events for software changes, so it's re-read when
// ~/.config/hypr/scripts/brightness.sh reports one (`qs -c rune ipc call brightness changed`),
// and every second as a fallback for other tools.
Singleton {
    id: root
    property real level: -1

    // reload() finishes asynchronously; the level is computed once the file has loaded.
    function read() { cur.reload() }
    function compute() {
        const c = parseInt(cur.text()), m = parseInt(max.text());
        level = (m > 0 && !isNaN(c)) ? c / m : -1;
    }
    function step(up) {
        Quickshell.execDetached([Quickshell.env("HOME") + "/.config/hypr/scripts/brightness.sh", up ? "up" : "down"]);
    }

    readonly property string dir: "/sys/class/backlight/" + (dirName.text.trim().split("\n")[0] || "nvidia_0")
    Process {
        id: find
        running: true
        command: ["sh", "-c", "ls /sys/class/backlight | head -1"]
        stdout: StdioCollector { id: dirName; onStreamFinished: root.read() }
    }
    FileView { id: cur; path: root.dir + "/brightness"; onLoaded: root.compute() }
    FileView { id: max; path: root.dir + "/max_brightness"; onLoaded: root.compute() }

    Timer { interval: 1000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.read() }

    IpcHandler {
        target: "brightness"
        function changed(): void { root.read() }
    }
}
