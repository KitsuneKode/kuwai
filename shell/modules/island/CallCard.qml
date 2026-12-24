import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/calls.mjs" as Calls
import "../../services/notchKeys.mjs" as NK
import "../../services/tileMarks.mjs" as Marks

Item {
    id: card
    required property var item
    readonly property var call: item && item.call ? item.call : null
    readonly property var offers: Calls.offers(item ? item.actions : [])
    readonly property bool open: !!call && !offers.answer && Notifs.jumpable(item)
    readonly property string who: call ? Calls.callerName(call, Notifs.bodyHidden(item, false)) : ""
    readonly property real wantH: height
    readonly property bool stacked: row.width > (width - Theme.s4 * 2) * 0.45
    readonly property real topH: Math.max(mark.height, words.implicitHeight)
    readonly property real restGrow: Math.max(0, topH + Theme.s3 * 2 + (stacked ? row.height + Theme.s3 : 0) - Theme.sp(76))
    readonly property real lead: stacked ? Theme.s3 : (height - topH) / 2
    width: Theme.cardW
    height: parent ? parent.height : Theme.sp(76)
    Accessible.role: Accessible.AlertMessage
    Accessible.name: who + ". " + line.text

    function geom() { return { h: height, want: wantH, swipeY: 0, markY: mark.y, copyY: words.y, copyH: words.height, expanded: false }; }
    function press(action) {
        const i = card.item;
        Island.cardKeys = false;
        Notifs.hangUp(i);
        Notifs.invokeAction(i, action.id);
    }
    function openApp() {
        const i = card.item;
        Island.cardKeys = false;
        Notifs.hangUp(i);
        Notifs.openOrRead(i, "key");
    }
    function hide() { Island.cardKeys = false; Notifs.dismissPeekItem(card.item); }
    function buttons() { return Array.from(row.children).filter(b => b.visible && b.activeFocusOnTab); }
    function focusFirst() {
        const b = Island.cardKeys && visible ? buttons() : [];
        if (b.length) b[b.length - 1].forceActiveFocus(Qt.TabFocusReason);
    }
    Component.onCompleted: if (Island.cardKeys) Qt.callLater(focusFirst)
    Connections { target: Island; function onCardKeysChanged() { if (Island.cardKeys) Qt.callLater(card.focusFirst); } }
    HoverHandler { onHoveredChanged: Notifs.peekHeld = hovered }
    Keys.forwardTo: Island.cardKeys ? [presses] : []
    PressKeys { id: presses; command: e => card.took(e) }
    function took(e) {
        const c = NK.cardKey(e.key, e.modifiers, { surface: "peek", actions: 0, canReply: false, expanded: true });
        const b = buttons();
        if (c.cmd === "release") Island.cardKeys = false;
        else if (c.cmd === "dismiss") hide();
        else if (c.cmd === "button" && b.length) b[NK.walk(b.indexOf(card.Window.activeFocusItem), b.length, c.delta)].forceActiveFocus(Qt.TabFocusReason);
        else return false;
        return true;
    }

    Item {
        id: mark
        x: Theme.s4
        y: Math.round(card.lead + (card.topH - height) / 2)
        width: Theme.sp(44); height: width
        ClippingRectangle {
            anchors.fill: parent
            radius: width / 2
            color: "transparent"
            visible: face.status === Image.Ready
            Image { id: face; anchors.fill: parent; source: card.item ? NotifAdapters.resolveIcon(card.item) : ""; sourceSize: Qt.size(width * 2, height * 2); fillMode: Image.PreserveAspectCrop; asynchronous: true; mipmap: true }
        }
        MarkTile {
            readonly property var sender: Marks.senderMark(card.item && card.item.app)
            anchors.fill: parent
            visible: face.status !== Image.Ready
            size: Math.round(width)
            icon: sender.icon; letter: sender.letter; tone: sender.tone
        }
    }
    Column {
        id: words
        x: mark.x + mark.width + Theme.s3
        y: Math.round(card.lead + (card.topH - height) / 2)
        width: (card.stacked ? card.width - Theme.s4 : row.x - Theme.s3) - x
        spacing: Theme.s1 / 2
        Label {
            width: parent.width
            text: card.who
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            size: Theme.tCallout
            weight: Theme.wSemibold
        }
        Label {
            id: line
            width: parent.width
            text: card.call ? Calls.callLine(card.call) : ""
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            size: Theme.tSub
            color: Theme.textSecondary
        }
    }
    Row {
        id: row
        x: card.width - Theme.s4 - width
        y: Math.round(card.stacked ? card.height - Theme.s3 - height : (card.height - height) / 2)
        spacing: Theme.s2
        CallButton {
            glyph: "x"
            label: "Hide the call"
            small: true
            onPressed: card.hide()
        }
        Repeater {
            model: card.offers.more
            CallButton {
                required property var modelData
                glyph: /mute/i.test(modelData.text) ? "bell-slash" : ""
                label: modelData.text
                onPressed: card.press(modelData)
            }
        }
        CallButton {
            visible: !!card.offers.decline
            glyph: "phone-x"
            label: card.offers.decline ? card.offers.decline.text : ""
            fill: Theme.fillFor(Theme.red)
            onPressed: card.press(card.offers.decline)
        }
        CallButton {
            visible: !!card.offers.answer
            glyph: "phone"
            label: card.offers.answer ? card.offers.answer.text : ""
            fill: Theme.fillFor(Theme.green)
            onPressed: card.press(card.offers.answer)
        }
        CallButton {
            visible: card.open
            label: "Open"
            onPressed: card.openApp()
        }
    }
}
