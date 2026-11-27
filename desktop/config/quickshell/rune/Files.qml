import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io

// Files: a file manager in yazi's shape and with yazi's keys, drawn natively. Three columns, the
// parent, the folder you're in and a preview of what's hovered, in runeterm's colours.
// `qs -c rune ipc call files toggle` (Super+E), or `open <path>`.
//
//   j k ↑ ↓  move        h ← ⌫  up a folder      l →  into a folder (or open a file)
//   gg G  top / bottom    ^d ^u  half a page      J K  scroll the preview
//   ↵ o  open (xdg-open)  O  open with a command you type
//   space  select         v  visual (select a run)    ^a  select all    esc  clear
//   y x  yank / cut       p  paste (a name taken gets _1)    P  paste over    Y X  forget the yank
//   d  trash              D  delete for good (both ask first)
//   a  new (a trailing / makes a folder)    r F2  rename    .  hidden files
//   / ?  find forward / back, n N  again    f  filter the folder    s S  jump: fuzzy, here / in ~
//   ,m ,M ,n ,N ,s ,S ,e ,E ,a ,A  sort by modified, natural, size, extension, alphabetical
//   cc cd cf cn  copy the path, the folder, the name, the name without its extension
//   gh gc gd gt  go home, ~/.config, ~/Downloads, /tmp     g␣  type a path
//   t  new tab   1–9  a tab   [ ]  prev / next   ^c  close the tab     q  close
//   ;  run a command here (detached; "$@" are the files)   :  run one and show what it printed
//   T  real yazi here, in ghostty      w  tasks      ~ F1  these keys
// Drag a row (with the rest of the selection) out to another app to copy it there.
//
// Folders are read by Qt's FolderListModel, which watches them, so changes show up by themselves;
// sorting is ours (folders first, natural order, as yazi). The preview comes from
// scripts/preview.sh, and pastes from scripts/fileop.sh, one at a time in the task queue.
Scope {
    id: root

    property bool open: false

    readonly property string home: Quickshell.env("HOME")
    // "yazi here" in a terminal (Ghostty if installed, else foot): runeterm can't be given a command.
    readonly property string termRun: Qt.resolvedUrl("scripts/term.sh").toString().replace("file://", "")
    readonly property string previewScript: Quickshell.shellPath("scripts/preview.sh")
    readonly property string fileopScript: Quickshell.shellPath("scripts/fileop.sh")
    readonly property string previews: Quickshell.cachePath("preview")
    readonly property string pickIndex: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/rune-files-pick"
    // What not to list in the fuzzy jump: caches, toolchains and build trees (as the launcher).
    readonly property var fdExcludes: [".git", "node_modules", ".cache", "target", ".rustup", ".cargo",
        ".npm", ".local/share/Trash", ".mozilla", "__pycache__", ".venv", ".local/share/Steam", ".steam", ".var"]

    // ---- state --------------------------------------------------------------------------------

    property var tabs: [home]               // each tab's folder
    property int tab: 0
    readonly property string cwd: tabs[tab] || home

    property bool showHidden: false
    property string sortBy: "natural"       // natural | alpha | mtime | size | ext
    property bool sortReverse: false
    property int sortStamp: 0               // bumped when the order changes, so listings re-sort

    property int cursor: 0
    // The name hovered in each folder visited, so going back lands where you were.
    property var cursors: ({})

    property var selected: ({})             // path -> true
    property bool visual: false
    property int visualFrom: 0
    property var yanked: ({})               // path -> true
    property bool yankCut: false

    property string filter: ""              // the current folder's filter (f), cleared on leaving
    property string findText: ""
    property bool findBack: false
    property string pending: ""             // a key waiting for its second: g, c or ,

    // What's on top: "" | prompt | confirm | help | output | tasks | pick
    property string overlay: ""
    property string promptKind: ""          // create | rename | find | filter | cd | open | shell | shellShow
    property string promptTitle: ""
    property string promptError: ""
    property var confirmAsk: null           // { title, items, run }
    property string message: ""             // a short note in the status line

    readonly property var rows: {
        const all = cur.rows;
        const f = filter.toLowerCase();
        return f ? all.filter(r => r.name.toLowerCase().includes(f)) : all;
    }
    readonly property var hovered: rows[Math.min(cursor, rows.length - 1)] ?? null

    onCwdChanged: { filter = ""; visual = false; }
    // (Only rows of this folder: for a moment after a cd the listing is still the last one's.)
    onCursorChanged: if (hovered && parentOf(hovered.path) === cwd) cursors[cwd] = hovered.name

    // ---- ipc ----------------------------------------------------------------------------------

    IpcHandler {
        target: "files"
        function toggle(): void { root.open = !root.open; }
        // A folder, or a file (opens its folder with it hovered).
        function open(path: string): void {
            root.open = true;
            if (path) root.resolverOpen(root.expand(path));
        }
        function close(): void { root.open = false; }
    }
    Process {
        id: resolver
        stdout: StdioCollector {
            onStreamFinished: {
                // "d/path" for a folder, "f/path" for anything else (shown in its folder).
                const out = text.trim();
                if (out.length < 2) return;
                if (out[0] === "d") root.cd(out.slice(1)); else root.reveal(out.slice(1));
            }
        }
    }

    // ---- paths --------------------------------------------------------------------------------

    function fileUrl(path) { return "file://" + path.split("/").map(encodeURIComponent).join("/"); }
    function parentOf(p) { if (p === "/") return ""; const i = p.lastIndexOf("/"); return i <= 0 ? "/" : p.slice(0, i); }
    function baseOf(p) { return p.slice(p.lastIndexOf("/") + 1); }
    function join(dir, name) { return dir === "/" ? "/" + name : dir + "/" + name; }
    function pretty(p) { return p === home ? "~" : p.startsWith(home + "/") ? "~" + p.slice(home.length) : p; }
    function expand(p) {
        p = p.trim();
        if (p === "~") return home;
        if (p.startsWith("~/")) return home + p.slice(1);
        if (!p.startsWith("/")) return join(cwd, p);
        return p;
    }
    function normal(p) {
        const out = [];
        for (const part of p.split("/")) {
            if (part === "" || part === ".") continue;
            if (part === "..") out.pop(); else out.push(part);
        }
        return "/" + out.join("/");
    }
    function human(n) {
        if (n === undefined || n === null || n === "") return "";
        n = Number(n);
        const u = ["B", "K", "M", "G", "T"];
        let i = 0;
        while (n >= 1024 && i < u.length - 1) { n /= 1024; i++; }
        return (i === 0 ? n : n.toFixed(n < 10 ? 1 : 0)) + u[i];
    }
    function when(d) {
        if (!d) return "";
        const pad = x => String(x).padStart(2, "0");
        return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()) + " "
            + pad(d.getHours()) + ":" + pad(d.getMinutes());
    }

    // ---- moving about -------------------------------------------------------------------------

    function cd(path, hover) {
        path = normal(path);
        if (hover) cursors[path] = hover;
        if (path === cwd) { settleCursor(); return; }
        const t = tabs.slice();
        t[tab] = path;
        tabs = t;
    }
    // Go to the folder a path is in, with it hovered.
    function reveal(path) { cd(parentOf(path) || "/", baseOf(path)); }
    function leave() { if (cwd !== "/") cd(parentOf(cwd), baseOf(cwd)); }
    function enter() {
        const h = hovered;
        if (!h) return;
        if (h.dir) cd(h.path); else openPaths([h.path]);
    }
    function move(by) { if (rows.length) cursor = Math.max(0, Math.min(rows.length - 1, cursor + by)); }
    function to(i) { if (rows.length) cursor = Math.max(0, Math.min(rows.length - 1, i)); }
    // After a listing changes: the remembered name, if it's still there, else the same place.
    function settleCursor() {
        const name = cursors[cwd];
        const i = name !== undefined ? rows.findIndex(r => r.name === name) : -1;
        cursor = i >= 0 ? i : Math.max(0, Math.min(rows.length - 1, cursor));
    }
    onRowsChanged: settleCursor()

    function find(next) {
        const q = findText.toLowerCase();
        if (!q || !rows.length) return;
        const n = rows.length, back = next ? findBack : !findBack;
        for (let k = 1; k <= n; k++) {
            const i = ((back ? cursor - k : cursor + k) % n + n) % n;
            if (rows[i].name.toLowerCase().includes(q)) { cursor = i; return; }
        }
        message = "Nothing called “" + findText + "” here";
    }
    // As you type: the first match from where you are, this row included.
    function findLive() {
        const q = findText.toLowerCase();
        if (!q) return;
        const n = rows.length;
        for (let k = 0; k < n; k++) {
            const i = ((findBack ? cursor - k : cursor + k) % n + n) % n;
            if (rows[i].name.toLowerCase().includes(q)) { cursor = i; return; }
        }
    }

    // ---- tabs ---------------------------------------------------------------------------------

    function newTab() { const t = tabs.slice(); t.splice(tab + 1, 0, cwd); tabs = t; tab = tab + 1; }
    function goTab(i) { if (i >= 0 && i < tabs.length) tab = i; }
    function closeTab() {
        if (tabs.length === 1) { open = false; return; }
        const t = tabs.slice(); t.splice(tab, 1);
        const i = Math.min(tab, t.length - 1);
        tab = 0; tabs = t; tab = i;
    }

    // ---- selection ----------------------------------------------------------------------------

    function isMarked(i, path) {
        if (selected[path]) return true;
        return visual && i >= Math.min(visualFrom, cursor) && i <= Math.max(visualFrom, cursor);
    }
    function commitVisual() {
        if (!visual) return;
        const s = Object.assign({}, selected);
        for (let i = Math.min(visualFrom, cursor); i <= Math.max(visualFrom, cursor); i++)
            if (rows[i]) s[rows[i].path] = true;
        selected = s;
        visual = false;
    }
    function toggleSelect() {
        const h = hovered;
        if (!h) return;
        const s = Object.assign({}, selected);
        if (s[h.path]) delete s[h.path]; else s[h.path] = true;
        selected = s;
        move(1);
    }
    function selectAll() {
        const s = Object.assign({}, selected);
        const all = rows.every(r => s[r.path]);
        for (const r of rows) { if (all) delete s[r.path]; else s[r.path] = true; }
        selected = s;
    }
    readonly property int selectedCount: Object.keys(selected).length
    // What an action is about: the selection (with a visual run), else the hovered row.
    function targets() {
        commitVisual();
        const s = Object.keys(selected);
        return s.length ? s : hovered ? [hovered.path] : [];
    }
    function clearSelection() { selected = {}; visual = false; }

    // ---- actions ------------------------------------------------------------------------------

    function openPaths(paths) {
        for (const p of paths) Quickshell.execDetached(["xdg-open", p]);
    }
    function yank(cut) {
        const t = targets();
        if (!t.length) return;
        const y = {};
        for (const p of t) y[p] = true;
        yanked = y;
        yankCut = cut;
        clearSelection();
        message = (cut ? "Cut " : "Yanked ") + t.length + (t.length === 1 ? " item" : " items");
    }
    function paste(force) {
        const src = Object.keys(yanked);
        if (!src.length) { message = "Nothing yanked"; return; }
        enqueue((yankCut ? "Move " : "Copy ") + src.length + " → " + pretty(cwd),
                ["sh", fileopScript, yankCut ? "mv" : "cp", force ? "force" : "keep", cwd, ...src]);
        if (yankCut) yanked = {};
    }
    function remove(forGood) {
        const t = targets();
        if (!t.length) return;
        ask((forGood ? "Delete for good " : "Move to the trash ") + (t.length === 1 ? "this?" : t.length + " items?"), t, () => {
            enqueue((forGood ? "Delete " : "Trash ") + t.length,
                    forGood ? ["rm", "-rf", "--", ...t] : ["gio", "trash", "--", ...t]);
            clearSelection();
        });
    }
    function copyPath(what) {
        const h = hovered;
        const t = targets().map(p => what === "c" ? p
            : what === "d" ? parentOf(p)
            : what === "f" ? baseOf(p)
            : baseOf(p).replace(/(.)\.[^.]*$/, "$1"));
        if (!t.length && what !== "d") return;
        const text = t.length ? t.join("\n") : cwd;
        Quickshell.execDetached(["wl-copy", "--", text]);
        message = "Copied " + (t.length === 1 ? "“" + text + "”" : t.length + " lines");
    }
    function setSort(c) {
        const by = { m: "mtime", n: "natural", s: "size", e: "ext", a: "alpha" }[c.toLowerCase()];
        if (!by) return;
        sortBy = by;
        sortReverse = c !== c.toLowerCase();
        sortStamp++;
        message = "Sorted by " + ({ mtime: "modified", natural: "name", size: "size", ext: "extension", alpha: "name (a–z)" })[by]
            + (sortReverse ? ", reversed" : "");
    }
    function openYazi() {
        Quickshell.execDetached({ command: [termRun, "yazi", cwd], workingDirectory: cwd });
    }
    function runShell(cmd, show) {
        const args = targets();
        if (show) {
            shellOut.text = "";
            shellOut.title = cmd;
            shell.command = ["sh", "-c", cmd + " 2>&1", "sh", ...args];
            shell.workingDirectory = cwd;
            shell.running = true;
            overlay = "output";
        } else {
            Quickshell.execDetached({ command: ["sh", "-c", cmd, "sh", ...args], workingDirectory: cwd });
        }
    }

    // ---- the task queue -----------------------------------------------------------------------

    property var tasks: []                  // [{ label, command }], the first is running
    property string taskError: ""
    function enqueue(label, command) {
        tasks = tasks.concat([{ label: label, command: command }]);
        if (!worker.running) Qt.callLater(nextTask);
    }
    function nextTask() {
        if (worker.running || !tasks.length) return;
        worker.label = tasks[0].label;
        worker.command = tasks[0].command;
        worker.running = true;
    }
    Process {
        id: worker
        property string label: ""
        stderr: StdioCollector { id: workerErr }
        onExited: (code) => {
            if (code !== 0) {
                const lines = workerErr.text.trim().split("\n");
                root.taskError = worker.label + ": " + (lines[lines.length - 1] || "failed (" + code + ")");
            }
            root.tasks = root.tasks.slice(1);
            Qt.callLater(root.nextTask);
        }
    }

    Process {
        id: shell
        stdout: StdioCollector { onStreamFinished: shellOut.text = text || "(nothing)" }
    }
    QtObject { id: shellOut; property string text: ""; property string title: "" }

    // ---- prompts ------------------------------------------------------------------------------

    function prompt(kind, title, text, selectTo) {
        promptKind = kind;
        promptTitle = title;
        promptError = "";
        overlay = "prompt";
        promptInput.text = text || "";
        promptInput.select(0, selectTo === undefined ? 0 : selectTo);
        if (selectTo === undefined) promptInput.cursorPosition = promptInput.text.length;
        promptInput.forceActiveFocus();
    }
    function closeOverlay() {
        overlay = "";
        keys.forceActiveFocus();
    }
    function ask(title, items, run) {
        confirmAsk = { title: title, items: items, run: run };
        overlay = "confirm";
        keys.forceActiveFocus();
    }

    function promptEdited(text) {
        promptError = "";
        if (promptKind === "find") { findText = text; findLive(); }
        else if (promptKind === "filter") filter = text;
    }
    function promptCancel() {
        if (promptKind === "filter") filter = "";
        closeOverlay();
    }
    function promptAccept(text) {
        const k = promptKind;
        if (k === "find" || k === "filter") { closeOverlay(); return; }
        if (k === "cd") { closeOverlay(); if (text.trim()) resolverOpen(expand(text)); return; }
        if (k === "open") { closeOverlay(); if (text.trim()) runShell(text.trim() + " \"$@\"", false); return; }
        if (k === "shell" || k === "shellShow") { closeOverlay(); if (text.trim()) runShell(text, k === "shellShow"); return; }
        if (k === "create" || k === "rename") {
            const name = text.trim();
            if (!name || name === "." || name === "..") { promptError = "It needs a name"; return; }
            if (k === "rename" && name.includes("/")) { promptError = "A name can't have a / in it"; return; }
            const dir = name.endsWith("/");
            const target = join(cwd, dir ? name.slice(0, -1) : name);
            const from = k === "rename" ? hovered.path : "";
            fsop.after = name.replace(/\/.*$/, "");
            fsop.command = k === "rename"
                ? ["sh", "-c", "[ -e \"$2\" ] && { echo 'Something by that name is already there'; exit; }; mv -n -- \"$1\" \"$2\" 2>&1 && echo ok", "sh", from, target]
                : ["sh", "-c", "[ -e \"$1\" ] && { echo 'Something by that name is already there'; exit; }; "
                   + (dir ? "mkdir -p -- \"$1\"" : "mkdir -p -- \"$(dirname -- \"$1\")\" && touch -- \"$1\"") + " 2>&1 && echo ok", "sh", target];
            fsop.running = true;
        }
    }
    function resolverOpen(p) {
        resolver.command = ["sh", "-c", "p=$(realpath -m -- \"$1\") && if [ -d \"$p\" ]; then echo \"d$p\"; else echo \"f$p\"; fi", "sh", p];
        resolver.running = true;
    }
    // Create and rename: the answer is "ok", else what went wrong (shown in the prompt).
    Process {
        id: fsop
        property string after: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const out = text.trim().split("\n").pop();
                if (out !== "ok") { root.promptError = out.replace(/^(mv|mkdir|touch): /, "") || "That didn't work"; return; }
                root.cursors[root.cwd] = fsop.after;
                root.closeOverlay();
                root.settleCursor();
            }
        }
    }

    // ---- fuzzy jump (s / S) -------------------------------------------------------------------

    property string pickBase: ""
    property var picks: []
    property int pickCursor: 0
    function startPick(base) {
        pickBase = base;
        picks = [];
        pickCursor = 0;
        overlay = "pick";
        pickInputItem.text = "";
        pickInputItem.forceActiveFocus();
        pickList.command = ["sh", "-c", "fd -H -t f -t d " + fdExcludes.map(e => "-E '" + e + "'").join(" ")
            + " --base-directory \"$1\" > \"$2.part\" && mv \"$2.part\" \"$2\"", "sh", base, pickIndex];
        pickList.running = true;
    }
    function pickQuery() {
        const q = pickInputItem.text.trim();
        pickRun.ask(["sh", "-c", (q ? "fzf --filter \"$1\" < \"$2\"" : "cat \"$2\"") + " | head -n 200", "sh", q, pickIndex], q);
    }
    Process { id: pickList; onExited: root.pickQuery() }
    Runner {
        id: pickRun
        onAnswered: (tag, text) => {
            if (tag !== pickInputItem.text.trim()) return;
            root.picks = text.split("\n").filter(l => l !== "");
            root.pickCursor = 0;
        }
    }
    function pickAccept() {
        const p = picks[pickCursor];
        closeOverlay();
        if (!p) return;
        const full = join(pickBase, p.replace(/\/$/, ""));
        if (p.endsWith("/")) cd(full); else reveal(full);
    }

    // ---- sorting ------------------------------------------------------------------------------

    // Names split into runs of digits and the rest, so "file10" comes after "file9".
    function chunks(s) { return (s.toLowerCase().match(/\d+|\D+/g) || []).map(c => /^\d/.test(c) ? Number(c) : c); }
    function natural(a, b) {
        const x = a.k, y = b.k;
        for (let i = 0; i < Math.min(x.length, y.length); i++) {
            const p = x[i], q = y[i];
            if (p === q) continue;
            const pn = typeof p === "number", qn = typeof q === "number";
            if (pn && qn) return p - q;
            if (pn !== qn) return pn ? -1 : 1;
            return p < q ? -1 : 1;
        }
        return x.length - y.length || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0);
    }
    function compare(a, b) {
        if (a.dir !== b.dir) return a.dir ? -1 : 1;
        let c = 0;
        if (sortBy === "mtime") c = a.mtime - b.mtime;
        else if (sortBy === "size") c = a.size - b.size;
        else if (sortBy === "ext") c = a.ext < b.ext ? -1 : a.ext > b.ext ? 1 : 0;
        else if (sortBy === "alpha") { const x = a.name.toLowerCase(), y = b.name.toLowerCase(); c = x < y ? -1 : x > y ? 1 : 0; }
        if (c === 0) c = natural(a, b);
        return sortReverse ? -c : c;
    }

    // A folder's listing, kept up to date: rows of { name, path, dir, size, mtime, date, ext, hidden }.
    component Listing: QtObject {
        id: listing
        property string dir: ""
        property var rows: []
        property bool ready: false
        property int stamp: root.sortStamp
        property bool hidden: root.showHidden
        onStampChanged: rebuild()
        onDirChanged: { rows = []; ready = false; }
        property FolderListModel model: FolderListModel {
            folder: listing.dir ? root.fileUrl(listing.dir) : ""
            showDirsFirst: false
            showDotAndDotDot: false
            showHidden: listing.hidden
            showOnlyReadable: false
            sortField: FolderListModel.Unsorted
            onStatusChanged: settle.restart()
            onCountChanged: settle.restart()
        }
        property Timer settle: Timer { interval: 20; onTriggered: listing.rebuild() }
        function rebuild() {
            const m = model;
            if (!dir || m.status !== FolderListModel.Ready) return;
            // Just after the folder changes the model can still hold the last one's files.
            if (m.count && root.parentOf(m.get(0, "filePath")) !== dir) { settle.restart(); return; }
            const out = [];
            for (let i = 0; i < m.count; i++) {
                const name = m.get(i, "fileName");
                const isDir = m.get(i, "fileIsDir");
                const date = m.get(i, "fileModified");
                const dot = name.lastIndexOf(".");
                out.push({ name: name, path: root.join(dir, name), dir: isDir, size: isDir ? 0 : m.get(i, "fileSize"),
                           date: date, mtime: date ? date.getTime() : 0,
                           ext: !isDir && dot > 0 ? name.slice(dot + 1).toLowerCase() : "",
                           hidden: name.startsWith("."), k: root.chunks(name) });
            }
            out.sort(root.compare);
            rows = out;
            ready = true;
        }
    }

    Listing { id: cur; dir: root.cwd }
    Listing { id: par; dir: root.parentOf(root.cwd) }
    Listing { id: peekDir; dir: root.hovered && root.hovered.dir ? root.hovered.path : "" }

    // ---- preview ------------------------------------------------------------------------------

    readonly property var imageExts: ["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "ico", "tif", "tiff", "avif", "jxl"]
    readonly property bool hoveredImage: !!hovered && !hovered.dir && imageExts.includes(hovered.ext)
    // What preview.sh said of the hovered path: { path, mime, size, modified, thumb, perms, lines }.
    property var peeked: ({})
    readonly property bool peekFresh: !!hovered && peeked.path === hovered.path

    onHoveredChanged: peekLater.restart()
    Timer {
        id: peekLater
        interval: 50
        onTriggered: {
            const h = root.hovered;
            if (h && h.path !== root.peeked.path)
                peek.ask(["sh", root.previewScript, h.path, root.previews, Qt.md5(h.path)], h.path);
        }
    }
    Runner {
        id: peek
        onAnswered: (tag, text) => {
            const cut = text.indexOf("\n---\n");
            const head = (cut < 0 ? text : text.slice(0, cut)).split("\n");
            const body = cut < 0 ? "" : text.slice(cut + 5);
            root.peeked = { path: tag, mime: head[0] || "", size: head[1] || "", modified: head[2] || "",
                            thumb: head[3] || "", perms: head[4] || "", lines: body.replace(/\n$/, "") };
        }
    }

    // A Nerd Font glyph for a row (as yazi draws them), and its colour.
    readonly property string glyphFont: "BlexMono Nerd Font"
    function kindOf(r) {
        if (r.dir) return "dir";
        const e = r.ext;
        if (imageExts.includes(e)) return "image";
        if (["mp4", "mkv", "webm", "mov", "avi", "m4v"].includes(e)) return "video";
        if (["mp3", "flac", "ogg", "opus", "wav", "m4a"].includes(e)) return "audio";
        if (e === "pdf") return "pdf";
        if (["zip", "tar", "gz", "xz", "zst", "bz2", "7z", "rar", "deb", "rpm"].includes(e)) return "archive";
        if (["sh", "zsh", "bash", "fish", "py", "js", "ts", "rs", "c", "h", "cpp", "go", "lua", "qml",
             "json", "toml", "yaml", "yml", "html", "css", "kdl", "nix", "typ"].includes(e)) return "code";
        if (["md", "txt", "rst", "org", "log"].includes(e)) return "text";
        return "file";
    }
    function glyphFor(r) {
        return ({ dir: "\uf07b", image: "\uf1c5", video: "\uf1c8", audio: "\uf1c7", pdf: "\uf1c1",
                  archive: "\uf1c6", code: "\uf1c9", text: "\uf15c", file: "\uf15b" })[kindOf(r)];
    }
    function glyphColor(r) {
        const k = kindOf(r);
        return k === "dir" ? Qt.lighter(Look.accent, 1.35)
             : k === "image" || k === "video" ? "#c79bf2"
             : k === "audio" ? "#f2c879"
             : k === "pdf" ? "#f28b82"
             : k === "archive" ? Look.attention
             : k === "code" ? Look.busy
             : Look.dim;
    }

    // ---- dragging out -------------------------------------------------------------------------

    // A real Wayland drag of the file URIs (the selection, if the row is in it), so another app
    // takes them as files.
    function dragOut(item, path) {
        const paths = selected[path] ? Object.keys(selected) : [path];
        item.Drag.dragType = Drag.None;
        item.Drag.supportedActions = Qt.CopyAction;
        item.Drag.mimeData = { "text/uri-list": paths.map(fileUrl).join("\r\n") + "\r\n", "text/plain": paths.join("\n") };
        item.Drag.active = true;
        item.Drag.startDrag(Qt.CopyAction);
        item.Drag.active = false;
    }

    // ---- keys ---------------------------------------------------------------------------------

    function key(e) {
        const ctrl = e.modifiers & Qt.ControlModifier;
        const t = e.text;
        message = "";

        if (overlay === "confirm") {
            if (t === "y" || t === "Y" || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { const a = confirmAsk; closeOverlay(); a.run(); }
            else if (t === "n" || t === "N" || t === "q" || e.key === Qt.Key_Escape) closeOverlay();
            return;
        }
        if (overlay === "help" || overlay === "output" || overlay === "tasks") {
            if (overlay === "output" && (t === "j" || e.key === Qt.Key_Down)) outputFlick.flick(0, -800);
            else if (overlay === "output" && (t === "k" || e.key === Qt.Key_Up)) outputFlick.flick(0, 800);
            else closeOverlay();
            return;
        }

        if (pending) {
            const p = pending;
            pending = "";
            if (e.key === Qt.Key_Escape) return;
            if (p === "g") {
                if (t === "g") to(0);
                else if (t === "h") cd(home);
                else if (t === "c") cd(home + "/.config");
                else if (t === "d") cd(home + "/Downloads");
                else if (t === "t") cd("/tmp");
                else if (t === " ") prompt("cd", "Go to", pretty(cwd) + "/");
            } else if (p === "c") {
                if ("cdfn".includes(t) && t) copyPath(t);
            } else if (p === ",") {
                setSort(t);
            }
            return;
        }

        if (ctrl) {
            if (e.key === Qt.Key_D) move(Math.floor(current.visibleRows / 2));
            else if (e.key === Qt.Key_U) move(-Math.floor(current.visibleRows / 2));
            else if (e.key === Qt.Key_F) move(current.visibleRows);
            else if (e.key === Qt.Key_B) move(-current.visibleRows);
            else if (e.key === Qt.Key_A) selectAll();
            else if (e.key === Qt.Key_C) closeTab();
            else if (e.key === Qt.Key_R) { const s = {}; for (const r of rows) if (!selected[r.path]) s[r.path] = true; selected = s; }
            return;
        }

        switch (e.key) {
        case Qt.Key_Down: move(1); return;
        case Qt.Key_Up: move(-1); return;
        case Qt.Key_Left: case Qt.Key_Backspace: leave(); return;
        case Qt.Key_Right: enter(); return;
        case Qt.Key_Return: case Qt.Key_Enter: { const h = hovered; if (h && h.dir && !selectedCount) cd(h.path); else openPaths(targets()); return; }
        case Qt.Key_Home: to(0); return;
        case Qt.Key_End: to(rows.length - 1); return;
        case Qt.Key_PageDown: move(current.visibleRows); return;
        case Qt.Key_PageUp: move(-current.visibleRows); return;
        case Qt.Key_F1: overlay = "help"; return;
        case Qt.Key_F2: startRename(); return;
        case Qt.Key_Escape:
            if (visual) commitVisual();
            else if (selectedCount) clearSelection();
            else if (filter) filter = "";
            else if (Object.keys(yanked).length) yanked = {};
            return;
        case Qt.Key_Tab: goTab((tab + 1) % tabs.length); return;
        }

        switch (t) {
        case "j": move(1); break;
        case "k": move(-1); break;
        case "h": leave(); break;
        case "l": enter(); break;
        case "G": to(rows.length - 1); break;
        case "H": move(-current.visibleRows); break;
        case "L": move(current.visibleRows); break;
        case "J": previewPane.scroll(1); break;
        case "K": previewPane.scroll(-1); break;
        case "g": case "c": case ",": pending = t; break;
        case "o": openPaths(targets()); break;
        case "O": prompt("open", "Open with (a command; the files follow)", ""); break;
        case " ": toggleSelect(); break;
        case "v": case "V":
            if (visual) commitVisual();
            else { visual = true; visualFrom = cursor; }
            break;
        case "y": yank(false); break;
        case "x": yank(true); break;
        case "Y": case "X": yanked = {}; message = "Forgot the yank"; break;
        case "p": paste(false); break;
        case "P": paste(true); break;
        case "d": remove(false); break;
        case "D": remove(true); break;
        case "a": prompt("create", "New (end with / for a folder)", ""); break;
        case "r": startRename(); break;
        case ".": showHidden = !showHidden; message = showHidden ? "Showing hidden files" : "Hiding hidden files"; break;
        case "/": findBack = false; findText = ""; prompt("find", "Find", ""); break;
        case "?": findBack = true; findText = ""; prompt("find", "Find backwards", ""); break;
        case "n": find(true); break;
        case "N": find(false); break;
        case "f": prompt("filter", "Filter", filter); break;
        case "s": startPick(cwd); break;
        case "S": startPick(home); break;
        case "t": newTab(); break;
        case "[": goTab((tab - 1 + tabs.length) % tabs.length); break;
        case "]": goTab((tab + 1) % tabs.length); break;
        case "q": open = false; break;
        case ";": prompt("shell", "Run here (\"$@\" are the files)", ""); break;
        case ":": prompt("shellShow", "Run here and show the output", ""); break;
        case "T": openYazi(); break;
        case "w": overlay = "tasks"; break;
        case "~": overlay = "help"; break;
        case "-": leave(); break;
        default:
            if (t >= "1" && t <= "9" && t.length === 1) goTab(Number(t) - 1);
        }
    }
    function startRename() {
        const h = hovered;
        if (!h) return;
        const dot = h.name.lastIndexOf(".");
        prompt("rename", "Rename", h.name, !h.dir && dot > 0 ? dot : h.name.length);
    }

    // ---- the window ---------------------------------------------------------------------------

    // Type and rows grow with the screen as the launcher's do: 1 at 1100px tall, at most 1.6.
    readonly property real u: Math.max(1, Math.min(1.6, (win.focused ? win.focused.height : 1100) / 1100))
    readonly property int fontPx: Math.round(15 * u)      // the launcher's row titles
    readonly property int rowH: Math.round(fontPx * 1.9)
    readonly property string mono: "monospace"

    // A row in a column.
    component Entry: Item {
        id: entry
        required property var modelData
        required property int index
        property bool current: false
        property bool active: false          // the column you're in
        property bool marked: false
        property bool showSize: false
        signal clicked()
        signal doubleClicked()
        height: root.rowH

        readonly property bool yankedHere: !!root.yanked[modelData.path]

        Rectangle {
            anchors { fill: parent; leftMargin: 4; rightMargin: 4; topMargin: 1; bottomMargin: 1 }
            radius: 6
            color: entry.current ? (entry.active ? Look.tint(Look.accent, 0.28) : Look.ink(0.07))
                 : hover.containsMouse ? Look.ink(0.03) : "transparent"
        }
        // Selected rows (and yanked ones) are marked on the left, as yazi does.
        Rectangle {
            visible: entry.marked || entry.yankedHere
            anchors { left: parent.left; leftMargin: 4; verticalCenter: parent.verticalCenter }
            width: 3; height: root.rowH - 8; radius: 1.5
            color: entry.marked ? Look.accent : root.yankCut ? Look.attention : Look.busy
        }
        Text {
            id: icon
            anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
            width: Math.round(root.fontPx * 1.2)
            horizontalAlignment: Text.AlignHCenter
            text: root.glyphFor(entry.modelData)
            font.family: root.glyphFont; font.pixelSize: root.fontPx + 1
            color: root.glyphColor(entry.modelData)
            opacity: entry.modelData.hidden ? 0.55 : 1
        }
        Text {
            anchors { left: icon.right; leftMargin: 8; right: size.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            text: entry.modelData.name
            elide: Text.ElideMiddle
            font.family: Look.font; font.pixelSize: root.fontPx
            font.weight: entry.modelData.dir ? 600 : 400
            color: entry.marked ? Look.accent
                 : entry.modelData.dir ? Qt.lighter(Look.accent, 1.35)
                 : entry.modelData.hidden ? Look.dim : Look.text
        }
        Text {
            id: size
            anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
            visible: entry.showSize && !entry.modelData.dir
            width: visible ? implicitWidth : 0
            text: root.human(entry.modelData.size)
            font.family: Look.font; font.pixelSize: root.fontPx - 2
            color: Look.faint
        }

        MouseArea {
            id: hover
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton
            property point at
            property bool dragged: false
            onPressed: m => { at = Qt.point(m.x, m.y); dragged = false; }
            onPositionChanged: m => {
                if (pressed && !dragged && Math.hypot(m.x - at.x, m.y - at.y) > 8) {
                    dragged = true;
                    root.dragOut(entry, entry.modelData.path);
                }
            }
            onClicked: if (!dragged) entry.clicked()
            onDoubleClicked: entry.doubleClicked()
        }
    }

    // A column of rows.
    component Pane: ListView {
        id: pane
        property bool active: false
        property bool sizes: false
        readonly property int visibleRows: Math.max(1, Math.floor(height / root.rowH))
        signal picked(int i, var row)
        signal opened(int i, var row)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        highlightFollowsCurrentItem: false
        currentIndex: -1
        onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
        onCountChanged: if (currentIndex >= 0) Qt.callLater(() => positionViewAtIndex(currentIndex, ListView.Contain))
        delegate: Entry {
            width: pane.width
            current: index === pane.currentIndex
            active: pane.active
            showSize: pane.sizes
            marked: pane.active && root.isMarked(index, modelData.path)
            onClicked: pane.picked(index, modelData)
            onDoubleClicked: pane.opened(index, modelData)
        }
    }

    component Box: Rectangle {
        anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
        radius: Look.windowRadius
        color: Look.surface1
        border.color: Look.ink(0.09)
        border.width: 1
        MouseArea { anchors.fill: parent }   // a click inside doesn't close it
    }
    component Title: Text {
        font.family: Look.font; font.pixelSize: root.fontPx; font.weight: 600
        color: Look.text
    }
    component Hint: Text {
        font.family: Look.font; font.pixelSize: root.fontPx - 2
        color: Look.faint
    }

    FloatingWindow {
        id: win
        visible: root.open
        title: "Files — " + root.pretty(root.cwd)
        // 72% × 78% of the screen in focus when it opens (sway floats and centres it, rules.conf).
        readonly property var focused: Quickshell.screens.find(s => s.name === Wm.focusedScreen) ?? Quickshell.screens[0]
        implicitWidth: Math.round((focused ? focused.width : 1600) * 0.72)
        implicitHeight: Math.round((focused ? focused.height : 1000) * 0.78)
        color: Look.window

        onVisibleChanged: if (!visible) root.open = false; else keys.forceActiveFocus()

        Item {
            id: keys
            anchors.fill: parent
            focus: true
            Keys.onPressed: e => { root.key(e); e.accepted = true; }

            // ---- header: where you are, and the tabs ----
            Item {
                id: header
                anchors { top: parent.top; left: parent.left; right: parent.right }
                height: Math.round(root.fontPx * 2.8)

                Row {
                    id: crumbs
                    anchors { left: parent.left; leftMargin: 14; right: tabRow.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    spacing: 2
                    clip: true
                    Repeater {
                        model: {
                            const p = root.pretty(root.cwd);
                            const parts = p.split("/").filter((x, i) => x !== "" || i === 0);
                            const out = [];
                            let path = p.startsWith("~") ? root.home : "";
                            for (let i = 0; i < parts.length; i++) {
                                const part = parts[i];
                                if (i === 0 && part === "~") { out.push({ label: "~", path: root.home }); continue; }
                                if (i === 0 && part === "") { out.push({ label: "/", path: "/" }); path = ""; continue; }
                                path = path + "/" + part;
                                out.push({ label: part, path: path });
                            }
                            return out;
                        }
                        delegate: Row {
                            required property var modelData
                            required property int index
                            spacing: 2
                            Text {
                                visible: index > 0 && modelData.label !== "/"
                                text: "/"
                                font.family: Look.font; font.pixelSize: root.fontPx + 1
                                color: Look.faint
                            }
                            Text {
                                text: modelData.label
                                font.family: Look.font; font.pixelSize: root.fontPx + 1
                                font.weight: modelData.path === root.cwd ? 650 : 450
                                color: modelData.path === root.cwd ? Look.accent : crumbHover.containsMouse ? Look.text : Look.dim
                                MouseArea {
                                    id: crumbHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.cd(modelData.path)
                                }
                            }
                        }
                    }
                }

                Row {
                    id: tabRow
                    anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    visible: root.tabs.length > 1
                    Repeater {
                        model: root.tabs
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            readonly property bool on: index === root.tab
                            height: Math.round(root.fontPx * 1.7)
                            width: tabText.implicitWidth + 18
                            radius: height / 2
                            color: on ? Look.tint(Look.accent, 0.25) : Look.surface3
                            Text {
                                id: tabText
                                anchors.centerIn: parent
                                text: (index + 1) + " " + (root.baseOf(modelData) || "/")
                                font.family: Look.font; font.pixelSize: root.fontPx - 1
                                color: parent.on ? Look.text : Look.dim
                            }
                            MouseArea { anchors.fill: parent; onClicked: root.goTab(index) }
                        }
                    }
                }
            }

            // ---- the three columns ----
            Item {
                id: body
                anchors { top: header.bottom; bottom: footer.top; left: parent.left; right: parent.right }
                readonly property real unit: width / 8

                Pane {
                    id: parentPane
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                    width: Math.round(body.unit)
                    model: par.rows
                    currentIndex: par.rows.findIndex(r => r.path === root.cwd)
                    onPicked: (i, row) => { if (row.dir) root.cd(row.path); else root.reveal(row.path); }
                }
                Rectangle { x: parentPane.width; width: 1; height: parent.height; color: Look.ink(0.06) }

                Item {
                    id: currentBox
                    x: parentPane.width + 1
                    width: Math.round(body.unit * 4)
                    height: parent.height
                    Pane {
                        id: current
                        anchors.fill: parent
                        active: true
                        sizes: true
                        model: root.rows
                        currentIndex: root.rows.length ? root.cursor : -1
                        onPicked: (i, row) => { root.cursor = i; }
                        onOpened: (i, row) => { root.cursor = i; if (row.dir) root.cd(row.path); else root.openPaths([row.path]); }
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: cur.ready && root.rows.length === 0
                        text: root.filter ? "Nothing matches “" + root.filter + "”" : "Empty"
                        font.family: Look.font; font.pixelSize: root.fontPx
                        color: Look.faint
                    }
                }
                Rectangle { x: currentBox.x + currentBox.width; width: 1; height: parent.height; color: Look.ink(0.06) }

                // ---- the preview ----
                Item {
                    id: previewPane
                    x: currentBox.x + currentBox.width + 1
                    width: parent.width - x
                    height: parent.height
                    clip: true

                    function scroll(dir) {
                        if (peekDirPane.visible) peekDirPane.contentY = Math.max(0, Math.min(peekDirPane.contentHeight - peekDirPane.height, peekDirPane.contentY + dir * root.rowH * 5));
                        else textFlick.contentY = Math.max(0, Math.min(textFlick.contentHeight - textFlick.height, textFlick.contentY + dir * 80));
                    }

                    // A folder: its listing.
                    Pane {
                        id: peekDirPane
                        anchors.fill: parent
                        visible: !!root.hovered && root.hovered.dir
                        model: peekDir.rows
                        currentIndex: {
                            const name = root.hovered && root.hovered.dir ? root.cursors[root.hovered.path] : undefined;
                            const i = name !== undefined ? peekDir.rows.findIndex(r => r.name === name) : -1;
                            return peekDir.rows.length ? Math.max(0, i) : -1;
                        }
                        onPicked: (i, row) => { root.cd(root.hovered.path, row.name); }
                        onOpened: (i, row) => { if (row.dir) root.cd(row.path); else root.openPaths([row.path]); }
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: peekDirPane.visible && peekDir.ready && peekDir.rows.length === 0
                        text: "Empty"
                        font.family: Look.font; font.pixelSize: root.fontPx
                        color: Look.faint
                    }

                    // An image, or a PDF's / video's thumbnail; and below, what it is.
                    Item {
                        id: picture
                        anchors { fill: parent; margins: 14; bottomMargin: info.height + 22 }
                        readonly property string src: root.hoveredImage ? root.fileUrl(root.hovered.path)
                            : root.peekFresh && root.peeked.thumb ? root.fileUrl(root.peeked.thumb) : ""
                        visible: !peekDirPane.visible && src !== ""
                        Image {
                            id: img
                            anchors.fill: parent
                            source: picture.visible ? picture.src : ""
                            sourceSize.width: Math.min(2400, picture.width * 2)
                            sourceSize.height: Math.min(2400, picture.height * 2)
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            cache: false
                            smooth: true
                            mipmap: true
                        }
                    }

                    // Text: its first lines.
                    Flickable {
                        id: textFlick
                        anchors { fill: parent; margins: 14; bottomMargin: info.height + 22 }
                        visible: !peekDirPane.visible && picture.src === "" && root.peekFresh && root.peeked.lines !== ""
                        contentHeight: textBody.implicitHeight
                        contentWidth: width
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        Text {
                            id: textBody
                            width: textFlick.width
                            text: textFlick.visible ? root.peeked.lines : ""
                            textFormat: Text.PlainText
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            font.family: root.mono; font.pixelSize: root.fontPx - 1
                            lineHeight: 1.15
                            color: Look.dim
                        }
                    }

                    // Anything else: its glyph, large.
                    Text {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: -info.height / 2
                        visible: !peekDirPane.visible && !picture.visible && !textFlick.visible && !!root.hovered
                        text: root.hovered ? root.glyphFor(root.hovered) : ""
                        font.family: root.glyphFont; font.pixelSize: Math.round(88 * root.u)
                        color: root.hovered ? root.glyphColor(root.hovered) : Look.dim
                        opacity: 0.7
                    }

                    // What it is: type, size and date.
                    Column {
                        id: info
                        visible: !peekDirPane.visible && !!root.hovered
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 14 }
                        spacing: 2
                        Text {
                            width: parent.width
                            text: root.peekFresh ? root.peeked.mime : " "
                            elide: Text.ElideRight
                            font.family: Look.font; font.pixelSize: root.fontPx - 1
                            color: Look.dim
                        }
                        Text {
                            width: parent.width
                            text: root.hovered ? root.human(root.hovered.size) + "  ·  " + root.when(root.hovered.date)
                                + (img.status === Image.Ready && root.hoveredImage ? "  ·  " + img.implicitWidth + "×" + img.implicitHeight : "") : ""
                            elide: Text.ElideRight
                            font.family: Look.font; font.pixelSize: root.fontPx - 2
                            color: Look.faint
                        }
                    }
                }
            }

            // ---- the status line ----
            Rectangle {
                id: footer
                anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                height: Math.round(root.fontPx * 2.1)
                color: Look.surface0

                Row {
                    anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                    spacing: 10
                    Rectangle {
                        height: Math.round(root.fontPx * 1.4); radius: height / 2
                        width: modeText.implicitWidth + 16
                        color: root.visual ? Look.attention : root.selectedCount ? Look.busy : Look.accent
                        Text {
                            id: modeText
                            anchors.centerIn: parent
                            text: root.visual ? "VIS" : root.selectedCount ? "SEL" : "NOR"
                            font.family: Look.font; font.pixelSize: root.fontPx - 2; font.weight: 700
                            color: Look.window
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.peekFresh ? root.peeked.perms : ""
                        font.family: root.mono; font.pixelSize: root.fontPx - 1
                        color: Look.dim
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.hovered && !root.hovered.dir ? root.human(root.hovered.size) : ""
                        font.family: Look.font; font.pixelSize: root.fontPx - 1
                        color: Look.dim
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.hovered ? root.when(root.hovered.date) : ""
                        font.family: Look.font; font.pixelSize: root.fontPx - 1
                        color: Look.faint
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.message || (root.taskError ? root.taskError : "")
                        font.family: Look.font; font.pixelSize: root.fontPx - 1
                        color: root.message ? Look.text : Look.attention
                        MouseArea { anchors.fill: parent; onClicked: root.taskError = "" }
                    }
                }

                Row {
                    anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    spacing: 14
                    Text {
                        visible: root.pending !== ""
                        text: root.pending + "…"
                        font.family: root.mono; font.pixelSize: root.fontPx
                        color: Look.accent
                    }
                    Text {
                        visible: root.tasks.length > 0
                        text: "⟳ " + (root.tasks[0] ? root.tasks[0].label : "") + (root.tasks.length > 1 ? "  +" + (root.tasks.length - 1) : "")
                        font.family: Look.font; font.pixelSize: root.fontPx - 1
                        color: Look.busy
                    }
                    Text {
                        visible: root.filter !== ""
                        text: "filter: " + root.filter
                        font.family: Look.font; font.pixelSize: root.fontPx - 1
                        color: Look.attention
                    }
                    Text {
                        visible: Object.keys(root.yanked).length > 0
                        text: (root.yankCut ? "✂ " : "⎘ ") + Object.keys(root.yanked).length
                        font.family: Look.font; font.pixelSize: root.fontPx - 1
                        color: root.yankCut ? Look.attention : Look.busy
                    }
                    Text {
                        visible: root.selectedCount > 0
                        text: "✓ " + root.selectedCount
                        font.family: Look.font; font.pixelSize: root.fontPx - 1
                        color: Look.accent
                    }
                    Text {
                        text: root.sortBy + (root.sortReverse ? " ↓" : "") + (root.showHidden ? "  .*" : "")
                        font.family: Look.font; font.pixelSize: root.fontPx - 1
                        color: Look.faint
                    }
                    Text {
                        text: (root.rows.length ? root.cursor + 1 : 0) + "/" + root.rows.length
                        font.family: Look.font; font.pixelSize: root.fontPx - 1
                        color: Look.dim
                    }
                }
            }

            // ---- overlays ----

            // Darkens the window under a box; a click on it closes the box.
            Rectangle {
                anchors.fill: parent
                visible: root.overlay !== ""
                color: Qt.rgba(0, 0, 0, root.overlay === "prompt" ? 0.25 : 0.45)
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.overlay === "prompt" ? root.promptCancel() : root.closeOverlay()
                }
            }

            // A line to type: new, rename, find, filter, go to, open with, run.
            Box {
                id: promptBox
                visible: root.overlay === "prompt"
                width: Math.min(Math.round(560 * root.u), parent.width - 40)
                height: promptCol.implicitHeight + 28
                // Find and filter sit low, out of the list's way; the rest in the middle.
                y: root.promptKind === "find" || root.promptKind === "filter"
                    ? parent.height - footer.height - height - 16 : Math.round(parent.height * 0.3)
                Column {
                    id: promptCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                    spacing: 10
                    Title { text: root.promptTitle }
                    Rectangle {
                        width: parent.width
                        height: Math.round(root.fontPx * 2.4)
                        radius: 8
                        color: Look.surface0
                        border.color: root.promptError !== "" ? Look.attention : Look.tint(Look.accent, 0.45)
                        TextInput {
                            id: promptInput
                            anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                            verticalAlignment: TextInput.AlignVCenter
                            font.family: root.promptKind === "shell" || root.promptKind === "shellShow" || root.promptKind === "open" ? root.mono : Look.font
                            font.pixelSize: root.fontPx + 1
                            color: Look.text
                            selectionColor: Look.tint(Look.accent, 0.45)
                            selectedTextColor: Look.text
                            clip: true
                            cursorDelegate: Rectangle { width: 2; color: Look.accent; visible: promptInput.cursorVisible }
                            onTextEdited: root.promptEdited(text)
                            Keys.onPressed: e => {
                                if (e.key === Qt.Key_Escape) { root.promptCancel(); e.accepted = true; }
                                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { root.promptAccept(text); e.accepted = true; }
                            }
                        }
                    }
                    Hint {
                        text: root.promptError !== "" ? root.promptError
                            : root.promptKind === "filter" ? "↵ keep the filter    esc drop it"
                            : root.promptKind === "find" ? "↵ done    then n / N for the next match"
                            : "↵ ok    esc cancel"
                        color: root.promptError !== "" ? Look.attention : Look.faint
                    }
                }
            }

            // Are you sure: trash / delete.
            Box {
                visible: root.overlay === "confirm"
                width: Math.min(Math.round(520 * root.u), parent.width - 40)
                height: confirmCol.implicitHeight + 28
                y: Math.round(parent.height * 0.3)
                Column {
                    id: confirmCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                    spacing: 8
                    Title { text: root.confirmAsk ? root.confirmAsk.title : "" }
                    Repeater {
                        model: root.confirmAsk ? root.confirmAsk.items.slice(0, 8) : []
                        delegate: Text {
                            required property var modelData
                            width: confirmCol.width
                            text: root.pretty(modelData)
                            elide: Text.ElideMiddle
                            font.family: Look.font; font.pixelSize: root.fontPx - 1
                            color: Look.dim
                        }
                    }
                    Hint {
                        visible: root.confirmAsk && root.confirmAsk.items.length > 8
                        text: root.confirmAsk ? "and " + (root.confirmAsk.items.length - 8) + " more" : ""
                    }
                    Hint { text: "y ↵ yes    n esc no" }
                }
            }

            // The fuzzy jump.
            Box {
                visible: root.overlay === "pick"
                width: Math.min(Math.round(760 * root.u), parent.width - 40)
                height: Math.min(parent.height - 80, Math.round(520 * root.u))
                y: 40
                Column {
                    anchors { fill: parent; margins: 14 }
                    spacing: 10
                    Title { text: "Jump to something in " + root.pretty(root.pickBase) }
                    Rectangle {
                        width: parent.width
                        height: Math.round(root.fontPx * 2.4)
                        radius: 8
                        color: Look.surface0
                        border.color: Look.tint(Look.accent, 0.45)
                        TextInput {
                            id: pickInputItem
                            anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                            verticalAlignment: TextInput.AlignVCenter
                            font.family: Look.font; font.pixelSize: root.fontPx + 1
                            color: Look.text
                            clip: true
                            cursorDelegate: Rectangle { width: 2; color: Look.accent; visible: pickInputItem.cursorVisible }
                            onTextEdited: root.pickQuery()
                            Keys.onPressed: e => {
                                const ctrl = e.modifiers & Qt.ControlModifier;
                                if (e.key === Qt.Key_Escape) root.closeOverlay();
                                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) root.pickAccept();
                                else if (e.key === Qt.Key_Down || (ctrl && (e.key === Qt.Key_N || e.key === Qt.Key_J)))
                                    root.pickCursor = Math.min(root.picks.length - 1, root.pickCursor + 1);
                                else if (e.key === Qt.Key_Up || (ctrl && (e.key === Qt.Key_P || e.key === Qt.Key_K)))
                                    root.pickCursor = Math.max(0, root.pickCursor - 1);
                                else return;
                                e.accepted = true;
                            }
                        }
                    }
                    ListView {
                        id: pickView
                        width: parent.width
                        height: parent.height - Math.round(root.fontPx * 2.4) - 10 - 30
                        clip: true
                        model: root.picks
                        currentIndex: root.pickCursor
                        onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            width: pickView.width
                            height: root.rowH
                            radius: 6
                            color: index === root.pickCursor ? Look.tint(Look.accent, 0.28) : "transparent"
                            Text {
                                anchors { left: parent.left; leftMargin: 10; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                text: modelData
                                elide: Text.ElideMiddle
                                font.family: Look.font; font.pixelSize: root.fontPx
                                color: modelData.endsWith("/") ? Qt.lighter(Look.accent, 1.35) : Look.text
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: { root.pickCursor = index; root.pickAccept(); }
                            }
                        }
                        Hint {
                            anchors.centerIn: parent
                            visible: root.picks.length === 0
                            text: pickList.running ? "Listing…" : "Nothing"
                        }
                    }
                }
            }

            // What a `:` command printed.
            Box {
                visible: root.overlay === "output"
                width: Math.min(900, parent.width - 40)
                height: parent.height - 80
                y: 40
                Title {
                    id: outTitle
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                    text: "$ " + shellOut.title + (shell.running ? "   …" : "")
                    font.family: root.mono
                    elide: Text.ElideRight
                }
                Flickable {
                    id: outputFlick
                    anchors { left: parent.left; right: parent.right; top: outTitle.bottom; bottom: parent.bottom; margins: 14 }
                    contentHeight: outText.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    Text {
                        id: outText
                        width: outputFlick.width
                        text: shellOut.text
                        textFormat: Text.PlainText
                        wrapMode: Text.WrapAnywhere
                        font.family: root.mono; font.pixelSize: root.fontPx - 1
                        color: Look.dim
                    }
                }
            }

            // The task queue.
            Box {
                visible: root.overlay === "tasks"
                width: Math.min(Math.round(560 * root.u), parent.width - 40)
                height: tasksCol.implicitHeight + 28
                y: Math.round(parent.height * 0.25)
                Column {
                    id: tasksCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                    spacing: 8
                    Title { text: root.tasks.length ? "Tasks" : "No tasks running" }
                    Repeater {
                        model: root.tasks
                        delegate: Text {
                            required property var modelData
                            required property int index
                            text: (index === 0 ? "⟳ " : "· ") + modelData.label
                            font.family: Look.font; font.pixelSize: root.fontPx - 1
                            color: index === 0 ? Look.busy : Look.dim
                        }
                    }
                    Text {
                        visible: root.taskError !== ""
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: "Last error: " + root.taskError
                        font.family: Look.font; font.pixelSize: root.fontPx - 1
                        color: Look.attention
                    }
                }
            }

            // The keys.
            Box {
                visible: root.overlay === "help"
                width: Math.min(Math.round(820 * root.u), parent.width - 40)
                height: helpText.implicitHeight + 32
                y: Math.max(20, Math.round((parent.height - height) / 2))
                Text {
                    id: helpText
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
                    textFormat: Text.PlainText
                    font.family: root.mono; font.pixelSize: root.fontPx - 1
                    lineHeight: 1.2
                    color: Look.dim
                    text: [
                        "j k ↑ ↓   move              h ← ⌫ -   up a folder       l →   in (or open)",
                        "gg G      top / bottom      ^d ^u     half a page       J K   scroll the preview",
                        "↵ o       open              O         open with…",
                        "space     select            v         visual            ^a    all     ^r invert",
                        "y x       yank / cut        p P       paste / over      Y X   forget the yank",
                        "d D       trash / delete    a         new (dir/)        r F2  rename",
                        ".         hidden files      f         filter            esc   clear",
                        "/ ?       find  n N again   s S       jump here / in ~",
                        ",m ,n ,s ,e ,a   sort: modified, natural, size, extension, a–z (capital: reversed)",
                        "cc cd cf cn      copy path, folder, name, name without extension",
                        "gh gc gd gt      home, ~/.config, ~/Downloads, /tmp        g␣  type a path",
                        "t         new tab           1–9 [ ] ⇥ tabs              ^c    close tab    q  close",
                        ";         run here          :         run and show      T     yazi here (ghostty)",
                        "w         tasks             ~ F1      this",
                        "",
                        "Drag rows out to copy them into another app."
                    ].join("\n")
                }
            }
        }
    }
}
