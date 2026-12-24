import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.config
import qs.services
import "../../../services/skills.mjs" as Skills
import "../../../config/agentRegistry.mjs" as Registry

Item {
    id: kit
    required property var owner
    property var stage: null
    property var from: null
    property var found: []
    property bool loaded: false
    property bool failed: false
    readonly property var ask: Skills.askOf(owner.query)
    readonly property bool wanted: owner.showing && !stage && (ask !== null || owner.mode === "search" && owner.query.trim().length >= 3)
    readonly property var known: Skills.shown(stage ? stage.skills : found, a => AgentPrefs.off.some(ref => Registry.agentId(ref) === a))
    readonly property var origin: stage ? stage.from : from
    onWantedChanged: if (wanted && !loaded && !reader.running) reader.running = true

    Connections {
        target: kit.owner
        function onShowingChanged() { if (kit.owner.showing) kit.arrive(); }
    }
    Component.onCompleted: if (owner.showing) arrive()
    function arrive() {
        loaded = false;
        const top = Hyprland.activeToplevel;
        from = Skills.originOf({
            windowClass: String(top?.wayland?.appId || top?.lastIpcObject?.class || ""), sessions: Agents.sessions,
            onScreen: s => s.pane ? Kittymux.onScreen(s.pane.pid + ":" + s.pane.w) : s.hook ? Agents.inFront(s) : false
        });
    }
    function rows(text, asked, limit) {
        return Skills.find(known, text, { asked, limit }).map(s => Skills.rowOf(s, origin));
    }
    readonly property string note: known.length ? "" : failed ? "Couldn’t read your agents’ skills. Open the launcher again to look once more"
        : stage || loaded ? "None of your agents has a skill yet" : "Reading your agents’ skills…"
    function copy(row) {
        const said = Skills.copied(row.skill, origin);
        Quickshell.execDetached(["wl-copy", "--", row.name]);
        Moments.show({ kind: "copied", glyph: "copy", label: said.label, value: said.value, ring: -1, tone: Theme.textPrimary }, Theme.markNewsMs);
    }

    Process {
        id: reader
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-skills"]
        stdout: StdioCollector { id: said }
        onExited: code => {
            const got = code === 0 ? Skills.parse(said.text) : null;
            kit.failed = !got;
            if (got) kit.found = got;
            kit.loaded = true;
        }
    }
}
