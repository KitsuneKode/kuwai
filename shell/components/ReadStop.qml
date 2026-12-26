import QtQuick
import qs.config
import "../services/announce.mjs" as Said

Item {
    id: stop
    required property Flickable scroll
    property var parts: []
    property string name: "Message"
    property bool newestOnly: false
    property int at: -1
    readonly property string whole: parts.join("\n")
    readonly property string opening: newestOnly ? String(parts[parts.length - 1] || "") : whole
    function readOut(text) {
        Announce.forget("read-");
        Said.split(text).forEach((p, i) => Announce.say(p, { key: "read-" + i, wait: Theme.handoffMs }));
    }
    function step(i) {
        at = i;
        const spare = Math.max(0, scroll.contentHeight - scroll.height);
        scroll.contentY = parts.length > 1 ? spare * i / (parts.length - 1) : 0;
        readOut((i + 1) + " of " + parts.length + ". " + parts[i]);
    }
    onOpeningChanged: { at = -1; if (visible) Qt.callLater(() => stop.readOut(stop.opening)); }

    visible: whole.trim() !== ""
    activeFocusOnTab: visible
    onActiveFocusChanged: { at = -1; if (activeFocus) readOut(opening); }
    Accessible.role: Accessible.List
    Accessible.name: name
    property ListKeys keys: ListKeys { count: stop.parts.length; current: stop.at; activate: false; onMoved: i => stop.step(i) }
    Keys.forwardTo: [pressed]
    PressKeys { id: pressed; command: e => stop.keys.handle(e) }
    FocusRing { cornerRadius: Theme.r2 }
}
