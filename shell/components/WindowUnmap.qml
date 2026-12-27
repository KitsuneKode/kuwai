pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland

Singleton {
    id: root
    property bool active: false
    function finish() { active = false; }

    GlobalShortcut {
        appid: "kuwai"
        name: "unmapping"
        onPressed: {
            root.active = true;
            Qt.callLater(root.finish);
        }
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "unmapped"
        onPressed: root.finish()
    }
}
