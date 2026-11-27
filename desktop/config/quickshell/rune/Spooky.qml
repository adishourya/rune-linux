pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// spooky sessions and their runeterm colours. Sessions (animal, name, open or detached)
// come from `spooky ls`; each session's colour from runeterm's
// ~/.local/state/runeterm/accents ("name #rrggbb" per line).
//
// The current session is the one in the runeterm window you were last in, from runeterm's
// ~/.rune_state_exports ("key = value": session, accent, ...). Before runeterm has written it
// (or if that session is gone), the first open session stands in.
Singleton {
    id: root

    property var sessions: []
    readonly property string fallback: "#8ab5f7"   // runeterm's default accent

    function isHex(c) { return /^#[0-9a-fA-F]{6}$/.test(c ?? ""); }

    // ~/.rune_state_exports as an object: { session, animal, accent, theme }.
    readonly property var exported: {
        const out = {};
        for (const line of exportsFile.text().split("\n")) {
            const eq = line.indexOf("=");
            if (line.trim().startsWith("#") || eq < 0) continue;
            out[line.slice(0, eq).trim()] = line.slice(eq + 1).trim();
        }
        return out;
    }
    readonly property var current: sessions.find(s => s.open && s.name === exported.session)
        ?? sessions.find(s => s.open) ?? null

    // Session `name`'s colour from runeterm's accents file, or `otherwise` if it has none.
    function colorOf(name, otherwise) {
        const line = accents.text().split("\n").find(l => l.split(" ")[0] === name);
        const hex = line ? line.split(" ")[1] : "";
        return isHex(hex) ? hex : (otherwise ?? fallback);
    }
    // The colour always comes from the accents file, which runeterm rewrites the moment a
    // session's colour is changed. The exported accent is only a stand-in for a session the
    // accents file doesn't list yet (it can lag behind: runeterm only exports from the focused
    // window).
    readonly property color accent: {
        const name = current?.name ?? exported.session;
        const exportedAccent = name === exported.session && isHex(exported.accent) ? exported.accent : fallback;
        return name ? colorOf(name, exportedAccent) : exportedAccent;
    }

    // Reopens an existing, detached session. Never makes one: `runeterm attach NAME` would
    // create NAME if it were gone, so spooky is asked again right before, and the attach only
    // happens if the session is still there and not already open.
    // Hand the colour to Firefox: <profile>/chrome/rune-accent.css, imported by userChrome.css and
    // userContent.css (read when Firefox starts). The profile is the default one in profiles.ini
    // (~/.config/mozilla/firefox, or ~/.mozilla/firefox before Firefox moved it). A profile with no
    // chrome/ styles yet gets rune-linux's (/usr/share/rune/firefox), when that's installed.
    readonly property var firefoxDirs: [Quickshell.env("HOME") + "/.config/mozilla/firefox", Quickshell.env("HOME") + "/.mozilla/firefox"]
    FileView {
        id: profilesIni
        path: root.firefoxDirs[0] + "/profiles.ini"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoadFailed: if (path.startsWith(root.firefoxDirs[0])) path = root.firefoxDirs[1] + "/profiles.ini"
    }
    // The default profile's folder: the [Install…] section's Default= (what Firefox opens), else the
    // profile marked Default=1, else the first one.
    readonly property string firefoxProfile: {
        const text = profilesIni.text();
        if (!text) return "";
        const sections = [];
        for (const line of text.split("\n")) {
            const t = line.trim();
            if (t.startsWith("[")) sections.push({ name: t.slice(1, -1) });
            else if (sections.length && t.includes("=")) sections[sections.length - 1][t.slice(0, t.indexOf("="))] = t.slice(t.indexOf("=") + 1);
        }
        const base = profilesIni.path.slice(0, profilesIni.path.lastIndexOf("/"));
        const install = sections.find(s => s.name.startsWith("Install") && s.Default);
        const profiles = sections.filter(s => s.name.startsWith("Profile") && s.Path);
        const p = install ? profiles.find(s => s.Path === install.Default) ?? { Path: install.Default, IsRelative: "1" }
                          : profiles.find(s => s.Default === "1") ?? profiles[0];
        if (!p) return "";
        return p.IsRelative === "0" ? p.Path : base + "/" + p.Path;
    }
    onFirefoxProfileChanged: {
        if (!firefoxProfile) return;
        Quickshell.execDetached(["sh", "-c", 'c="$1/chrome"; s=/usr/share/rune/firefox; mkdir -p "$c"; [ -d "$s" ] || exit 0; for f in userChrome.css userContent.css; do [ -e "$c/$f" ] || cp "$s/$f" "$c/$f"; done', "sh", firefoxProfile]);
        handOutAccent();
    }
    FileView {
        id: firefoxAccent
        path: root.firefoxProfile ? root.firefoxProfile + "/chrome/rune-accent.css" : ""
        blockLoading: true
        printErrors: false
    }
    // …and to dunst: dunstrc.d/50-rune-accent.conf, applied live with `dunstctl reload`.
    FileView {
        id: dunstAccent
        path: Quickshell.env("HOME") + "/.config/dunst/dunstrc.d/50-rune-accent.conf"
        blockLoading: true
    }
    // …and, under sway, to the focused window's titlebar: accent.conf (included by sway/config, so
    // a reload keeps it), applied live with swaymsg. runeterm's pane colour with the accent through it.
    FileView {
        id: swayAccent
        path: Quickshell.env("HOME") + "/.config/sway/accent.conf"
        blockLoading: true
        printErrors: false
    }
    // …and, under Hyprland, to the focused window's border: accent.lua (required by hyprland.lua,
    // so a reload keeps it), applied live with `hyprctl eval`. The colour lifted a little toward
    // white so it stands out against the wallpaper (the colour, deep); unfocused borders are clear.
    FileView {
        id: hyprAccent
        path: Quickshell.env("HOME") + "/.config/hypr/accent.lua"
        blockLoading: true
        printErrors: false
    }
    function hyprBorders(c) {
        const k = 0.2;
        const lifted = Qt.rgba(c.r + (1 - c.r) * k, c.g + (1 - c.g) * k, c.b + (1 - c.b) * k, 1);
        return "hl.config({ general = { col = { active_border = \"rgba(" + lifted.toString().slice(1) + "ff)\", "
            + "inactive_border = \"rgba(00000000)\" } } })";
    }

    function swayTitlebar(c) {
        const pane = Qt.rgba(0x10 / 255, 0x10 / 255, 0x10 / 255, 1);
        const k = 0.22;
        const mixed = Qt.rgba(pane.r + (c.r - pane.r) * k, pane.g + (c.g - pane.g) * k, pane.b + (c.b - pane.b) * k, 1);
        const hex = mixed.toString();
        return "client.focused " + [hex, hex, "#eef0f3", hex, hex].join(" ");
    }

    // Also on startup: the accent can be right from the start, and then never "changes".
    Component.onCompleted: handOutAccent()
    onAccentChanged: handOutAccent()
    function handOutAccent() {
        const hex = accent.toString();
        const css = ":root { --rune-accent: " + hex + "; }\n";
        if (firefoxAccent.path && firefoxAccent.text() !== css) firefoxAccent.setText(css);

        const conf = "# Written by the rune bar (~/.config/quickshell/rune/Spooky.qml): the current spooky session's colour.\n"
            + "[urgency_normal]\n    frame_color = \"" + hex + "33\"\n    highlight = \"" + hex + "\"\n"
            + "[urgency_low]\n    highlight = \"" + hex + "\"\n";
        if (dunstAccent.text() !== conf) {
            dunstAccent.setText(conf);
            Quickshell.execDetached(["dunstctl", "reload"]);
        }

        if (Wm.sway) {
            const line = swayTitlebar(accent);
            const file = "# Written by the rune bar (~/.config/quickshell/rune/Spooky.qml): the current spooky session's colour.\n" + line + "\n";
            if (swayAccent.text() !== file) swayAccent.setText(file);
            Quickshell.execDetached(["swaymsg", line]);
        } else {
            const lua = hyprBorders(accent);
            const file = "-- Written by the rune bar (~/.config/quickshell/rune/Spooky.qml): the current spooky session's colour.\n" + lua + "\n";
            if (hyprAccent.text() !== file) hyprAccent.setText(file);
            Quickshell.execDetached(["hyprctl", "eval", lua]);
        }
    }

    function attach(name) {
        check.target = name;
        check.running = true;
    }
    Process {
        id: check
        property string target: ""
        command: ["spooky", "ls"]
        stdout: StdioCollector {
            onStreamFinished: {
                const ok = text.split("\n").slice(1).some(line => {
                    const f = line.trim().split(/\s+/);
                    return f.length >= 3 && f[1] === check.target && f[2] !== "open";
                });
                if (ok)
                    Quickshell.execDetached(["runeterm", "attach", check.target]);
                ls.running = true;   // refresh the list either way
            }
        }
    }

    // runeterm replaces this file with a rename. The watch follows that (checked), and the timer
    // below re-reads it too, in case a watch is ever lost.
    FileView {
        id: exportsFile
        path: Quickshell.env("HOME") + "/.rune_state_exports"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }

    FileView {
        id: accents
        path: Quickshell.env("HOME") + "/.local/state/runeterm/accents"
        watchChanges: true
        onFileChanged: reload()
    }

    Process {
        id: ls
        command: ["spooky", "ls"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const out = [];
                for (const line of text.split("\n").slice(1)) {
                    const f = line.trim().split(/\s+/);
                    if (f.length >= 3) out.push({ animal: f[0], name: f[1], open: f[2] === "open" });
                }
                if (JSON.stringify(out) !== JSON.stringify(root.sessions)) root.sessions = out;
            }
        }
    }
    Timer {
        interval: 3000; running: true; repeat: true
        onTriggered: { ls.running = true; exportsFile.reload(); }
    }
}
