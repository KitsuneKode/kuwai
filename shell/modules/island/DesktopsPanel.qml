import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/agentDesktops.mjs" as Desk

FocusScope {
    id: dp
    focus: true
    readonly property var d: AgentDesktops.shown
    property string frame: ""
    property bool held: false
    property string trouble: ""
    property bool lost: false
    property real nowS: Date.now() / 1000
    Timer { interval: 30000; repeat: true; running: !!dp.d && !Saver.sessionAway; onTriggered: dp.nowS = Date.now() / 1000 }
    readonly property bool named: !!d && d.agent !== "you" && d.agent !== "mcp" && d.agent !== ""
    readonly property string who: AgentDesktops.nameOf(d)
    readonly property real chrome: head.height + foot.height + Theme.s5 * 2 + Theme.s3 * 2
    readonly property real ratio: d ? d.h / d.w : 0.625
    implicitWidth: d ? Theme.panelL : Theme.panelS
    implicitHeight: d ? Math.min(Theme.panelMaxH, chrome + (width - Theme.s4 * 2) * ratio) : empty.implicitHeight + Theme.s5 * 2
    Accessible.role: Accessible.Grouping
    Accessible.name: Island.titleOf("desktops")
    Accessible.description: d ? who + "'s desktop. " + hint.text : "No agent has a desktop open"

    function send(doc) { if (viewer.running) viewer.write(JSON.stringify(doc) + "\n"); }
    function act(action) { if (held && action) send({ op: "input", actions: [action] }); }
    function take() { trouble = ""; send({ op: "take" }); picture.forceActiveFocus(); }
    function give() { send({ op: "give" }); held = false; dp.forceActiveFocus(); }
    function heard(line) {
        let m = null;
        try { m = JSON.parse(line); } catch (e) { return; }
        if (m.type === "frame") { frame = "file://" + m.path; lost = false; }
        else if (m.type === "held") held = m.held;
        else if (m.type === "error") trouble = m.message;
    }
    readonly property string watching: d && !Saver.sessionAway ? d.id : ""
    onWatchingChanged: { viewer.running = false; frame = ""; held = false; trouble = ""; lost = false; begin.restart(); }
    Component.onCompleted: begin.restart()
    Timer { id: begin; interval: Theme.handoffMs; onTriggered: if (dp.watching !== "" && !viewer.running) viewer.running = true }
    Process {
        id: viewer
        command: ["setpriv", "--pdeathsig", "TERM", "--", Paths.bin + "/kuwai-desktop", "_watch", dp.watching]
        stdinEnabled: true
        stdout: SplitParser { onRead: line => dp.heard(line) }
        onExited: { dp.held = false; dp.lost = dp.watching !== "" && !begin.running; }
    }
    Keys.onPressed: e => {
        if (!dp.held) return;
        Island.noteKey();
        if (e.key === Qt.Key_Escape) dp.give();
        else dp.act(Desk.keyAction({ key: e.key, text: e.text, ctrl: !!(e.modifiers & Qt.ControlModifier), alt: !!(e.modifiers & Qt.AltModifier),
                                     shift: !!(e.modifiers & Qt.ShiftModifier), meta: !!(e.modifiers & Qt.MetaModifier) }));
        e.accepted = true;
    }

    Ui.EmptyState {
        id: empty
        visible: !dp.d
        y: Theme.s5
        x: Theme.s4
        width: parent.width - Theme.s4 * 2
        icon: "monitor-play"
        title: "No agent has a desktop open"
        body: "Ask an agent to try an app on its own desktop, and watch it here. It keeps running while your screen is locked, and can't see or unlock yours.\n\nFirst time? Run “kuwai mcp install claude” in a terminal (or codex)."
        actionLabel: "Show agents"
        onActionTriggered: Island.open("agents", Island.screen, "pointer")
    }

    Row {
        id: head
        visible: !!dp.d
        x: Theme.s4
        y: Theme.s5
        width: parent.width - Theme.s4 * 2
        spacing: Theme.s3
        AgentMark {
            visible: dp.named
            anchors.verticalCenter: parent.verticalCenter
            agent: dp.named ? dp.d.agent : ""
            name: dp.who
        }
        Ui.MarkTile {
            visible: !dp.named
            anchors.verticalCenter: parent.verticalCenter
            size: Theme.sp(Theme.s5)
            icon: "monitor-play"
            tone: "cyan"
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - Theme.sp(Theme.s5) - parent.spacing - (pick.visible ? pick.width + parent.spacing : 0)
            Label { width: parent.width; elide: Text.ElideRight; text: dp.who === "You" ? "Your extra desktop" : dp.who + "'s desktop"; size: Theme.tTitle3; weight: Theme.wSemibold }
            Label { width: parent.width; elide: Text.ElideRight; text: dp.d ? Desk.detail(dp.d, dp.nowS) : ""; size: Theme.tFootnote; color: Theme.textSecondary }
        }
        Segmented {
            id: pick
            visible: AgentDesktops.count > 1
            anchors.verticalCenter: parent.verticalCenter
            options: AgentDesktops.list.map((x, i) => ({ id: x.id, label: Desk.tabName(AgentDesktops.list, i) }))
            current: dp.d ? dp.d.id : ""
            onPicked: id => AgentDesktops.chosen = id
        }
    }

    Rectangle {
        id: picture
        objectName: "desk-picture"
        visible: !!dp.d
        anchors.horizontalCenter: parent.horizontalCenter
        y: head.y + head.height + Theme.s3
        height: Math.max(0, Math.min(dp.height - dp.chrome, (dp.width - Theme.s4 * 2) * dp.ratio))
        width: height / dp.ratio
        color: Theme.glassBlack
        radius: Theme.r1
        activeFocusOnTab: dp.held
        Accessible.role: Accessible.Graphic
        Accessible.name: dp.who + "'s screen"
        Image {
            anchors.fill: parent
            anchors.margins: Theme.s1
            source: dp.frame
            cache: false
            asynchronous: true
            retainWhileLoading: true
            smooth: true
            mipmap: true
            fillMode: Image.PreserveAspectFit
        }
        Label {
            visible: dp.frame === ""
            anchors.centerIn: parent
            text: dp.lost ? "This desktop can't be shown right now." : "Connecting…"
            size: Theme.tBody
            color: Theme.textSecondary
        }
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: "transparent"
            border.width: dp.held ? 2 : 1
            border.color: dp.held ? Theme.accent : Theme.wash(2)
        }
        FocusRing { cornerRadius: Theme.r1 }
        MouseArea {
            id: hand
            anchors.fill: parent
            anchors.margins: Theme.s1
            enabled: dp.held
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            Accessible.ignored: true
            property real fromX: 0
            property real fromY: 0
            function at(x, y) { return { x: Desk.toScreen(x, width, dp.d.w), y: Desk.toScreen(y, height, dp.d.h) }; }
            onPressed: e => { fromX = e.x; fromY = e.y; picture.forceActiveFocus(); }
            onReleased: e => {
                const a = at(fromX, fromY), b = at(e.x, e.y);
                const button = e.button === Qt.RightButton ? "right" : e.button === Qt.MiddleButton ? "middle" : "left";
                if (Math.abs(e.x - fromX) + Math.abs(e.y - fromY) > Theme.s2) dp.act({ type: "drag", x1: a.x, y1: a.y, x2: b.x, y2: b.y, button: button });
                else dp.act({ type: "click", x: b.x, y: b.y, button: button });
            }
            onWheel: e => { const p = at(e.x, e.y); dp.act({ type: "scroll", x: p.x, y: p.y, dy: -e.angleDelta.y / 8, dx: -e.angleDelta.x / 8 }); }
        }
    }

    Row {
        id: foot
        visible: !!dp.d
        x: Theme.s4
        y: dp.height - Theme.s5 - height
        width: parent.width - Theme.s4 * 2
        spacing: Theme.s3
        Label {
            id: hint
            width: parent.width - buttons.width - parent.spacing
            anchors.verticalCenter: parent.verticalCenter
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
            text: dp.trouble !== "" ? dp.trouble
                : dp.held ? "You have it. " + dp.who + " can't see or use it. Esc gives it back."
                : dp.frame === "" ? ""
                : "You're watching. Take over to sign in or help, without " + dp.who + " seeing."
            size: Theme.tFootnote
            color: Theme.textSecondary
        }
        Row {
            id: buttons
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.s2
            Ui.Button {
                objectName: "desk-take"
                enabled: dp.frame !== ""
                kind: dp.held ? "primary" : "secondary"
                text: dp.held ? "Give back" : "Take over"
                onClicked: dp.held ? dp.give() : dp.take()
            }
            Ui.HoldPill {
                text: "Hold to stop"
                settledText: "Stopped"
                onConfirmed: dp.send({ op: "stop" })
            }
        }
    }
}
