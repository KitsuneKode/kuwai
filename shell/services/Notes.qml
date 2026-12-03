pragma Singleton

// Quick notes: one line from the launcher ("note buy milk") or `kuwai note …`,
// appended to ~/Notes/inbox.md as a timestamped Markdown list item. Plain
// text you own: open it in any editor, sync it however you like.
// (No braces before the pragma: Quickshell's scanner stops at the first.)

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "../modules/notes/notes.mjs" as N

Singleton {
    id: root

    readonly property string dir: (Quickshell.env("KUWAI_NOTES") || Quickshell.env("HOME") + "/Notes").replace(/\/+$/, "")
    readonly property string file: root.dir + "/" + N.INBOX
    property int added: 0
    property bool shown: false
    property var screen: null
    property var notes: N.parseListing("", root.dir, new Date())
    property bool listed: false
    signal touched(string path)

    // The line goes in as an argument ("$2"), never into the command.
    function add(text) {
        const t = String(text || "").trim();
        if (!t) return false;
        // ISO, not the locale (config/Dates): a stamp in a text file sorts and greps.
        const stamp = Qt.formatDateTime(new Date(), "yyyy-MM-dd HH:mm");
        appender.createObject(root, { line: t, stamp: stamp });
        added++;
        Moments.show({ kind: "note", glyph: "\u{f0219}", label: "Noted", value: "", ring: -1, tone: Theme.textPrimary }, 1400);
        return true;
    }
    Component {
        id: appender
        Process {
            property string line
            property string stamp
            running: true
            command: ["sh", "-c", 'mkdir -p "$(dirname "$1")" && printf -- "- %s · %s\\n" "$3" "$2" >> "$1"', "sh", root.file, line, stamp]
            onExited: { root.touched(root.file); root.refresh(); destroy(); }
        }
    }
    function open() { Apps.run(["sh", "-c", 'mkdir -p "$(dirname "$1")" && { [ -s "$1" ] || printf "# Notes\\n\\n" >> "$1"; } && { gio open "$1" 2>/dev/null || xdg-open "$1"; }', "sh", root.file]); }

    function show(screenName) {
        root.screen = screenName ? Screens.screenNamed(screenName) : Screens.focused;
        if (Clipboard.open) Clipboard.open = false;
        if (Island.panel !== "" && !Island.keyless) Island.close();
        refresh();
        shown = true;
    }
    function hide() { shown = false; }
    function toggle(screenName) {
        if (shown) hide();
        else show(screenName);
    }

    function owns(path) { return N.inside(root.dir, path); }
    function pathOf(name) { return root.dir + "/" + name; }

    property bool relist: false
    function refresh() {
        if (lister.running) { relist = true; return; }
        lister.running = true;
    }
    Process {
        id: lister
        command: ["sh", "-c", 'mkdir -p "$1" && find "$1" -maxdepth 1 -type f -name "*.md" -printf "%T@\\t%f\\n"', "sh", root.dir]
        stdout: StdioCollector {
            onStreamFinished: {
                root.notes = N.parseListing(text, root.dir, new Date());
                root.listed = true;
            }
        }
        onExited: if (root.relist) { root.relist = false; running = true; }
    }

    function createNote(name, cb) {
        const title = String(name || "").trim();
        const fileName = N.freeName(N.slug(title), root.notes.map(n => n.name));
        if (!N.safeName(fileName)) { if (cb) cb(""); return ""; }
        const path = root.pathOf(fileName);
        creator.createObject(root, { want: path, title: title || "Untitled", done: cb || null });
        return path;
    }
    Component {
        id: creator
        Process {
            property string want
            property string title
            property var done
            running: true
            command: ["sh", "-c", 'mkdir -p "$(dirname "$1")" && { set -C; printf "# %s\\n\\n" "$2" > "$1"; } 2>/dev/null; [ -f "$1" ]', "sh", want, title]
            onExited: code => {
                const cb = done;
                done = null;
                root.refresh();
                if (cb) cb(code === 0 ? want : "");
                destroy();
            }
        }
    }

    function readNote(path, cb) {
        if (!owns(path)) { if (cb) cb("", false); return; }
        reader.createObject(root, { want: path, done: cb || null });
    }
    Component {
        id: reader
        Process {
            property string want
            property var done
            running: true
            command: ["cat", "--", want]
            stdout: StdioCollector { id: readOut }
            onExited: code => {
                const cb = done;
                done = null;
                if (cb) cb(code === 0 ? readOut.text : "", code === 0);
                destroy();
            }
        }
    }

    property var writing: ({})
    property var queued: ({})
    function writeNote(path, content, cb) {
        if (!owns(path)) { if (cb) cb(false); return; }
        const body = String(content === undefined || content === null ? "" : content);
        if (writing[path]) {
            const prev = queued[path];
            const next = Object.assign({}, queued);
            next[path] = { content: body, cbs: (prev ? prev.cbs : []).concat(cb ? [cb] : []) };
            queued = next;
            return;
        }
        startWrite(path, body, cb ? [cb] : []);
    }
    function startWrite(path, body, cbs) {
        const w = Object.assign({}, writing);
        w[path] = true;
        writing = w;
        writer.createObject(root, { want: path, payload: body, done: cbs });
    }
    function wrote(path, ok, cbs) {
        const w = Object.assign({}, writing);
        delete w[path];
        writing = w;
        for (const cb of cbs) cb(ok);
        const q = queued[path];
        if (!q) { refresh(); return; }
        const next = Object.assign({}, queued);
        delete next[path];
        queued = next;
        startWrite(path, q.content, q.cbs);
    }
    Component {
        id: writer
        Process {
            property string want
            property string payload
            property var done: []
            running: true
            stdinEnabled: true
            command: ["sh", "-c", 'd=$(dirname "$1") && mkdir -p "$d" && t=$(mktemp "$d/.kuwai-note.XXXXXX") || exit 1; cat > "$t" && mv -f "$t" "$1" || { rm -f "$t"; exit 1; }', "sh", want]
            onStarted: {
                write(payload);
                payload = "";
                stdinEnabled = false;
            }
            onExited: code => {
                root.wrote(want, code === 0, done);
                destroy();
            }
        }
    }

    function deleteNote(path, cb) {
        if (!owns(path) || path === root.file) { if (cb) cb(false); return; }
        trasher.createObject(root, { want: path, done: cb || null });
    }
    Component {
        id: trasher
        Process {
            property string want
            property var done
            running: true
            command: ["sh", "-c", 'gio trash -- "$1"', "sh", want]
            onExited: code => {
                const cb = done;
                done = null;
                root.refresh();
                if (cb) cb(code === 0);
                destroy();
            }
        }
    }

    function openInEditor(path) {
        if (!owns(path)) return false;
        Apps.lastUserLaunchAt = Date.now();
        Apps.run([Paths.bin + "/kuwai-term", "--title", N.titleOf(path.slice(root.dir.length + 1), new Date()), "--",
                  "sh", "-c", 'f="$1"; mkdir -p "$(dirname "$f")"; [ -e "$f" ] || : > "$f"; command -v nvim >/dev/null 2>&1 && exec nvim -- "$f"; set -- ${VISUAL:-${EDITOR:-vi}}; exec "$@" "$f"', "sh", path]);
        return true;
    }

    IpcHandler {
        target: "note"
        function add(text: string): bool { return root.add(text); }
        function open(): void { root.open(); }
        function toggle(): void { root.toggle(""); }
        function show(): void { root.show(""); }
        function hide(): void { root.hide(); }
        function list(): string {
            root.refresh();
            return JSON.stringify(root.notes.map(n => ({ name: n.name, title: n.title, path: n.path, mtime: n.mtime })));
        }
    }
}
