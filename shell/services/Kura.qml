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
    property bool peeking: false
    readonly property bool wanted: (users > 0 || peeking || trashBusy || drain.running) && !pinned
    readonly property bool trashBusy: trashPending.some(x => x.state === "pending" || x.state === "committing")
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
    property string problem: ""
    property int seq: 0
    property int shownId: 0
    property string sentKey: ""
    property string lastLine: ""
    property int crashes: 0
    property int dupsSeq: 0
    property var dups: ({ path: "", paths: [], loading: false })
    property var trashPending: []
    property string scope: "all"
    property string prefill: ""
    property string prefillScope: "all"
    property string peekText: ""
    property int peekSeq: 0
    property int peekLimit: K.PEEK_LIMIT
    property var peekHits: []
    property var peekThumbs: ({})
    property bool peekAnswered: false
    readonly property var shown: K.inScope(K.shownHits(hits, trashPending), scope)
    readonly property bool gridAuto: K.wantsGrid(chips.concat(folded))
    readonly property bool empty: field === "" && folded.length === 0
    readonly property string undoPath: K.undoTrash(trashPending).restored
    readonly property bool canUndo: !!undoPath
    readonly property string undoLabel: canUndo ? "Moved " + K.nameOf(undoPath) + " to Trash" : ""
    signal refolded(int cursor)

    function hold() {
        users++;
        if (pinned) return;
        if (phase === "missing") phase = "idle";
        queryNow();
    }
    function release() {
        users = Math.max(0, users - 1);
        if (users > 0) return;
        commitTrash(true);
        if (!peeking && !trashBusy) retry.stop();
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
        problem = "";
        lastLine = "";
        sentKey = "";
        dups = { path: "", paths: [], loading: false };
        scope = "all";
        if (!pinned && !wanted) phase = "idle";
    }
    function stage(d) {
        const v = d && typeof d === "object" ? d : {};
        pinned = true;
        phase = typeof v.phase === "string" ? v.phase : "ready";
        problem = typeof v.problem === "string" ? v.problem : "";
        answered = !problem && v.answered !== false;
        folded = (Array.isArray(v.folded) ? v.folded : []).map(K.cleanChip).filter(c => !!c);
        chips = (Array.isArray(v.chips) ? v.chips : []).map(K.cleanChip).filter(c => !!c);
        hits = (Array.isArray(v.hits) ? v.hits : []).map(K.cleanHit).filter(h => !!h);
        field = typeof v.field === "string" ? v.field : "";
        scope = typeof v.scope === "string" ? K.scopeOf(v.scope).id : "all";
        peekHits = (Array.isArray(v.peek) ? v.peek : []).map(K.cleanHit).filter(h => !!h);
        peekAnswered = Array.isArray(v.peek);
        cursor = field.length;
        refolded(cursor);
    }
    function setScope(id) {
        const next = K.scopeOf(id).id;
        if (next === scope) return;
        scope = next;
        queryNow();
    }

    function peek(text, more) {
        if (pinned) return;
        const t = String(text || "").trim();
        const limit = more ? K.PEEK_MORE : K.PEEK_LIMIT;
        if (peeking && t === peekText && limit === peekLimit) return;
        peekLimit = limit;
        if (!peeking && phase === "missing" && users === 0) phase = "idle";
        peekSeq = K.nextPeek(peekSeq);
        if (t === "" && peekHits.length) peekHits = [];
        peekAnswered = false;
        peekText = t;
        peeking = true;
        peekSoon.restart();
    }
    function peekEnd() {
        peekSoon.stop();
        if (pinned || !peeking) return;
        peekText = "";
        peekHits = [];
        peekThumbs = ({});
        peekAnswered = false;
        peeking = false;
    }
    Timer { id: peekSoon; interval: Theme.hoverMs * 2; onTriggered: root.peekNow() }
    function peekNow() {
        peekSoon.stop();
        if (pinned || !peeking || !proc.running || phase !== "ready") return;
        peekSeq = K.nextPeek(peekSeq);
        proc.write(K.peekLine(peekText, peekSeq, peekLimit));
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
        if (pinned || users === 0 || !proc.running || phase !== "ready") return;
        const probe = K.queryLine(0, folded, field, removed, K.LIMIT, scope);
        if (probe === lastLine) return;
        lastLine = probe;
        seq++;
        sentKey = keyOf();
        searching = true;
        problem = "";
        answered = false;
        proc.write(K.queryLine(seq, folded, field, removed, K.LIMIT, scope));
    }

    function take(line) {
        const ev = K.parseLine(line);
        if (!ev) return;
        if (ev.op === "hello") {
            if (!K.speaks(ev)) { crashes = 3; phase = "error"; return; }
            caps = ev.caps;
            phase = "ready";
            for (const x of trashPending) if (x.state === "completed") forget(x.path);
            lastLine = "";
            queryNow();
            peekNow();
        } else if (ev.op === "result" && K.isPeek(ev.id)) {
            if (ev.id !== peekSeq || !peeking) return;
            crashes = 0;
            peekAnswered = true;
            peekThumbs = ({});
            peekHits = K.shownHits(ev.hits, trashPending);
        } else if (ev.op === "result") {
            if (ev.id !== seq || !searching) return;
            crashes = 0;
            searching = false;
            answered = true;
            shownId = ev.id;
            chips = ev.chips;
            thumbs = ({});
            hits = K.shownHits(ev.hits, trashPending.filter(x => x.state === "completed"));
            if (sentKey === keyOf()) {
                const f = K.fold(ev.chips, folded, field, cursor);
                if (f.changed) {
                    folded = f.folded;
                    field = f.field;
                    cursor = f.cursor;
                    lastLine = K.queryLine(0, folded, field, removed, K.LIMIT, scope);
                    refolded(f.cursor);
                }
            }
        } else if (ev.op === "thumb") {
            if (ev.id === shownId) thumbs = K.addThumb(thumbs, ev);
            else if (peeking && ev.id === peekSeq) peekThumbs = K.addThumb(peekThumbs, ev);
        } else if (ev.op === "dups") {
            if (ev.id === dupsSeq && ev.path === dups.path) dups = { path: ev.path, paths: ev.paths, loading: false };
        } else if (ev.op === "error") {
            if (ev.path) {
                if (ev.id === dupsSeq && ev.path === dups.path) dups = { path: ev.path, paths: [], loading: false, failed: true };
                return;
            }
            if (K.isPeek(ev.id) || (!ev.id && peeking && !searching)) {
                if (peeking && (!ev.id || ev.id === peekSeq)) { peekHits = []; peekAnswered = true; }
                return;
            }
            if (ev.id && (ev.id !== seq || !searching)) return;
            searching = false;
            answered = false;
            hits = [];
            thumbs = ({});
            problem = ev.message;
            lastLine = "";
        }
    }

    Process {
        id: proc
        running: root.wanted && root.phase !== "missing" && root.phase !== "error"
        stdinEnabled: true
        command: ["setpriv", "--pdeathsig", "TERM", "--", Paths.bin + "/kuwai-suite", "serve-shiori"]
        onStarted: { root.phase = "starting"; root.lastLine = ""; }
        onExited: code => {
            if (root.pinned) return;
            root.searching = false;
            root.answered = false;
            root.hits = [];
            root.peekHits = [];
            root.peekAnswered = root.peeking;
            if (!root.wanted) { root.phase = "idle"; root.trashPending = []; return; }
            if (code === 127) { root.phase = "missing"; return; }
            root.phase = "error";
            if (++root.crashes < 3) retry.restart();
        }
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => root.take(line)
        }
    }
    readonly property bool away: Saver.sessionAway
    function cool() {
        if (wanted || pinned) return;
        const had = hits.length > 0 || peekHits.length > 0 || chips.length > 0 || Object.keys(thumbs).length > 0 || Object.keys(peekThumbs).length > 0 || dups.paths.length > 0;
        if (!had) return;
        hits = [];
        thumbs = ({});
        chips = [];
        peekHits = [];
        peekThumbs = ({});
        dups = { path: "", paths: [], loading: false };
        answered = false;
        peekAnswered = false;
        lastLine = "";
        if (typeof gc === "function") Qt.callLater(gc);
    }
    onAwayChanged: if (away) cool()
    Timer {
        interval: Theme.panelForgetMs
        running: !root.wanted && !root.pinned && (root.hits.length > 0 || root.peekHits.length > 0 || root.chips.length > 0 || Object.keys(root.thumbs).length > 0 || Object.keys(root.peekThumbs).length > 0 || root.dups.paths.length > 0)
        onTriggered: root.cool()
    }
    Timer { id: retry; interval: Theme.undoMs / 3; onTriggered: if (root.wanted && root.phase === "error") root.phase = "idle" }
    function tryAgain() {
        retry.stop();
        if (phase === "error" || phase === "missing") phase = "idle";
        else queryNow();
    }

    function noteOpened(path) {
        const line = K.openedLine(path);
        if (line && proc.running && phase === "ready") proc.write(line);
    }
    function open(hit) {
        if (!hit || !hit.path) return;
        noteOpened(hit.path);
        if (!hit.onDisk) { copyText(hit); return; }
        Apps.open(hit.path);
        Island.close();
    }
    function reveal(hit) {
        if (!hit || !hit.path || !hit.onDisk) return;
        Apps.run([Paths.bin + "/kuwai-reveal", hit.path]);
        Island.close();
    }
    function copyText(hit) {
        const text = K.copyText(hit);
        if (!text) return;
        Quickshell.execDetached(["wl-copy", "--", text]);
        Moments.show({ kind: "copied", glyph: "copy", label: K.kindName(hit) ? K.kindName(hit) + " copied" : "Copied", value: hit.name, ring: -1, tone: Theme.textPrimary }, Theme.copiedMs);
    }
    function openInPanel(text, hit) {
        prefill = String(text || "");
        prefillScope = hit && hit.kind === "meeting" ? "meetings" : hit && hit.kind === "dictation" ? "dictation" : "all";
        Qt.callLater(() => Island.open("kura", Island.screen, "key"));
    }
    function takePrefill() {
        const t = prefill;
        if (!t && prefillScope === "all") return false;
        prefill = "";
        scope = K.scopeOf(prefillScope).id;
        prefillScope = "all";
        setField(t, t.length);
        return true;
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
        if (!hit.onDisk) { copyText(hit); return; }
        Quickshell.execDetached(["wl-copy", "--type", "text/uri-list", "--", DropShelfLogic.uriList([hit.path])]);
        Moments.show({ kind: "copied", glyph: "copy", label: "File copied", value: K.nameOf(hit.path), ring: -1, tone: Theme.textPrimary }, Theme.copiedMs);
    }
    function copyPath(hit) {
        if (!hit || !hit.path || !hit.onDisk) return;
        Quickshell.execDetached(["wl-copy", "--", hit.path]);
        Moments.show({ kind: "copied", glyph: "copy", label: "Path copied", value: K.nameOf(hit.path), ring: -1, tone: Theme.textPrimary }, Theme.copiedMs);
    }
    function shelve(hit) {
        if (!hit || !hit.path || !hit.onDisk) return;
        Island.shelfKeep([hit.path]);
        Island.shelfShow(Island.screen);
    }
    function findDups(hit) {
        if (!hit || !hit.path || !hit.onDisk) return;
        dupsSeq++;
        dups = { path: hit.path, paths: [], loading: !pinned };
        const line = K.dupsLine(dupsSeq, hit.path);
        if (line && proc.running && phase === "ready") proc.write(line);
        else dups = { path: hit.path, paths: [], loading: false };
    }
    function closeDups() { dups = { path: "", paths: [], loading: false }; }

    function trash(hit) {
        if (pinned || !hit || !hit.path || !hit.onDisk) return;
        trashPending = K.stageTrash(trashPending, hit.path, Date.now());
        scheduleTrash();
    }
    function undoTrash() {
        const u = K.undoTrash(trashPending);
        trashPending = u.pending;
        scheduleTrash();
        return u.restored !== "";
    }
    Timer { id: trashTick; onTriggered: root.commitTrash(false) }
    Timer { id: drain; interval: Theme.hoverMs * 2 }
    function commitTrash(flush) {
        trashTick.stop();
        const batch = K.dueTrash(trashPending, Date.now(), flush ? 0 : Theme.undoMs);
        trashPending = batch.pending;
        for (const path of batch.due) {
            const t = trasher.createObject(root, { path, command: K.trashArgv(["gio"], path) });
            if (t) t.running = true;
            else finishTrash(path, false);
        }
        scheduleTrash();
    }
    function scheduleTrash() {
        trashTick.stop();
        const next = trashPending.find(x => x.state === "pending");
        if (next) {
            trashTick.interval = Math.max(1, next.at + Theme.undoMs - Date.now());
            trashTick.start();
        }
    }
    function forget(path) {
        if (!proc.running || phase !== "ready") return;
        proc.write(K.forgetLine(path, caps));
        drain.restart();
    }
    function finishTrash(path, ok) {
        const next = K.finishTrash(trashPending, path, ok);
        if (ok) {
            hits = hits.filter(h => h.path !== path);
            peekHits = peekHits.filter(h => h.path !== path);
            forget(path);
        } else {
            Moments.failed({ key: "trash", label: "Couldn’t move to Trash", still: K.nameOf(path) + " is still where it was", icon: "trash", act: ["Show it", () => Apps.open(K.parentOf(path))] });
        }
        trashPending = next.filter(x => x.state !== "failed");
    }
    Component.onDestruction: {
        for (const x of trashPending) {
            if (x.state !== "pending") continue;
            Quickshell.execDetached([Paths.bin + "/kuwai-suite", "finish-trash", x.path, K.forgetOp(caps)]);
        }
    }
    Component {
        id: trasher
        Process {
            property string path
            onExited: (code, status) => {
                root.finishTrash(path, code === 0 && status === 0);
                destroy();
            }
        }
    }
}
