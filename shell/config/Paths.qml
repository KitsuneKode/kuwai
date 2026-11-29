pragma Singleton

import QtQuick
import Quickshell

Singleton {
    readonly property string root: (Quickshell.env("KUWAI_ROOT") || (Quickshell.shellDir + "/..")).replace(/\/+$/, "")
    readonly property string bin: root + "/bin"
    readonly property string stateHome: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")).replace(/\/+$/, "")
    readonly property string kittymuxState: Quickshell.env("KITTYMUX_STATE") || (stateHome + "/kittymux")
    readonly property string runtime: (Quickshell.env("XDG_RUNTIME_DIR") || (Quickshell.env("HOME") + "/.cache/kuwai/runtime")).replace(/\/+$/, "")
    readonly property string lockFlag: runtime + "/kuwai/locked-" + (Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || "session")
}
