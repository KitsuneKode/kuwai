pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

Singleton {
    id: root

    property var nodes: []
    property var linkGroups: []
    function take() {
        root.nodes = Pipewire.nodes.values.slice();
        root.linkGroups = Pipewire.linkGroups.values.slice();
    }
    Connections { target: Pipewire.nodes; function onValuesChanged() { Qt.callLater(root.take); } }
    Connections { target: Pipewire.linkGroups; function onValuesChanged() { Qt.callLater(root.take); } }
    Component.onCompleted: take()
}
