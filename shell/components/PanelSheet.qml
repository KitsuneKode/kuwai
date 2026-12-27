import QtQuick
import qs.config

FocusScope {
    id: host
    required property PanelKeys keys
    property string title: ""
    property real corner: Theme.r3
    property Item opener: null
    readonly property bool open: loader.active && !!loader.item && loader.item.open
    readonly property var letters: (keys.keyMap && keys.keyMap.letters || []).map(l => ({ k: [l.k], t: l.t }))
    readonly property var act: keys.keyMap && keys.keyMap.act ? [{ k: ["space"], t: keys.keyMap.act.label }] : []
    readonly property var extra: (keys.keyMap?.more || []).concat(keys.keyMap?.move ? [keys.keyMap.move.hint] : [])
    anchors.fill: parent
    z: 60
    visible: open || closing.running
    function ask() {
        opener = keys.held;
        loader.active = true;
        loader.item.open = true;
        forceActiveFocus(Qt.OtherFocusReason);
    }
    function leave() {
        closing.restart();
        if (opener && opener.visible && keys.path.owns(opener)) opener.forceActiveFocus(Qt.OtherFocusReason);
        else if (keys.surface) keys.surface.forceActiveFocus(Qt.OtherFocusReason);
        opener = null;
    }
    function key(event) { return open && loader.item.key(event); }
    Timer { id: closing; interval: Theme.durExit; onTriggered: loader.active = false }
    Connections {
        target: loader.item
        function onOpenChanged() { if (!loader.item.open) host.leave(); }
    }
    Loader {
        id: loader
        anchors.fill: parent
        active: false
        sourceComponent: KeySheet {
            title: host.title
            corner: host.corner
            inset: Theme.s4
            keysW: 76
            columns: host.width >= (host.keys.keyMap?.move ? Theme.panelM : Theme.panelS) && Theme.textScale < 1.4 ? 2 : 1
            sections: [
                { title: "Move", items: [{ k: ["tab"], t: "Next group" }, { k: ["↑↓←→"], t: "Next to it" },
                    { k: ["↵"], t: "Press it" }, { k: ["esc"], t: "One step back" }] },
                { title: "Here", items: host.act.concat(host.letters, host.extra) }
            ].filter(s => s.items.length > 0)
        }
    }
}
