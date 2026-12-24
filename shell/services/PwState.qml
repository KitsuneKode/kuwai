pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

Singleton {
    id: root

    property bool settled: false
    property var nodes: []
    property var linkGroups: []
    property var defaultSink: null
    property var defaultSource: null
    property var preferredSink: null
    function take() {
        root.nodes = Pipewire.nodes.values.slice();
        root.linkGroups = Pipewire.linkGroups.values.slice();
        root.settled = Pipewire.ready;
    }
    function takeDefaults() {
        const s = Pipewire.defaultAudioSink;
        const src = Pipewire.defaultAudioSource;
        const pref = Pipewire.preferredDefaultAudioSink;
        if (root.defaultSink !== s) root.defaultSink = s;
        if (root.defaultSource !== src) root.defaultSource = src;
        if (root.preferredSink !== pref) root.preferredSink = pref;
    }
    Connections { target: Pipewire.nodes; function onValuesChanged() { Qt.callLater(root.take); } }
    Connections { target: Pipewire.linkGroups; function onValuesChanged() { Qt.callLater(root.take); } }
    Connections {
        target: Pipewire
        function onReadyChanged() { Qt.callLater(root.take); }
        function onDefaultAudioSinkChanged() { Qt.callLater(root.takeDefaults); }
        function onDefaultAudioSourceChanged() { Qt.callLater(root.takeDefaults); }
        function onPreferredDefaultAudioSinkChanged() { Qt.callLater(root.takeDefaults); }
    }
    Component.onCompleted: { take(); takeDefaults(); }
}
