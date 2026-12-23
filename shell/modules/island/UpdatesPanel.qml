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
    implicitHeight: Math.min(ceiling, (view === "review" || view === "pkgs" ? ceiling : view === "run" && runSlot.item ? runSlot.item.wantH
        : listFlick.contentHeight + listFlick.anchors.bottomMargin + listFoot.height + listFoot.anchors.bottomMargin))

    // A result only keeps the run view when this session actually started the job.
    // A restart must land on the package list (the review), not a stale failure.
    property string view: Updates.running || (Updates.ownedRun && Updates.result) ? "run" : "list"
    property string pkg: ""                       // the package under review
    property bool showAllRepo: false
    property bool allAgents: false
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
    property var packages: null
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
        else if (v === "review" && keyed) Qt.callLater(() => { if (reviewSlot.item.approveButton.enabled) reviewSlot.item.approveButton.forceActiveFocus(Qt.TabFocusReason); else up.forceActiveFocus(); });
        else if (v !== "list" && keyed) up.forceActiveFocus();
        if (Theme.reduceMotion) return;
        enterSpring.value = Math.min(enterSpring.value, 0.4);
        enterSpring.settled = false;
    }

    Component.onCompleted: {
        Updates.markViewed();
        Updates.checkIfStale();
        if (!Updates.agents.rows.length) Updates.agents.check();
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
            x: Theme.s4; y: Theme.s4
            width: up.width - Theme.s4 * 2
            spacing: 12

            // Header
            Item {
                width: parent.width; height: Math.max(Theme.sp(40), headWords.implicitHeight)
                Column {
                    id: headWords
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - refresh.width - Theme.s3
                    spacing: 2
                    Label { text: up.phase === "empty" && !Updates.firmware.length && !Updates.agents.available.length ? "Up to date" : "Software Update"; size: Theme.tTitle3; weight: Theme.wSemibold }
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
                    label: Updates.checking ? "Checking for updates" : up.checkFailed ? "Check for updates again (R)" : "Check again (R)"
                    busy: Updates.checking
                    onClicked: Updates.check()
                }
            }

            Notice {
                visible: up.phase === "error"
                icon: "warning"; tone: Theme.red
                title: "The check didn't finish"
                detail: up.checkTrouble && up.checkTrouble !== "Couldn't read the update check" ? up.checkTrouble : ""
                action: "Check again"
                onActed: Updates.check()
            }
            UpdaterNotice {}
            Column {
                width: parent.width
                visible: Updates.agents.rows.length > 0 || Updates.agents.trouble !== ""
                spacing: Theme.s2
                Button {
                    kind: "quiet"
                    text: "Coding agents · " + (Updates.agents.available.length ? Updates.agents.available.length + " updates" : "Versions")
                    icon: up.allAgents ? "caret-up" : "caret-down"
                    onClicked: up.allAgents = !up.allAgents
                }
                Label {
                    visible: text !== ""
                    text: Updates.agents.trouble
                    color: Theme.orange
                    width: parent.width
                    wrapMode: Text.Wrap
                }
                Repeater {
                    model: up.allAgents ? Updates.agents.rows : Updates.agents.rows.filter(r => r.ready || (r.note && r.source !== "Arch"))
                    delegate: Row {
                        id: agentRow
                        required property var modelData
                        readonly property bool busy: Updates.agents.inUse(modelData)
                        width: parent.width
                        spacing: Theme.s2
                        Label {
                            width: parent.width - (updateAgent.visible ? updateAgent.width + parent.spacing : 0)
                            anchors.verticalCenter: parent.verticalCenter
                            wrapMode: Text.Wrap
                            size: Theme.tSub
                            text: [agentRow.modelData.name, agentRow.modelData.current || "Version unknown",
                                agentRow.modelData.latest ? "Latest " + agentRow.modelData.latest : "Latest unavailable",
                                agentRow.modelData.source, agentRow.busy ? "In use" : "", agentRow.modelData.note].filter(Boolean).join(" · ")
                        }
                        Button {
                            id: updateAgent
                            agentHidden: true
                            visible: agentRow.modelData.canUpdate
                            busy: Updates.agents.applying === agentRow.modelData.id
                            enabled: !agentRow.busy && !Updates.agents.busy && !Updates.running
                            text: "Update"
                            Accessible.name: "Update " + agentRow.modelData.name
                            onClicked: Updates.agents.check(agentRow.modelData)
                        }
                    }
                }
            }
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

            UpdatesConfigReview {}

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
                                UpdateVersion { visible: !repoRow.held; from: modelData.old; to: modelData.new }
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
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: "package"; size: Theme.glyphM; color: Theme.accent }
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
                            UpdateVersion { from: aurRow.modelData.old; to: aurRow.modelData.new }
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
                            UpdateVersion { visible: fpRow.modelData.old !== ""; from: fpRow.modelData.old; to: fpRow.modelData.new }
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
    Later {
        id: pkgSlot
        wanted: up.view === "pkgs"
        visible: wanted
        sourceComponent: PackagesView { focus: true; list: up.packages; onFound: packages => up.packages = packages }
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
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Theme.s4; rightMargin: Theme.s4; bottomMargin: 18 }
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

    Later {
        id: reviewSlot
        wanted: up.view === "review"
        visible: wanted
        sourceComponent: UpdatesReview { panel: up }
        opacity: up.view === "review" ? up.enter : 0
        x: (1 - up.enter) * Theme.s2
        width: parent.width; height: parent.height
    }
    Later {
        id: runSlot
        wanted: up.view === "run"
        visible: wanted
        opacity: up.view === "run" ? up.enter : 0
        anchors.fill: parent
        sourceComponent: Item {
            readonly property real wantH: runFlick.contentHeight + runActions.height + Theme.s4
            UpdatesRun {
                id: runFlick
                panel: up
                anchors { top: parent.top; left: parent.left; right: parent.right; bottom: runActions.top }
            }
            ScrollFade { flickable: runFlick }
            ScrollHint { flickable: runFlick; anchors { right: parent.right; top: runFlick.top; bottom: runFlick.bottom; rightMargin: 4 } }
            Item {
                id: runActions
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Theme.s4; rightMargin: Theme.s4; bottomMargin: Theme.s4 }
                height: Math.max(showLogBtn.implicitHeight, runBtns.implicitHeight)
                Button {
                    id: showLogBtn
                    anchors.left: parent.left
                    icon: "file-text"
                    text: up.showLog ? "Hide log" : "Show log"
                    onClicked: up.showLog = !up.showLog
                }
                Row {
                    id: runBtns
                    anchors.right: parent.right
                    spacing: 8
                    Button {
                        visible: Updates.running
                        enabled: !Updates.cancelling
                        text: Updates.cancelling ? "Cancelling…" : "Cancel"
                        onClicked: Updates.cancel()
                    }
                    Button { visible: !Updates.running && !!Updates.result && !!Updates.result.log; text: "Open log file"; onClicked: Updates.openLog() }
                    Button {
                        visible: !Updates.running
                        primary: true
                        readonly property bool later: Updates.restartOutcome === "restart" && !Updates.restartReview && runFlick.success
                        text: later ? "Later" : "Done"
                        onClicked: {
                            if (later) Updates.deferRestart(Updates.result.restartId);
                            Updates.result = null;
                            up.go("list");
                        }
                    }
                }
            }
        }
    }
}
