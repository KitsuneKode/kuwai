import QtQuick
import Quickshell.Hyprland

QtObject {
    id: root
    required property bool active
    required property list<QtObject> windows
    signal cleared()

    readonly property bool unmapping: WindowUnmap.active
    property bool interrupted: false
    onUnmappingChanged: if (!unmapping) interrupted = false

    readonly property HyprlandFocusGrab grab: HyprlandFocusGrab {
        windows: root.windows
        active: root.active && !root.interrupted
        onCleared: {
            if (!root.active) return;
            if (root.unmapping) root.interrupted = true;
            else root.cleared();
        }
    }
}
