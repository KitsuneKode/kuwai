pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "../config/appearance.mjs" as Appearance

Singleton {
    id: root
    readonly property bool covered: Saver.locked || Saver.showing
    readonly property string wanted: Theme.wantsLight ? "light" : "dark"
    property string applied: Theme.lookAppearance
    function sync(again) {
        if (!Settings.loaded || apply.running || (!again && applied === wanted)) return;
        apply.asked = wanted;
        apply.command = [Paths.bin + "/kuwai-look", "appearance", wanted];
        apply.running = true;
    }
    onWantedChanged: Qt.callLater(sync)
    Component.onCompleted: Qt.callLater(sync)
    Binding { target: Theme; property: "covered"; value: root.covered }
    Connections {
        target: Settings
        function onLoadedChanged() { root.sync(); }
    }
    Connections {
        target: Sun
        function onSchedule(text) {
            const read = Appearance.sunRead(text);
            if (read) Theme.daylight = read.phase === "day";
        }
    }
    Connections {
        target: Theme
        function onThemeNameChanged() { if (root.wanted === "light") themeSettled.restart(); }
    }
    Timer { id: themeSettled; interval: Theme.appearanceReassertMs; onTriggered: root.sync(root.wanted === "light") }
    Process {
        id: apply
        property string asked: ""
        onExited: {
            root.applied = asked;
            Qt.callLater(root.sync);
        }
    }
}
