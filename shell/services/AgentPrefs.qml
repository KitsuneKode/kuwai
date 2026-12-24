pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "../config/agentRegistry.mjs" as R
import "notifTriage.mjs" as Triage

Singleton {
    id: root
    readonly property var off: R.cleanOff(Settings.agentsHidden)
    readonly property string offArg: "--off=" + off.join(",")
    property var here: []
    property bool looked: false
    property var missing: []
    property bool pinned: false

    function rows(instances, providers) { return R.settingsRows(here, instances, providers, off); }
    function set(ref, on) { return Settings.set("agentsHidden", R.withRef(off, ref, on)); }
    function sessions(list) { return off.length ? list.filter(s => !R.sessionOff(off, s)) : list; }
    function threads(list) { return off.length ? list.filter(i => !R.threadOff(off, i)) : list; }
    function panes(list) { return off.length ? list.filter(r => !R.paneOff(off, r)) : list; }
    function events(list) { return off.length ? list.filter(e => !R.eventOff(off, e)) : list; }
    function providers(list) { return R.providersOn(list, off); }
    function instances(list) { return off.length ? list.filter(p => !R.instanceOff(off, p.id, p.driver)) : list; }
    function counts(by) { return R.hiddenCounts(by, off); }
    function mutes(n, a) {
        if (!off.length) return false;
        const hints = n.hints || {}, driver = String(hints["x-kuwai-driver"] || "");
        const kind = hints["x-kuwai-agent-limit"] ? "agent-limit" : Triage.kindOf(Object.assign({ urgency: n.urgency }, a));
        const agents = driver ? [driver] : a.app !== "T3 Code" ? [String(a.app || "")]
            : T3Code.everyItem.filter(i => i.title === a.title && i.provider).map(i => i.provider);
        return R.noteOff(off, kind, agents);
    }

    function look() { if (!pinned && !finder.running) finder.running = true; }
    function lookFurther() { if (!pinned && !lister.running) lister.running = true; }
    Process {
        id: lister
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-agent-install", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.pinned) return;
                try {
                    const d = JSON.parse(text);
                    if (Array.isArray(d.agents)) root.missing = d.agents;
                } catch (e) {}
            }
        }
    }
    Process {
        id: finder
        command: [Paths.bin + "/kuwai-agents-here"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    if (Array.isArray(d.agents) && !root.pinned) root.here = d.agents;
                } catch (e) {}
                root.looked = true;
            }
        }
    }
}
