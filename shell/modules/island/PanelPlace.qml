import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.components
import qs.config
import qs.services

Scope {
    id: place
    required property string name
    property int initialWidth: name === "settings" ? Theme.panelXL : Theme.panelM
    property int initialHeight: Theme.panelMaxH
    property Item slot: null
    readonly property alias item: panel.item
    readonly property alias window: separate.item
    readonly property bool preferred: (name === "settings" ? Settings.settingsPlace : Settings.agentsPlace) === "window"
    function detach() {
        if (Saver.locked) return;
        if (window) {
            if (item?.reopened) item.reopened();
            window.minimized = false;
            const top = Hyprland.toplevels.values.find(t => t.title === window.title && t.lastIpcObject?.pid === Quickshell.processId);
            if (top) Island.giveFocus(top.address);
        } else {
            separate.active = true;
            slot = null;
        }
        Island.close();
    }
    function dock() {
        if (!window || Saver.locked) return;
        const here = window.screen?.name || Screens.focusedName;
        Island.close();
        Island.openOn(name, here, "key", "", false, true);
        if (slot) separate.active = false;
    }
    Loader {
        id: panel
        parent: place.window ? place.window.host : place.slot
        active: !!parent
        opacity: place.window?.keysOpen ? 0 : 1
        Binding on width { value: panel.parent?.width || 0; when: panel.parent?.width > 0; restoreMode: Binding.RestoreNone }
        Binding on height { value: panel.parent?.height || 0; when: panel.parent?.height > 0; restoreMode: Binding.RestoreNone }
        focus: true
        source: place.name === "settings" ? "SettingsPanel.qml" : "AgentsPanel.qml"
        onParentChanged: if (parent) focus = true
        onStatusChanged: if (status === Loader.Error) {
            separate.active = false;
            if (Island.panel === place.name) Island.close();
        }
        Binding {
            target: panel.item
            property: "inStrip"
            value: !place.window && !!place.slot?.inStrip
            when: !!panel.item && place.name === "agents"
            restoreMode: Binding.RestoreNone
        }
        Binding {
            target: panel.item
            property: "windowed"
            value: !!place.window
            when: !!panel.item
            restoreMode: Binding.RestoreNone
        }
    }
    LazyLoader {
        id: separate
        FloatingWindow {
            id: win
            readonly property alias host: host
            readonly property alias keysOpen: sheet.open
            title: Island.titleOf(place.name)
            color: Theme.glassSolid
            implicitWidth: place.initialWidth
            implicitHeight: place.initialHeight
            minimumSize: Qt.size(Theme.panelS, Theme.panelS - Theme.s5 * 4)
            visible: true
            onClosed: separate.active = false
            Connections { target: Island; function onCleared() { separate.active = false; } }
            FocusScope {
                id: host
                Rectangle { anchors.fill: parent; color: Theme.glassSolid; z: -1 }
                anchors.fill: parent
                focus: true
                property PanelKeys keys: PanelKeys { scope: host; surface: panel.item; intercept: e => sheet.key(e); onSheetAsked: sheet.ask() }
                Keys.forwardTo: [keys]
                PanelSheet { id: sheet; corner: 0; keys: host.keys; title: win.title + " keys" }
            }
        }
    }
}
