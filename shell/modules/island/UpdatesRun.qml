import QtQuick
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui
import qs.services

Flickable {
    id: runFlick
    required property var panel
    readonly property bool success: runCol.ok
    contentHeight: runCol.y + runCol.implicitHeight + Theme.s3
    onVisibleChanged: if (visible) contentY = 0
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    Column {
        id: runCol
        x: 22 + (1 - panel.enter) * Theme.s2; y: 20
        width: panel.width - 44
        spacing: 14
        readonly property var res: Updates.result
        readonly property bool ok: !!res && res.ok && !res.unknown && !res.partial && !Updates.runError && Updates.restartOutcome !== "review"
        readonly property bool clean: ok && !Updates.serviceNotice.review && !res.warnings && !(res.pacnew || []).length

        Item {
            width: parent.width; height: Math.max(44, runHead.implicitHeight)
            Rectangle {
                id: runBadge
                width: 44; height: 44; radius: Theme.r4
                color: Updates.running ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.18)
                     : runCol.clean ? Qt.rgba(0.19, 0.82, 0.35, 0.18) : Qt.rgba(1, 0.62, 0.04, 0.18)
                Icon {
                    anchors.centerIn: parent
                    name: Updates.running ? "arrow-clockwise" : runCol.clean ? "check" : "warning"
                    size: Theme.glyphM
                    color: Updates.running ? Theme.accent : runCol.clean ? Theme.green : Theme.orange
                    RotationAnimation on rotation { running: Updates.running && !Theme.reduceMotion; loops: Animation.Infinite; from: 0; to: 360; duration: Theme.spinMs }
                }
            }
            Column {
                id: runHead
                x: 56; anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 56
                spacing: 2
                Label {
                    readonly property bool undoing: !!Updates.plan.undo
                    text: Updates.running ? (undoing ? "Undoing the update" : Updates.app.doing || "Updating") : undoing && Updates.restartOutcome !== "review" && !runCol.ok ? (runCol.res && runCol.res.partial ? "Partly undone" : "Undo stopped") : undoing && runCol.clean ? "Update undone" : Updates.restartOutcome === "review" ? "Review update" : runCol.clean ? (Updates.serviceNotice.title ? "Update installed" : "All done") : runCol.ok ? "Installed · Review needed" : (runCol.res && runCol.res.cancelled) ? "Cancelled"
                        : (runCol.res && runCol.res.partial && !runCol.res.unknown) ? "Partly updated" : "Update stopped"
                    width: parent.width; wrapMode: Text.Wrap
                    size: Theme.tTitle3; weight: Theme.wSemibold
                }
                Label {
                    width: parent.width
                    wrapMode: !Updates.running && Updates.runError ? Text.Wrap : Text.NoWrap
                    maximumLineCount: !Updates.running && Updates.runError ? 3 : 1
                    elide: Text.ElideRight
                    text: Updates.running ? (Updates.app.doing ? Updates.app.stage : Updates.phaseLabel)
                        : Updates.runError || (runCol.res && !runCol.res.ok && runCol.res.reason ? runCol.res.reason : "") || (runCol.res ? [runCol.res.repo ? "Arch packages updated" : "", runCol.res.undone ? runCol.res.undone + (runCol.res.undone === 1 ? " package" : " packages") + " went back" : "", runCol.res.installed && runCol.res.installed.length ? runCol.res.installed.length + " AUR installed" : "",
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
                    Behavior on width { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.glideMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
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
            visible: !Updates.running && !!Updates.staleAppsNotice
            icon: "arrow-clockwise"
            tone: Theme.accent
            detailLines: 3
            title: Updates.staleAppsNotice ? Updates.staleAppsNotice.title : ""
            detail: Updates.staleAppsNotice ? Updates.staleAppsNotice.detail : ""
            action: Updates.restartingApps ? "Restarting…" : (Updates.staleAppsNotice ? Updates.staleAppsNotice.action : "")
            onActed: if (!Updates.restartingApps) Updates.restartStaleApps()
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
                wrapMode: Text.Wrap
                text: runCol.res && runCol.res.warnings ? runCol.res.warnings : ""
                size: Theme.tFootnote; color: Theme.textSecondary
            }
        }
        Notice {
            visible: !Updates.running && Updates.serviceNotice.title !== ""
            icon: "warning"
            tone: Updates.serviceNotice.review ? Theme.activityWarning : Theme.textSecondary
            title: Updates.serviceNotice.title
            detail: Updates.serviceNotice.detail
            detailLines: 5
        }
        Column {
            width: parent.width
            spacing: 6
            Repeater {
                model: [
                    { id: "check", label: "Space and power" },
                    ...(Updates.plan.repo ? [{ id: "repo", label: "Arch packages" }] : []),
                    ...(Updates.plan.aur.length ? [{ id: "build", label: "Build AUR packages, as you" }, { id: "install", label: "Install AUR packages" }] : []),
                    ...(Updates.plan.undo ? [{ id: "undo", label: "Put the older packages back" }] : []),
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
                        && (modelData.id === Updates.phase || (runCol.res.phases || []).some(p => p.id === modelData.id && p.ok === false) || (modelData.id === "repo" && runCol.res.repo === false))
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

        Notice {
            id: unused
            readonly property var names: Updates.orphansLeft
            property bool reviewing: false
            property string issue: ""
            visible: !Updates.running && names.length > 0
            icon: "package"; tone: Theme.textSecondary
            title: names.length + (names.length === 1 ? " unused dependency" : " unused dependencies")
            detail: issue || (reviewing ? "Keep anything you use directly. Removing a package is optional." : names.join(" · "))
            action: reviewing ? "Hide" : "Review…"
            onActed: { reviewing = !reviewing; issue = ""; }
            onNamesChanged: { reviewing = false; issue = ""; }
        }
        Repeater {
            model: unused.visible && unused.reviewing ? unused.names : []
            Notice {
                required property string modelData
                title: modelData
                tone: Theme.textSecondary
                icon: "package"
                action: verifyPackage.running ? "" : "Remove…"
                onActed: { reviewRemoval.pkg = modelData; reviewRemoval.open(); }
            }
        }
        ConfirmationDialog {
            id: reviewRemoval
            parent: runFlick
            property string pkg: ""
            title: "Remove " + pkg + "?"
            message: "This package was installed as a dependency. Keep it if you still use it."
            confirmLabel: "Remove"
            onConfirmed: if (!Updates.running && !verifyPackage.running && unused.names.includes(pkg)) {
                verifyPackage.selected = pkg;
                verifyPackage.running = true;
            }
        }
        Process {
            id: verifyPackage
            property string selected: ""
            command: ["setpriv", "--pdeathsig", "KILL", "--", "timeout", "10", Paths.bin + "/kuwai-update", "orphans", selected]
            stdout: StdioCollector { id: unusedList }
            onExited: code => {
                let fresh = null;
                try { fresh = JSON.parse(unusedList.text); } catch (e) {}
                if (!unused.visible || !unused.reviewing || Updates.running || !unused.names.includes(selected)) return;
                if (code !== 0 || !Array.isArray(fresh) || !fresh.includes(selected)) {
                    unused.issue = "Couldn’t verify that only this unused package would be removed. Nothing was removed.";
                    return;
                }
                if (!Updates.change("remove", selected)) unused.issue = "Couldn’t start removal.";
            }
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
        Rectangle {
            visible: panel.showLog
            onVisibleChanged: if (visible) Qt.callLater(() => { if (visible) runFlick.contentY = Math.max(0, runFlick.contentHeight - runFlick.height); })
            width: parent.width; height: 190; radius: Theme.r2
            color: Theme.well(0.35)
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
    }
}
