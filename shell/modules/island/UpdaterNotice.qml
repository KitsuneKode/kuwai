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
    tone: failed && !mismatch ? Theme.orange : Theme.accent
    title: working ? "Software Update needs permission" : mismatch ? "Updates here wait for kuwai’s next release" : failed ? "The updater wasn't updated" : "Update the updater"
    detail: working ? "Enter your password in the prompt to continue."
        : mismatch ? "This kuwai doesn’t match the signed release on this computer, and only signed parts may install packages. That’s normal between releases. You can update in Terminal now."
        : failed ? (Updates.helperError || "Cancelled at the password prompt. Nothing was changed.")
        : "The part of Software Update that installs as root changed since it was set up. It asks for your password once, then this update carries on."
          + (clone ? " No signed kuwai release is on this computer to check it against, so it comes from your own copy of kuwai, as it is." : "")
    detailLines: 6
    action: working ? "" : mismatch ? "Open Terminal" : failed ? "Set it up again" : "Update"
    onActed: { if (mismatch) { Island.close(); Updates.terminal(); } else Updates.updateUpdater(); }
}
