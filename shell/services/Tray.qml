pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.SystemTray

Singleton {
    id: root
    readonly property var items: SystemTray.items.values
    function find(test) { return items.find(i => i && test(i)) || null; }
}
