// The power menu, grown out of the island (Super+Backspace). Who you are and
// how long the machine has been up on top, then large tiles. Lock acts at
// once; Sleep, Log Out, Restart, Firmware (restart into the UEFI setup) and
// Shut Down are held: a wash of colour fills the tile while you hold (0.9 s,
// linear: the deliberate part) and drains quickly if you let go (200 ms);
// then every screen says goodbye (services/Goodbye) before it happens.
//
//   (◉) Kitsunekode                         up 1d 11h · 87% ⚡
//   ┌──────┐ ┌──────┐ ┌──────┐ ┌──────┐ ┌──────┐ ┌──────┐
//   │  🔒  │ │  ☾   │ │  ⇥   │ │  ↻   │ │  ⌁   │ │  ⏻   │
//   │ Lock │ │Sleep │ │LogOut│ │Restrt│ │Firmw.│ │ShutDn│
//   └──────┘ └──────┘ └──────┘ └──────┘ └──────┘ └──────┘
//                         Hold ↵ to restart
//
// Keys: ←→ (or 1–6) choose, ↵ / Space (held for the held ones), Esc.
// KUWAI_DRYRUN=1 logs the command instead of running it (the off-screen test).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services
import "../../services/keynav.mjs" as Nav

FocusScope {
    id: power
    focus: true
    activeFocusOnTab: true
    readonly property var keyMap: ({ more: [{ k: ["←", "→", "↑", "↓"], t: "Choose" }, { k: ["1", "–", "6"], t: "Choose by number" }, { k: ["↵"], t: "Hold it to confirm" }] })
    Accessible.role: Accessible.List
    Accessible.name: "Power"
    Spoken {
        id: said
        live: power.activeFocus
        text: {
            const a = power.actions[power.current];
            return a ? [a.label + ", " + (power.current + 1) + " of " + power.actions.length, a.hold ? Tr.t("Hold Enter to confirm") : "", updateNote.visible ? updateNote.label : ""].filter(Boolean).join(". ") : "";
        }
    }

    readonly property var actions: [
        { id: "lock", label: Tr.t("Lock"), hint: Tr.t("Click or press ↵ to lock"), glyph: "lock", hold: false, cmd: [Paths.bin + "/kuwai", "lock"] },
        { id: "sleep", label: Tr.t("Sleep"), hint: Tr.t("Hold to sleep"), glyph: "moon-stars", hold: true, bye: "suspend", cmd: [Paths.bin + "/kuwai", "sleep"] },
        { id: "logout", label: Tr.t("Log Out"), hint: Tr.t("Hold to log out"), glyph: "sign-out", hold: true, bye: "logout", cmd: ["hyprctl", "dispatch", "hl.dsp.exit()"] },
        { id: "reboot", label: Tr.t("Restart"), hint: Tr.t("Hold to restart"), glyph: "arrow-counter-clockwise", hold: true, bye: "reboot", cmd: ["systemctl", "reboot"] },
        { id: "firmware", label: Tr.t("Firmware"), hint: Tr.t("Hold to restart into the firmware setup"), glyph: "cpu", hold: true, bye: "reboot", cmd: ["systemctl", "reboot", "--firmware-setup"] },
        { id: "off", label: Tr.t("Shut Down"), hint: Tr.t("Hold to shut down"), glyph: "power", hold: true, danger: true, bye: "poweroff", cmd: ["systemctl", "poweroff"] }
    ]
    property int current: 0
    property int holding: -1
    property real held: 0                 // 0–1 of the current hold
    property string uptime: ""
    readonly property string user: { const u = Quickshell.env("USER") || ""; return u.charAt(0).toUpperCase() + u.slice(1); }

    readonly property string updateLine: Updates.running ? "Update in progress"
        : Updates.restartReview ? "Check Updates before restarting"
        : Updates.restartPending ? "Updates installed · Restart when ready"
        : Updates.total > 0 && !Updates.checkError && !Updates.data?.repoError ? "Review updates before restarting" : ""
    readonly property real noticeHeight: updateNote.visible ? updateNote.height + Theme.s1 : 0
    implicitWidth: Theme.panelM
    // As tall as its tiles and hint (they grow with Text size; it was 236).
    implicitHeight: Math.min(Theme.panelMaxH, row.y + row.height + (bootList.visible ? Theme.s4 + bootList.height : 0) + (limitRow.visible ? Theme.s4 + limitRow.height : 0) + Theme.s5 + hint.implicitHeight + noticeHeight + 18)
    readonly property real bootMaxH: Math.max(Theme.rowMin, Theme.panelMaxH - (row.y + row.height + Theme.s4) - (limitRow.visible ? Theme.s4 + limitRow.height : 0) - Theme.s5 - hint.implicitHeight - noticeHeight - Theme.s5)
    property real widestLabel: 0
    readonly property bool limitShown: Battery.present && Battery.limit.supported
    readonly property int bootAt: actions.length
    readonly property int bootCount: Boot.targets.length
    readonly property int limitAt: actions.length + bootCount
    readonly property int lastIndex: limitShown ? limitAt : limitAt - 1
    function isBoot(i) { return i >= bootAt && i < limitAt; }
    function holds(i) { return isBoot(i) || (i < actions.length && actions[i].hold); }
    property int lastTile: 0
    onCurrentChanged: {
        if (current !== 1) sleepHint = "";
        if (holding >= 0 && holding !== current) letGo();
        if (current < actions.length) lastTile = current;
        else if (isBoot(current)) bootList.keepVisible(current - bootAt);
    }
    onLimitShownChanged: if (!limitShown && current === limitAt) current = lastTile
    onBootCountChanged: if (current >= actions.length) current = lastTile
    function reopened() {
        letGo();
        current = Math.max(0, actions.findIndex(a => a.id === Island.powerChoice));
        if (Island.powerChoice) Island.powerChoice = "";
        forceActiveFocus();
    }
    Component.onCompleted: { reopened(); Battery.readLimit(); Boot.refresh(); }
    onVisibleChanged: if (visible) forceActiveFocus()

    function reviewUpdates(source) {
        letGo();
        Island.open("updates", Island.screen, source, "island");
    }
    function changesSession(i) {
        return isBoot(i) || ["reboot", "off", "firmware", "logout"].includes(actions[i]?.id);
    }
    property string sleepHint: ""
    property string agentTicket: ""
    function checkSleep() {
        if (Updates.running) { reviewUpdates("key"); return; }
        if (sleepCheck.running) return;
        agentTicket = "";
        sleepHint = "Checking sleep…";
        sleepCheck.running = true;
    }
    Process {
        id: sleepCheck
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-sleep", "check"]
        stdout: StdioCollector { id: sleepReply }
        onExited: code => {
            if (!power.visible || power.current !== 1 || Island.panel !== "power") return;
            let state = {};
            try { if (code === 0) state = JSON.parse(sleepReply.text); } catch (e) {}
            power.sleepHint = state.message || "";
            if (Updates.running) { power.reviewUpdates("key"); return; }
            if (state.state === "ready") { power.startSleep(""); return; }
            if (state.state === "agents" && state.ticket) {
                power.agentTicket = state.ticket;
                power.confirmAction(1);
            } else {
                if (!power.sleepHint) power.sleepHint = "Couldn’t check sleep blockers.";
                Announce.say(power.sleepHint, { key: "sleep" });
            }
        }
    }
    function startSleep(ticket) {
        if (Updates.running) { reviewUpdates("key"); return; }
        if (!visible || Island.panel !== "power" || current !== 1) return;
        const cmd = actions[1].cmd.concat(ticket ? ["--pause-agents", ticket] : []);
        Island.close();
        Goodbye.run("suspend", cmd);
    }
    function confirmAction(i) {
        if (confirm.visible || i < 0 || i >= limitAt) return;
        letGo();
        current = i;
        if (!holds(i)) { run(i); return; }
        if (Updates.running && changesSession(i)) { reviewUpdates("key"); return; }
        confirm.choice = i;
        confirm.destination = isBoot(i) ? Boot.targets[i - bootAt].id : "";
        confirm.actionName = isBoot(i) ? Tr.t("Restart into {name}", { name: Boot.targets[i - bootAt].title }) : actions[i].label;
        confirm.open();
    }
    ConfirmationDialog {
        id: confirm
        parent: power
        returnFocus: power
        property int choice: -1
        property string destination: ""
        property string actionName: ""
        readonly property bool pausing: choice === 1 && power.agentTicket !== ""
        title: pausing ? "Sleep while agents are working?" : actionName + "?"
        confirmLabel: pausing ? "Sleep anyway" : choice >= power.bootAt ? Tr.t("Restart") : actionName
        onRejected: { power.agentTicket = ""; power.sleepHint = ""; }
        destructive: choice !== 1
        message: pausing ? power.sleepHint : Updates.restartReview && power.changesSession(choice) ? "An update step failed. Check Updates before restarting."
            : power.changesSession(choice) ? Settings.closeAppsFirst ? "Open apps are asked to close first, so you can still save." : "Save your work first. Open apps will close." : ""
        onConfirmed: {
            if (choice < 0 || choice >= power.limitAt) return;
            if (power.isBoot(choice) && Boot.targets[choice - power.bootAt]?.id !== destination) return;
            if (pausing) power.startSleep(power.agentTicket);
            else power.run(choice, true);
        }
    }
    function run(i, confirmed) {
        if (changesSession(i)) {
            if (Updates.running) { reviewUpdates("key"); return; }
            if (Updates.restartReview && !confirmed && actions[i]?.id !== "logout") { confirmAction(i); return; }
        }
        if (isBoot(i)) { Island.close(); Boot.restartInto(Boot.targets[i - bootAt]); return; }
        const a = actions[i];
        if (a.id === "sleep") { checkSleep(); return; }
        if (a.bye) { Island.close(); Leaving.start(a.bye, a.cmd); return; }
        if (Quickshell.env("KUWAI_DRYRUN") === "1") { Island.close(); console.warn("power (dry run): " + a.cmd.join(" ")); return; }
        Island.lock();
    }

    function press(i) {
        if (holding >= 0 || confirm.visible) return;
        current = i;
        if (i === limitAt) { Battery.setLimit(!Battery.limit.enabled); return; }
        if (!holds(i)) { run(i); return; }
        holding = i;
        release.stop();
        fill.from = 0;
        fill.duration = Theme.holdMs;
        fill.restart();
    }
    function letGo() {
        if (holding < 0) return;
        fill.stop();
        holding = -1;
        if (held < 1) release.restart();
    }
    NumberAnimation {
        id: fill
        target: power; property: "held"; to: 1
        onFinished: if (power.holding >= 0 && power.held >= 1) { const i = power.holding; power.holding = -1; power.run(i); }
    }
    NumberAnimation { id: release; target: power; property: "held"; to: 0; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }

    Keys.onPressed: event => {
        Island.noteKey();
        const k = event.key;
        if (event.isAutoRepeat) { event.accepted = true; return; }
        if (power.Window.activeFocusItem !== power || Nav.chorded(event.modifiers)) return;
        const inRows = current >= actions.length, across = row.columns, col = current % across;
        if (Nav.activates(k)) press(current);
        else if (k >= Qt.Key_1 && k <= Qt.Key_6) current = k - Qt.Key_1;
        else if (k === Qt.Key_Home) current = 0;
        else if (k === Qt.Key_End) current = lastIndex;
        else if (k === Qt.Key_Left && !inRows && col > 0) current--;
        else if (k === Qt.Key_Right && !inRows && col < across - 1 && current < actions.length - 1) current++;
        else if (k === Qt.Key_Up && current > 0 && (inRows || current >= across)) current = !inRows ? current - across : current > actions.length ? current - 1 : lastTile;
        else if (k === Qt.Key_Down && inRows && current < lastIndex) current++;
        else if (k === Qt.Key_Down && !inRows && current + across < actions.length) current += across;
        else if (k === Qt.Key_Down && !inRows && lastIndex >= actions.length) current = actions.length;
        else return;
        event.accepted = true;
    }
    Keys.onReleased: event => {
        if (event.isAutoRepeat) return;
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) letGo();
    }

    Process {
        running: true
        command: ["cat", "/proc/uptime"]
        stdout: StdioCollector {
            onStreamFinished: {
                const s = Math.floor(parseFloat(text));
                if (!Number.isFinite(s)) return;
                const d = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60);
                power.uptime = Tr.t("up {time}", { time: (d ? Tr.t("{n}d", { n: d }) + " " : "") + (d || h ? Tr.t("{n}h", { n: h }) : "") + (d ? "" : (h ? " " : "") + Tr.t("{n}m", { n: m })) });
            }
        }
    }

    // ── Who ──────────────────────────────────────────────────────────────
    Item {
        x: Theme.s4; y: Theme.s4
        width: parent.width - Theme.s4 * 2; height: 40
        ClippingRectangle {
            id: face
            width: 40; height: 40; radius: height / 2
            color: Theme.pill
            Image { id: faceImg; anchors.fill: parent; source: "file://" + Quickshell.env("HOME") + "/.face"; sourceSize: Qt.size(80, 80); fillMode: Image.PreserveAspectCrop; asynchronous: true }
            Label { visible: faceImg.status !== Image.Ready; anchors.centerIn: parent; text: power.user.charAt(0); size: Theme.tTitle3; weight: Theme.wSemibold }
        }
        Column {
            anchors { left: face.right; leftMargin: 12; right: parent.right; verticalCenter: parent.verticalCenter }
            Label { visible: text !== ""; width: parent.width; elide: Text.ElideRight; text: power.user; size: Theme.tHeadline; weight: Theme.wSemibold }
            Row {
                id: facts
                spacing: Theme.s2
                Label {
                    readonly property real others: battery.width + (charge.visible ? charge.width + facts.spacing : 0) + facts.spacing
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, Math.min(implicitWidth, facts.parent.width - others)); elide: Text.ElideRight
                    text: power.uptime; size: Theme.tSub; color: Theme.textTertiary
                }
                PowerGlyph { id: battery; anchors.verticalCenter: parent.verticalCenter; place: "full"; ink: Theme.textSecondary }
                Label { id: charge; visible: Battery.present; anchors.verticalCenter: parent.verticalCenter; text: Battery.status; size: Theme.tSub; color: Theme.textTertiary }
            }
        }
    }

    // ── Tiles ────────────────────────────────────────────────────────────
    // Six across; three across where six don't fit (a large Text size).
    Grid {
        id: row
        anchors.horizontalCenter: parent.horizontalCenter
        y: 80
        columnSpacing: 10; rowSpacing: 10
        readonly property real minW: Math.max(88, power.widestLabel + 2 * Theme.s3)
        readonly property real tileW: Math.max(minW, Math.floor((power.width - Theme.s4 * 2 - (columns - 1) * columnSpacing) / columns))
        columns: power.actions.length * (minW + columnSpacing) - columnSpacing <= power.width - Theme.s4 * 2 ? power.actions.length : Math.ceil(power.actions.length / 2)
        Repeater {
            model: power.actions
            Item {
                id: tile
                required property var modelData
                required property int index
                readonly property bool on: power.current === index
                readonly property color wash: modelData.danger || modelData.id === "reboot" || modelData.id === "firmware" ? Theme.red : Theme.accent
                width: row.tileW; height: Math.max(96, tileCol.implicitHeight + 2 * Theme.s3)
                scale: area.pressed && !modelData.hold ? Theme.pressScaleSmall : 1
                Behavior on scale { NumberAnimation { duration: (area.pressed && !modelData.hold) ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

                ClippingRectangle {
                    anchors.fill: parent
                    radius: Theme.r4
                    color: tile.on ? Theme.wash(3) : area.containsMouse ? Theme.tileHover : Theme.tileRest
                    border.width: tile.on ? 1 : 0
                    border.color: Theme.edge(3)
                    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                    // The hold: a wash of colour from the left.
                    Rectangle {
                        visible: tile.modelData.hold && power.current === tile.index && power.held > 0
                        width: parent.width * power.held
                        height: parent.height
                        color: Qt.alpha(tile.wash, 0.55)
                    }
                }
                Column {
                    id: tileCol
                    anchors.centerIn: parent
                    spacing: 8
                    Icon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        color: tile.modelData.danger && tile.on ? Theme.red : Theme.textPrimary
                        nerd: tile.modelData.glyph
                        size: Theme.glyphXL
                    }
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: tile.modelData.label
                        onImplicitWidthChanged: power.widestLabel = Math.max(power.widestLabel, implicitWidth)
                        Component.onCompleted: power.widestLabel = Math.max(power.widestLabel, implicitWidth)
                        size: Theme.tSub
                        weight: tile.on ? Theme.wMedium : Theme.wRegular
                        color: tile.on ? Theme.textPrimary : Theme.textSecondary
                    }
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: power.press(tile.index)
                    onExited: if (pressed) power.letGo()
                    onReleased: power.letGo()
                    onCanceled: power.letGo()
                }
                FocusRing { focusOf: power; visible: shown && tile.on; cornerRadius: Theme.r4 }
                Accessible.role: Accessible.Button
                Accessible.name: tile.modelData.label
                Accessible.description: tile.modelData.hold ? "Hold to confirm" : ""
                Accessible.selected: tile.on
                Accessible.onPressAction: power.confirmAction(tile.index)
            }
        }
    }

    Flickable {
        id: bootList
        visible: power.bootCount > 0
        x: Theme.s4
        y: row.y + row.height + Theme.s4
        width: power.width - Theme.s4 * 2
        height: Math.min(bootRows.implicitHeight, power.bootMaxH)
        contentWidth: width
        contentHeight: bootRows.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        function keepVisible(idx) {
            const item = bootRep.itemAt(idx);
            if (!item || contentHeight <= height) return;
            if (item.y < contentY) contentY = item.y;
            else if (item.y + item.height > contentY + height) contentY = item.y + item.height - height;
        }
        Column {
            id: bootRows
            width: bootList.width
            spacing: Theme.s2
            Repeater {
                id: bootRep
                model: Boot.targets
                Item {
                    id: bootRow
                    required property var modelData
                    required property int index
                    readonly property int at: power.bootAt + index
                    readonly property bool on: power.current === at
                    readonly property string label: Tr.t("Restart into {name}", { name: modelData.title })
                    width: bootRows.width
                    height: Math.max(Theme.rowMin, bootLabel.implicitHeight + Theme.s2 * 2)
                ClippingRectangle {
                    anchors.fill: parent
                    radius: Theme.r3
                    color: bootRow.on ? Theme.wash(3) : bootArea.containsMouse ? Theme.tileHover : Theme.tileRest
                    border.width: bootRow.on ? 1 : 0
                    border.color: Theme.edge(3)
                    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                    Rectangle {
                        visible: bootRow.on && power.held > 0
                        width: parent.width * power.held
                        height: parent.height
                        color: Qt.alpha(Theme.red, 0.55)
                    }
                }
                Icon {
                    id: bootIcon
                    x: Theme.s4
                    anchors.verticalCenter: parent.verticalCenter
                    name: "arrow-counter-clockwise"
                    size: Theme.sp(Theme.glyphM)
                    color: Theme.textSecondary
                }
                Label {
                    id: bootLabel
                    anchors { left: bootIcon.right; leftMargin: Theme.s3; right: parent.right; rightMargin: Theme.s4; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    text: bootRow.label
                    size: Theme.tBody
                    weight: bootRow.on ? Theme.wMedium : Theme.wRegular
                    color: bootRow.on ? Theme.textPrimary : Theme.textSecondary
                }
                MouseArea {
                    id: bootArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: power.press(bootRow.at)
                    onExited: if (pressed) power.letGo()
                    onReleased: power.letGo()
                    onCanceled: power.letGo()
                }
                FocusRing { focusOf: power; visible: shown && bootRow.on; cornerRadius: Theme.r3 }
                Accessible.role: Accessible.Button
                Accessible.name: bootRow.label
                Accessible.description: Tr.t("Hold to confirm")
                Accessible.selected: bootRow.on
                Accessible.onPressAction: power.confirmAction(bootRow.at)
                }
            }
        }
    }

    Item {
        id: limitRow
        visible: power.limitShown
        readonly property bool on: power.current === power.limitAt
        x: Theme.s4
        y: (bootList.visible ? bootList.y + bootList.height : row.y + row.height) + Theme.s4
        width: power.width - Theme.s4 * 2
        height: Math.max(Theme.sp(52), limitText.implicitHeight + Theme.s3 * 2)
        Rectangle {
            anchors.fill: parent
            radius: Theme.r3
            color: limitRow.on ? Theme.wash(3) : limitArea.containsMouse ? Theme.tileHover : Theme.tileRest
            border.width: limitRow.on ? 1 : 0
            border.color: Theme.edge(3)
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        }
        Icon {
            id: limitIcon
            x: Theme.s4
            anchors.verticalCenter: parent.verticalCenter
            name: "battery-charging"
            size: Theme.sp(Theme.glyphM)
            color: Theme.textSecondary
        }
        Column {
            id: limitText
            anchors { left: limitIcon.right; leftMargin: Theme.s3; right: limitSwitch.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
            spacing: 1
            Label { width: parent.width; wrapMode: Text.Wrap; text: Tr.t(Battery.limitTitle); size: Theme.tBody; weight: Theme.wMedium }
            Label { width: parent.width; wrapMode: Text.Wrap; text: Tr.t(Battery.limitDetail); size: Theme.tFootnote; color: Theme.textTertiary }
        }
        Toggle {
            id: limitSwitch
            anchors { right: parent.right; rightMargin: Theme.s4; verticalCenter: parent.verticalCenter }
            on: Battery.limit.enabled
            enabled: !Battery.limitBusy
            label: Tr.t(Battery.limitTitle)
            onToggled: { power.current = power.limitAt; Battery.setLimit(!Battery.limit.enabled); }
        }
        MouseArea {
            id: limitArea
            z: -1
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: power.press(power.limitAt)
        }
        FocusRing { focusOf: power; visible: shown && limitRow.on; cornerRadius: Theme.r3 }
        Accessible.role: Accessible.CheckBox
        Accessible.selected: limitRow.on
        Accessible.name: Tr.t(Battery.limitTitle)
        Accessible.description: Tr.t(Battery.limitDetail)
        Accessible.checkable: true
        Accessible.checked: Battery.limit.enabled
        Accessible.onToggleAction: power.press(power.limitAt)
        Accessible.onPressAction: power.press(power.limitAt)
    }

    Pressable {
        id: updateNote
        visible: power.updateLine !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: hint.top
        anchors.bottomMargin: Theme.s1
        width: parent.width - Theme.s4 * 2
        height: Math.max(Theme.controlMin, Theme.sp(28), noteText.implicitHeight + Theme.s2)
        label: power.updateLine + ". Open Updates"
        onActivated: power.reviewUpdates(updateNote.activeFocus ? "key" : "pointer")
        Row {
            id: noteText
            anchors.centerIn: parent
            spacing: Theme.s2
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: power.updateLine
                color: Updates.restartReview ? Theme.orange : updateNote.hovered ? Theme.textPrimary : Theme.textSecondary
                size: Theme.tSub
            }
        }
    }
    Label {
        id: hint
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 18 }
        readonly property var a: power.current === power.limitAt ? { hint: Tr.t("Press ↵ to switch") }
                               : power.isBoot(power.current) ? { hint: Tr.t("Hold to restart into {name}", { name: (Boot.targets[power.current - power.bootAt] || {}).title || "" }) }
                               : power.actions[power.current]
        width: parent.width - Theme.s4 * 2
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        opacity: confirm.visible ? 0 : 1
        text: a.id === "sleep" && power.sleepHint ? power.sleepHint : a.hint
        size: Theme.tSub
        color: power.holding >= 0 ? Theme.textPrimary : Theme.textTertiary
    }
}
