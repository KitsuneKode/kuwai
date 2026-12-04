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

FocusScope {
    id: power
    focus: true
    Accessible.role: Accessible.List
    Accessible.name: "Power"
    Accessible.description: power.actions[power.current] ? power.actions[power.current].label : ""

    readonly property var actions: [
        { id: "lock", label: Tr.t("Lock"), hint: Tr.t("Click or press ↵ to lock"), glyph: "lock", hold: false, cmd: [Paths.bin + "/kuwai", "lock"] },
        { id: "sleep", label: Tr.t("Sleep"), hint: Tr.t("Hold to sleep"), glyph: "moon-stars", hold: true, bye: "suspend", cmd: ["sh", "-c", '"$1" lock --wait && exec "$1" sleep', "sh", Paths.bin + "/kuwai"] },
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

    implicitWidth: Theme.panelM
    // As tall as its tiles and hint (they grow with Text size; it was 236).
    implicitHeight: row.y + row.height + Theme.s5 + hint.implicitHeight + 18
    property real widestLabel: 0

    function run(i) {
        const a = actions[i];
        Island.close();
        // The rest say goodbye first (services/Goodbye runs the command).
        if (a.bye) { Goodbye.run(a.bye, a.cmd); return; }
        if (Quickshell.env("KUWAI_DRYRUN") === "1") { console.warn("power (dry run): " + a.cmd.join(" ")); return; }
        // Let the island fold away first, so a lock screen doesn't catch it half-open.
        launch.command = a.cmd;
        later.restart();
    }
    Process { id: launch }
    Timer { id: later; interval: 220; onTriggered: launch.running = true }

    function press(i) {
        current = i;
        if (!actions[i].hold) { run(i); return; }
        holding = i;
        release.stop();
        fill.from = held;
        fill.duration = Math.round(Theme.holdMs * (1 - held));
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
        if (k === Qt.Key_Left || k === Qt.Key_Backtab) current = (current + actions.length - 1) % actions.length;
        else if (k === Qt.Key_Right || k === Qt.Key_Tab) current = (current + 1) % actions.length;
        else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) press(current);
        else if (k >= Qt.Key_1 && k <= Qt.Key_6) current = k - Qt.Key_1;
        else if (k === Qt.Key_Home) current = 0;
        else if (k === Qt.Key_End) current = actions.length - 1;
        else if ((k === Qt.Key_Down || k === Qt.Key_Up) && row.columns < actions.length) {
            const to = current + (k === Qt.Key_Down ? row.columns : -row.columns);
            if (to >= 0 && to < actions.length) current = to;
        }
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
                power.uptime = Tr.t("up {time}", { time: (d ? Tr.t("{n}d", { n: d }) + " " : "") + (d || h ? Tr.t("{n}h", { n: h }) + " " : "") + Tr.t("{n}m", { n: m }) });
            }
        }
    }

    // ── Who ──────────────────────────────────────────────────────────────
    Item {
        x: 24; y: 20
        width: parent.width - 48; height: 40
        ClippingRectangle {
            id: face
            width: 40; height: 40; radius: 20
            color: Theme.pill
            Image { id: faceImg; anchors.fill: parent; source: "file://" + Quickshell.env("HOME") + "/.face"; sourceSize: Qt.size(80, 80); fillMode: Image.PreserveAspectCrop; asynchronous: true }
            Label { visible: faceImg.status !== Image.Ready; anchors.centerIn: parent; text: power.user.charAt(0); size: Theme.tTitle3; weight: Theme.wSemibold }
        }
        Column {
            anchors { left: face.right; leftMargin: 12; verticalCenter: parent.verticalCenter }
            Label { text: power.user; size: Theme.tHeadline; weight: Theme.wSemibold }
            Row {
                spacing: Theme.s2
                Label { anchors.verticalCenter: parent.verticalCenter; text: power.uptime; size: Theme.tSub; color: Theme.textTertiary }
                PowerGlyph { anchors.verticalCenter: parent.verticalCenter; place: "full"; ink: Theme.textSecondary }
                Label { visible: Battery.present; anchors.verticalCenter: parent.verticalCenter; text: Battery.status; size: Theme.tSub; color: Theme.textTertiary }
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
        readonly property real tileW: Math.max(88, power.widestLabel + 2 * Theme.s3)
        columns: power.actions.length * (tileW + columnSpacing) - columnSpacing <= power.width - 48 ? power.actions.length : Math.ceil(power.actions.length / 2)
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
                    onPositionChanged: power.current = tile.index
                    onPressed: power.press(tile.index)
                    onReleased: power.letGo()
                    onCanceled: power.letGo()
                }
                // A screen reader's press is one deliberate act: it does what a completed hold does.
                FocusRing { focusOf: power; visible: shown && tile.on; cornerRadius: Theme.r4 }
                Accessible.role: Accessible.Button
                Accessible.name: tile.modelData.label
                Accessible.description: tile.modelData.hold ? "Hold to confirm" : ""
                Accessible.selected: tile.on
                Accessible.onPressAction: { power.current = tile.index; power.run(tile.index); }
            }
        }
    }

    Label {
        id: hint
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 18 }
        readonly property var a: power.actions[power.current]
        text: a.hint
        size: Theme.tSub
        color: power.holding >= 0 ? Theme.textPrimary : Theme.textTertiary
    }
}
