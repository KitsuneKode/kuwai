pragma Singleton

// Quick notes: one line from the launcher ("note buy milk") or `kuwai note …`,
// appended to ~/Notes/inbox.md as a timestamped Markdown list item. Plain
// text you own: open it in any editor, sync it however you like.
// (No braces before the pragma: Quickshell's scanner stops at the first.)

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

Singleton {
    id: root

    readonly property string file: (Quickshell.env("KUWAI_NOTES") || Quickshell.env("HOME") + "/Notes") + "/inbox.md"
    property int added: 0
    property var items: []
    property bool loaded: false

    function parseItems(raw) {
        const lines = String(raw || "").split("\n");
        const out = [];
        for (let i = 0; i < lines.length; i++) {
            const line = lines[i];
            const m = /^\s*[-*]\s+(?:(\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2})\s*[·-]\s*)?(.+)$/.exec(line);
            if (m) out.push({ line: i, stamp: m[1] || "", text: m[2].trim() });
        }
        return out.reverse();
    }

    FileView {
        id: store
        path: root.file
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { root.items = root.parseItems(text()); root.loaded = true; }
        onLoadFailed: { root.items = []; root.loaded = true; }
    }

    // The line goes in as an argument ("$2"), never into the command.
    function add(text) {
        const t = String(text || "").trim();
        if (!t) return false;
        // ISO, not the locale (config/Dates): a stamp in a text file sorts and greps.
        const stamp = Qt.formatDateTime(new Date(), "yyyy-MM-dd HH:mm");
        Quickshell.execDetached(["sh", "-c", 'mkdir -p "$(dirname "$1")" && printf -- "- %s · %s\\n" "$3" "$2" >> "$1"', "sh", root.file, t, stamp]);
        items = [{ line: -1, stamp: stamp, text: t }, ...items];
        added++;
        Moments.show({ kind: "note", glyph: "\u{f0219}", label: "Noted", value: "", ring: -1, tone: Theme.textPrimary }, 1400);
        return true;
    }
    function remove(lineIdx) {
        if (lineIdx < 0 || !store.loaded) return false;
        const lines = store.text().split("\n");
        if (lineIdx >= lines.length) return false;
        lines.splice(lineIdx, 1);
        store.setText(lines.join("\n"));
        root.items = root.parseItems(lines.join("\n"));
        return true;
    }
    function open() {
        Apps.openText(root.file, "Notes");
    }

    IpcHandler {
        target: "note"
        function add(text: string): bool { return root.add(text); }
        function list(): string { return JSON.stringify(root.items); }
        function open(): void { root.open(); }
    }
}
