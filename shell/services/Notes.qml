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

    readonly property string helper: Paths.root + "/lib/kuwai_notes.py"
    property string folder: dir
    property string query: ""
    property var folders: []
    property var matches: []
    property var snippets: ({})
    property string problem: ""
    property var deleted: null

    function request(action, path, payload, cb, args) {
        worker.createObject(root, { command: ["python3", helper, action, dir, path].concat(args || []),
                                   payload: payload, done: cb });
    }
    Component {
        id: worker
        Process {
            property string payload
            property var done
            running: true
            stdinEnabled: true
            stdout: StdioCollector { id: result }
            onStarted: {
                if (payload) write(payload);
                payload = "";
                stdinEnabled = false;
            }
            onExited: code => {
                done(code === 0, result.text, code);
                destroy();
            }
        }
    }
    function add(text) {
        const t = String(text || "").trim();
        if (!t) return false;
        const stamp = Qt.formatDateTime(new Date(), "yyyy-MM-dd HH:mm");
        request("append", file, "- " + stamp + " · " + t + "\n", ok => {
            if (ok) { root.added++; root.touched(root.file); root.refresh(); }
            if (ok) Moments.show({ kind: "note", glyph: "note", label: "Noted", value: "", ring: -1, tone: Theme.textPrimary }, Theme.copiedMs);
            else Moments.failed({ key: "note", label: "Couldn’t save note", still: "Not lost: " + t, icon: "note", act: ["Try again", () => root.add(t)] });
        });
        return true;
    }
    function open() { request("ensure", file, "", ok => { if (ok) Apps.open(root.file); }); }

    function show(screenName) {
        if (Saver.locked) return;
        root.screen = screenName ? Screens.screenNamed(screenName) : Screens.focused;
        if (Clipboard.open) Clipboard.open = false;
        if (Island.panel !== "" && !Island.keyless) Island.close();
        query = "";
        matches = [];
        snippets = ({});
        refresh();
        shown = true;
    }
    function hide() { shown = false; query = ""; matches = []; snippets = ({}); }
    function toggle(screenName) {
        if (shown) hide();
        else show(screenName);
    }

    function owns(path) {
        if (typeof path !== "string") return false;
        const parent = path.slice(0, path.lastIndexOf("/"));
        return N.inside(dir, path) || (parent.startsWith(dir + "/") && parent.slice(dir.length + 1).split("/").every(N.safeFolder) && N.inside(parent, path));
    }
    property bool listing: false
    property bool relist: false
    function refresh() {
        if (listing) { relist = true; return; }
        listing = true;
        const target = folder, q = query;
        request("list", target, q, (ok, text) => {
            root.listing = false;
            if (root.relist) { root.relist = false; root.refresh(); return; }
            if (target !== root.folder || q !== root.query) return;
            if (!ok) { root.problem = "Couldn’t read this folder"; return; }
            const data = JSON.parse(text);
            root.folders = data.folders;
            root.matches = data.rows.filter(r => r[2]).map(r => r[1]);
            root.snippets = data.snippets || ({});
            const rows = N.parseListing(data.rows.map(r => r[0] + "\t" + r[1]).join("\n"), target, new Date());
            root.notes = target === root.dir ? rows : rows.filter(n => n.exists).map(n => Object.assign({}, n, { isInbox: false, isToday: false, title: n.name.slice(n.name.lastIndexOf("/") + 1, -3) }));
            root.listed = true;
        });
    }
    function browse(target) {
        if (target !== dir && !(target.startsWith(dir + "/") && target.slice(dir.length + 1).split("/").every(N.safeFolder))) return;
        problem = "";
        folder = target;
        query = "";
        folders = [];
        matches = [];
        snippets = ({});
        notes = [];
        refresh();
    }
    function createFolder(name, cb) {
        if (!N.safeFolder(name)) { problem = "Choose a plain folder name"; return; }
        const target = folder + "/" + name;
        request("mkdir", target, "", ok => {
            if (ok) cb(target);
            else root.problem = "Couldn’t create folder";
        });
    }
    function createNote(name, cb) {
        const title = String(name || "").trim();
        const fileName = N.freeName(N.slug(title), root.notes.map(n => n.name));
        if (!N.safeName(fileName)) { if (cb) cb(""); return ""; }
        const path = folder + "/" + fileName;
        request("create", path, title || "Untitled", ok => {
            if (!ok) root.problem = "Couldn’t create note";
            root.refresh();
            if (cb) cb(ok ? path : "");
        });
        return path;
    }
    function readNote(path, cb) {
        if (!owns(path)) { if (cb) cb("", false); return; }
        request("read", path, "", (ok, text) => {
            const doc = ok ? JSON.parse(text) : null;
            cb(ok ? doc.text : "", ok, ok ? doc.mtime_ns : "");
        });
    }

    property var writing: ({})
    property var queued: ({})
    function writeNote(path, content, cb) {
        saveNote(path, content, "", cb);
    }
    function saveNote(path, content, expected, cb) {
        if (!owns(path)) { if (cb) cb(false); return; }
        const body = String(content === undefined || content === null ? "" : content);
        if (writing[path]) {
            const prev = queued[path];
            const next = Object.assign({}, queued);
            next[path] = { content: body, expected, cbs: (prev ? prev.cbs : []).concat(cb ? [cb] : []) };
            queued = next;
            return;
        }
        startWrite(path, body, expected, cb ? [cb] : []);
    }
    function startWrite(path, body, expected, cbs) {
        const w = Object.assign({}, writing);
        w[path] = true;
        writing = w;
        request("write", path, body, (ok, text, code) => {
            const stamp = ok ? JSON.parse(text).mtime_ns : "";
            root.wrote(path, ok, stamp, code === 2, cbs);
        }, expected ? [expected] : []);
    }
    function wrote(path, ok, stamp, conflict, cbs) {
        const w = Object.assign({}, writing);
        delete w[path];
        writing = w;
        const q = queued[path];
        if (q) {
            const next = Object.assign({}, queued);
            delete next[path];
            queued = next;
            if (ok) startWrite(path, q.content, q.expected ? stamp : "", q.cbs);
            else cbs = cbs.concat(q.cbs);
        }
        for (const cb of cbs) cb(ok, stamp, conflict);
        if (!writing[path]) refresh();
    }
    function deleteNote(path, cb) {
        if (!owns(path) || path === file || writing[path]) { cb(false); return; }
        request("delete", path, "", (ok, token) => {
            if (ok) root.deleted = { path: path, token: token.trim() };
            else root.problem = "Couldn’t delete note";
            root.refresh();
            cb(ok);
        });
    }
    function undoDelete(cb) {
        const item = deleted;
        if (!item) return;
        request("restore", item.path, "", ok => {
            if (!ok) { root.problem = "Couldn’t restore · Check the name"; return; }
            if (root.deleted === item) root.deleted = null;
            root.refresh();
            cb(item.path);
        }, [item.token]);
    }
    function openInEditor(path) {
        if (!owns(path)) return false;
        Apps.lastUserLaunchAt = Date.now();
        Apps.run([Paths.bin + "/kuwai-term", "--title", N.titleOf(path.split("/").pop(), new Date()), "--",
                  "python3", helper, "editor", dir, path]);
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
