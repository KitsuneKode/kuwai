import QtQuick
import Quickshell.Wayland

IdleMonitor {
    id: step

    property bool wanted: false
    property int after: 1
    property bool rearming: false
    enabled: wanted && !rearming
    timeout: Math.max(1, after)
    onTimeoutChanged: if (wanted) { rearming = true; rearming = false; }
}
