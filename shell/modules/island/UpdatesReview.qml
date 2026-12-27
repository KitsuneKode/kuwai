import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/links.mjs" as Links

Item {
    id: reviewView
    required property var panel
    readonly property real wantH: r?.error ? reviewError.y + reviewError.height + rvFoot.height + Theme.s5 * 2 : panel.ceiling
    readonly property Item approveButton: approveBtn
    readonly property var r: Updates.reviewOf(panel.pkg)
    readonly property var p: Updates.aur.find(a => a.name === panel.pkg) || null
    readonly property var file: r && r.files && r.files.length ? r.files[Math.min(panel.fileIx, r.files.length - 1)] : null

    Item {
        id: rvHead
        x: Theme.s4; y: 12
        width: parent.width - Theme.s4 * 2; height: Math.max(Theme.sp(44), rvTitle.implicitHeight)
        Column {
            id: rvTitle
            width: rvHead.width - reviewActions.width - Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Label { width: parent.width; wrapMode: Text.Wrap; text: panel.pkg; size: Theme.tTitle3; weight: Theme.wSemibold }
            UpdateVersion { width: parent.width; visible: !!reviewView.p; from: reviewView.p ? reviewView.p.old : ""; to: reviewView.p ? reviewView.p.new : "" }
        }
        Row {
            id: reviewActions
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 8
            Chip {
                anchors.verticalCenter: parent.verticalCenter
                visible: !!reviewView.r && !reviewView.r.error
                readonly property var r: reviewView.r
                readonly property int flagged: r && r.flags ? r.flags.length : 0
                text: !r ? "" : r.firstTime ? "First time: every file is new" : r.routine && !flagged ? "Only versions and checksums changed" : flagged ? flagged + " lines worth a look" : "Changes beyond a version bump"
                tone: !r ? Theme.textTertiary : r.routine && !flagged ? Theme.green : (r.firstTime || flagged) ? Theme.orange : Theme.textSecondary
            }
            Button {
                readonly property string page: reviewView.r ? Links.webLink(reviewView.r.url) : ""
                anchors.verticalCenter: parent.verticalCenter
                icon: "arrow-square-out"; text: "AUR"
                enabled: page !== ""
                onClicked: Apps.open(page)
            }
        }
    }

    Column {
        id: rvInfo
        x: Theme.s4; y: rvHead.y + rvHead.height + 10
        width: parent.width - Theme.s4 * 2
        spacing: 6
        Repeater {
            model: reviewView.r && reviewView.r.commits ? reviewView.r.commits.slice(0, 2) : []
            Row {
                required property var modelData
                spacing: 8
                Label { text: modelData.sha; size: Theme.tFootnote; font.family: Theme.fontMono; color: Theme.accent }
                Label { text: modelData.subject; size: Theme.tSub; color: Theme.textSecondary; width: Math.min(implicitWidth, rvInfo.width - 260); elide: Text.ElideRight }
                Label { text: modelData.author + " · " + modelData.when; size: Theme.tFootnote; color: Theme.textTertiary }
            }
        }
        Row {
            readonly property var c: reviewView.r ? reviewView.r.community : null
            visible: !!c
            spacing: 6
            Chip {
                id: standing
                readonly property var c: parent.c
                text: c ? (c.established ? "Established" : "Not established") : ""
                tone: c && c.established ? Theme.green : Theme.orange
                icon: c && c.established ? "check" : "warning"
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                readonly property var c: parent.c
                readonly property real years: c ? (Date.now() / 1000 - c.firstSubmitted) / (365 * 86400) : 0
                text: !c ? "" : [c.votes + (c.votes === 1 ? " vote" : " votes"), "popularity " + c.popularity,
                                 c.maintainer ? "kept by " + c.maintainer : "orphaned",
                                 years >= 1 ? Math.floor(years) + (Math.floor(years) === 1 ? " year" : " years") + " on the AUR" : Math.max(1, Math.round(years * 12)) + " months on the AUR",
                                 c.outOfDate ? "flagged out of date" : "",
                                 c.binary ? "prebuilt program (not reviewable)" : ""].filter(x => x).join(" · ")
                width: rvInfo.width - standing.width - 6
                wrapMode: Text.Wrap
                size: Theme.tFootnote; color: Theme.textTertiary
            }
        }
        Flow {
            width: parent.width
            spacing: 6
            id: dependencies
            readonly property var waiting: Updates.waitingDeps(reviewView.r)
            visible: waiting.length > 0
            Button {
                readonly property var first: parent.waiting.length ? parent.waiting[0] : null
                readonly property string more: parent.waiting.length > 1 ? " · " + (parent.waiting.length - 1) + " more" : ""
                kind: "quiet"
                size: Theme.tFootnote
                tone: first && first.pkg ? Theme.orange : Theme.red
                icon: first && first.pkg ? "eye" : "warning"
                text: !first ? "" : first.pkg ? "Needs " + first.pkg + " from the AUR · review it first" + more
                    : "Needs " + first.dep + ", which the AUR doesn't have" + more
                enabled: !!(first && first.pkg)
                onClicked: panel.openReview(first.pkg)
            }
        }
        Flow {
            width: parent.width
            spacing: 6
            visible: !!(reviewView.r && reviewView.r.flags && reviewView.r.flags.length)
            Repeater {
                model: reviewView.r && reviewView.r.flags ? reviewView.r.flags : []
                Button {
                    required property var modelData
                    kind: "quiet"
                    size: Theme.tFootnote
                    tone: Theme.orange; icon: "warning"
                    text: modelData.why + " · " + modelData.path + ":" + modelData.line
                    label: modelData.why + ", " + modelData.path + " line " + modelData.line
                    onClicked: {
                        const i = reviewView.r.files.findIndex(f => f.path === modelData.path);
                        if (i >= 0) panel.fileIx = i;
                        Qt.callLater(() => diff.scrollToLine(modelData.line));
                    }
                }
            }
        }
    }

    ReviewFiles {
        id: fileList
        visible: !!(reviewView.r && !reviewView.r.error && reviewView.r.files && reviewView.r.files.length > 1)
        x: Theme.s4
        anchors { top: rvInfo.bottom; topMargin: 10; bottom: rvFoot.top; bottomMargin: 12 }
        width: Math.min(Theme.sp(200), (reviewView.width - Theme.s4 * 2) * 0.4)
        files: visible ? reviewView.r.files : []
        current: panel.fileIx
        onPicked: i => panel.fileIx = i
    }
    DiffView {
        id: diff
        x: Theme.s4 + (fileList.visible ? fileList.width + Theme.s3 : 0)
        anchors { top: rvInfo.bottom; topMargin: 10; bottom: rvFoot.top; bottomMargin: 12 }
        width: parent.width - Theme.s4 * 2 - (fileList.visible ? fileList.width + Theme.s3 : 0)
        file: reviewView.file
        flags: reviewView.r ? reviewView.r.flags : []
        visible: !!reviewView.r && !reviewView.r.error
    }
    Skeleton {
        visible: !reviewView.r
        x: Theme.s4; width: parent.width - Theme.s4 * 2
        anchors { top: rvInfo.bottom; topMargin: 10; bottom: rvFoot.top; bottomMargin: 12 }
        radius: Theme.r2
    }
    Notice {
        id: reviewError
        visible: !!(reviewView.r && reviewView.r.error)
        anchors { top: diff.top; left: diff.left; right: diff.right }
        icon: "warning"; tone: Theme.red
        title: "Couldn't review this package"
        detail: "The recipe couldn’t be read. Check your connection and review it again before approving."
        detailLines: 5
        action: "Review again"
        onActed: Updates.review(panel.pkg, true)
    }

    Item {
        id: rvFoot
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Theme.s4; rightMargin: Theme.s4; bottomMargin: 18 }
        height: Theme.sp(34) + (installWarning.visible ? installWarning.implicitHeight + Theme.s2 : 0)
        Label {
            id: installWarning
            width: parent.width; wrapMode: Text.Wrap
            visible: !!text
            text: Updates.mutationError || (panel.installing ? Updates.blockedLine || Updates.safety.issue(false, true) : "")
            color: Theme.orange
            anchors.top: parent.top
            size: Theme.tSub
        }
        Row {
            anchors.bottom: parent.bottom
            spacing: Theme.s2
            Toggle {
                anchors.verticalCenter: parent.verticalCenter
                enabled: !!reviewView.r && !reviewView.r.error
                label: "Trust " + panel.pkg
                on: Updates.trusted.indexOf(panel.pkg) >= 0
                onToggled: Updates.setTrusted(panel.pkg, !on)
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                Label { text: "Trust this package"; size: Theme.tSub; weight: Theme.wMedium }
                Label { text: "Skip future reviews"; size: Theme.tFootnote; color: Theme.textTertiary }
            }
        }
        Row {
            anchors { right: parent.right; bottom: parent.bottom }
            spacing: Theme.s2
            Button {
                visible: Updates.aurState(panel.pkg) === "approved"
                text: "Withdraw"
                onClicked: Updates.unapprove(panel.pkg)
            }
            Button {
                id: approveBtn
                primary: true
                readonly property bool done: Updates.aurState(panel.pkg) === "approved" || Updates.aurState(panel.pkg) === "trusted"
                enabled: !dependencies.waiting.length && !!reviewView.r?.head && !reviewView.r.error && Updates.aurState(panel.pkg) !== "loading" && (panel.installing ? !Updates.running && !Updates.blocked && !Updates.safety.issue(false, true) && Updates.installPending === "" : !done)
                icon: done && !panel.installing ? "check" : ""
                text: dependencies.waiting.length ? "Needs review" : panel.installing ? (Updates.helperStale ? "Set up first" : done ? "Install" : "Approve and install") : done ? "Approved" : "Approve this change"
                onClicked: panel.approveHere()
            }
        }
    }
}
