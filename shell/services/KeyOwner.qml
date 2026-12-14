pragma Singleton

import QtQuick
import Quickshell
import qs.config
import Quickshell.Io
import "sessionContract.mjs" as SessionContract

Singleton {
    id: root
    readonly property bool panel: (Island.panel !== "" && !Island.keyless) || Notifs.centerOpen || Assistant.open || Clipboard.open
    readonly property string openPanel: Island.panel || (Notifs.centerOpen ? Notifs.centerTab : "") || (Assistant.open ? "assistant" : "") || (Clipboard.open ? "clipboard" : "")
    function publish() {
        file.setText(panel ? "panel\n" : "\n");
        sessionFile.setText(JSON.stringify(SessionContract.buildSessionV1({
            locked: Saver.locked,
            keyboardPanel: panel,
            openPanel: openPanel,
            theme: String(Theme.themeName || ""),
            palettePath: String(Theme.kuwaiLookPath || ""),
            updatedAtMs: Date.now()
        })) + "\n");
    }
    onPanelChanged: publish()
    onOpenPanelChanged: publish()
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
