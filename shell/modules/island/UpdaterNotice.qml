import QtQuick
import qs.config
import qs.components.ui
import qs.services

Notice {
    readonly property bool failed: Updates.helperState === "failed"
    readonly property bool working: Updates.helperState === "working"
    readonly property bool unavailable: Updates.safety.needsSigned
    readonly property bool arch: Updates.safety.archNeedsSigned && Updates.repoLive.length > 0
    readonly property bool aur: !Updates.aurReadOnly && Updates.aurLive.length > 0
    visible: !Updates.running && Updates.helperStale && (!!Updates.pendingStart || arch || aur || Updates.pacnew.length > 0)
    icon: "shield-check"
    tone: failed || unavailable ? Theme.orange : Theme.accent
    title: working ? "Software Update needs permission" : unavailable ? (arch && aur ? "Arch and AUR updates need a signed release" : arch ? "Arch updates need a signed release"
            : aur ? "AUR updates need a signed release" : "A matching signed release is needed")
        : failed ? "Setup didn’t finish" : "Set up the package installer"
    detail: working ? "Enter your password in the prompt to continue." : unavailable ? Updates.safety.signedLine
        : failed ? "Check your password and try again."
        : "Use the signed copy of kuwai on this computer. Setup asks for your password." + (Updates.pendingStart ? " Your update will then continue." : "")
    detailLines: 6
    action: working || Updates.pacLocked || (!unavailable && Updates.safety.setup && !Updates.pendingStart) ? "" : unavailable ? (Updates.chosenAur.length && !arch && (Updates.chosenFlatpak.length || (Updates.safety.archOn && Updates.repoLive.length)) ? "Leave out AUR" : "")
        : failed ? "Set up again" : "Set up"
    otherAction: !working && !unavailable && !!Updates.pendingStart ? "Cancel" : ""
    onOtherActed: Updates.pendingStart = null
    onActed: {
        if (unavailable) {
            for (const name of Updates.chosenAur.slice()) Updates.setExcluded(name, true);
            Updates.pendingStart = null;
        } else Updates.updateUpdater();
    }
}
