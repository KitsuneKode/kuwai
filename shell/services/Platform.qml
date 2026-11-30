pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string forced: Quickshell.env("KUWAI_PLATFORM") || ""
    readonly property string markerPath: Quickshell.env("KUWAI_PLATFORM_MARKER") || "/usr/share/omarchy/default/hypr/bootstrap.lua"
    readonly property bool omarchyPath: (Quickshell.env("OMARCHY_PATH") || "") !== ""

    FileView { id: marker; path: root.forced === "" && root.omarchyPath ? root.markerPath : ""; blockLoading: true; printErrors: false }

    readonly property string name: forced === "arch" || forced === "omarchy" ? forced : omarchyPath && marker.loaded ? "omarchy" : "arch"
    readonly property bool omarchy: name === "omarchy"
}
