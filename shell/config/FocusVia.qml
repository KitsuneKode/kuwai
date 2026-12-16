pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: via
    property bool down: false
    property real at: 0
    readonly property string mark: "kuwai.focusVia"
    function pointerish(now) { return down || (now === undefined ? Date.now() : now) - at < Theme.hoverLeaveMs; }
    function keyed(item) {
        if (!item) return false;
        if (item.focusReason !== undefined) return item.focusReason !== Qt.MouseFocusReason;
        return !pointerish();
    }
    function watch(win) {
        const root = win && win.contentItem;
        if (!root) return;
        for (let i = 0; i < root.children.length; i++) if (root.children[i].objectName === mark) return;
        watcher.createObject(root, { objectName: mark });
    }
    Component {
        id: watcher
        Item {
            anchors.fill: parent
            z: 1e9
            PointHandler {
                target: null
                acceptedButtons: Qt.AllButtons
                onActiveChanged: { via.down = active; via.at = Date.now(); }
            }
        }
    }
}
