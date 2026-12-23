import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/liveThings.mjs" as LiveLogic

Item {
    id: card
    required property string modelData
    required property int index
    property real pos: 0
    property bool still: Theme.reduceMotion
    property real now: 0
    readonly property var live: Live.known[modelData] || null
    property var t: live
    onLiveChanged: if (live) t = live
    readonly property bool on: Live.row.at === modelData
    readonly property bool ended: on && Live.row.ended
    readonly property real away: LiveLogic.offset(index, pos, Live.count, Live.ring)
    readonly property real near: Math.max(0, 1 - Math.abs(away))
    readonly property alias readable: ask.readable
    readonly property alias answer: ask
    readonly property string time: t ? Live.timeOf(t, now) : ""
    readonly property bool waits: !!t && t.kind === "ask"
    readonly property color tone: toneOf(t ? t.tone : "")
    function toneOf(k) {
        return ({ needs: Theme.orange, bad: Theme.redText, done: Theme.green, timer: Theme.orange, rec: Theme.red, vox: Theme.accent, awake: Theme.yellow })[k] || Theme.textSecondary;
    }
    x: still ? 0 : Math.round(away * width)
    opacity: still ? (on ? 1 : 0) : Math.min(1, near * 1.6)
    Behavior on opacity { enabled: card.still; NumberAnimation { duration: Theme.colorMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    visible: opacity > 0.01
    enabled: on && !ended
    height: col.implicitHeight
    implicitHeight: col.implicitHeight

    Column {
        id: col
        width: parent.width
        spacing: Theme.s3
        opacity: card.ended ? 0.55 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.colorMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        Item {
            width: parent.width
            height: Math.max(Theme.sp(48), words.implicitHeight)
            ClippingRectangle {
                id: plate
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.sp(48); height: width
                radius: Theme.r2
                color: Theme.wash(1)
                Icon {
                    anchors.centerIn: parent
                    visible: !pic.visible && logo.status !== Image.Ready
                    name: card.t ? card.t.icon : ""
                    size: Theme.sp(Theme.glyphL)
                    color: card.tone
                }
                ArtImage {
                    id: pic
                    anchors.fill: parent
                    visible: !!card.t && card.t.kind === "music" && String(card.t.source || "") !== ""
                    source: visible ? card.t.source : ""
                    px: 96
                }
                Image {
                    id: logo
                    anchors.centerIn: parent
                    width: Theme.sp(26); height: width
                    source: card.t && card.t.kind !== "music" ? card.t.source || "" : ""
                    sourceSize: Qt.size(96, 96)
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                }
            }
            Column {
                id: words
                anchors { left: plate.right; leftMargin: Theme.s3; right: main.visible ? main.left : parent.right; rightMargin: main.visible ? Theme.s3 : 0; verticalCenter: parent.verticalCenter }
                spacing: 2
                Label {
                    width: parent.width
                    elide: Text.ElideRight
                    text: card.t ? card.t.title : ""
                    size: Theme.tHeadline; weight: Theme.wSemibold
                }
                Row {
                    width: parent.width
                    spacing: Theme.s2
                    Label {
                        id: clock
                        visible: card.time !== "" && !card.ended && !card.waits
                        text: card.time
                        size: Theme.tHeadline; weight: Theme.wSemibold; tabular: true; rounded: true
                        color: card.tone
                    }
                    Label {
                        anchors.baseline: clock.visible ? clock.baseline : undefined
                        width: parent.width - (clock.visible ? clock.width + parent.spacing : 0)
                        elide: Text.ElideRight
                        wrapMode: card.waits ? Text.Wrap : Text.NoWrap
                        maximumLineCount: card.waits ? 2 : 1
                        text: card.ended ? "Ended" : card.t ? card.t.detail + (card.waits && card.time !== "" ? " · " + card.time : "") : ""
                        size: Theme.tSub
                        color: Theme.textSecondary
                    }
                }
            }
            Ui.Button {
                id: main
                visible: !!card.t && !!card.t.act && !card.ended
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: visible ? card.t.act.word : ""
                icon: visible ? card.t.act.icon : ""
                onClicked: Live.act()
            }
        }
        Ui.AskAnswer {
            id: ask
            readonly property var a: card.t ? card.t.ask : null
            readonly property var said: Live.answerOf(card.t)
            visible: !!a && showing
            held: true
            what: a ? a.what : ""
            tool: a ? a.tool : ""
            kind: a ? a.kind : ""
            askId: a ? a.id : ""
            canAllow: !!a && a.canAllow
            until: a ? a.until : 0
            now: card.now
            answer: said
            onAllow: Live.answer("allow")
            onDeny: Live.answer("deny")
            onOpen: Live.openCurrent("pointer")
        }
    }
    TapHandler {
        gesturePolicy: TapHandler.WithinBounds
        margin: Theme.s4
        enabled: card.on && !card.ended
        onTapped: point => { if (point.position.y <= plate.height + Theme.s2 && (!main.visible || point.position.x < main.x)) Live.openCurrent("pointer"); }
    }
    Accessible.role: Accessible.ListItem
    Accessible.ignored: !on
    Accessible.name: t ? [t.title, time, t.detail].filter(x => x).join(", ") : ""
    Accessible.selected: on
    Accessible.onPressAction: Live.openCurrent("pointer")
}
