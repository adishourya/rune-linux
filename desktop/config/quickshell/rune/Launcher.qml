import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets

// The launcher: apps, the clipboard history (cliphist), files in ~ (fd + fzf), maths (qalc) and
// words (hunspell + WordNet). It lives in the running shell, so opening it is only mapping a window:
// `qs -c rune ipc call launcher toggle` (or open apps|clip|files|calc|dict).
//
// Typing finds apps; a query that starts like a sum is also handed to qalc, and its answer leads the
// list. `=` starts a sum, `/` a file search, `?` a word; Tab / Shift+Tab switch between the tabs.
//   apps   ↵ launch (the most launched rise to the top)
//   clip   ↵ copy it again   ⇧Del forget it    (images, screenshots among them, show as thumbnails)
//   files  ↵ open   ⇧↵ copy the path   ^↵ open the folder it's in   ^R / F2 rename it (in its
//          folder)   ⇧Del move it to the trash (gio trash, after a ↵ to confirm)   drag a row (or
//          the preview) out to copy the file there. Each row says when it was last changed.
// In files and clip, the selected one is previewed beside the list: an image, a PDF's first
// page, a folder's listing, a text file's first lines (scripts/preview.sh), copied text in full.
// The card takes 60% of the screen, centred on each open; drag it by its header or footer.
//   calc   ↵ copy the answer
//   dict   a word: misspelt, hunspell's guesses (en_GB); spelt right, the word and its synonyms,
//          the selected one defined beside the list (WordNet, scripts/dict.py), so arrowing
//          down the synonyms reads like a thesaurus. ↵ copy it   ^↵ / → look it up instead
// Files come from an index of ~ (fd) in $XDG_RUNTIME_DIR, rebuilt in the background on each open
// and filtered by `fzf --filter`. The clipboard is read on each open too (scripts/clip.sh), its
// images decoded once into Quickshell's cache dir for the thumbnails.
Scope {
    id: root

    property bool open: false
    property string mode: "apps"          // the chosen tab: apps | clip | files | calc | dict
    readonly property var modes: ["apps", "clip", "files", "calc", "dict"]
    property string query: ""
    property int selected: 0
    property string screenName: ""
    // A file is being dragged out: the launcher lets the windows below take the drop.
    property bool dragging: false

    // `=` / `/` / `?` in front of a query switch apps to calc / files / dict for that query.
    readonly property string active: mode !== "apps" ? mode
        : query.startsWith("=") ? "calc" : query.startsWith("/") ? "files" : query.startsWith("?") ? "dict" : "apps"
    readonly property string term: (mode === "apps" && /^[=\/?]/.test(query) ? query.slice(1) : query).trim()

    readonly property string home: Quickshell.env("HOME")
    readonly property string index: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/rune-launcher-files"
    // Runs a terminal app (Ghostty if installed, else foot): runeterm can't be given a command.
    readonly property string termRun: Qt.resolvedUrl("scripts/term.sh").toString().replace("file://", "")
    // What not to index: caches, toolchains and build trees, which are most of ~ by count.
    readonly property string fd: "fd -t f -t d -H --base-directory \"$HOME\" "
        + ["-E .git", "-E node_modules", "-E .cache", "-E target", "-E .rustup", "-E .cargo",
           "-E .npm", "-E .local/share/Trash", "-E .mozilla", "-E __pycache__", "-E .venv",
           "-E .local/share/Steam", "-E .steam", "-E .var"].join(" ")

    property string calcAnswer: ""   // for calcFor
    property string calcFor: ""
    property var files: []           // { p: path in ~ (a folder's ends in /), m: modified, epoch s }, for filesFor
    property string filesFor: ""
    property var results: []

    function show(m) {
        screenName = Wm.focusedScreen;
        mode = m || "apps";
        query = "";
        selected = 0;
        calcAnswer = ""; calcFor = ""; files = []; filesFor = ""; word = ({}); defined = ({});
        now = Date.now() / 1000;
        open = true;
        reindex.running = true;
        clipList.running = true;
        refresh();
    }
    function hide() { open = false; }

    IpcHandler {
        target: "launcher"
        function toggle(): void { if (root.open) root.hide(); else root.show("apps"); }
        // open apps | clip | files | calc | dict
        function open(mode: string): void { root.show(root.modes.includes(mode) ? mode : "apps"); }
        function close(): void { root.hide(); }
    }

    // ---- apps ---------------------------------------------------------------------------------

    // Launch counts, { desktop id: n }, in Quickshell's state dir.
    property var usage: ({})
    FileView {
        id: usageFile
        path: Quickshell.statePath("launcher-usage.json")
        blockLoading: true
        printErrors: false
        onLoaded: { try { root.usage = JSON.parse(text()) || {}; } catch (e) { root.usage = {}; } }
    }
    function used(id) {
        const u = Object.assign({}, usage);
        u[id] = (u[id] || 0) + 1;
        usage = u;
        usageFile.setText(JSON.stringify(u));
    }

    // Fuzzy score of needle in hay (both lower case): -1 if the letters aren't all there in
    // order; more for a prefix, for letters at word starts and for runs of letters.
    function fuzzy(needle, hay) {
        if (!needle) return 0;
        const at = hay.indexOf(needle);
        if (at === 0) return 1000 - hay.length;
        if (at > 0) return (/[\s\-_.\/]/.test(hay[at - 1]) ? 800 : 600) - hay.length;
        let score = 0, h = 0, run = 0;
        for (let n = 0; n < needle.length; n++) {
            const c = needle[n];
            if (c === " ") continue;
            const found = hay.indexOf(c, h);
            if (found < 0) return -1;
            run = found === h ? run + 1 : 0;
            score += 10 + run * 8 + (found === 0 || /[\s\-_.\/]/.test(hay[found - 1]) ? 20 : 0);
            h = found + 1;
        }
        return score - hay.length;
    }

    function apps(q) {
        const seen = {};
        const out = [];
        for (const e of DesktopEntries.applications.values) {
            if (e.noDisplay || seen[e.id]) continue;
            seen[e.id] = true;
            const n = (usage[e.id] || 0);
            let s;
            if (!q) s = n * 100;
            else {
                const name = fuzzy(q, e.name.toLowerCase());
                const more = Math.max(fuzzy(q, (e.genericName || "").toLowerCase()),
                                      fuzzy(q, (e.keywords || []).join(" ").toLowerCase()),
                                      fuzzy(q, e.id.toLowerCase()));
                s = Math.max(name, more >= 0 ? more - 200 : -1);
                if (s < 0) continue;
                s += Math.min(n, 20) * 15;
            }
            out.push({ kind: "app", title: e.name, subtitle: e.genericName || e.comment || "",
                       icon: e.icon, entry: e, score: s });
        }
        out.sort((a, b) => b.score - a.score || a.title.localeCompare(b.title));
        return out.slice(0, 40);
    }

    // The desktop entries are read in the background (and again when they change on disk).
    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() { if (root.open) root.refresh(); }
    }

    function launch(e) {
        used(e.id);
        if (e.runInTerminal) Quickshell.execDetached([termRun, ...e.command]);
        else e.execute();
    }

    // ---- calc ---------------------------------------------------------------------------------

    // A query is a sum worth asking qalc about in calc, or in apps when it starts like one: a
    // digit, a sign, a bracket or a function call ("5 km to mi", "sqrt(2)"), not "firefox 2".
    function asksCalc() {
        return term !== "" && (active === "calc" || (active === "apps" && /^([-+(.\d]|[a-z]+\()/i.test(term)));
    }

    Runner {
        id: qalc
        onAnswered: (tag, text) => {
            const lines = text.trim().split("\n").filter(l => l.trim() !== "");
            const last = lines.length ? lines[lines.length - 1].trim() : "";
            root.calcAnswer = /^(error|warning)/i.test(last) ? "" : last;
            root.calcFor = tag;
            root.refresh();
        }
    }

    // ---- dictionary ---------------------------------------------------------------------------

    readonly property string dictScript: Quickshell.shellPath("scripts/dict.py")
    // What dict.py said of the query, and of the selected row's word (for the pane):
    // { word, correct, suggestions, senses: [{ pos, lemma, words, gloss, examples }], missing }.
    property var word: ({})
    property var defined: ({})

    function lookUp(w, runner) { runner.ask(["python3", "-I", dictScript, w], w); }
    function parseWord(tag, text) {
        try { const a = JSON.parse(text); a.word = tag; return a; } catch (e) { return { word: tag, senses: [], suggestions: [], missing: [] }; }
    }
    Runner {
        id: lookup
        onAnswered: (tag, text) => { root.word = root.parseWord(tag, text); root.defined = root.word; root.refresh(); }
    }
    Runner {
        id: define
        onAnswered: (tag, text) => root.defined = root.parseWord(tag, text)
    }

    // The query's word first (its parts of speech under it), then each of its synonyms once, under
    // the meaning they share; or, misspelt, hunspell's guesses.
    function wordRows() {
        const w = word;
        if (w.missing && w.missing.length)
            return [{ kind: "hint", title: "Install " + w.missing.join(" and "), subtitle: w.fix || "", icon: "accessories-dictionary" }];
        const out = [];
        if (!w.correct && w.suggestions.length) {
            for (const s of w.suggestions)
                out.push({ kind: "suggestion", title: s, subtitle: "did you mean, for “" + w.word + "”", icon: "tools-check-spelling" });
            return out;
        }
        if (!w.senses.length)
            return [{ kind: w.correct ? "word" : "hint", title: w.word,
                      subtitle: w.correct ? "spelt right · no definition" : "not a word hunspell knows, and nothing like it",
                      icon: "accessories-dictionary" }];
        const lemma = w.senses[0].lemma || w.word;
        const pos = [...new Set(w.senses.map(s => s.pos))];
        out.push({ kind: "word", title: lemma, subtitle: pos.join(" · ") + "  ·  " + w.senses.length
                   + (w.senses.length === 1 ? " meaning" : " meanings"), icon: "accessories-dictionary" });
        const seen = { [lemma.toLowerCase()]: true, [w.word.toLowerCase()]: true };
        const add = (x, s, how) => {
            if (seen[x.toLowerCase()]) return;
            seen[x.toLowerCase()] = true;
            out.push({ kind: "synonym", title: x, subtitle: how + s.pos + "  ·  " + s.gloss, icon: "accessories-dictionary" });
        };
        // Same meaning first, then near ones ("similar to"), then the wider words, each in the
        // order of the meanings (the commonest first).
        for (const s of w.senses) for (const x of s.words) add(x, s, "");
        for (const s of w.senses) for (const x of s.similar || []) add(x, s, "similar  ·  ");
        for (const s of w.senses) for (const x of s.broader || []) add(x, s, "a kind of  ·  ");
        return out;
    }

    // ---- files --------------------------------------------------------------------------------

    Process {
        id: reindex
        command: ["sh", "-c", root.fd + " > \"$1.part\" && mv \"$1.part\" \"$1\"", "sh", root.index]
    }
    Runner {
        id: find
        onAnswered: (tag, text) => {
            // "mtime<TAB>path" per line; a file gone since the index was built isn't listed.
            root.files = text.split("\n").filter(l => l !== "").map(l => {
                const tab = l.indexOf("\t");
                return { p: l.slice(tab + 1), m: Number(l.slice(0, tab)) };
            });
            root.filesFor = tag;
            root.refresh();
        }
    }

    function fileRows() {
        return files.map(f => {
            const p = f.p;
            const dir = p.endsWith("/");
            const path = dir ? p.slice(0, -1) : p;
            const cut = path.lastIndexOf("/");
            return { kind: "file", dir: dir, path: root.home + "/" + path, modified: f.m,
                     title: path.slice(cut + 1) + (dir ? "/" : ""),
                     subtitle: "~/" + path.slice(0, cut + 1),
                     icon: dir ? "folder" : "text-x-generic" };
        });
    }

    // A path as a file:// URL, each part percent-encoded (a '#' or '?' in a name stays a name).
    function fileUrl(path) { return "file://" + path.split("/").map(encodeURIComponent).join("/"); }

    // Drag a file out of the launcher from `item` (a row or the preview): a real Wayland drag of
    // its URI, so a folder in a file manager or a browser's upload button takes it as a file.
    // While it lasts only the card takes input (win.mask), so the drop lands on the window under
    // the cursor. A drop taken closes the launcher; a cancelled one doesn't.
    function dragOut(item, path) {
        dragging = true;
        item.Drag.dragType = Drag.None;          // startDrag() below starts it, not activation
        item.Drag.supportedActions = Qt.CopyAction;
        item.Drag.mimeData = { "text/uri-list": fileUrl(path) + "\r\n", "text/plain": path };
        item.Drag.active = true;                 // startDrag() needs the drag active first
        const done = item.Drag.startDrag(Qt.CopyAction);
        item.Drag.active = false;
        dragging = false;
        if (done !== Qt.IgnoreAction) hide();
    }

    // ---- rename -------------------------------------------------------------------------------

    // The file row being renamed (the rename box is open), and what went wrong, if anything.
    property var renaming: null
    property string renameError: ""

    function startRename(row) {
        if (!row || row.kind !== "file") return;
        renameError = "";
        renaming = row;
    }
    function stopRename() { renaming = null; renameError = ""; }

    // Renames the file within its folder; an existing name is never overwritten.
    function rename(name) {
        const r = renaming;
        if (!r) return;
        name = name.trim();
        const old = r.title.replace(/\/$/, "");
        if (name === "" || name === old) { stopRename(); return; }
        if (name.includes("/") || name === "." || name === "..") { renameError = "A name can't have a / in it"; return; }
        const to = r.path.slice(0, r.path.lastIndexOf("/") + 1) + name;
        renamer.from = r.path; renamer.to = to;
        renamer.command = ["sh", "-c", "[ -e \"$2\" ] && { echo 'Something by that name is already there'; exit; }; "
                           + "mv -n -- \"$1\" \"$2\" 2>&1 && echo ok", "sh", r.path, to];
        renamer.running = true;
    }
    Process {
        id: renamer
        property string from
        property string to
        stdout: StdioCollector {
            onStreamFinished: {
                const out = text.trim();
                if (out !== "ok") { root.renameError = out.replace(/^mv: /, "") || "Couldn't rename it"; return; }
                // The renamed row keeps its place; the index catches up in the background.
                const rel = p => p.slice(root.home.length + 1);
                root.files = root.files.map(f => f.p.replace(/\/$/, "") === rel(renamer.from)
                    ? { p: rel(renamer.to) + (f.p.endsWith("/") ? "/" : ""), m: f.m } : f);
                root.peeked = ({});
                root.stopRename();
                root.refresh();
                reindex.running = true;
            }
        }
    }

    // ---- trash --------------------------------------------------------------------------------

    // The file row waiting for a ↵ to go to the trash, and what went wrong, if anything.
    property var deleting: null
    property string deleteError: ""

    function startDelete(row) {
        if (!row || row.kind !== "file") return;
        deleteError = "";
        deleting = row;
    }
    function stopDelete() { deleting = null; deleteError = ""; }
    // To the trash (restorable from Dolphin's Trash), not gone.
    function trash() {
        if (!deleting) return;
        trasher.path = deleting.path;
        trasher.command = ["sh", "-c", "gio trash -- \"$1\" 2>&1 && echo ok", "sh", deleting.path];
        trasher.running = true;
    }
    Process {
        id: trasher
        property string path
        stdout: StdioCollector {
            onStreamFinished: {
                const out = text.trim();
                if (out !== "ok") { root.deleteError = out.replace(/^gio: /, "").replace(/^file:\/\/\S*: /, "") || "Couldn't move it to the trash"; return; }
                const rel = trasher.path.slice(root.home.length + 1);
                root.files = root.files.filter(f => f.p.replace(/\/$/, "") !== rel);
                root.peeked = ({});
                root.stopDelete();
                root.refresh();
                reindex.running = true;
            }
        }
    }

    // ---- preview ------------------------------------------------------------------------------

    // The selected file or clipboard entry, previewed beside the list in those two tabs.
    readonly property bool previewing: active === "files" || active === "clip" || active === "dict"
    readonly property var currentRow: {
        const r = previewing ? results[selected] : null;
        return r && ["file", "clip", "word", "synonym", "suggestion"].includes(r.kind) ? r : null;
    }
    readonly property string previewScript: Quickshell.shellPath("scripts/preview.sh")
    readonly property string previews: Quickshell.cachePath("preview")
    // What preview.sh said of `path`: { path, mime, size, modified, thumb, lines }.
    property var peeked: ({})
    // A text clipboard entry in full (the list only has cliphist's one-line preview): { id, text }.
    property var clipText: ({})

    onCurrentRowChanged: peekLater.restart()
    Timer {
        id: peekLater
        interval: 60
        onTriggered: {
            const r = root.currentRow;
            if (!r) return;
            if (r.kind === "file" && r.path !== root.peeked.path)
                peek.ask(["sh", root.previewScript, r.path, root.previews, Qt.md5(r.path)], r.path);
            else if (r.kind === "clip" && !r.image && !r.binary && r.id !== root.clipText.id)
                peekClip.ask(["sh", root.clipScript, "show", r.id], r.id);
            else if (r.kind !== "file" && r.kind !== "clip" && r.title !== root.defined.word)
                root.lookUp(r.title, define);
        }
    }
    Runner {
        id: peek
        onAnswered: (tag, text) => {
            const cut = text.indexOf("\n---\n");
            const head = (cut < 0 ? text : text.slice(0, cut)).split("\n");
            const body = cut < 0 ? "" : text.slice(cut + 5);
            root.peeked = { path: tag, mime: head[0] || "", size: head[1] || "", modified: head[2] || "",
                            thumb: head[3] || "", lines: body.replace(/\n$/, "").split("\n") };
        }
    }
    Runner {
        id: peekClip
        onAnswered: (tag, text) => root.clipText = { id: tag, text: text }
    }

    readonly property var imageTypes: ["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "avif", "ico", "tif", "tiff"]
    // How to show the current row: image | pdf | dir | text | cliptext | other | wait (not read yet).
    readonly property string previewKind: {
        const r = currentRow;
        if (!r) return "";
        if (r.kind === "clip") return r.image ? "image" : r.binary ? "other" : "cliptext";
        if (r.kind !== "file") return defined.word === r.title || r.kind === "word" && word.word === r.title ? "dict" : "wait";
        const ext = r.path.slice(r.path.lastIndexOf(".") + 1).toLowerCase();
        if (!r.dir && imageTypes.includes(ext)) return "image";
        if (peeked.path !== r.path) return "wait";
        const m = peeked.mime;
        if (m === "inode/directory") return "dir";
        if (m === "application/pdf") return peeked.thumb ? "pdf" : "other";
        if (m.startsWith("image/")) return "image";
        if (peeked.lines.length && peeked.lines[0] !== "") return "text";
        return "other";
    }
    // When the launcher opened, for "3 h ago" (it's open for seconds, so this is close enough).
    property real now: Date.now() / 1000
    function ago(t) {
        if (!t) return "";
        const d = now - t;
        if (d < 60) return "just now";
        if (d < 3600) return Math.floor(d / 60) + " min ago";
        if (d < 86400) return Math.floor(d / 3600) + " h ago";
        if (d < 2 * 86400) return "yesterday";
        if (d < 7 * 86400) return Math.floor(d / 86400) + " days ago";
        const date = new Date(t * 1000);
        return date.toLocaleDateString(Qt.locale(), date.getFullYear() === new Date(now * 1000).getFullYear() ? "d MMM" : "d MMM yyyy");
    }
    function humanSize(b) {
        b = Number(b);
        const u = ["B", "KB", "MB", "GB", "TB"];
        let i = 0;
        while (b >= 1024 && i < u.length - 1) { b /= 1024; i++; }
        return (i === 0 ? b : b.toFixed(b < 10 ? 1 : 0)) + " " + u[i];
    }

    // ---- clipboard ----------------------------------------------------------------------------

    readonly property string clipScript: Quickshell.shellPath("scripts/clip.sh")
    readonly property string thumbs: Quickshell.cachePath("clip")
    property var clips: []           // { id, text, image }, newest first

    Process {
        id: clipList
        command: ["sh", root.clipScript, "list", root.thumbs]
        stdout: StdioCollector {
            onStreamFinished: {
                root.clips = text.split("\n").filter(l => l !== "").map(l => {
                    const tab = l.indexOf("\t");
                    const id = l.slice(0, tab), body = l.slice(tab + 1);
                    // "[[ binary data 12 KiB png 200x100 ]]"
                    const bin = body.match(/^\[\[ binary data (.*) \]\]$/);
                    const image = bin && /\b(png|jpe?g|bmp|webp|gif)\b/.test(bin[1]);
                    return { id: id, text: bin ? (image ? "Image · " : "Data · ") + bin[1] : body,
                             image: image ? root.thumbs + "/" + id : "", binary: !!bin };
                });
                root.refresh();
            }
        }
    }

    function clipRows(q) {
        const out = [];
        for (const c of clips) {
            const s = q ? fuzzy(q, c.text.toLowerCase()) : 0;
            if (s < 0) continue;
            out.push({ kind: "clip", id: c.id, title: c.text.replace(/\s+/g, " ").trim(),
                       subtitle: "", image: c.image, binary: c.binary,
                       icon: c.image ? "image-x-generic" : "edit-paste", score: s, order: out.length });
        }
        if (q) out.sort((a, b) => b.score - a.score || a.order - b.order);
        return out.slice(0, 200);
    }

    // ---- results ------------------------------------------------------------------------------

    // Refresh once `active` and `term` have caught up with the change (they're bindings on mode and
    // query, and a handler here can run before them), and only once for a query and mode changed
    // together, as Tab does.
    onQueryChanged: { selected = 0; ask.restart(); Qt.callLater(refresh); }
    onModeChanged: { selected = 0; ask.restart(); Qt.callLater(refresh); }

    // Ask qalc / fzf a moment after the last key, not on every one.
    Timer {
        id: ask
        interval: 40
        onTriggered: {
            if (root.asksCalc()) qalc.ask(["qalc", "-t", root.term], root.term);
            if (root.active === "dict" && root.term !== "") root.lookUp(root.term, lookup);
            if (root.active === "files" && root.term !== "")
                find.ask(["sh", "-c", "[ -s \"$2\" ] || " + root.fd + " > \"$2\"; fzf --filter \"$1\" < \"$2\" | head -n 50"
                          + " | (cd \"$HOME\" && xargs -d '\\n' -r stat -c '%Y\t%n' -- 2>/dev/null)",
                          "sh", root.term, root.index], root.term);
        }
    }

    function refresh() {
        let r = [];
        const calcRow = asksCalc() && calcFor === term && calcAnswer !== ""
            ? { kind: "calc", title: calcAnswer, subtitle: term, icon: "accessories-calculator" } : null;
        if (active === "apps") {
            if (calcRow) r.push(calcRow);
            r = r.concat(apps(term.toLowerCase()));
        } else if (active === "calc") {
            r = calcRow ? [calcRow]
                : [{ kind: "hint", title: term === "" ? "Type a sum, a conversion, a unit…" : "…", subtitle: "qalc", icon: "accessories-calculator" }];
        } else if (active === "dict") {
            r = term === "" ? [{ kind: "hint", title: "Type a word to define it, spell it or find others like it", subtitle: "hunspell (en_GB) + WordNet 3.0", icon: "accessories-dictionary" }]
                : word.word === term ? wordRows() : results.filter(x => x.kind !== "hint").length ? results
                : [{ kind: "hint", title: "…", subtitle: "", icon: "accessories-dictionary" }];
        } else if (active === "clip") {
            r = clipRows(term.toLowerCase());
            if (!r.length) r = [{ kind: "hint", title: clips.length ? "Nothing copied matches" : "Nothing copied yet", subtitle: "cliphist", icon: "edit-paste" }];
        } else {
            r = term === "" ? [{ kind: "hint", title: "Type to find a file in ~", subtitle: "fd + fzf", icon: "system-search" }]
                : filesFor === term ? fileRows() : results.filter(x => x.kind === "file");
        }
        results = r;
        selected = Math.max(0, Math.min(selected, r.length - 1));
    }

    function activate(row, how) {
        if (!row || row.kind === "hint") return;
        if (row.kind === "app") launch(row.entry);
        else if (row.kind === "calc") Quickshell.execDetached(["wl-copy", row.title]);
        else if (["word", "synonym", "suggestion"].includes(row.kind)) {
            if (how === "lookup") {
                // This one becomes the query, and stays open.
                query = (mode === "apps" ? "?" : "") + row.title;
                return;
            }
            Quickshell.execDetached(["wl-copy", row.title]);
        }
        else if (row.kind === "clip") {
            if (how === "delete") {
                // Forget it, and stay open on what's left.
                clips = clips.filter(c => c.id !== row.id);
                refresh();
                Quickshell.execDetached(["sh", clipScript, "delete", row.id]);
                return;
            }
            Quickshell.execDetached(["sh", clipScript, "copy", row.id]);
        }
        else if (row.kind === "file") {
            if (how === "copy") Quickshell.execDetached(["wl-copy", row.path]);
            else if (how === "folder") Quickshell.execDetached(["xdg-open", row.path.slice(0, row.path.lastIndexOf("/")) || "/"]);
            else Quickshell.execDetached(["xdg-open", row.path]);
        }
        hide();
    }

    function cycle(step) {
        const at = modes.indexOf(active);
        query = term;
        mode = modes[(at + step + modes.length) % modes.length];
    }

    // ---- window -------------------------------------------------------------------------------

    PanelWindow {
        id: win
        visible: root.open
        screen: Quickshell.screens.find(s => s.name === root.screenName) ?? Quickshell.screens[0]
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "rune-launcher"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        // While a file is dragged out, only the card takes input, so the drop lands on the window
        // under the cursor rather than on this full-screen backdrop.
        color: root.dragging ? "transparent" : Qt.rgba(0, 0, 0, 0.35)
        property Region cardOnly: Region { item: card }
        mask: root.dragging ? cardOnly : null

        // A click outside the card closes it.
        MouseArea { anchors.fill: parent; onClicked: root.hide() }

        // The card: 60% of the screen each way, centred each time it opens; drag it by anything
        // that isn't the list or the query (the header, the footer, the preview's margins).
        Rectangle {
            id: card
            // Type and rows grow with the screen: 1 at 1100px tall.
            readonly property real u: Math.max(1, Math.min(1.6, win.height / 1100))
            property point offset: Qt.point(0, 0)
            width: Math.round(win.width * 0.6)
            height: Math.round(win.height * 0.6)
            x: Math.max(0, Math.min(win.width - width, (win.width - width) / 2 + offset.x))
            y: Math.max(0, Math.min(win.height - height, (win.height - height) / 2 + offset.y))
            radius: Look.innerRadius
            color: Look.surface0
            border.color: Look.ink(0.08)
            border.width: 1
            clip: true

            opacity: root.open ? 1 : 0
            scale: root.open ? 1 : 0.98
            Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

            Connections {
                target: root
                function onOpenChanged() { if (root.open) card.offset = Qt.point(0, 0); }
            }

            // Moves the card (and keeps clicks on it from closing it).
            MouseArea {
                anchors.fill: parent
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.ArrowCursor
                property point last
                onPressed: m => last = mapToItem(null, m.x, m.y)
                onPositionChanged: m => {
                    const p = mapToItem(null, m.x, m.y);
                    card.offset = Qt.point(card.offset.x + p.x - last.x, card.offset.y + p.y - last.y);
                    last = p;
                }
            }

            // The query, with the active tab's name in front and the tabs at the end.
            Item {
                id: header
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: Math.round(64 * card.u)

                Rectangle {
                    id: chip
                    anchors { left: parent.left; leftMargin: 18 * card.u; verticalCenter: parent.verticalCenter }
                    width: chipText.implicitWidth + 18 * card.u; height: 26 * card.u; radius: 7 * card.u
                    color: Look.tint(Look.accent, 0.12)
                    border.color: Look.tint(Look.accent, 0.30)
                    Text {
                        id: chipText
                        anchors.centerIn: parent
                        text: root.active.toUpperCase()
                        font.family: Look.font; font.pixelSize: 11 * card.u; font.weight: 650; font.letterSpacing: 0.8
                        color: Look.accent
                    }
                }

                TextInput {
                    id: input
                    anchors { left: chip.right; leftMargin: 14 * card.u; right: tabs.left; rightMargin: 14 * card.u; verticalCenter: parent.verticalCenter }
                    text: root.query
                    onTextEdited: root.query = text
                    focus: true
                    clip: true
                    font.family: Look.font; font.pixelSize: 21 * card.u
                    color: Look.text
                    selectionColor: Look.tint(Look.accent, 0.35)
                    cursorDelegate: Rectangle { width: 2; color: Look.accent; visible: input.cursorVisible }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: input.text === ""
                        text: root.mode === "files" ? "Find a file in ~" : root.mode === "calc" ? "Calculate"
                            : root.mode === "clip" ? "Search what you've copied" : root.mode === "dict" ? "Define, spell, find synonyms"
                            : "Search apps, = to calculate, / for files, ? for a word"
                        font: input.font
                        color: Look.faint
                    }

                    Keys.onPressed: event => {
                        const k = event.key, ctrl = event.modifiers & Qt.ControlModifier;
                        const go = n => { root.selected = Math.max(0, Math.min(root.results.length - 1, root.selected + n)); list.positionViewAtIndex(root.selected, ListView.Contain); };
                        if (k === Qt.Key_Escape) root.hide();
                        else if (k === Qt.Key_Down || (ctrl && (k === Qt.Key_J || k === Qt.Key_N))) go(1);
                        else if (k === Qt.Key_Up || (ctrl && (k === Qt.Key_K || k === Qt.Key_P))) go(-1);
                        else if (k === Qt.Key_PageDown) go(7);
                        else if (k === Qt.Key_PageUp) go(-7);
                        else if (k === Qt.Key_Tab) root.cycle(1);
                        else if (k === Qt.Key_Backtab) root.cycle(-1);
                        else if (root.active === "files" && (k === Qt.Key_F2 || (ctrl && k === Qt.Key_R)))
                            root.startRename(root.results[root.selected]);
                        else if (k === Qt.Key_Delete && (event.modifiers & Qt.ShiftModifier) && root.active === "clip")
                            root.activate(root.results[root.selected], "delete");
                        else if (k === Qt.Key_Delete && (event.modifiers & Qt.ShiftModifier) && root.active === "files")
                            root.startDelete(root.results[root.selected]);
                        else if (root.active === "dict" && ((ctrl && (k === Qt.Key_Return || k === Qt.Key_Enter))
                                 || (k === Qt.Key_Right && input.cursorPosition === input.text.length)))
                            root.activate(root.results[root.selected], "lookup");
                        else if (k === Qt.Key_Return || k === Qt.Key_Enter)
                            root.activate(root.results[root.selected],
                                          event.modifiers & Qt.ShiftModifier ? "copy" : ctrl ? "folder" : "open");
                        else return;
                        event.accepted = true;
                    }
                }

                Row {
                    id: tabs
                    anchors { right: parent.right; rightMargin: 20 * card.u; verticalCenter: parent.verticalCenter }
                    spacing: 14 * card.u
                    Repeater {
                        model: root.modes
                        Text {
                            required property string modelData
                            text: modelData.toUpperCase()
                            font.family: Look.font; font.pixelSize: 11 * card.u; font.weight: 650; font.letterSpacing: 0.8
                            color: root.active === modelData ? Look.text : tabHover.hovered ? Look.dim : Look.faint
                            HoverHandler { id: tabHover }
                            TapHandler { onTapped: { root.query = root.term; root.mode = modelData; input.forceActiveFocus(); } }
                        }
                    }
                }

                Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Look.ink(0.06) }
            }

            // Keys for what's selected.
            Item {
                id: footer
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: Math.round(34 * card.u)
                Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Look.ink(0.06) }
                Text {
                    anchors { left: parent.left; leftMargin: 20 * card.u; verticalCenter: parent.verticalCenter }
                    text: root.active === "files" ? "↵ open    ⇧↵ copy path    ^↵ open folder    ^R rename    ⇧del trash    drag out to copy    ⇥ mode    esc"
                        : root.active === "calc" ? "↵ copy    ⇥ mode    esc"
                        : root.active === "clip" ? "↵ copy    ⇧del forget    ⇥ mode    esc"
                        : root.active === "dict" ? "↵ copy word    ^↵ or → look it up    ⇥ mode    esc"
                        : "↵ launch    = calc    / files    ? words    ⇥ mode    esc"
                    font.family: Look.font; font.pixelSize: 11 * card.u; font.letterSpacing: 0.3
                    color: Look.faint
                }
                Text {
                    anchors { right: parent.right; rightMargin: 20 * card.u; verticalCenter: parent.verticalCenter }
                    text: "drag here to move"
                    font.family: Look.font; font.pixelSize: 11 * card.u; font.letterSpacing: 0.3
                    color: Look.faint
                    opacity: 0.6
                }
            }

            ListView {
                id: list
                anchors { left: parent.left; top: header.bottom; bottom: footer.top }
                width: root.previewing ? Math.round(parent.width * 0.42) : parent.width
                topMargin: 8 * card.u; bottomMargin: 8 * card.u
                clip: true
                model: root.results
                currentIndex: root.selected
                boundsBehavior: Flickable.StopAtBounds
                highlightMoveDuration: 0

                delegate: Item {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool current: index === root.selected
                    readonly property bool picture: (row.modelData.image ?? "") !== ""
                    width: list.width
                    height: Math.round((picture ? 96 : 56) * card.u)

                    Rectangle {
                        anchors { fill: parent; leftMargin: 8 * card.u; rightMargin: 8 * card.u; topMargin: 1; bottomMargin: 1 }
                        radius: 10 * card.u
                        color: row.current ? Look.surface3 : rowHover.hovered ? Look.ink(0.025) : "transparent"
                        Rectangle {
                            visible: row.current
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            width: 3; height: 22 * card.u; radius: 1.5
                            color: Look.accent
                        }
                    }

                    // The theme's icon, else the title's first letter on a tile.
                    readonly property string iconSource: row.picture ? "" : Quickshell.iconPath(row.modelData.icon || "", true)
                    IconImage {
                        id: icon
                        visible: !row.picture && row.iconSource !== ""
                        anchors { left: parent.left; leftMargin: 24 * card.u; verticalCenter: parent.verticalCenter }
                        implicitSize: Math.round(30 * card.u)
                        asynchronous: true
                        source: row.iconSource
                        opacity: row.modelData.kind === "hint" ? 0.5 : 1
                    }
                    Rectangle {
                        visible: !row.picture && row.iconSource === ""
                        anchors.fill: icon
                        radius: 8 * card.u
                        color: Look.tint(Look.accent, 0.10)
                        border.color: Look.tint(Look.accent, 0.22)
                        Text {
                            anchors.centerIn: parent
                            text: row.modelData.kind === "clip" ? "“" : (row.modelData.title || "?").trim().charAt(0).toUpperCase()
                            font.family: Look.font; font.pixelSize: 14 * card.u; font.weight: 650
                            color: Look.accent
                        }
                    }

                    // A copied image (a screenshot, say) as a thumbnail.
                    ClippingRectangle {
                        id: thumb
                        visible: row.picture
                        anchors { left: parent.left; leftMargin: 20 * card.u; verticalCenter: parent.verticalCenter }
                        width: Math.round(128 * card.u); height: Math.round(76 * card.u)
                        radius: 6 * card.u
                        color: Look.surface1
                        border.color: Look.ink(0.08); border.width: 1
                        Image {
                            anchors.fill: parent
                            source: row.picture ? root.fileUrl(row.modelData.image) : ""
                            sourceSize.height: 200
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                        }
                    }

                    // When a file was last changed.
                    Text {
                        id: when
                        visible: row.modelData.kind === "file"
                        anchors { right: parent.right; rightMargin: 22 * card.u; verticalCenter: parent.verticalCenter }
                        text: visible ? root.ago(row.modelData.modified) : ""
                        font.family: Look.font; font.pixelSize: 12 * card.u
                        font.features: { "tnum": 1 }
                        color: Look.faint
                    }

                    Column {
                        anchors { left: row.picture ? thumb.right : icon.right; leftMargin: 16 * card.u
                                  right: when.visible ? when.left : parent.right; rightMargin: (when.visible ? 14 : 22) * card.u
                                  verticalCenter: parent.verticalCenter }
                        spacing: 3 * card.u
                        Text {
                            width: parent.width
                            text: row.modelData.title
                            elide: Text.ElideRight
                            font.family: Look.font
                            font.pixelSize: (row.modelData.kind === "calc" ? 20 : 15) * card.u
                            font.weight: row.modelData.kind === "calc" ? 600 : 500
                            font.features: { "tnum": 1 }
                            color: row.modelData.kind === "hint" ? Look.dim : row.modelData.kind === "calc" ? Look.accent : Look.text
                        }
                        Text {
                            width: parent.width
                            visible: text !== ""
                            text: row.modelData.kind === "calc" ? "= " + row.modelData.subtitle + "   ↵ copy" : row.modelData.subtitle
                            elide: row.modelData.kind === "file" ? Text.ElideMiddle : Text.ElideRight
                            font.family: Look.font; font.pixelSize: 12 * card.u
                            color: Look.faint
                        }
                    }

                    HoverHandler { id: rowHover }
                    TapHandler { onTapped: root.activate(row.modelData, "open") }

                    // Drag a file out, onto a folder or an upload button.
                    DragHandler {
                        enabled: row.modelData.kind === "file"
                        target: null
                        onActiveChanged: if (active) { root.selected = row.index; root.dragOut(row, row.modelData.path); }
                    }
                }
            }

            // The selected file or clipboard entry: the picture, the folder's listing or the text,
            // and under it what it is. A file drags out like its row.
            Rectangle {
                id: pane
                visible: root.previewing
                anchors { left: list.right; right: parent.right; top: header.bottom; bottom: footer.top
                          topMargin: 12 * card.u; bottomMargin: 12 * card.u; rightMargin: 12 * card.u }
                radius: 10 * card.u
                color: Look.surface1
                border.color: Look.ink(0.06); border.width: 1
                clip: true
                readonly property var r: root.currentRow
                readonly property string kind: root.previewKind
                readonly property bool isFile: r !== null && r.kind === "file"
                readonly property bool fresh: isFile && root.peeked.path === r.path
                readonly property bool clipFresh: r !== null && r.kind === "clip" && root.clipText.id === r.id
                readonly property bool isWord: r !== null && r.kind !== "file" && r.kind !== "clip"

                DragHandler {
                    target: null
                    enabled: pane.isFile
                    onActiveChanged: if (active) root.dragOut(pane, pane.r.path)
                }
                TapHandler { onDoubleTapped: root.activate(pane.r, "open") }

                Text {
                    visible: pane.r === null
                    anchors.centerIn: parent
                    text: root.active === "clip" ? "Nothing to show" : root.active === "dict" ? "A word's meanings show here"
                        : "Pick a file to see it here"
                    font.family: Look.font; font.pixelSize: 13 * card.u
                    color: Look.faint
                }

                Item {
                    id: stage
                    anchors { left: parent.left; right: parent.right; top: parent.top; bottom: info.top; margins: 16 * card.u }

                    Image {
                        anchors.fill: parent
                        visible: pane.kind === "image" || pane.kind === "pdf"
                        source: !pane.r ? "" : pane.kind === "pdf" ? root.fileUrl(root.peeked.thumb)
                              : pane.kind !== "image" ? "" : root.fileUrl(pane.isFile ? pane.r.path : pane.r.image)
                        sourceSize.width: 1600
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        cache: false
                        smooth: true; mipmap: true
                    }

                    // A folder: how many things are in it, then them, folders first in the accent.
                    Column {
                        visible: pane.kind === "dir"
                        anchors.fill: parent
                        spacing: 4 * card.u
                        Text {
                            text: pane.fresh ? (root.peeked.lines[0] === "0" ? "Empty" : root.peeked.lines[0] + " items") : ""
                            font.family: Look.font; font.pixelSize: 11 * card.u; font.weight: 650; font.letterSpacing: 0.6
                            color: Look.faint
                            bottomPadding: 6 * card.u
                        }
                        Repeater {
                            model: pane.kind === "dir" ? root.peeked.lines.slice(1, 1 + Math.max(0, Math.floor((stage.height - 28 * card.u) / (22 * card.u)))) : []
                            Text {
                                required property string modelData
                                width: stage.width
                                text: modelData
                                elide: Text.ElideMiddle
                                font.family: Look.font; font.pixelSize: 14 * card.u
                                color: modelData.endsWith("/") ? Look.accent : Look.dim
                            }
                        }
                    }

                    // A text file's first lines.
                    Text {
                        visible: pane.kind === "text"
                        anchors.fill: parent
                        text: pane.kind === "text" ? root.peeked.lines.join("\n") : ""
                        textFormat: Text.PlainText
                        wrapMode: Text.NoWrap
                        clip: true
                        font.family: "monospace"; font.pixelSize: 13 * card.u
                        color: Look.dim
                        lineHeight: 1.15
                    }

                    // Copied text, in full (cliphist's one-line preview until it's read).
                    Text {
                        visible: pane.kind === "cliptext"
                        anchors.fill: parent
                        text: !pane.r || pane.kind !== "cliptext" ? "" : pane.clipFresh ? root.clipText.text : pane.r.title
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        clip: true
                        font.family: Look.font; font.pixelSize: 15 * card.u
                        color: Look.text
                        lineHeight: 1.2
                    }

                    // A word: its meanings, numbered under each part of speech, each with an example
                    // and the other words for it. Scrolls when there are many (wheel or drag).
                    Flickable {
                        id: meanings
                        visible: pane.kind === "dict"
                        anchors.fill: parent
                        clip: true
                        contentHeight: sensesColumn.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        readonly property var entry: pane.kind === "dict" ? root.defined : ({})
                        onEntryChanged: contentY = 0

                        Column {
                            id: sensesColumn
                            width: meanings.width
                            spacing: 10 * card.u

                            Text {
                                width: parent.width
                                text: pane.r ? (meanings.entry.senses?.[0]?.lemma || pane.r.title) : ""
                                elide: Text.ElideRight
                                font.family: Look.font; font.pixelSize: 26 * card.u; font.weight: 650
                                color: Look.accent
                            }
                            Text {
                                visible: !(meanings.entry.senses?.length)
                                width: parent.width
                                wrapMode: Text.Wrap
                                text: !pane.r ? "" : meanings.entry.correct === false
                                    ? (meanings.entry.suggestions?.length ? "Misspelt. ↵ on a guess copies it, → looks it up."
                                                                         : "Not a word hunspell knows.")
                                    : "Spelt right, but WordNet has no entry for it (a name, a plural or an inflection it doesn't know)."
                                font.family: Look.font; font.pixelSize: 14 * card.u
                                color: Look.dim
                            }

                            Repeater {
                                model: (meanings.entry.senses || []).map((s, i, all) => ({
                                    sense: s,
                                    first: i === 0 || all[i - 1].pos !== s.pos,
                                    n: all.slice(0, i + 1).filter(x => x.pos === s.pos).length
                                }))
                                Column {
                                    id: sense
                                    required property var modelData
                                    readonly property var others: modelData.sense.words.filter(w => w.toLowerCase() !== (pane.r ? pane.r.title.toLowerCase() : "")
                                                                                              && w.toLowerCase() !== modelData.sense.lemma.toLowerCase())
                                    width: sensesColumn.width
                                    spacing: 3 * card.u

                                    Text {
                                        visible: sense.modelData.first
                                        text: sense.modelData.sense.pos.toUpperCase()
                                        topPadding: 6 * card.u; bottomPadding: 2 * card.u
                                        font.family: Look.font; font.pixelSize: 11 * card.u; font.weight: 650; font.letterSpacing: 0.8
                                        color: Look.faint
                                    }
                                    Row {
                                        width: parent.width
                                        spacing: 8 * card.u
                                        Text {
                                            id: num
                                            text: sense.modelData.n + "."
                                            font.family: Look.font; font.pixelSize: 15 * card.u; font.features: { "tnum": 1 }
                                            color: Look.faint
                                        }
                                        Column {
                                            width: parent.width - num.width - parent.spacing
                                            spacing: 3 * card.u
                                            Text {
                                                width: parent.width
                                                text: sense.modelData.sense.gloss
                                                wrapMode: Text.Wrap
                                                font.family: Look.font; font.pixelSize: 15 * card.u
                                                color: Look.text
                                                lineHeight: 1.15
                                            }
                                            Text {
                                                width: parent.width
                                                visible: sense.modelData.sense.examples.length > 0
                                                text: sense.modelData.sense.examples.slice(0, 2).map(e => "“" + e + "”").join("   ")
                                                wrapMode: Text.Wrap
                                                font.family: Look.font; font.pixelSize: 13 * card.u; font.italic: true
                                                color: Look.faint
                                            }
                                            Text {
                                                width: parent.width
                                                readonly property var all: sense.others.concat(sense.modelData.sense.similar || [])
                                                visible: all.length > 0
                                                text: "≈ " + all.join(", ")
                                                wrapMode: Text.Wrap
                                                font.family: Look.font; font.pixelSize: 13 * card.u
                                                color: Look.dim
                                            }
                                            Text {
                                                width: parent.width
                                                visible: (sense.modelData.sense.broader || []).length > 0
                                                text: "a kind of " + (sense.modelData.sense.broader || []).join(", ")
                                                wrapMode: Text.Wrap
                                                font.family: Look.font; font.pixelSize: 13 * card.u
                                                color: Look.faint
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Anything else: its type's icon (or a tile with its extension).
                    Column {
                        visible: pane.kind === "other"
                        anchors.centerIn: parent
                        spacing: 12 * card.u
                        readonly property string icon: pane.fresh ? Quickshell.iconPath(root.peeked.mime.replace("/", "-"), true) : ""
                        IconImage {
                            anchors.horizontalCenter: parent.horizontalCenter
                            visible: parent.icon !== ""
                            implicitSize: Math.round(80 * card.u)
                            source: parent.icon
                        }
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            visible: parent.icon === ""
                            width: 80 * card.u; height: 80 * card.u; radius: 16 * card.u
                            color: Look.tint(Look.accent, 0.10)
                            border.color: Look.tint(Look.accent, 0.22)
                            Text {
                                anchors.centerIn: parent
                                text: !pane.r ? "" : !pane.isFile ? "DATA"
                                    : (pane.r.path.slice(pane.r.path.lastIndexOf(".") + 1) || "?").slice(0, 4).toUpperCase()
                                font.family: Look.font; font.pixelSize: 16 * card.u; font.weight: 650; font.letterSpacing: 0.6
                                color: Look.accent
                            }
                        }
                    }
                }

                // What it is: a file's name, then size · modified · type; a clipboard entry's kind.
                Column {
                    id: info
                    visible: pane.r !== null
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 16 * card.u }
                    spacing: 3 * card.u
                    Rectangle { width: parent.width; height: 1; color: Look.ink(0.06) }
                    Item { width: 1; height: 8 * card.u }
                    Text {
                        width: parent.width
                        text: !pane.r ? "" : pane.isFile || pane.isWord ? pane.r.title
                            : pane.r.image ? "Copied image" : pane.r.binary ? "Copied data" : "Copied text"
                        elide: Text.ElideMiddle
                        font.family: Look.font; font.pixelSize: 15 * card.u; font.weight: 600
                        color: Look.text
                    }
                    Text {
                        width: parent.width
                        text: {
                            const r = pane.r;
                            if (!r) return "";
                            if (pane.isWord) {
                                const e = root.defined;
                                if (pane.kind !== "dict") return r.kind === "suggestion" ? "a guess at “" + root.word.word + "”" : "";
                                const n = e.senses.length;
                                return [e.correct ? "spelt right" : "misspelt",
                                        n ? n + (n === 1 ? " meaning" : " meanings") : "",
                                        [...new Set(e.senses.map(x => x.pos))].join(", ")].filter(x => x !== "").join("  ·  ");
                            }
                            if (!pane.isFile) {
                                if (r.image || r.binary) return r.title.replace(/^(Image|Data) · /, "");
                                if (!pane.clipFresh) return "";
                                const t = root.clipText.text;
                                const n = t.split("\n").length;
                                return (t.length >= 20000 ? "20,000+" : t.length.toLocaleString()) + " characters  ·  "
                                    + n + (n === 1 ? " line" : " lines");
                            }
                            if (!pane.fresh) return r.subtitle;
                            return [
                                root.peeked.size !== "" ? root.humanSize(root.peeked.size) : "",
                                root.peeked.modified ? "Modified " + new Date(root.peeked.modified * 1000).toLocaleString(Qt.locale(), "d MMM yyyy, HH:mm")
                                    + " (" + root.ago(Number(root.peeked.modified)) + ")" : "",
                                root.peeked.mime,
                                r.subtitle
                            ].filter(x => x !== "").join("  ·  ");
                        }
                        elide: Text.ElideRight
                        font.family: Look.font; font.pixelSize: 12 * card.u
                        font.features: { "tnum": 1 }
                        color: Look.faint
                    }
                }
            }

            // Renaming a file: a box over the card with the name, the part before the extension
            // selected. ↵ renames, esc (or a click outside the box) cancels.
            Rectangle {
                anchors.fill: parent
                visible: root.renaming !== null
                color: Qt.rgba(0, 0, 0, 0.55)
                MouseArea { anchors.fill: parent; onClicked: root.stopRename() }

                Rectangle {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 48 * card.u, 640 * card.u)
                    height: renameColumn.implicitHeight + 40 * card.u
                    radius: 12 * card.u
                    color: Look.surface1
                    border.color: Look.ink(0.10); border.width: 1
                    MouseArea { anchors.fill: parent }   // clicks in the box stay in it

                    Column {
                        id: renameColumn
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 * card.u }
                        spacing: 10 * card.u

                        Text {
                            text: "RENAME"
                            font.family: Look.font; font.pixelSize: 11 * card.u; font.weight: 650; font.letterSpacing: 0.8
                            color: Look.accent
                        }
                        Text {
                            width: parent.width
                            text: root.renaming ? root.renaming.subtitle : ""
                            elide: Text.ElideMiddle
                            font.family: Look.font; font.pixelSize: 12 * card.u
                            color: Look.faint
                        }
                        Rectangle {
                            width: parent.width
                            height: 44 * card.u
                            radius: 8 * card.u
                            color: Look.surface0
                            border.color: root.renameError !== "" ? Look.attention : Look.tint(Look.accent, 0.45)
                            border.width: 1

                            TextInput {
                                id: renameInput
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 * card.u }
                                clip: true
                                font.family: Look.font; font.pixelSize: 17 * card.u
                                color: Look.text
                                selectionColor: Look.tint(Look.accent, 0.35)
                                selectedTextColor: Look.text
                                cursorDelegate: Rectangle { width: 2; color: Look.accent; visible: renameInput.cursorVisible }
                                onTextEdited: root.renameError = ""
                                Keys.onPressed: event => {
                                    if (event.key === Qt.Key_Escape) root.stopRename();
                                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.rename(text);
                                    else return;
                                    event.accepted = true;
                                }

                                Connections {
                                    target: root
                                    function onRenamingChanged() {
                                        const r = root.renaming;
                                        if (!r) return;
                                        const dir = r.title.endsWith("/");
                                        const name = dir ? r.title.slice(0, -1) : r.title;
                                        renameInput.text = name;
                                        const dot = name.lastIndexOf(".");
                                        renameInput.select(0, !dir && dot > 0 ? dot : name.length);
                                        renameInput.forceActiveFocus();
                                    }
                                }
                            }
                        }
                        Text {
                            width: parent.width
                            text: root.renameError !== "" ? root.renameError : "↵ rename    esc cancel"
                            wrapMode: Text.Wrap
                            font.family: Look.font; font.pixelSize: 11 * card.u
                            color: root.renameError !== "" ? Look.attention : Look.faint
                        }
                    }
                }
            }

            // Moving a file to the trash: ↵ confirms, esc (or a click outside the box) cancels.
            Rectangle {
                anchors.fill: parent
                visible: root.deleting !== null
                color: Qt.rgba(0, 0, 0, 0.55)
                MouseArea { anchors.fill: parent; onClicked: root.stopDelete() }

                Item {
                    id: trashKeys
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Escape) root.stopDelete();
                        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.trash();
                        else return;
                        event.accepted = true;
                    }
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 48 * card.u, 640 * card.u)
                    height: trashColumn.implicitHeight + 40 * card.u
                    radius: 12 * card.u
                    color: Look.surface1
                    border.color: Look.tint(Look.attention, 0.45); border.width: 1
                    MouseArea { anchors.fill: parent }   // clicks in the box stay in it

                    Column {
                        id: trashColumn
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 * card.u }
                        spacing: 10 * card.u

                        Text {
                            text: "MOVE TO TRASH"
                            font.family: Look.font; font.pixelSize: 11 * card.u; font.weight: 650; font.letterSpacing: 0.8
                            color: Look.attention
                        }
                        Text {
                            width: parent.width
                            text: root.deleting ? root.deleting.title : ""
                            elide: Text.ElideMiddle
                            font.family: Look.font; font.pixelSize: 19 * card.u; font.weight: 600
                            color: Look.text
                        }
                        Text {
                            width: parent.width
                            text: !root.deleting ? "" : root.deleting.subtitle
                                + (root.deleting.dir ? "    the folder and everything in it" : "")
                            elide: Text.ElideMiddle
                            font.family: Look.font; font.pixelSize: 12 * card.u
                            color: Look.faint
                        }
                        Text {
                            width: parent.width
                            text: root.deleteError !== "" ? root.deleteError : "↵ move to trash    esc cancel    (restore it from the Trash)"
                            wrapMode: Text.Wrap
                            font.family: Look.font; font.pixelSize: 11 * card.u
                            color: root.deleteError !== "" ? Look.attention : Look.faint
                        }
                    }
                }
            }
        }

        // Focus the query each time the window maps.
        Connections {
            target: root
            function onRenamingChanged() { if (!root.renaming) input.forceActiveFocus(); }
            function onDeletingChanged() { if (root.deleting) trashKeys.forceActiveFocus(); else input.forceActiveFocus(); }
        }
        onVisibleChanged: if (visible) input.forceActiveFocus()
    }
}
