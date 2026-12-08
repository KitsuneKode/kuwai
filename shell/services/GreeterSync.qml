pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config

Singleton {
    id: root

    property bool syncing: syncProc.running
    property bool queued: false
    property string lastSettingsSig: ""
    property string lastWallSig: ""

    readonly property string settingsSig: [
        Settings.clock24 ? "1" : "0",
        Settings.showSeconds ? "1" : "0",
        Settings.highContrast ? "1" : "0",
        String(Settings.textScale),
        Settings.islandStyle,
        String(Settings.hoverDelay),
        Settings.fontProfile,
        Settings.clockFont,
        Settings.monoFont,
        Settings.lockClockColor
    ].join("|")
    readonly property bool settingsReady: Settings.loaded && !Settings.pending
    readonly property string wallSig: Hyde.wallpaper + "|" + Hyde.lockWallpaper

    function schedule() {
        debounce.restart();
    }

    function syncNow() {
        debounce.stop();
        if (syncProc.running) { queued = true; return; }
        queued = false;
        syncProc.running = true;
    }

    function checkSettings() {
        if (!settingsReady) return;
        if (lastSettingsSig === "") { lastSettingsSig = settingsSig; return; }
        if (lastSettingsSig === settingsSig) return;
        lastSettingsSig = settingsSig;
        schedule();
    }

    function checkWall() {
        if (wallSig === "|") return;
        if (lastWallSig === "") { lastWallSig = wallSig; return; }
        if (lastWallSig === wallSig) return;
        lastWallSig = wallSig;
        schedule();
    }

    onSettingsReadyChanged: checkSettings()
    onSettingsSigChanged: checkSettings()
    onWallSigChanged: checkWall()

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            const n = event.name;
            if (n === "monitoradded" || n === "monitorremoved" || n === "configreloaded" || n === "activelayout")
                root.schedule();
        }
    }

    Timer {
        id: debounce
        interval: 1500
        onTriggered: root.syncNow()
    }

    Process {
        id: syncProc
        command: [Paths.root + "/greeter/sync"]
        onExited: {
            if (root.queued) {
                root.queued = false;
                debounce.restart();
            }
        }
    }

    IpcHandler {
        target: "greetersync"
        function sync(): void { root.syncNow(); }
    }
}
