import QtQuick
import Quickshell
import qs.config
import "appChange.mjs" as Change
import "sizes.mjs" as Sizes

Scope {
    id: root

    required property var plan
    property var result: null
    property var seen: null
    property string stage: ""
    readonly property var change: Change.changeOf(plan, seen)
    readonly property string only: change && change.ids.length === 1 ? change.ids[0] : ""
    readonly property string appId: !only ? "" : result && result.apps ? String(result.apps[only] || "") : mine ? seen.app || "" : ""
    readonly property bool mine: !!seen && seen.id === only
    readonly property var entry: appId ? DesktopEntries.byId(appId) : null
    readonly property string name: Change.nameOf(change, seen, entry ? entry.name : "")
    readonly property string icon: (entry ? NotifAdapters.iconSource(entry.icon) : "") || (mine ? seen.icon || "" : "")
    readonly property string doing: Change.doing(change, name)
    readonly property string size: mine && seen.size ? Sizes.bytes(seen.size) : ""

    function follow(ev, was) {
        stage = Change.stageOf(ev, stage);
        return Change.ringOf(ev, was);
    }
    function ending(error) {
        const end = Change.endingOf({ change: change, name: name, openable: appId !== "", result: result, size: size, error: error });
        const app = appId, what = name, details = () => Island.open("updates", Island.screen, "pointer", "island");
        return {
            key: "update-done", kind: "update", id: Date.now(), ok: end.ok, title: end.title, sub: end.sub, source: end.ok ? icon : "",
            act: end.act === "open" ? { primary: ["Open", () => { const e = DesktopEntries.byId(app); if (e) Apps.launch(e); else Apps.failed(what); }] }
                : end.act === "details" ? { secondary: ["Details", details], primary: ["Done", () => {}] }
                : { primary: ["Done", () => {}] }
        };
    }
}
