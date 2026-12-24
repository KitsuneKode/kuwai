import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.services
import "../../services/liveThings.mjs" as LiveLogic

FocusScope {
    id: lp
    focus: true
    readonly property int pad: Theme.s4
    readonly property bool many: Live.count > 1
    readonly property Item card: cards.count >= 0 ? cardOf(Live.row.at) : null
    readonly property bool holdOpen: Live.keyDown
    readonly property string failed: card ? card.failed : ""
    property real now: Date.now()
    implicitWidth: Theme.textScale > 1.4 ? Theme.panelM : Theme.panelS
    implicitHeight: Math.round(Math.min(Theme.panelMaxH, pad + (card ? card.implicitHeight : 0) + (foot.visible ? Theme.s3 + foot.height : 0) + (foot.visible ? Theme.s3 : pad)))
    Accessible.role: Accessible.List
    Accessible.name: LiveLogic.countLine(Live.count)
    Accessible.description: Live.current ? Live.current.title + (Live.ending ? ", " + Live.ending.word : Live.did ? ", " + Live.did.word : failed ? ", " + failed : "") + (many ? ", " + (Live.index + 1) + " of " + Live.count : "") : ""

    function cardOf(id) {
        for (let i = 0; i < cards.count; i++) { const c = cards.itemAt(i); if (c && c.modelData === id) return c; }
        return null;
    }
    TickListener { every: "second"; running: lp.visible && Live.up; triggeredOnStart: true; onTriggered: lp.now = Date.now() }
    Binding { target: Live; property: "cardW"; value: lp.implicitWidth }

    Spring {
        id: track
        tier: Theme.springModerate
        epsilon: 0.001
        onValueChanged: Live.seen = value
        onSettledChanged: if (settled) Qt.callLater(Live.landed)
        Component.onCompleted: snap(Live.turn)
    }
    Connections {
        target: Live
        function onTurnChanged() { if (!Live.dragging) lp.follow(); }
        function onFingerChanged() { if (Live.dragging) track.snap(Live.finger); }
        function onDraggingChanged() {
            if (Live.dragging) return;
            track.velocity = Theme.reduceMotion ? 0 : Live.flung;
            lp.follow();
        }
        function onShifted(by) {
            if (Live.dragging) return;
            const v = track.velocity, at = track.value + by;
            track.snap(Live.turn);
            if (Theme.reduceMotion) return;
            track.value = at;
            track.velocity = v;
        }
        function onBumped(dir) {
            if (Theme.reduceMotion) return;
            track.velocity = dir * lp.kick;
            track.settled = false;
        }
        function onTouchesChanged() { Island.noteKey(); }
    }
    readonly property real kick: 6
    function follow() {
        track.target = Live.turn;
        if (track.settled) Qt.callLater(Live.landed);
    }

    Keys.forwardTo: [keyed]
    PressKeys {
        id: keyed
        command: e => {
            const k = e.key;
            if (k === Qt.Key_Right || k === Qt.Key_Left) Live.move(k === Qt.Key_Right ? 1 : -1, false);
            else if (k >= Qt.Key_1 && k <= Qt.Key_9 && !(e.modifiers & ~Qt.KeypadModifier)) Live.nth(k - Qt.Key_0);
            else if (k === Qt.Key_Home || k === Qt.Key_End) Live.edge(k === Qt.Key_Home ? -1 : 1);
            else if (k === Qt.Key_Escape) Live.cancel();
            else if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (!e.isAutoRepeat) Live.openCurrent("key"); }
            else if (k === Qt.Key_Space) lp.space(e.isAutoRepeat);
            else return false;
            return true;
        }
        release: e => {
            if (e.key !== Qt.Key_Space || e.isAutoRepeat) return false;
            lp.letUp();
            return true;
        }
    }
    function space(repeat) {
        const does = Live.space(repeat, !!card && card.readable);
        if (does === "act") Live.act();
        else if (does === "hold") { Live.acted = true; Live.pressing = true; card.answer.holdBegin(); }
    }
    function letUp() {
        if (!Live.pressing) return;
        Live.pressing = false;
        for (let i = 0; i < cards.count; i++) { const c = cards.itemAt(i); if (c) c.answer.holdEnd(); }
    }
    onActiveFocusChanged: if (!activeFocus) letUp()

    HoverHandler { onHoveredChanged: Live.over = hovered }
    LiveWheel { anchors.fill: parent; z: 5; upright: false; screenName: Live.screen }
    DragHandler {
        id: pull
        target: null
        yAxis.enabled: false
        enabled: lp.many
        property real last: 0
        onActiveChanged: { last = 0; if (!active) Live.drop(); }
        onTranslationChanged: if (active) { Live.drag(last - translation.x); last = translation.x; }
    }

    Item {
        id: stage
        x: 0; y: lp.pad
        width: parent.width
        height: lp.card ? lp.card.implicitHeight : 0
        clip: !Theme.reduceMotion && lp.many
        Repeater {
            id: cards
            model: ScriptModel { values: Live.keys }
            LiveCard {
                width: stage.width - lp.pad * 2
                transform: Translate { x: lp.pad }
                pos: track.value
                now: lp.now
            }
        }
    }

    Item {
        id: foot
        visible: lp.many || hints.wanted
        x: lp.pad
        width: parent.width - lp.pad * 2
        height: Theme.sp(24)
        anchors { bottom: parent.bottom; bottomMargin: Theme.s3 }
        LiveMarks {
            id: marks
            visible: lp.many
            anchors.verticalCenter: parent.verticalCenter
            pos: track.value
            most: Theme.textScale > 1.4 ? 6 : 7
        }
        Label {
            id: tally
            visible: lp.many
            anchors { left: marks.right; leftMargin: Theme.s2; verticalCenter: parent.verticalCenter }
            text: (Live.index + 1) + " of " + Live.count
            size: Theme.tFootnote; tabular: true
            color: Theme.textTertiary
        }
        Row {
            id: hints
            readonly property var list: {
                const t = Live.current;
                if (!t || Live.row.ended || Live.ending) return [];
                const act = t.ask && t.ask.canAllow ? "Hold to allow" : t.act && !t.act.busy ? t.act.word : "";
                return (act ? [["Space", act]] : []).concat(t.open ? [["↵", t.open]] : []);
            }
            readonly property bool wanted: Live.byKey && Island.via === "key" || Live.byKey && !!Live.staged
            readonly property real room: foot.width - (tally.visible ? tally.x + tally.width + Theme.s3 : 0)
            visible: wanted && implicitWidth <= room
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: Theme.s3
            Repeater {
                model: hints.list
                Row {
                    required property var modelData
                    spacing: Theme.s1
                    KeyCap { anchors.verticalCenter: parent.verticalCenter; text: parent.modelData[0] }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: parent.modelData[1]; size: Theme.tFootnote; color: Theme.textTertiary }
                }
            }
        }
    }
}
