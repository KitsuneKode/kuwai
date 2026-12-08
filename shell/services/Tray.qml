pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import qs.config

Singleton {
    id: root
    readonly property var items: SystemTray.items.values
    function find(test) { return items.find(i => i && test(i)) || null; }
    Component.onCompleted: Quickshell.execDetached([Paths.bin + "/kuwai-tray-recover"])
}
