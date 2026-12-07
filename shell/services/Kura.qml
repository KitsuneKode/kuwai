pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "kuraClient.mjs" as K
import "links.mjs" as Links
import "dropShelf.mjs" as DropShelfLogic

Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME") || ""
    property int users: 0
    property bool pinned: false
    readonly property bool wanted: users > 0 && !pinned
    property string phase: "idle"
    property var caps: []
    property var folded: []
    property string field: ""
    property int cursor: 0
    property var removed: []
    property var chips: []
    property var hits: []
    property var thumbs: ({})
    property bool searching: false
    property bool answered: false
    property int seq: 0
    property int shownId: 0
    property string sentKey: ""
    property string lastLine: ""
    property int crashes: 0
    property int dupsSeq: 0
    property var dups: ({ path: "", paths: [], loading: false })
    property var trashPending: []
    readonly property var shown: K.shownHits(hits, trashPending)
    readonly property bool gridAuto: K.wantsGrid(chips.concat(folded))
    readonly property bool empty: field === "" && folded.length === 0
    readonly property bool canUndo: trashPending.length > 0
    readonly property string undoLabel: trashPending.length ? "Moved " + K.nameOf(trashPending[trashPending.length - 1].path) + " to Trash" : ""
    signal refolded(int cursor)

    function hold() {
        users++;
        if (pinned) return;
        if (phase === "missing") phase = "idle";
        crashes = 0;
        queryNow();
    }
    function release() {
        users = Math.max(0, users - 1);
        if (users > 0) return;
        retry.stop();
        querySoon.stop();
        reset();
    }
    function reset() {
        folded = [];
        field = "";
        cursor = 0;
        removed = [];
        chips = [];
        hits = [];
        thumbs = ({});
        searching = false;
        answered = false;
        lastLine = "";
        sentKey = "";
        dups = { path: "", paths: [], loading: false };
        if (!pinned) phase = "idle";
    }
    function stage(d) {
        const v = d && typeof d === "object" ? d : {};
        pinned = true;
        phase = typeof v.phase === "string" ? v.phase : "ready";
        answered = v.answered !== false;
        folded = (Array.isArray(v.folded) ? v.folded : []).map(K.cleanChip).filter(c => !!c);
        chips = (Array.isArray(v.chips) ? v.chips : []).map(K.cleanChip).filter(c => !!c);
        hits = (Array.isArray(v.hits) ? v.hits : []).map(K.cleanHit).filter(h => !!h);
        field = typeof v.field === "string" ? v.field : "";
        cursor = field.length;
        refolded(cursor);
    }
    function keyOf() { return JSON.stringify([folded.map(c => c.id), field, removed]); }

    function setField(text, at) {
        cursor = at;
        if (text === field) return;
        field = text;
        querySoon.restart();
    }
    function setCursor(at) { cursor = at; }
    function unfold() {
        const u = K.unfoldLast(folded, field);
        if (!u) return false;
        folded = u.folded;
        field = u.field;
        cursor = u.cursor;
        refolded(u.cursor);
        querySoon.restart();
        return true;
    }
    function removeChip(id) {
        const r = K.removeChip(folded, removed, id);
        folded = r.folded;
        removed = r.removed;
        queryNow();
    }
    function addWord(raw) {
        const next = K.addWord(folded, raw, field);
        if (next === field) return;
        field = next;
        cursor = next.length;
        refolded(cursor);
        queryNow();
    }
    function clear() {
        folded = [];
        field = "";
        cursor = 0;
        removed = [];
        refolded(0);
        queryNow();
    }

    Timer { id: querySoon; interval: Theme.hoverMs; onTriggered: root.queryNow() }
    function queryNow() {
        querySoon.stop();
        if (pinned || !proc.running || phase !== "ready") return;
        const probe = K.queryLine(0, folded, field, removed);
        if (probe === lastLine) return;
        lastLine = probe;
        seq++;
        sentKey = keyOf();
        searching = true;
        proc.write(K.queryLine(seq, folded, field, removed));
    }

    function take(line) {
        const ev = K.parseLine(line);
        if (!ev) return;
        if (ev.op === "hello") {
            if (!K.speaks(ev)) { crashes = 3; phase = "error"; return; }
            caps = ev.caps;
            phase = "ready";
            crashes = 0;
            lastLine = "";
            queryNow();
        } else if (ev.op === "result") {
            if (ev.id !== seq) return;
            searching = false;
            answered = true;
            shownId = ev.id;
            chips = ev.chips;
            thumbs = ({});
            hits = ev.hits;
            if (sentKey === keyOf()) {
                const f = K.fold(ev.chips, folded, field, cursor);
                if (f.changed) {
                    folded = f.folded;
                    field = f.field;
                    cursor = f.cursor;
                    lastLine = K.queryLine(0, folded, field, removed);
                    refolded(f.cursor);
                }
            }
        } else if (ev.op === "thumb") {
            if (ev.id === shownId) thumbs = K.addThumb(thumbs, ev);
        } else if (ev.op === "dups") {
            if (ev.id === dupsSeq && ev.path === dups.path) dups = { path: ev.path, paths: ev.paths, loading: false };
        } else if (ev.op === "error") {
            searching = false;
        }
    }

    Process {
        id: proc
        running: root.wanted && root.phase !== "missing" && root.phase !== "error"
        stdinEnabled: true
        command: ["setpriv", "--pdeathsig", "TERM", "--", "sh", "-c", 'PATH="$PATH:$HOME/.local/bin"; command -v kura >/dev/null 2>&1 || exit 127; exec kura serve --stdio']
        onStarted: { root.phase = "starting"; root.lastLine = ""; }
        onExited: code => {
            root.searching = false;
            if (!root.wanted) { root.phase = "idle"; return; }
            if (code === 127) { root.phase = "missing"; return; }
            root.phase = "error";
            if (++root.crashes < 3) retry.restart();
        }
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => root.take(line)
        }
    }
    Timer { id: retry; interval: Theme.undoMs / 3; onTriggered: if (root.wanted && root.phase === "error") root.phase = "idle" }
    function tryAgain() { crashes = 0; if (phase === "error" || phase === "missing") phase = "idle"; }

    function noteOpened(path) {
        const line = K.openedLine(path);
        if (line && proc.running && phase === "ready") proc.write(line);
    }
    function open(hit) {
        if (!hit || !hit.path) return;
        noteOpened(hit.path);
        Apps.open(hit.path);
        Island.close();
    }
    function reveal(hit) {
        if (!hit || !hit.path) return;
        Apps.open(K.parentOf(hit.path));
        Island.close();
    }
    function openOrigin(hit) {
        const url = hit && hit.origin ? K.originLink(hit.origin.url, Links.safeLink) : "";
        if (!url) return false;
        Apps.open(url);
        Island.close();
        return true;
    }
    function copyUri(hit) {
        if (!hit || !hit.path) return;
        Quickshell.execDetached(["wl-copy", "--type", "text/uri-list", "--", DropShelfLogic.uriList([hit.path])]);
        Moments.show({ kind: "copied", glyph: "copy", label: "File copied", value: K.nameOf(hit.path), ring: -1, tone: Theme.textPrimary }, Theme.copiedMs);
    }
    function copyPath(hit) {
        if (!hit || !hit.path) return;
        Quickshell.execDetached(["wl-copy", "--", hit.path]);
        Moments.show({ kind: "copied", glyph: "copy", label: "Path copied", value: K.nameOf(hit.path), ring: -1, tone: Theme.textPrimary }, Theme.copiedMs);
    }
    function shelve(hit) {
        if (!hit || !hit.path) return;
        Island.shelfKeep([hit.path]);
        Island.shelfShow(Island.screen);
    }
    function findDups(hit) {
        if (!hit || !hit.path) return;
        dupsSeq++;
        dups = { path: hit.path, paths: [], loading: !pinned };
        const line = K.dupsLine(dupsSeq, hit.path);
        if (line && proc.running && phase === "ready") proc.write(line);
        else dups = { path: hit.path, paths: [], loading: false };
    }
    function closeDups() { dups = { path: "", paths: [], loading: false }; }

    function trash(hit) {
        if (!hit || !hit.path) return;
        trashPending = K.stageTrash(trashPending, hit.path, Date.now());
        trashTick.restart();
    }
    function undoTrash() {
        const u = K.undoTrash(trashPending);
        trashPending = u.pending;
        return u.restored !== "";
    }
    Timer {
        id: trashTick
        interval: Theme.undoMs
        onTriggered: {
            const d = K.dueTrash(root.trashPending, Date.now(), Theme.undoMs);
            for (const p of d.due) {
                const argv = K.trashArgv(["gio"], p);
                if (!argv.length) continue;
                const t = trasher.createObject(root, { path: p, command: argv });
                if (t) t.running = true;
            }
            root.trashPending = d.pending;
            if (d.pending.length) restart();
        }
    }
    Component {
        id: trasher
        Process {
            property string path
            onExited: code => {
                if (code !== 0) Moments.show({ kind: "launch", glyph: "warning", label: "Couldn’t move to Trash", value: K.nameOf(path), ring: -1, tone: Theme.orange }, 3200);
                destroy();
            }
        }
    }
}
