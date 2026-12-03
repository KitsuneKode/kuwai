pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

Singleton {
    id: root

    property var nodes: []
    property var linkGroups: []
    property var defaultSink: null
    property var defaultSource: null
    property var preferredSink: null
    function take() {
        root.nodes = Pipewire.nodes.values.slice();
        root.linkGroups = Pipewire.linkGroups.values.slice();
    }
    function takeDefaults() {
        root.defaultSink = Pipewire.defaultAudioSink;
        root.defaultSource = Pipewire.defaultAudioSource;
        root.preferredSink = Pipewire.preferredDefaultAudioSink;
    }
    Connections { target: Pipewire.nodes; function onValuesChanged() { Qt.callLater(root.take); } }
    Connections { target: Pipewire.linkGroups; function onValuesChanged() { Qt.callLater(root.take); } }
    Connections {
        target: Pipewire
        function onDefaultAudioSinkChanged() { Qt.callLater(root.takeDefaults); }
        function onDefaultAudioSourceChanged() { Qt.callLater(root.takeDefaults); }
        function onPreferredDefaultAudioSinkChanged() { Qt.callLater(root.takeDefaults); }
    }
    Component.onCompleted: { take(); takeDefaults(); }
}
