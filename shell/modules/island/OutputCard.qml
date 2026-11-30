import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services

Item {
    id: card
    required property var item
    required property var bar
    implicitWidth: Theme.cardW
    implicitHeight: Math.max(84, body.implicitHeight + Theme.s5)

    readonly property string kind: item ? item.kind || "" : ""
    readonly property bool asks: kind === "output"
    readonly property var choices: item && item.choices ? item.choices : []
    readonly property bool calm: Theme.reduceMotion
    property bool choosing: false
    onChoosingChanged: Moments.cardHeld = choosing || hover.hovered

    property real enter: 1
    property real line1: 1
    property real line2: 1
    property real actsIn: 1
    property real pulse: 1
    property string shownKey: ""
    onItemChanged: {
        if (!item || item.key + item.id === shownKey) return;
        const first = shownKey === "";
        shownKey = item.key + item.id;
        choosing = false;
        if (calm) { entering.stop(); enter = 1; line1 = 1; line2 = 1; actsIn = 1; return; }
        if (!first) { pulsing.restart(); return; }
        entering.stop();
        enter = 0; line1 = 0; line2 = 0; actsIn = 0;
        entering.restart();
    }
    SequentialAnimation {
        id: pulsing
        NumberAnimation { target: card; property: "pulse"; to: 1.02; duration: Theme.pressMs; easing.type: Easing.BezierSpline; easing.bezierCurve: card.ease }
        NumberAnimation { target: card; property: "pulse"; to: 1; duration: Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: card.ease }
    }
    readonly property var ease: Theme.easeOut
    ParallelAnimation {
        id: entering
        SequentialAnimation {
            PauseAnimation { duration: Theme.handoffMs * 2 }
            NumberAnimation { target: card; property: "enter"; to: 1; duration: Theme.cardInMs; easing.type: Easing.BezierSpline; easing.bezierCurve: card.ease }
        }
        SequentialAnimation {
            PauseAnimation { duration: Theme.handoffMs * 4 }
            NumberAnimation { target: card; property: "line1"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: card.ease }
        }
        SequentialAnimation {
            PauseAnimation { duration: Theme.handoffMs * 4 }
            NumberAnimation { target: card; property: "line2"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: card.ease }
        }
        SequentialAnimation {
            PauseAnimation { duration: Theme.handoffMs * 4 }
            NumberAnimation { target: card; property: "actsIn"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: card.ease }
        }
    }

    function answer(which) {
        const a = item && item.act ? item.act[which] : null;
        if (!a) return;
        Island.cardKeys = false;
        const f = a[1];
        Moments.dropCard();
        if (f) f();
    }
    function pick(name) {
        Island.cardKeys = false;
        const f = item ? item.pick : null;
        Moments.dropCard();
        if (f) f(name);
    }
    function tapped() {
        if (asks) return;
        if (choices.length) { choosing = !choosing; return; }
        Moments.dropCard();
        Notifs.toggleCenter("sound", "pointer", card.bar && card.bar.screenName ? card.bar.screenName : "");
    }
    function focusFirst() {
        if (!Island.cardKeys || !visible) return;
        if (asks) playBtn.forceActiveFocus(Qt.TabFocusReason);
        else { choosing = choices.length > 0; Qt.callLater(() => { const b = choiceRow.children[0]; if (b && b.forceActiveFocus) b.forceActiveFocus(Qt.TabFocusReason); }); }
    }
    Connections { target: Island; function onCardKeysChanged() { if (Island.cardKeys) Qt.callLater(card.focusFirst); } }
    Component.onCompleted: if (Island.cardKeys) Qt.callLater(card.focusFirst)
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Escape) { if (card.choosing) card.choosing = false; else Island.cardKeys = false; e.accepted = true; }
    }

    HoverHandler { id: hover; onHoveredChanged: Moments.cardHeld = hovered || card.choosing }
    TapHandler { enabled: !card.asks; onTapped: card.tapped() }
    Accessible.role: card.asks ? Accessible.Dialog : Accessible.Button
    Accessible.name: card.item ? [card.item.title, card.item.sub].filter(x => x).join(", ") : ""
    Accessible.onPressAction: card.tapped()

    Item {
        id: mark
        x: Theme.s4; y: Math.max(Theme.s4, (Math.min(card.height, 84) - height) / 2)
        width: 52; height: 52
        opacity: card.enter
        scale: (0.9 + 0.1 * card.enter) * card.pulse
        Image {
            id: photo
            anchors.fill: parent
            source: card.item ? card.item.image || "" : ""
            sourceSize: Qt.size(104, 104)
            fillMode: Image.PreserveAspectFit
            asynchronous: true; mipmap: true
            visible: status === Image.Ready
        }
        Rectangle {
            anchors.fill: parent
            visible: photo.status !== Image.Ready
            radius: width / 2
            color: card.asks ? Theme.platter : Qt.alpha(Theme.green, 0.18)
            Text {
                textFormat: Text.PlainText
                anchors.centerIn: parent
                text: card.item ? card.item.glyph || "\u{f04c3}" : ""
                font.family: Theme.fontGlyph; font.pixelSize: Theme.glyphXL
                color: card.asks ? Theme.textPrimary : Theme.green
            }
        }
        Rectangle {
            readonly property string linkGlyph: !card.item ? "" : card.item.link === "bluetooth" ? "\u{f00af}" : card.item.link === "usb" ? "\u{f0553}" : ""
            visible: linkGlyph !== ""
            x: parent.width - width + 3; y: -3
            width: 22; height: 22; radius: width / 2
            color: Theme.chip
            border.width: 2; border.color: "black"
            Text {
                textFormat: Text.PlainText
                anchors.centerIn: parent
                text: parent.linkGlyph
                font.family: Theme.fontGlyph; font.pixelSize: Theme.tFootnote
                color: card.item && card.item.link === "bluetooth" ? Theme.blue : Theme.textPrimary
            }
        }
    }

    Column {
        id: body
        anchors { left: mark.right; leftMargin: 14; right: parent.right; rightMargin: Theme.s4 }
        y: Math.max(Theme.s3, (Math.min(card.height, 84) - words.implicitHeight) / 2)
        spacing: Theme.s3
        Column {
            id: words
            width: parent.width
            spacing: 3
            Label {
                width: parent.width; elide: Text.ElideRight
                wrapMode: Text.Wrap; maximumLineCount: 2
                text: card.item ? card.item.title || "" : ""
                size: Theme.tHeadline; weight: Theme.wSemibold
                color: card.asks ? Theme.textPrimary : Theme.green
                opacity: card.line1
                transform: Translate { y: 4 * (1 - card.line1) }
            }
            Label {
                visible: text !== ""
                width: parent.width; elide: Text.ElideRight
                wrapMode: Text.Wrap; maximumLineCount: 2
                text: card.item ? [card.item.sub, card.item.battery >= 0 ? Math.round(card.item.battery * 100) + "\u00a0%" : ""].filter(x => x).join(" · ") : ""
                size: Theme.tSub; weight: Theme.wMedium
                color: Theme.textSecondary
                opacity: card.line2
                transform: Translate { y: 4 * (1 - card.line2) }
            }
            Label {
                visible: !card.asks && card.choices.length > 0 && !card.choosing
                width: parent.width; elide: Text.ElideRight
                text: "Tap for the others"
                size: Theme.tFootnote
                color: Theme.textTertiary
                opacity: card.line2
            }
        }
        Flow {
            id: choiceRow
            width: parent.width
            visible: card.choosing
            spacing: Theme.s2
            Repeater {
                model: ScriptModel { values: card.choosing ? card.choices : []; objectProp: "name" }
                Button {
                    required property var modelData
                    kind: "secondary"
                    size: Theme.tSub
                    height: Theme.sp(32)
                    width: Math.min(implicitWidth, choiceRow.width)
                    elideText: true
                    text: modelData.title
                    onClicked: card.pick(modelData.name)
                }
            }
        }
        Row {
            id: acts
            visible: card.asks
            x: parent.width - width
            spacing: Theme.s2
            opacity: card.actsIn
            transform: Translate { y: 4 * (1 - card.actsIn) }
            Button {
                id: laterBtn
                kind: "secondary"
                size: Theme.tCallout
                height: Theme.sp(34)
                text: card.item && card.item.act && card.item.act.secondary ? card.item.act.secondary[0] : "Not now"
                onClicked: card.answer("secondary")
            }
            Button {
                id: playBtn
                kind: "primary"
                size: Theme.tCallout
                height: Theme.sp(34)
                text: card.item && card.item.act && card.item.act.primary ? card.item.act.primary[0] : "Play"
                onClicked: card.answer("primary")
            }
        }
    }

}
