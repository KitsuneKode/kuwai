import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services

Flickable {
    id: runFlick
    required property var panel
    readonly property real bodyHeight: runCol.implicitHeight
    contentHeight: runCol.y + runCol.implicitHeight + 20
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    Column {
        id: runCol
        x: 22 + (1 - panel.enter) * Theme.s2; y: 20
        width: panel.width - 44
        spacing: 14
        readonly property var res: Updates.result
        readonly property bool ok: !!res && res.ok && !Updates.runError && Updates.restartOutcome !== "review"

        Item {
            width: parent.width; height: Math.max(44, runHead.implicitHeight)
            Rectangle {
                id: runBadge
                width: 44; height: 44; radius: Theme.r4
                color: Updates.running ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.18)
                     : runCol.ok ? Qt.rgba(0.19, 0.82, 0.35, 0.18) : Qt.rgba(1, 0.62, 0.04, 0.18)
                Icon {
                    anchors.centerIn: parent
                    name: Updates.running ? "arrow-clockwise" : runCol.ok ? "check" : "warning"
                    size: Theme.glyphM
                    color: Updates.running ? Theme.accent : runCol.ok ? Theme.green : Theme.orange
                    RotationAnimation on rotation { running: Updates.running && !Theme.reduceMotion; loops: Animation.Infinite; from: 0; to: 360; duration: Theme.spinMs }
                }
            }
            Column {
                id: runHead
                x: 56; anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 56
                spacing: 2
                Label {
                    readonly property var p: Updates.plan
                    readonly property bool onlyChange: !p.repo && !(p.aur || []).length && !(p.flatpak || []).length
                    text: Updates.running ? (onlyChange && ((p.add || []).length || (p.flatpakAdd || []).length) ? "Installing" : onlyChange && ((p.remove || []).length || (p.flatpakRemove || []).length) ? "Removing" : "Updating") : Updates.restartOutcome === "review" ? "Review update" : runCol.ok ? "All done" : (runCol.res && runCol.res.cancelled) ? "Cancelled"
                        : (runCol.res && runCol.res.partial && !runCol.res.unknown) ? "Partly updated" : "Update stopped"
                    size: Theme.tTitle3; weight: Theme.wSemibold
                }
                Label {
                    width: parent.width
                    wrapMode: !Updates.running && Updates.runError ? Text.Wrap : Text.NoWrap
                    maximumLineCount: !Updates.running && Updates.runError ? 3 : 1
                    elide: Text.ElideRight
                    text: Updates.running ? Updates.phaseLabel
                        : Updates.runError || (runCol.res && !runCol.res.ok && runCol.res.reason ? runCol.res.reason : "") || (runCol.res ? [runCol.res.repo ? "Arch packages updated" : "", runCol.res.installed && runCol.res.installed.length ? runCol.res.installed.length + " AUR installed" : "",
                                                             runCol.res.added && runCol.res.added.length ? runCol.res.added.join(", ") + " installed" : "",
                                                             runCol.res.removed && runCol.res.removed.length ? runCol.res.removed.join(", ") + " removed" : ""].filter(x => x).join(" · ") : "")
                    size: Theme.tSub; color: Updates.runError || (runCol.res && !runCol.res.ok && runCol.res.reason) ? Theme.orange : Theme.textTertiary
                }
            }
        }

        Item {
            visible: Updates.running
            width: parent.width; height: 26
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 6; radius: 3
                color: Theme.pill
                Rectangle {
                    width: parent.width * Updates.progress; height: parent.height; radius: 3
                    color: Theme.accent
                    Behavior on width { NumberAnimation { duration: Theme.glideMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                }
            }
        }

        Column {
            width: parent.width
            spacing: 6
            Repeater {
                model: [
                    { id: "check", label: "Space and power" },
                    ...(Updates.plan.repo ? [{ id: "repo", label: "Arch packages" }] : []),
                    ...(Updates.plan.aur.length ? [{ id: "build", label: "Build AUR packages, as you" }, { id: "install", label: "Install AUR packages" }] : []),
                    ...(Updates.plan.flatpak && Updates.plan.flatpak.length ? [{ id: "flatpak", label: "Flatpak" }] : []),
                    ...(Updates.plan.add && Updates.plan.add.length ? [{ id: "add", label: "Install " + Updates.plan.add.join(", ") }] : []),
                    ...(Updates.plan.remove && Updates.plan.remove.length ? [{ id: "remove", label: "Remove " + Updates.plan.remove.join(", ") }] : []),
                    ...(Updates.plan.flatpakAdd && Updates.plan.flatpakAdd.length ? [{ id: "flatpak-add", label: "Install " + Updates.plan.flatpakAdd.map(a => a.replace(/^.*:/, "")).join(", ") }] : []),
                    ...(Updates.plan.flatpakRemove && Updates.plan.flatpakRemove.length ? [{ id: "flatpak-remove", label: "Remove " + Updates.plan.flatpakRemove.join(", ") }] : []),
                    { id: "after", label: "Finish up" }
                ]
                Row {
                    required property var modelData
                    readonly property bool seen: Updates.phasesSeen.indexOf(modelData.id) >= 0
                    readonly property bool now: Updates.running && Updates.phase === modelData.id
                    readonly property bool failed: !Updates.running && !!runCol.res && !runCol.ok && !runCol.res.cancelled
                        && (modelData.id === Updates.phase || (modelData.id === "repo" && runCol.res.repo === false))
                    readonly property bool skipped: !Updates.running && !!runCol.res && !runCol.res.unknown && !seen && !failed
                    spacing: 10
                    Icon {
                        width: Theme.sp(Theme.glyphS)
                        anchors.verticalCenter: parent.verticalCenter
                        name: parent.now ? "arrow-circle-down" : parent.failed ? "warning" : parent.seen ? "check" : parent.skipped ? "minus" : "circle-dashed"
                        size: Theme.sp(Theme.tSub)
                        color: parent.now ? Theme.accent : parent.failed ? Theme.orange : parent.seen ? Theme.green : Theme.textTertiary
                    }
                    Label {
                        id: stepLabel
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, runCol.width - parent.spacing - Theme.sp(Theme.glyphS))
                        elide: Text.ElideRight
                        text: modelData.label + (parent.failed ? " · failed" : parent.skipped ? " · skipped" : ""); size: Theme.tBody; weight: parent.now || parent.failed ? Theme.wSemibold : Theme.wRegular; color: parent.failed ? Theme.orange : parent.seen || parent.now ? Theme.textPrimary : Theme.textTertiary
                        HoverHandler { id: stepHover }
                        Tip { text: stepLabel.text; shown: stepHover.hovered && stepLabel.truncated; below: true }
                    }
                }
            }
        }

        Label {
            visible: Updates.running && !panel.showLog
            width: parent.width; elide: Text.ElideRight
            text: Updates.currentLine
            size: Theme.tFootnote; font.family: Theme.fontMono; color: Theme.textTertiary
        }

        UpdaterNotice {}
        Notice {
            visible: Updates.systemHasDrift && !Updates.running && panel.phase !== "error"
            icon: "shield-check"; tone: Theme.orange
            title: "System files need syncing"
            detail: Updates.systemDriftDetail
            action: Updates.systemSyncing ? "Syncing…" : "Sync"
            onActed: Updates.syncSystem()
        }
        Notice {
            readonly property string next: Updates.restartOutcome
            readonly property bool review: next === "review" || Updates.restartReview
            visible: !Updates.running && !!runCol.res && (next !== "" || review)
            icon: review ? "warning" : "arrow-counter-clockwise"
            tone: review ? Theme.orange : Theme.accent
            title: review ? "Check before restarting" : next === "session" ? "Ready at next login" : "Ready to restart?"
            detailLines: 4
            detail: review ? "An update step failed. Check the update log before restarting."
                : next === "session" ? "Your desktop can stay open. Sign out when convenient."
                : "Save your work first. Choose Later to keep working."
            action: !review && next === "restart" && runCol.ok ? "Restart…" : ""
            onActed: if (!review && runCol.ok && !Updates.running) Updates.restart()

        }
        Notice {
            visible: !Updates.running && !!runCol.res && runCol.res.deferred === "system"
            icon: "arrow-counter-clockwise"; tone: Theme.accent
            title: "Arch packages update with " + Omarchy.label
            detail: "Its own update runs them; the rest is done here."
            action: "Terminal"
            onActed: { Island.close(); Updates.terminal(); }
        }
        Item {
            visible: !Updates.running && !!runCol.res && !!runCol.res.warnings
            width: parent.width; height: Math.max(Theme.sp(20), warnLine.implicitHeight)
            Icon { id: warnMark; anchors.verticalCenter: parent.verticalCenter; name: "warning"; size: Theme.sp(Theme.tSub); color: Theme.orange }
            Label {
                id: warnLine
                x: warnMark.width + Theme.s2; anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x
                elide: Text.ElideRight
                text: runCol.res && runCol.res.warnings ? runCol.res.warnings : ""
                size: Theme.tFootnote; color: Theme.textSecondary
                HoverHandler { id: warnHover }
                Tip { text: warnLine.text; shown: warnHover.hovered && warnLine.truncated; below: true }
            }
        }
        Notice {
            readonly property var names: runCol.res && runCol.res.orphans ? runCol.res.orphans : []
            visible: !Updates.running && names.length > 0
            icon: "package"; tone: Theme.textSecondary
            title: names.length + (names.length === 1 ? " package nothing needs now" : " packages nothing needs now")
            detail: names.join(" · ")
            action: "Remove"
            onActed: Updates.removeOrphans()
        }
        Repeater {
            model: !Updates.running && runCol.res && runCol.res.skipped ? runCol.res.skipped : []
            Notice {
                required property var modelData
                icon: "warning"
                title: modelData.pkg + " wasn't updated"
                detail: modelData.why
            }
        }
        Notice {
            visible: !Updates.running && !!runCol.res && runCol.res.oneprompt === false && (runCol.res.prompts || 0) > 1 && Updates.helperState !== "done"
            icon: "key"; tone: Theme.accent
            title: Updates.helperState !== "failed" ? "Asked for your password " + (runCol.res ? runCol.res.prompts : 0) + " times"
                 : Updates.helperError ? "Not set up" : "Not set up (cancelled?)"
            detail: Updates.helperState === "failed" && Updates.helperError ? Updates.helperError
                  : "Set up once (your password one more time) and every update after asks just once."
            detailLines: 8
            action: Updates.helperState === "working" ? "" : "Set up"
            onActed: Updates.setupOnePrompt()
        }
        UpdatesConfigReview {}
        Notice {
            visible: !Updates.running && !!runCol.res && !!runCol.res.failedUnits && runCol.res.failedUnits.length > 0
            icon: "warning"; tone: Theme.red
            title: "Services that failed"
            detail: runCol.res && runCol.res.failedUnits ? runCol.res.failedUnits.join(" · ") : ""
        }

        Rectangle {
            visible: panel.showLog
            width: parent.width; height: 190; radius: Theme.r2
            color: Qt.rgba(0, 0, 0, 0.35)
            ListView {
                id: logList
                anchors { fill: parent; margins: 10 }
                clip: true
                model: Updates.log
                onCountChanged: if (atYEnd || count < 3) positionViewAtEnd()
                delegate: Label {
                    required property var modelData
                    width: logList.width
                    text: modelData
                    elide: Text.ElideRight
                    size: Theme.tCaption
                    font.family: Theme.fontMono; font.letterSpacing: 0
                    color: /error|failed|warning/i.test(modelData) ? Theme.orange : Theme.textSecondary
                }
            }
        }

        Item {
            width: parent.width; height: 34
            Button {
                anchors.left: parent.left
                icon: "file-text"
                text: panel.showLog ? "Hide log" : "Show log"
                onClicked: panel.showLog = !panel.showLog
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Button {
                    visible: Updates.running
                    enabled: !Updates.cancelling
                    text: Updates.cancelling ? "Cancelling…" : "Cancel"
                    onClicked: Updates.cancel()
                }
                Button { visible: !Updates.running && !!runCol.res && !!runCol.res.log; text: "Open log file"; onClicked: Updates.openLog() }
                Button {
                    visible: !Updates.running
                    primary: true
                    readonly property bool later: Updates.restartOutcome === "restart" && !Updates.restartReview && runCol.ok
                    text: later ? "Later" : "Done"
                    onClicked: {
                        if (later) Updates.deferRestart(runCol.res.restartId);
                        Updates.result = null;
                        panel.go("list");
                    }
                }
            }
        }
    }
}
