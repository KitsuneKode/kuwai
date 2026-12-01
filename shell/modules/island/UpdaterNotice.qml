import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services

Notice {
    readonly property bool failed: Updates.helperState === "failed"
    readonly property bool working: Updates.helperState === "working"
    readonly property bool clone: Updates.helperInfo.trust === "clone"
    visible: !!Updates.pendingStart && !Updates.running
    icon: "wrench"
    tone: failed ? Theme.orange : Theme.accent
    title: failed ? "The updater wasn't updated" : "Update the updater"
    detail: working ? "Waiting for your password…"
        : failed ? (Updates.helperError || "Cancelled at the password prompt. Nothing was changed.")
        : "The part of Software Update that installs as root changed since it was set up. It asks for your password once, then this update carries on."
          + (clone ? " No signed kuwai release is on this computer to check it against, so it comes from your own copy of kuwai, as it is." : "")
    detailLines: 6
    action: working ? "" : failed ? "Try again" : "Update"
    onActed: Updates.updateUpdater()
}
