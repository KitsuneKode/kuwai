import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "agents.mjs" as Fleet

Scope {
    id: root
    property var rows: []
    property var announced: ({})
    property string applying: ""
    property string trouble: ""
    readonly property bool offline: ["none", "limited", "portal"].includes(Moments.reach)
    readonly property bool unreachable: rows.length > 0 && rows.every(r => r.reached === false)
    readonly property bool busy: reader.running
    readonly property bool isolated: !!Quickshell.env("KUWAI_UI_COMPILE") || !!Quickshell.env("KUWAI_SANDBOX_SESSION")
    readonly property var available: rows.filter(r => r.ready && r.canUpdate)
    readonly property var eligible: Fleet.availableUpdates(available.filter(r => r.reached !== false), Agents.everySession, announced)
    readonly property bool canTell: !offline && Moments.armed && !Saver.sessionAway && !Notifs.muted && !Notifs.fullscreenNow && !Moments.now
    onCanTellChanged: if (canTell) announce()
    onEligibleChanged: Qt.callLater(root.announce)
    function inUse(row) { return Fleet.inUse(row, Agents.everySession); }
    function announce() {
        if (canTell && eligible.length && !isolated && !busy && !activity.running) activity.running = true;
    }
    Process {
        id: activity
        command: [Paths.bin + "/kuwai-agent-updates", "--busy"]
        stdout: StdioCollector {
            onStreamFinished: {
                let active;
                try { active = JSON.parse(text); } catch (e) { return; }
                if (Array.isArray(active)) root.say(active);
            }
        }
    }
    function say(active) {
        if (!canTell || busy || isolated) return;
        const list = eligible.filter(r => !r.ids.some(id => active.includes(id)));
        if (!list.length) return;
        const next = Object.assign({}, announced);
        for (const row of list) next[row.id] = row.latest;
        announced = next;
        told.setText(JSON.stringify(next));
        Moments.show({ kind: "update", glyph: "arrow-circle-up", tone: Theme.accent, ring: -1,
            label: list.length === 1 ? list[0].name : "Coding agents",
            value: list.length === 1 ? "Update ready" : list.length + " updates ready",
            go: () => Island.open("updates", "", "pointer") }, Theme.markNewsMs);
    }
    FileView {
        id: told
        path: Paths.stateHome + "/kuwai/agent-updates-seen.json"
        printErrors: false
        onLoaded: { try { root.announced = JSON.parse(text()); } catch (e) {} }
    }
    function check(row) {
        if (busy || isolated || (row && (offline || row.reached === false || !row.canUpdate || inUse(row)))) return;
        applying = row ? row.id : "";
        trouble = "";
        reader.command = [Paths.bin + "/kuwai-agent-updates"].concat(row ? ["--apply", row.id, "--expected", row.latest] : []);
        reader.running = true;
    }
    Process {
        id: reader
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.rows = JSON.parse(text); }
                catch (e) { root.trouble = "Couldn’t check coding agents."; }
            }
        }
        onExited: code => {
            if (code !== 0) root.trouble = root.applying ? "The agent update stopped." : "Couldn’t check coding agents.";
            root.applying = "";
            Qt.callLater(root.announce);
        }
    }
}
