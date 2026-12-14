pragma Singleton

import QtQuick
import Quickshell
import qs.config
import Quickshell.Io
import "sessionContract.mjs" as SessionContract

Singleton {
    id: root
    readonly property bool panel: (Island.panel !== "" && !Island.keyless) || Notifs.centerOpen || Assistant.open || Clipboard.open
    function publish() {
        file.setText(panel ? "panel\n" : "\n");
        sessionFile.setText(JSON.stringify(SessionContract.buildSessionV1({
            locked: Saver.locked,
            keyboardPanel: panel,
            theme: String(Theme.themeName || ""),
            palettePath: String(Theme.kuwaiLookPath || ""),
            updatedAtMs: Date.now()
        })) + "\n");
    }
    onPanelChanged: publish()
    Connections {
        target: Saver
        function onLockedChanged() { root.publish(); }
    }
    Connections {
        target: Theme
        function onThemeNameChanged() { root.publish(); }
    }
    Component.onCompleted: publish()
    FileView {
        id: file
        path: Paths.runtime + "/kuwai/keys"
        printErrors: false
        blockWrites: true
    }
    FileView {
        id: sessionFile
        path: Paths.runtime + "/kuwai/session.json"
        printErrors: false
        blockWrites: true
    }
}
