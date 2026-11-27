import QtQuick
import Quickshell
import Quickshell.Io

// CPU, RAM and GPU memory, each as a CAPS label, a value and a thin meter (like the battery). The
// meter fills in dim grey and turns attention-orange above 85%.
// CPU from /proc/stat, RAM from /proc/meminfo (every 2s), GPU from nvidia-smi (every 3s).
Row {
    id: root
    spacing: 16

    property real cpu: 0        // 0–1
    property real ram: 0        // 0–1
    property real ramUsedGiB: 0
    property real gpu: -1       // 0–1, -1 = unknown
    property real vramUsedGiB: 0
    property real vramTotalGiB: 0

    property var lastCpu: null

    FileView { id: stat; path: "/proc/stat"; blockLoading: true }
    FileView { id: meminfo; path: "/proc/meminfo"; blockLoading: true }

    function sample() {
        stat.reload(); meminfo.reload();

        const f = stat.text().split("\n")[0].trim().split(/\s+/).slice(1).map(Number);
        const idle = f[3] + (f[4] || 0);
        const total = f.reduce((a, b) => a + b, 0);
        if (lastCpu) {
            const dt = total - lastCpu.total, di = idle - lastCpu.idle;
            if (dt > 0) cpu = Math.max(0, Math.min(1, 1 - di / dt));
        }
        lastCpu = { total, idle };

        const m = {};
        for (const line of meminfo.text().split("\n")) {
            const p = line.split(/:\s+/);
            if (p.length === 2) m[p[0]] = parseInt(p[1]);
        }
        if (m.MemTotal) {
            const used = m.MemTotal - (m.MemAvailable ?? m.MemFree);
            ram = used / m.MemTotal;
            ramUsedGiB = used / 1048576;
        }
    }
    Timer { interval: 2000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.sample() }

    Process {
        id: smi
        command: ["nvidia-smi", "--query-gpu=utilization.gpu,memory.used,memory.total", "--format=csv,noheader,nounits"]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim().split(/,\s*/).map(Number);
                if (p.length >= 3 && !isNaN(p[1]) && p[2] > 0) {
                    root.gpu = p[0] / 100;
                    root.vramUsedGiB = p[1] / 1024;
                    root.vramTotalGiB = p[2] / 1024;
                }
            }
        }
    }
    Timer { interval: 3000; running: true; repeat: true; triggeredOnStart: true; onTriggered: smi.running = true }

    component Meter: Row {
        id: meter
        property string label
        property string value
        property real level: 0
        property string detail: ""
        spacing: 7
        anchors.verticalCenter: parent.verticalCenter

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: meter.label
            font.family: Look.font; font.pixelSize: 10; font.weight: 650
            font.letterSpacing: 0.6
            color: Look.faint
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3
            Text {
                text: meter.value
                font.family: Look.font; font.pixelSize: 12; font.weight: 500
                font.features: { "tnum": 1 }
                color: hover.hovered ? Look.text : Look.dim
            }
            Rectangle {
                width: 34; height: 3; radius: 1.5
                color: Look.ink(0.08)
                Rectangle {
                    height: parent.height; radius: parent.radius
                    width: Math.max(2, parent.width * Math.max(0, Math.min(1, meter.level)))
                    color: meter.level > 0.85 ? Look.attention : Look.ink(0.38)
                    Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 300 } }
                }
            }
        }
        HoverHandler { id: hover }
    }

    Meter { label: "CPU"; value: Math.round(root.cpu * 100) + "%"; level: root.cpu }
    Meter { label: "RAM"; value: root.ramUsedGiB.toFixed(1) + "G"; level: root.ram }
    // GPU: video memory in use, e.g. "1.0/8G"; the meter is how full it is.
    Meter {
        visible: root.vramTotalGiB > 0
        label: "GPU"
        value: root.vramUsedGiB.toFixed(1) + "/" + Math.round(root.vramTotalGiB) + "G"
        level: root.vramUsedGiB / root.vramTotalGiB
    }
}
