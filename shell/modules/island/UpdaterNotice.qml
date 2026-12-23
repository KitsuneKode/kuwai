import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services

Notice {
    readonly property bool failed: Updates.helperState === "failed"
    readonly property bool working: Updates.helperState === "working"
    readonly property bool clone: Updates.helperInfo.trust === "clone"
    readonly property bool mismatch: Updates.helperInfo.trust === "mismatch"
    visible: !!Updates.pendingStart && !Updates.running
    icon: "wrench"
    tone: failed || mismatch ? Theme.orange : Theme.accent
    title: mismatch ? "Updater copy differs from signed release" : failed ? "The updater wasn't updated" : "Update the updater"
    detail: working ? "Waiting for your password…"
        : mismatch ? "Your copy of kuwai-update-root differs from the signed release on this computer. Run 'kuwai update install-helper --trust-clone' in a terminal if you edited it on purpose."
        : failed ? (Updates.helperError || "Cancelled at the password prompt. Nothing was changed.")
        : "The part of Software Update that installs as root changed since it was set up. It asks for your password once, then this update carries on."
          + (clone ? " No signed kuwai release is on this computer to check it against, so it comes from your own copy of kuwai, as it is." : "")
    detailLines: 6
    action: working || mismatch ? "" : failed ? "Set it up again" : "Update"
    onActed: Updates.updateUpdater()
}
