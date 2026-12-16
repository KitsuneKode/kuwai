// Software Update, grown out of the island (the update alert's "Review", the
// System panel, Super+Ctrl+Shift+U). Three views, drilled into in place:
//
//   list     Arch packages (one group: updated together, as Arch requires)
//            and AUR packages (each one reviewed before it can be chosen)
//   review   one AUR package: what changed in its build files since the
//            version you have (DiffView), lines worth a look, its commits;
//            Approve, or trust it from now on
//   run      the update as it happens: steps, progress, the live log; then
//            what's left for you (restart, .pacnew files, failed services)
//
// The work is bin/kuwai-update's (services/Updates). Passwords go to kuwai's
// prompt (shell-auth): one for Arch packages, one for the AUR installs.
//
// Keys: ↵ update (list) / approve (review) · Esc back · R check again.
// A package row: Tab reaches it, ↵ reviews (AUR), Space includes or leaves
// it out, Menu or Shift+F10 (or a right-click) opens what else it offers.
import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/links.mjs" as Links

FocusScope {
    id: up
    Accessible.role: Accessible.Grouping
    Accessible.name: Island.titleOf("updates")
    readonly property bool holdOpen: Updates.running || !!Updates.pendingStart || view !== "list" || phase === "content"
    focus: true
    implicitWidth: Theme.panelL
    property alias restartOpen: restartRow.open
    property alias preflightOpen: preflight.open
    readonly property real ceiling: Island.room(Island.canBack) - Theme.s5 - Theme.s4
    implicitHeight: Math.min(ceiling, (view === "review" || view === "pkgs" ? ceiling : view === "run" ? runCol.implicitHeight + Theme.s5 + Theme.s4
        : listFlick.contentHeight + listFlick.anchors.bottomMargin + listFoot.height + listFoot.anchors.bottomMargin))

    // A result only keeps the run view when this session actually started the job.
    // A restart must land on the package list (the review), not a stale failure.
    property string view: Updates.running || (Updates.ownedRun && Updates.result) ? "run" : "list"
    property string pkg: ""                       // the package under review
    property bool showAllRepo: false
    readonly property string checkTrouble: Updates.checkError || (Updates.data && typeof Updates.data.repoError === "string" ? Updates.data.repoError : "")
    readonly property bool checkFailed: Updates.checkError !== "" || !!(Updates.data && Updates.data.repoError)
    readonly property string phase: checkFailed && Updates.total <= 0 ? "error" : Updates.total < 0 ? "loading" : Updates.total === 0 ? "empty" : "content"
    property bool showLog: false
    property int fileIx: 0
    property string menuOf: ""                    // a package whose menu is open (the rehearsal stages it)

    function openReview(name) { pkg = name; fileIx = 0; Updates.review(name); go("review"); }
    function openAurRow(row) {
        if (Updates.aurReadOnly) { if (row.page !== "") Apps.open(row.page); return; }
        openReview(row.modelData.name);
    }
    property bool installing: false
    function openInstall(name) { installing = true; openReview(name); }
    function takeAsk() { if (Updates.installAsk) { const n = Updates.installAsk; Updates.installAsk = ""; openInstall(n); } }
    function approveHere() {
        if (installing) Updates.approveAndInstall(pkg);
        else { Updates.approve(pkg); go("list"); }
    }
    // The island's Back row leads back to the list from a review (or a result).
    readonly property bool deep: view === "review" || view === "pkgs" || (view === "run" && !Updates.running && !!Updates.result)
    property alias packages: pkgView.list
    function syncBack() {
        if (deep) { Island.innerBack = () => { if (up.view === "run") Updates.result = null; up.go("list"); }; Island.innerBackLabel = "Software Update"; }
        else if (Island.innerBackLabel === "Software Update") { Island.innerBack = null; Island.innerBackLabel = ""; }
    }
    onDeepChanged: syncBack()
    Component.onDestruction: if (Island.innerBackLabel === "Software Update") { Island.innerBack = null; Island.innerBackLabel = ""; }
    property Item opener: null
    function held() { return up.Window.window ? up.Window.window.activeFocusItem : null; }
    function holds(it) {
        for (let p = it; p; p = p.parent) if (p === up) return true;
        return false;
    }
    function bare() { const it = up.held(); return !it || it === up; }
    function takeKeys() {
        if (up.view !== "list" || !up.bare()) return;
        const to = runBtn.enabled && runBtn.visible ? runBtn : refresh.visible ? refresh : null;
        if (to) to.forceActiveFocus(Qt.TabFocusReason);
    }
    function go(v) {
        if (v !== "review" && v !== "run") installing = false;
        const it = up.held(), keyed = up.holds(it) && it !== up;
        if (view === "list" && v !== "list") up.opener = keyed ? it : null;
        view = v;
        if (v === "list" && up.opener) { const o = up.opener; up.opener = null; Qt.callLater(() => { if (o && o.visible) o.forceActiveFocus(Qt.TabFocusReason); }); }
        else if (v === "review" && keyed) Qt.callLater(() => { if (approveBtn.enabled) approveBtn.forceActiveFocus(Qt.TabFocusReason); else up.forceActiveFocus(); });
        else if (v !== "list" && keyed) up.forceActiveFocus();
        if (Theme.reduceMotion) return;
        enterSpring.value = Math.min(enterSpring.value, 0.4);
        enterSpring.settled = false;
    }

    Component.onCompleted: {
        Updates.markViewed();
        Updates.checkIfStale();
        Updates.loadPacnew();
        Updates.watchFirmware();
        Updates.checkSystem();
        // Read every AUR change now (the service also does on each check), so
        // the list can say which ones are only version bumps.
        for (const p of Updates.aur) if (Updates.aurState(p.name) === "review") Updates.review(p.name);
        takeAsk();
        Qt.callLater(up.takeKeys);
    }
    Connections {
        target: Updates
        function onRunningChanged() { if (Updates.running) up.go("run"); }
        function onPendingStartChanged() { if (Updates.pendingStart && up.view === "review") up.go("list"); }
        function onInstallAskChanged() { up.takeAsk(); }
    }

    Keys.onPressed: event => {
        Island.noteKey();
        if (event.key === Qt.Key_Escape && (view === "review" || view === "pkgs")) { go("list"); event.accepted = true; }
        else if (event.key === Qt.Key_Escape && view === "run" && !Updates.running && Updates.result) { Updates.result = null; go("list"); event.accepted = true; }
        else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && view === "list" && up.bare()) { Updates.run(); event.accepted = true; }
        else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && view === "review" && up.bare()) { approveHere(); event.accepted = true; }
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) event.accepted = true;
        else if (event.key === Qt.Key_R && view === "list") { Updates.check(); event.accepted = true; }
    }

    readonly property real enter: Theme.reduceMotion ? 1 : Math.max(0, Math.min(1, enterSpring.value))
    Spring { id: enterSpring; tier: Theme.springModerate; target: 1; epsilon: 0.005; Component.onCompleted: settle() }

    // ── Small building blocks ────────────────────────────────────────────
    // Chip, Button, Card, Notice: components/ui (one primitive per job).
    component Version: Row {
        property string from
        property string to
        readonly property var split: Updates.versionSplit(from, to)
        spacing: 0
        Label { text: parent.from; size: Theme.tFootnote; color: Theme.textTertiary; tabular: true }
        Label { text: "  →  "; size: Theme.tFootnote; color: Theme.textTertiary }
        Label { text: parent.split[0]; size: Theme.tFootnote; color: Theme.textSecondary; tabular: true }
        Label { text: parent.split[1]; size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.accentText; tabular: true }
    }


    // Config files an update left beside yours (Updates.pacnew): each with
    // what the new default would change, a recommendation, and Keep mine /
    // Use new. One password applies them all.
    component ConfigReview: Card {
        visible: Updates.pacnew.length > 0 && !Updates.running
        Row {
            width: parent.width
            spacing: 8
            Icon { anchors.verticalCenter: parent.verticalCenter; name: "file-text"; size: Theme.glyphS; color: Theme.textSecondary }
            Column {
                width: parent.width - 30
                spacing: 2
                Label { text: Updates.pacnew.length + " config files from updates"; size: Theme.tCallout; weight: Theme.wSemibold }
                Label { width: parent.width; wrapMode: Text.Wrap; text: "New config defaults (.pacnew) wait beside yours until reviewed."; size: Theme.tFootnote; color: Theme.textTertiary }
            }
        }
        Repeater {
            model: Updates.pacnew
            Item {
                id: row
                required property var modelData
                readonly property string choice: Updates.pacnewChoice[modelData.path] || ""
                width: parent.width
                height: Math.max(info.implicitHeight, choices.height) + 12
                Column {
                    id: info
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - choices.width - 12
                    spacing: 2
                    Row {
                        spacing: 6
                        Label { text: row.modelData.name; size: Theme.tSub; weight: Theme.wMedium; font.family: Theme.fontMono || Theme.fontText }
                        Chip {
                            anchors.verticalCenter: parent.verticalCenter
                            height: 18
                            text: ({ keep: "keep yours", take: "use new", review: "look first" })[row.modelData.rec] || row.modelData.rec
                            tone: row.modelData.rec === "review" ? Theme.orange : Theme.textSecondary
                        }
                    }
                    Label { width: parent.width; wrapMode: Text.Wrap; text: row.modelData.why; size: Theme.tFootnote; color: Theme.textSecondary }
                    Label {
                        visible: (row.modelData.gone || []).length > 0
                        width: parent.width; elide: Text.ElideRight
                        text: "New default drops: " + (row.modelData.gone || []).join(", ")
                        size: Theme.tFootnote; color: Theme.textTertiary
                    }
                    Label {
                        visible: (row.modelData.added || []).length > 0
                        width: parent.width; elide: Text.ElideRight
                        text: "Adds: " + (row.modelData.added || []).join(", ")
                        size: Theme.tFootnote; color: Theme.textTertiary
                    }
                    Label {
                        visible: !row.modelData.readable
                        width: parent.width; wrapMode: Text.Wrap
                        text: "See it: sudo diff /etc/" + row.modelData.name + "{,.pacnew}"
                        size: Theme.tFootnote; color: Theme.textTertiary
                    }
                }
                // Keep mine / Use new: one choice of two, the Segmented primitive.
                Segmented {
                    id: choices
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    options: [{ id: "keep", label: "Keep mine" }, { id: "take", label: "Use new" }]
                    current: row.choice
                    onPicked: id => Updates.choosePacnew(row.modelData.path, id)
                    Accessible.name: "Config file " + row.modelData.name
                }
            }
        }
        Row {
            width: parent.width
            spacing: 10
            Button {
                id: applyChoices
                primary: true
                text: Updates.pacnewBusy ? "Applying…" : "Apply " + Updates.pacnewChosen + (Updates.pacnewChosen === 1 ? " choice" : " choices")
                enabled: Updates.pacnewChosen > 0 && !Updates.pacnewBusy
                onClicked: Updates.applyPacnew()
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - applyChoices.width - parent.spacing; wrapMode: Text.Wrap
                text: Updates.pacnewResult || "Use new keeps a backup of your file first; system permission files are checked before saving."
                size: Theme.tFootnote; color: Updates.pacnewResult ? Theme.textSecondary : Theme.textTertiary
            }
        }
    }

    // ═════════════════════════════════════════════════════════════════════
    // List
    // ═════════════════════════════════════════════════════════════════════
    Flickable {
        id: listFlick
        visible: up.view === "list"
        opacity: up.view === "list" ? up.enter : 0
        x: (1 - up.enter) * -Theme.s2
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: listFoot.top; bottomMargin: 8 }
        contentHeight: listCol.y + listCol.implicitHeight + 8
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: listCol
            x: 22; y: 20
            width: up.width - 44
            spacing: 12

            // Header
            Item {
                width: parent.width; height: Math.max(Theme.sp(40), headWords.implicitHeight)
                Column {
                    id: headWords
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - refresh.width - Theme.s3
                    spacing: 2
                    Label { text: up.phase === "empty" && !Updates.firmware.length ? "Up to date" : "Software Update"; size: Theme.tTitle3; weight: Theme.wSemibold }
                    Label {
                        visible: text !== ""
                        text: Updates.checking ? "Checking…"
                            : up.phase === "error" ? ""
                            : Updates.total < 0 ? "Not checked yet"
                            : up.checkFailed ? (up.checkTrouble && up.checkTrouble !== "Couldn't read the update check" ? up.checkTrouble : "The latest check didn't finish") + " · this is the one before"
                            : ([Updates.repoLive.length + " Arch", Updates.aurLive.length + " AUR", Updates.flatpak.length ? Updates.flatpak.length + " Flatpak" : "",
                                Updates.firmware.length ? Updates.firmware.length + " firmware" : "", Updates.heldCount ? Updates.heldCount + " held" : ""].filter(x => x).join(" · ") + " · checked " + Updates.ago(Updates.checkedAt))
                        width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                        size: Theme.tSub; color: !Updates.checking && Updates.total >= 0 && up.checkFailed ? Theme.orange : Theme.textTertiary
                    }
                }
                Button {
                    id: refresh
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    kind: "quiet"
                    icon: "arrows-clockwise"
                    label: Updates.checking ? "Checking for updates" : up.checkFailed ? "Retry the check (R)" : "Check again (R)"
                    busy: Updates.checking
                    onClicked: Updates.check()
                }
            }

            Notice {
                visible: up.phase === "error"
                icon: "warning"; tone: Theme.red
                title: "The check didn't finish"
                detail: up.checkTrouble && up.checkTrouble !== "Couldn't read the update check" ? up.checkTrouble : ""
                action: "Retry"
                onActed: Updates.check()
            }
            UpdaterNotice {}
            Notice {
                visible: Updates.systemHasDrift && !Updates.running && up.phase !== "error"
                icon: "shield-check"; tone: Theme.orange
                title: "System files need syncing"
                detail: Updates.systemDriftDetail
                action: Updates.systemSyncing ? "Syncing…" : "Sync"
                onActed: Updates.syncSystem()
            }
            Notice {
                id: cancelNote
                property real now: Date.now()
                Timer { running: cancelNote.visible; interval: 30000; repeat: true; onTriggered: cancelNote.now = Date.now() }
                visible: Updates.cancelledAt > 0 && now - Updates.cancelledAt < 5 * 60 * 1000 && !Updates.pendingStart && up.phase !== "error"
                icon: "lock"; tone: Theme.textSecondary
                title: "Cancelled at the password prompt"
                detail: "Nothing was changed. Update again when you're ready."
            }
            RestartRow { id: restartRow }
            PreflightRow {
                id: preflight
                onActed: note => {
                    if (note.id === "handoff") { Island.close(); Updates.terminal(); }
                    else if (Links.safeLink(note.link)) Apps.open(note.link);
                }
            }

            // Skeleton while the first check runs; not once it has failed (the
            // rows stayed under "The check didn't finish", promising a list).
            Repeater {
                model: up.phase === "loading" ? 3 : 0
                Skeleton { width: listCol.width; height: 48; radius: 14 }
            }

            ConfigReview {}

            // Arch packages
            Card {
                visible: Updates.repo.length > 0
                Item {
                    width: parent.width; height: Math.max(Theme.sp(34), archHead.implicitHeight)
                    Icon { anchors.verticalCenter: parent.verticalCenter; nerd: "\u{f08c7}"; size: Theme.glyphM; color: Theme.accent }
                    Column {
                        id: archHead
                        x: 32; anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - x - archToggle.width - Theme.s3
                        spacing: 1
                        Label { text: "Arch Linux · " + Updates.repo.length + (Updates.repo.length === 1 ? " package" : " packages"); size: Theme.tCallout; weight: Theme.wSemibold }
                        Label {
                            width: parent.width; wrapMode: Text.Wrap
                            text: Updates.repo.length > Updates.repoLive.length ? (Updates.repo.length - Updates.repoLive.length) + " held at the version you have; the rest together, the way Arch supports"
                                : "Updated together, the way Arch supports · clear a check to hold one"
                            size: Theme.tFootnote; color: Theme.textTertiary
                        }
                    }
                    Toggle {
                        id: archToggle
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        label: "Include Arch packages"
                        on: Updates.includeRepo
                        onToggled: Updates.includeRepo = !Updates.includeRepo
                    }
                }
                Grid {
                    width: parent.width
                    columns: 2
                    columnSpacing: 18
                    rowSpacing: 6
                    opacity: Updates.includeRepo ? 1 : 0.45
                    Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }
                    Repeater {
                        model: up.showAllRepo ? Updates.repo : Updates.repo.slice(0, 8)
                        Item {
                            id: repoRow
                            required property var modelData
                            // Its own height: at a fixed 34 the version line sat on the name at 120 % text.
                            width: (listCol.width - 28 - 18) / 2; height: pkg.implicitHeight + 3
                            activeFocusOnTab: true
                            Keys.onPressed: e => {
                                Island.noteKey();
                                if (repoMenu.handleKey(e)) return;
                                if (e.key === Qt.Key_Space) { Updates.setHeld(repoRow.modelData.name, !repoRow.held); e.accepted = true; }
                                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) e.accepted = true;
                            }
                            FocusRing { cornerRadius: Theme.r1 }
                            Accessible.role: Accessible.CheckBox
                            Accessible.checkable: true
                            Accessible.checked: !repoRow.held
                            Accessible.name: (repoRow.held ? "Held: " : "Update ") + repoRow.modelData.name
                            Accessible.description: "Space holds it at " + repoRow.modelData.old + ". More in its menu."
                            Accessible.onToggleAction: Updates.setHeld(repoRow.modelData.name, !repoRow.held)
                            Accessible.onPressAction: Updates.setHeld(repoRow.modelData.name, !repoRow.held)
                            ContextMenu {
                                id: repoMenu
                                target: repoRow
                                bounds: up
                                title: repoRow.modelData.name
                                ContextMenuLabel { text: repoRow.modelData.name }
                                ContextMenuItem { text: "Copy name"; glyph: "copy"; onTriggered: Clipboard.copyText(repoRow.modelData.name) }
                                ContextMenuItem { text: "Copy name and versions"; onTriggered: Clipboard.copyText(repoRow.modelData.name + " " + repoRow.modelData.old + " → " + repoRow.modelData.new) }
                                ContextMenuSeparator {}
                                ContextMenuCheckboxItem { text: "Keep at " + repoRow.modelData.old; checked: Updates.isHeld(repoRow.modelData.name); onToggled: on => Updates.setHeld(repoRow.modelData.name, on) }
                                ContextMenuCheckboxItem { text: "Include Arch packages"; checked: Updates.includeRepo; onToggled: on => Updates.includeRepo = on }
                            }
                            readonly property bool held: Updates.isHeld(modelData.name)
                            Rectangle {
                                id: holdBox
                                y: Theme.s1 / 2
                                width: Theme.sp(18); height: width; radius: Theme.r1 / 2
                                color: repoRow.held ? "transparent" : Theme.accentFill
                                border.width: repoRow.held ? 1.5 : 0; border.color: Theme.edge(4)
                                Icon {
                                    visible: !repoRow.held
                                    anchors.centerIn: parent
                                    name: "check"; style: "bold"; size: Theme.sp(Theme.tCaption)
                                    color: Theme.contrastInk(Theme.accentFill)
                                }
                                TapHandler { margin: Theme.s1; onTapped: Updates.setHeld(repoRow.modelData.name, !repoRow.held) }
                                HoverHandler { margin: Theme.s1; cursorShape: Qt.PointingHandCursor }
                                Accessible.ignored: true
                            }
                            Column {
                                id: pkg
                                x: holdBox.width + Theme.s2
                                width: parent.width - x
                                spacing: 1
                                Label { width: parent.width; elide: Text.ElideRight; text: modelData.name; size: Theme.tBody; weight: Theme.wMedium; color: repoRow.held ? Theme.textSecondary : Theme.textPrimary }
                                Version { visible: !repoRow.held; from: modelData.old; to: modelData.new }
                                Label { visible: repoRow.held; text: "Held at " + modelData.old; size: Theme.tFootnote; color: Theme.textSecondary }
                            }
                            Label { anchors.right: parent.right; text: modelData.repo; size: Theme.tCaption; color: Theme.textTertiary; visible: modelData.repo !== "" && modelData.repo !== "extra" }
                        }
                    }
                }
                Label {
                    visible: Updates.repoExtra.length > 0
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: "Also installs " + Updates.repoExtra.slice(0, 6).map(p => p.name).join(", ")
                        + (Updates.repoExtra.length > 6 ? " and " + (Updates.repoExtra.length - 6) + " more" : "")
                        + " (new dependencies or replacements)"
                    size: Theme.tFootnote; color: Theme.textSecondary
                }
                Button {
                    visible: Updates.repo.length > 8
                    kind: "quiet"
                    size: Theme.tSub
                    text: up.showAllRepo ? "Show fewer" : "Show all " + Updates.repo.length
                    onClicked: up.showAllRepo = !up.showAllRepo
                }
            }

            // AUR packages
            Card {
                id: aurCard
                visible: Updates.aur.length > 0
                property Item hoverRow: null
                Item {
                    width: parent.width; height: Math.max(Theme.sp(34), aurHead.implicitHeight)
                    FluidHighlight { target: aurCard.hoverRow; radius: Theme.r1 }
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: "thermometer"; size: Theme.glyphM; color: Theme.accent }
                    Column {
                        id: aurHead
                        x: 32; anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 32 - (bumps.visible ? bumps.width + Theme.s3 : 0)
                        spacing: 1
                        Label { text: "AUR · " + Updates.aur.length + (Updates.aur.length === 1 ? " package" : " packages"); size: Theme.tCallout; weight: Theme.wSemibold }
                        Label { width: parent.width; wrapMode: Text.Wrap; text: Updates.aurReadOnly ? "Read-only here · update from a terminal" : "Built as you, from exactly the change you approve"; size: Theme.tFootnote; color: Theme.textTertiary }
                    }
                    // Approve the plain version bumps in one go (each one was read).
                    Button {
                        id: bumps
                        readonly property var routine: Updates.aur.filter(p => Updates.aurState(p.name) === "review" && Updates.reviewOf(p.name) && Updates.reviewOf(p.name).routine && !Updates.reviewOf(p.name).flags.length)
                        visible: routine.length > 0
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        icon: "check"
                        text: "Approve " + routine.length + " version bump" + (routine.length > 1 ? "s" : "")
                        onClicked: { for (const p of routine) Updates.approve(p.name); }
                    }
                }
                Repeater {
                    model: Updates.aur
                    Item {
                        id: aurRow
                        required property var modelData
                        required property int index
                        readonly property string st: Updates.aurState(modelData.name)
                        readonly property var rv: Updates.reviewOf(modelData.name)
                        readonly property string page: Links.webLink(rv && rv.url ? rv.url : "https://aur.archlinux.org/packages/" + encodeURIComponent(modelData.name))
                        width: parent.width; height: Math.max(Theme.sp(44), aurWords.implicitHeight + Theme.s2)
                        Rectangle { visible: aurRow.index > 0; width: parent.width; height: 1; color: Theme.cardEdge }
                        Rectangle {
                            id: aurWash
                            anchors.fill: parent; anchors.topMargin: 2; anchors.bottomMargin: 2
                            radius: Theme.r1
                            color: aurMenu.open ? Theme.rowHover : "transparent"
                        }
                        MouseArea {
                            id: rowArea
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: up.openAurRow(aurRow)
                            onContainsMouseChanged: {
                                if (containsMouse) aurCard.hoverRow = aurWash;
                                else if (aurCard.hoverRow === aurWash) aurCard.hoverRow = null;
                            }
                        }
                        // Keyboard: Tab reaches the row; ↵ reviews it, Space includes or leaves it out, Menu / Shift+F10 its menu.
                        activeFocusOnTab: true
                        Keys.onPressed: e => {
                            Island.noteKey();
                            if (aurMenu.handleKey(e)) return;
                            if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { up.openAurRow(aurRow); e.accepted = true; }
                            else if (e.key === Qt.Key_Space && Updates.selectable(aurRow.modelData.name)) { Updates.setExcluded(aurRow.modelData.name, Updates.selected(aurRow.modelData.name)); e.accepted = true; }
                        }
                        FocusRing { anchors.fill: aurWash; cornerRadius: Theme.r1 }
                        Accessible.role: Accessible.ListItem
                        Accessible.name: aurRow.modelData.name + ", " + stateChip.text
                        Accessible.description: Updates.aurReadOnly ? "Read-only. Open its AUR page. More in its menu." : "Review the changes. More in its menu."
                        Accessible.onPressAction: up.openAurRow(aurRow)
                        Component.onCompleted: if (up.menuOf === modelData.name) Qt.callLater(() => aurMenu.popup(aurRow.width * 0.55, aurRow.height / 2))
                        ContextMenu {
                            id: aurMenu
                            target: aurRow
                            bounds: up
                            title: aurRow.modelData.name
                            ContextMenuLabel { text: aurRow.modelData.name + "  " + aurRow.modelData.new }
                            ContextMenuItem { text: "Review changes"; glyph: "eye"; shortcut: "↵"; visible: !Updates.aurReadOnly; onTriggered: up.openAurRow(aurRow) }
                            ContextMenuCheckboxItem {
                                text: "Include in this update"
                                shortcut: "Space"
                                enabled: Updates.selectable(aurRow.modelData.name)
                                checked: Updates.selected(aurRow.modelData.name)
                                onToggled: on => Updates.setExcluded(aurRow.modelData.name, !on)
                            }
                            ContextMenuSeparator {}
                            ContextMenuItem {
                                text: "Approve this version"
                                glyph: "check"
                                visible: aurRow.st === "review" && !!aurRow.rv && !aurRow.rv.error
                                onTriggered: Updates.approve(aurRow.modelData.name)
                            }
                            ContextMenuItem {
                                text: "Withdraw approval"
                                visible: aurRow.st === "approved"
                                onTriggered: Updates.unapprove(aurRow.modelData.name)
                            }
                            ContextMenuCheckboxItem {
                                text: "Trust its future updates"
                                visible: !Updates.aurReadOnly
                                checked: Updates.trusted.indexOf(aurRow.modelData.name) >= 0
                                onToggled: on => Updates.setTrusted(aurRow.modelData.name, on)
                            }
                            ContextMenuSeparator {}
                            ContextMenuItem { text: "Open on the AUR"; glyph: "arrow-square-out"; enabled: aurRow.page !== ""; onTriggered: Apps.open(aurRow.page) }
                            ContextMenuCheckboxItem { text: "Keep at " + aurRow.modelData.old; checked: Updates.isHeld(aurRow.modelData.name); onToggled: on => Updates.setHeld(aurRow.modelData.name, on) }
                            ContextMenuItem { text: "Copy name"; glyph: "copy"; onTriggered: Clipboard.copyText(aurRow.modelData.name) }
                        }
                        Rectangle {
                            id: aurCheck
                            readonly property bool canPick: Updates.selectable(aurRow.modelData.name)
                            readonly property bool picked: Updates.selected(aurRow.modelData.name)
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.sp(18); height: width; radius: Theme.r1 / 2
                            color: picked ? Theme.accentFill : "transparent"
                            border.width: picked ? 0 : 1.5; border.color: Theme.edge(4)
                            opacity: canPick ? 1 : 0.35
                            Icon {
                                visible: aurCheck.picked
                                anchors.centerIn: parent
                                name: "check"; style: "bold"; size: Theme.sp(Theme.tCaption)
                                color: Theme.contrastInk(Theme.accentFill)
                            }
                            TapHandler {
                                enabled: aurCheck.canPick
                                margin: Theme.s2
                                gesturePolicy: TapHandler.ReleaseWithinBounds
                                onTapped: Updates.setExcluded(aurRow.modelData.name, aurCheck.picked)
                            }
                            HoverHandler { enabled: aurCheck.canPick; margin: Theme.s2; cursorShape: Qt.PointingHandCursor }
                            Accessible.role: Accessible.CheckBox
                            Accessible.checkable: true
                            Accessible.checked: aurCheck.picked
                            Accessible.name: "Include " + aurRow.modelData.name
                            Accessible.onPressAction: if (aurCheck.canPick) Updates.setExcluded(aurRow.modelData.name, aurCheck.picked)
                            Accessible.onToggleAction: if (aurCheck.canPick) Updates.setExcluded(aurRow.modelData.name, aurCheck.picked)
                        }
                        Column {
                            id: aurWords
                            x: aurCheck.width + Theme.s3; anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - x - stateChip.width - Theme.s5 - Theme.s4
                            spacing: 1
                            Label { width: parent.width; elide: Text.ElideRight; text: aurRow.modelData.name; size: Theme.tBody; weight: Theme.wMedium }
                            Version { from: aurRow.modelData.old; to: aurRow.modelData.new }
                        }
                        Chip {
                            id: stateChip
                            anchors { right: chev.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            readonly property var look: {
                                const s = aurRow.st, r = aurRow.rv;
                                if (Updates.isHeld(aurRow.modelData.name)) return ["Held at " + aurRow.modelData.old, Theme.textSecondary, ""];
                                if (Updates.aurReadOnly) return ["Read-only", Theme.textSecondary, ""];
                                if (s === "trusted") return ["Trusted", Theme.accent, "shield-check"];
                                if (s === "approved") return [Updates.autoApproved.indexOf(aurRow.modelData.name) >= 0 ? "Version bump · auto" : "Approved", Theme.green, "check"];
                                if (s === "loading" || !r) return ["Reading…", Theme.textSecondary, ""];   // tertiary read 3.7:1 on a row
                                if (r.error) return ["Couldn't read", Theme.red, ""];
                                if (r.firstTime) return ["New to you · review", Theme.orange, "warning"];
                                if (r.flags && r.flags.length) return [r.flags.length + " to look at", Theme.orange, "warning"];
                                if (r.routine) return ["Version bump · review", Theme.green, ""];
                                return ["Changed · review", Theme.textSecondary, ""];
                            }
                            text: look[0]; tone: look[1]; glyph: look[2]
                        }
                        Icon { id: chev; anchors.right: parent.right; anchors.rightMargin: 4; anchors.verticalCenter: parent.verticalCenter; name: "caret-right"; size: Theme.sp(Theme.glyphS); color: Theme.textTertiary }
                    }
                }
            }

            // Flatpak apps: sandboxed and signed, each updates on its own.
            Card {
                visible: Updates.flatpak.length > 0
                Item {
                    width: parent.width; height: Math.max(Theme.sp(34), fpHead.implicitHeight)
                    Icon { anchors.verticalCenter: parent.verticalCenter; nerd: "\u{f08c4}"; size: Theme.glyphM; color: Theme.accent }
                    Column {
                        id: fpHead
                        x: Theme.s5 + Theme.s2; anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - x
                        spacing: 1
                        Label { text: "Flatpak · " + Updates.flatpak.length + (Updates.flatpak.length === 1 ? " update" : " updates"); size: Theme.tCallout; weight: Theme.wSemibold }
                        Label { width: parent.width; wrapMode: Text.Wrap; text: "Sandboxed and signed: pick any, no review needed"; size: Theme.tFootnote; color: Theme.textTertiary }
                    }
                }
                Repeater {
                    model: Updates.flatpak
                    Item {
                        id: fpRow
                        required property var modelData
                        required property int index
                        readonly property bool chosen: !Updates.flatpakOff[modelData.id]
                        width: parent.width; height: Math.max(Theme.sp(42), fpWords.implicitHeight + Theme.s2)
                        Rectangle { visible: fpRow.index > 0; width: parent.width; height: 1; color: Theme.cardEdge }
                        activeFocusOnTab: true
                        Keys.onPressed: e => {
                            Island.noteKey();
                            if (fpMenu.handleKey(e)) return;
                            if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { Updates.setFlatpakOff(fpRow.modelData.id, fpRow.chosen); e.accepted = true; }
                        }
                        FocusRing { cornerRadius: Theme.r1 }
                        Accessible.role: Accessible.ListItem
                        Accessible.name: fpRow.modelData.name + (fpRow.chosen ? ", included" : ", left out")
                        ContextMenu {
                            id: fpMenu
                            target: fpRow
                            bounds: up
                            title: fpRow.modelData.name
                            ContextMenuLabel { text: fpRow.modelData.name }
                            ContextMenuCheckboxItem { text: "Include in this update"; shortcut: "Space"; checked: fpRow.chosen; onToggled: on => Updates.setFlatpakOff(fpRow.modelData.id, !on) }
                            ContextMenuSeparator {}
                            ContextMenuItem { text: "Copy app ID"; glyph: "copy"; onTriggered: Clipboard.copyText(fpRow.modelData.app || fpRow.modelData.id) }
                        }
                        Rectangle {
                            id: fpCheck
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.sp(18); height: width; radius: Theme.r1 / 2
                            color: fpRow.chosen ? Theme.accentFill : "transparent"
                            border.width: fpRow.chosen ? 0 : 1.5; border.color: Theme.edge(4)
                            Icon {
                                visible: fpRow.chosen
                                anchors.centerIn: parent
                                name: "check"; style: "bold"; size: Theme.sp(Theme.tCaption)
                                color: Theme.contrastInk(Theme.accentFill)
                            }
                            TapHandler {
                                margin: Theme.s2
                                gesturePolicy: TapHandler.ReleaseWithinBounds
                                onTapped: Updates.setFlatpakOff(fpRow.modelData.id, !Updates.flatpakOff[fpRow.modelData.id])
                            }
                            HoverHandler { margin: Theme.s2; cursorShape: Qt.PointingHandCursor }
                            Accessible.role: Accessible.CheckBox
                            Accessible.checkable: true
                            Accessible.checked: fpRow.chosen
                            Accessible.name: "Include " + fpRow.modelData.name
                            Accessible.onPressAction: Updates.setFlatpakOff(fpRow.modelData.id, !Updates.flatpakOff[fpRow.modelData.id])
                            Accessible.onToggleAction: Updates.setFlatpakOff(fpRow.modelData.id, !Updates.flatpakOff[fpRow.modelData.id])
                        }
                        Column {
                            id: fpWords
                            x: fpCheck.width + Theme.s3; anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - x
                            spacing: 1
                            Label {
                                width: parent.width; elide: Text.ElideRight; size: Theme.tBody; weight: Theme.wMedium
                                text: fpRow.modelData.name + "  ·  " + (fpRow.modelData.app || fpRow.modelData.id)
                                    + (fpRow.modelData.runtime ? "  ·  runtime" : "") + (fpRow.modelData.install === "system" ? "  ·  system-wide" : "")
                            }
                            Version { visible: fpRow.modelData.old !== ""; from: fpRow.modelData.old; to: fpRow.modelData.new }
                        }
                    }
                }
            }

            FirmwareCard {}

            Card {
                visible: !!Updates.data && !Updates.handedOff
                Item {
                    width: parent.width; height: Math.max(Theme.sp(34), steadyWords.implicitHeight)
                    Icon { id: steadyMark; anchors.verticalCenter: parent.verticalCenter; name: "clock-counter-clockwise"; size: Theme.sp(Theme.glyphM); color: Theme.accent }
                    Column {
                        id: steadyWords
                        x: Math.max(32, steadyMark.width + Theme.s3); anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - x - steadyToggle.width - Theme.s3
                        spacing: 1
                        Label { text: "Steady updates"; size: Theme.tCallout; weight: Theme.wSemibold }
                        Label {
                            width: parent.width; wrapMode: Text.Wrap
                            readonly property string pin: Updates.channelInfo.pin || ""
                            text: Updates.steady && pin
                                ? "Arch packages as of " + Qt.formatDate(new Date(pin.replace(/\//g, "-") + "T12:00:00"), "d MMM") + " · security fixes at once"
                                : "Arch packages " + Updates.channelInfo.days + " days behind, security fixes at once"
                            size: Theme.tFootnote; color: Theme.textTertiary
                        }
                    }
                    Toggle {
                        id: steadyToggle
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        label: "Steady updates"
                        on: Updates.steady
                        enabled: !Updates.running
                        onToggled: Updates.setSteady(!Updates.steady)
                    }
                }
            }

            Button {
                icon: "package"
                text: "Your packages"
                onClicked: up.go("pkgs")
            }

            Item { width: 1; height: 4 }
        }
    }
    PackagesView {
        id: pkgView
        visible: up.view === "pkgs"
        opacity: up.view === "pkgs" ? up.enter : 0
        x: (1 - up.enter) * Theme.s2
        width: parent.width; height: parent.height
        focus: visible
    }
    // Both follow the list's own visibility: never bind their `visible` (an
    // override showed ScrollFade's mask, a black rectangle, over the list).
    ScrollFade { flickable: listFlick }
    ScrollHint { flickable: listFlick; anchors { right: parent.right; top: listFlick.top; bottom: listFlick.bottom; rightMargin: 4 } }

    // Footer: what will happen, and the button.
    Item {
        id: listFoot
        visible: up.view === "list" && Updates.total > 0
        opacity: up.enter
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 22; rightMargin: 22; bottomMargin: 18 }
        height: visible ? Math.max(footBtns.implicitHeight, footLine.implicitHeight) : 0
        Icon {
            id: blockMark
            visible: Updates.blocked
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            name: Updates.blocked ? Updates.preflightBlockers[0].icon : ""
            size: Theme.sp(Theme.glyphS)
            color: Updates.lowSpace ? Theme.red : Theme.orange
        }
        Label {
            id: footLine
            anchors { left: blockMark.visible ? blockMark.right : parent.left; leftMargin: blockMark.visible ? Theme.s2 : 0; verticalCenter: parent.verticalCenter; right: footBtns.left; rightMargin: Theme.s3 }
            wrapMode: Text.Wrap; maximumLineCount: 2
            elide: Text.ElideRight
            text: Updates.blocked ? Updates.blockedLine
                : Updates.waitingReview > 0
                ? Updates.waitingReview + " AUR " + (Updates.waitingReview === 1 ? "package waits" : "packages wait") + " for your review"
                : Updates.aurReadOnly && Updates.chosenCount === 0 ? ""
                : "Sleep and shutdown wait until it's done"
            size: Theme.tFootnote
            color: Updates.blocked ? Theme.textSecondary : Theme.textTertiary
        }
        Row {
            id: footBtns
            anchors.right: parent.right
            spacing: 8
            Button { icon: "terminal"; text: "Terminal"; onClicked: { Island.close(); Updates.terminal(); } }
            Button {
                id: runBtn
                primary: true
                enabled: Updates.chosenCount > 0 && !Updates.blocked && !Updates.running
                text: Updates.chosenCount > 0 ? "Update " + Updates.chosenCount : "Nothing chosen"
                Accessible.description: Updates.blocked ? Updates.blockedLine : ""
                onClicked: Updates.run()
            }
        }
    }

    // ═════════════════════════════════════════════════════════════════════
    // Review
    // ═════════════════════════════════════════════════════════════════════
    Item {
        id: reviewView
        visible: up.view === "review"
        opacity: up.view === "review" ? up.enter : 0
        x: (1 - up.enter) * Theme.s2
        width: parent.width; height: parent.height
        readonly property var r: Updates.reviewOf(up.pkg)
        readonly property var p: Updates.aur.find(a => a.name === up.pkg) || null
        readonly property var file: r && r.files && r.files.length ? r.files[Math.min(up.fileIx, r.files.length - 1)] : null

        // Back + title
        Item {
            id: rvHead
            x: 22; y: 12
            width: parent.width - 44; height: Math.max(Theme.sp(44), rvTitle.implicitHeight)
            Column {
                id: rvTitle
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Label { text: up.pkg; size: Theme.tTitle3; weight: Theme.wSemibold }
                Version { visible: !!reviewView.p; from: reviewView.p ? reviewView.p.old : ""; to: reviewView.p ? reviewView.p.new : "" }
            }
            Row {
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

        // Commits + flags
        Column {
            id: rvInfo
            x: 22; y: rvHead.y + rvHead.height + 10
            width: parent.width - 44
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
            // Its standing in the AUR: how many use it, who keeps it, how old.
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
                readonly property var waiting: reviewView.r && reviewView.r.aurDeps
                    ? reviewView.r.aurDeps.filter(d => !d.pkg).concat(reviewView.r.aurDeps.filter(d => d.pkg && !(d.trusted || d.approved))) : []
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
                    onClicked: up.openReview(first.pkg)
                }
            }
            Flow {
                width: parent.width
                spacing: 6
                visible: !!(reviewView.r && reviewView.r.flags && reviewView.r.flags.length)
                Repeater {
                    model: reviewView.r && reviewView.r.flags ? reviewView.r.flags : []
                    // A line worth a look: pressing it shows that line (a Button, not a
                    // clickable Chip; its mark keeps the flag's orange).
                    Button {
                        required property var modelData
                        kind: "quiet"
                        size: Theme.tFootnote
                        tone: Theme.orange; icon: "warning"
                        text: modelData.why + " · " + modelData.path + ":" + modelData.line
                        label: modelData.why + ", " + modelData.path + " line " + modelData.line
                        onClicked: {
                            const i = reviewView.r.files.findIndex(f => f.path === modelData.path);
                            if (i >= 0) up.fileIx = i;
                            Qt.callLater(() => diff.scrollToLine(modelData.line));
                        }
                    }
                }
            }
        }

        ReviewFiles {
            id: fileList
            visible: !!(reviewView.r && !reviewView.r.error && reviewView.r.files && reviewView.r.files.length > 1)
            x: Theme.s5 - 2
            anchors { top: rvInfo.bottom; topMargin: 10; bottom: rvFoot.top; bottomMargin: 12 }
            width: Math.min(Theme.sp(200), (reviewView.width - 44) * 0.4)
            files: visible ? reviewView.r.files : []
            current: up.fileIx
            onPicked: i => up.fileIx = i
        }
        DiffView {
            id: diff
            x: 22 + (fileList.visible ? fileList.width + Theme.s3 : 0)
            anchors { top: rvInfo.bottom; topMargin: 10; bottom: rvFoot.top; bottomMargin: 12 }
            width: parent.width - 44 - (fileList.visible ? fileList.width + Theme.s3 : 0)
            file: reviewView.file
            flags: reviewView.r ? reviewView.r.flags : []
            visible: !!reviewView.r && !reviewView.r.error
        }
        Skeleton {
            visible: !reviewView.r
            x: 22; width: parent.width - 44
            anchors { top: rvInfo.bottom; topMargin: 10; bottom: rvFoot.top; bottomMargin: 12 }
            radius: Theme.r2
        }
        Notice {
            visible: !!(reviewView.r && reviewView.r.error)
            anchors { top: diff.top; left: diff.left; right: diff.right }
            icon: "warning"; tone: Theme.red
            title: "Couldn't review this package"
            detail: reviewView.r ? (reviewView.r.error || "") : ""
            action: "Retry"
            onActed: Updates.review(up.pkg, true)
        }

        Item {
            id: rvFoot
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 22; rightMargin: 22; bottomMargin: 18 }
            height: Theme.sp(34)
            Label {
                visible: Updates.mutationError !== ""
                text: Updates.mutationError
                color: Theme.orange
                anchors { bottom: parent.top; bottomMargin: 8 }
                size: Theme.tSub
            }
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10
                Toggle {
                    anchors.verticalCenter: parent.verticalCenter
                    label: "Trust " + up.pkg
                    on: Updates.trusted.indexOf(up.pkg) >= 0
                    onToggled: Updates.setTrusted(up.pkg, !on)
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    Label { text: "Trust " + up.pkg; size: Theme.tSub; weight: Theme.wMedium }
                    Label { text: "Skip reviewing its future updates"; size: Theme.tFootnote; color: Theme.textTertiary }
                }
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Button {
                    visible: Updates.aurState(up.pkg) === "approved"
                    text: "Withdraw"
                    onClicked: Updates.unapprove(up.pkg)
                }
                Button {
                    id: approveBtn
                    primary: true
                    readonly property bool done: Updates.aurState(up.pkg) === "approved" || Updates.aurState(up.pkg) === "trusted"
                    enabled: !!reviewView.r && !reviewView.r.error && (up.installing ? !Updates.running && Updates.installPending === "" : !done)
                    icon: done && !up.installing ? "check" : ""
                    text: up.installing ? (done ? "Install" : "Approve and install") : done ? "Approved" : "Approve this change"
                    onClicked: up.approveHere()
                }
            }
        }
    }

    // ═════════════════════════════════════════════════════════════════════
    // Run (and the result)
    // ═════════════════════════════════════════════════════════════════════
    Flickable {
        id: runFlick
        visible: up.view === "run"
        opacity: up.view === "run" ? up.enter : 0
        anchors.fill: parent
        contentHeight: runCol.y + runCol.implicitHeight + 20
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: runCol
            x: 22 + (1 - up.enter) * Theme.s2; y: 20
            width: up.width - 44
            spacing: 14
            readonly property var res: Updates.result
            readonly property bool ok: !!res && res.ok && !Updates.runError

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
                        text: Updates.running ? (onlyChange && ((p.add || []).length || (p.flatpakAdd || []).length) ? "Installing" : onlyChange && ((p.remove || []).length || (p.flatpakRemove || []).length) ? "Removing" : "Updating") : runCol.ok ? "All done" : (runCol.res && runCol.res.cancelled) ? "Cancelled"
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

            // Progress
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

            // Steps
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
                        // The run is over and this step never ran (its packages were skipped):
                        // say so, instead of an empty circle that looks like it stalled.
                        // (Not after a run that ended unexplained: "skipped" would be a guess.)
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

            // The current line, then the log on request.
            Label {
                visible: Updates.running && !up.showLog
                width: parent.width; elide: Text.ElideRight
                text: Updates.currentLine
                size: Theme.tFootnote; font.family: Theme.fontMono; color: Theme.textTertiary
            }

            // What needs you now.
            UpdaterNotice {}
            Notice {
                visible: Updates.systemHasDrift && !Updates.running && up.phase !== "error"
                icon: "shield-check"; tone: Theme.orange
                title: "System files need syncing"
                detail: Updates.systemDriftDetail
                action: Updates.systemSyncing ? "Syncing…" : "Sync"
                onActed: Updates.syncSystem()
            }
            Notice {
                readonly property var why: runCol.res && runCol.res.restartWhy ? runCol.res.restartWhy : []
                visible: !Updates.running && !!runCol.res && (!!runCol.res.restart || why.length > 0)
                icon: "arrow-counter-clockwise"; tone: Theme.accent
                title: runCol.res && runCol.res.restart ? "Restart to finish" : "Restart when you're ready"
                detail: runCol.res && runCol.res.restart ? "A new kernel is installed; the running one's modules are gone until you restart."
                    : why.length ? why.join(", ").replace(/^./, c => c.toUpperCase()) + " changed. Running apps keep the old copy until then." : ""
                action: "Restart"
                onActed: Updates.restart()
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
            // Asked more than once: offer the one-password helper (asks once more, to set it up).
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
            ConfigReview {}
            Notice {
                visible: !Updates.running && !!runCol.res && !!runCol.res.failedUnits && runCol.res.failedUnits.length > 0
                icon: "warning"; tone: Theme.red
                title: "Services that failed"
                detail: runCol.res && runCol.res.failedUnits ? runCol.res.failedUnits.join(" · ") : ""
            }

            Rectangle {
                visible: up.showLog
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
                    text: up.showLog ? "Hide log" : "Show log"
                    onClicked: up.showLog = !up.showLog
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
                        text: "Done"
                        onClicked: { Updates.result = null; up.go("list"); }
                    }
                }
            }
        }
    }
    ScrollFade { flickable: runFlick }
    ScrollHint { flickable: runFlick; anchors { right: parent.right; top: runFlick.top; bottom: runFlick.bottom; rightMargin: 4 } }
}
