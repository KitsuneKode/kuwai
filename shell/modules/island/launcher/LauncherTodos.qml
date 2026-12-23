import QtQuick
import qs.services
import "../../../services/notes.mjs" as N

QtObject {
    id: box
    required property var owner
    readonly property string query: owner.query
    readonly property bool active: owner.showing && /^\s*todos?(?:\s|$)/i.test(query)
    property int revision: 0
    property string content: ""
    property string stamp: ""
    property string problem: ""
    property bool saving: false
    property string notice: ""
    readonly property var rows: active ? todoRows(query, content, stamp, problem, saving, notice) : []
    onActiveChanged: {
        revision++;
        content = "";
        stamp = "";
        notice = "";
        problem = "";
        if (active) Qt.callLater(load);
    }
    onQueryChanged: notice = ""
    function load() {
        if (!active) return;
        const request = ++revision;
        problem = "";
        stamp = "";
        Notes.readNote(Notes.file, (text, ok, version) => {
            if (!box || request !== box.revision || !box.active) return;
            if (!ok) { box.problem = "Couldn’t read your inbox"; return; }
            box.content = text;
            box.stamp = version;
        });
    }
    function todoRows(input, text, version, error, busy, message) {
        if (error) return [{ kind: "todoRetry", name: error, sub: "Read your inbox again", mark: "arrow-clockwise" }];
        if (busy || !version) return [{kind:"tips",name:"",sub:busy ? "Saving…" : "Reading your inbox…",tips:[]}];
        const body = input.trim().replace(/^todos?\s*/i, "");
        const completed = /^done(?:\s|$)/i.test(body);
        const find = /^find(?:\s|$)/i.test(body);
        const term = body.replace(/^(?:add|done|find)(?:\s+|$)/i, "").trim();
        if (/^add$/i.test(body)) return [{kind:"tips",name:"",sub:"Type a task to add it",tips:[]}];
        const list = N.tasks(text);
        const pending = list.filter(t => !t.done).length;
        const shown = list.filter(t => t.done === completed && t.label.toLowerCase().includes(term.toLowerCase()));
        const rows = [{kind:"header", name:message || (pending + " open · " + (list.length - pending) + " completed")}];
        if (term && !completed && !find) {
            if (shown.some(t => t.label.toLowerCase() === term.toLowerCase()))
                rows.push({kind:"todoSwitch", name:"Already in your inbox", sub:"View matching to-dos", prefix:"todo find " + term, mark:"list"});
            else rows.push({kind:"todoAdd", name:term, sub:"Add to Notes inbox", mark:"plus", version});
        }
        for (const t of shown) rows.push({kind:completed ? "todoReopen" : "todoDone", name:t.label, key:String(t.line),
            sub:completed ? "Completed" : "", mark:completed ? "check-circle" : "circle", version});
        if (!shown.length && rows.length === 1)
            rows.push({kind:"tips",name:"",sub:term ? "No matching to-dos" : completed ? "No completed to-dos" : "Type a task after todo to add it",tips:[]});
        if (!term && (completed || pending < list.length))
            rows.push({kind:"todoSwitch", name:completed ? "Show open to-dos" : "Show completed", prefix:completed ? "todo " : "todo done",mark:"list"});
        return rows;
    }
    function run(r) {
        if (saving || !active) return;
        if (r.kind === "todoRetry") { load(); return; }
        if (r.kind === "todoSwitch") { owner.enterMode(r.prefix); return; }
        if (r.version !== stamp || !stamp || Notes.writing[Notes.file] || Notes.shown) {
            problem = Notes.shown ? "Finish editing Notes first" : "Inbox changed";
            return;
        }
        const add = r.kind === "todoAdd";
        const newline = content.includes("\r\n") ? "\r\n" : "\n";
        const next = add ? content + (content && !content.endsWith("\n") ? newline : "") + "- [ ] " + r.name + newline : N.flipTask(content, Number(r.key));
        if (next === content || (add && (/\r|\n/.test(r.name) || N.tasks(next).length !== N.tasks(content).length + 1))) {
            problem = "Check the last lines of your inbox in Notes";
            return;
        }
        const original = query, token = revision;
        saving = true;
        Notes.saveNote(Notes.file, next, stamp, (ok, version, conflict) => {
            if (ok) Notes.touched(Notes.file);
            if (!box) return;
            box.saving = false;
            if (!box.active) return;
            if (token !== box.revision) { box.load(); return; }
            if (!ok) { box.problem = conflict ? "Inbox changed · nothing overwritten" : "Couldn’t save your to-do"; return; }
            box.content = next;
            box.stamp = version;
            if (add && box.query === original) box.owner.enterMode("todo ");
            box.notice = add ? "Added to inbox" : r.kind === "todoDone" ? "Completed" : "Reopened";
            box.owner.say(box.notice);
        });
    }
}
