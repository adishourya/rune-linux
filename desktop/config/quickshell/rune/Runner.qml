import QtQuick
import Quickshell.Io

// A process that answers the latest question only: asking while it's busy queues the question,
// replacing any queued before it. Used by the launcher and the file manager.
Process {
    id: runner
    property var next: null
    property string tag: ""
    signal answered(string tag, string text)
    function ask(cmd, t) { next = [cmd, t]; if (!running) Qt.callLater(go); }
    function go() {
        if (running || !next) return;
        command = next[0]; tag = next[1]; next = null;
        running = true;
    }
    stdout: StdioCollector { onStreamFinished: runner.answered(runner.tag, text) }
    onRunningChanged: if (!running) Qt.callLater(go)
}
