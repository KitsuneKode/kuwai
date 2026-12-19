import QtQuick
import qs.config
import qs.components
import qs.services

Item {
    id: card
    required property var item
    required property var bar
    property real reveal: 1
    readonly property real battery: item && item.battery >= 0 ? Math.min(1, item.battery) : 0
    readonly property real ringSize: Theme.sp(Theme.cardRingSize)
    readonly property real tileSize: ringSize + Theme.s2
    readonly property real dotSize: Theme.sp(6)
    readonly property bool drawsPlug: !!item && item.mark === "plug"
    readonly property real stateW: dotSize + stateRow.spacing + stateLabel.implicitWidth
    readonly property real besideW: detailBeside.text === "" ? 0 : stateRow.spacing + detailBeside.implicitWidth
    readonly property real wordsNeed: Math.max(title.implicitWidth, stateW + besideW)
    readonly property real chrome: 2 * Theme.s4 + tileSize + ringSize + 2 * Theme.s3

    implicitWidth: Math.max(Theme.cardWNarrow, Math.min(Theme.sp(Theme.cardWNarrow), Math.ceil(chrome + wordsNeed)))
    implicitHeight: Math.max(tileSize, ringSize, words.implicitHeight) + 2 * Theme.s4

    property real playedAt: -1
    property bool waiting: false
    Component.onCompleted: { begin(); if (Island.cardKeys) Qt.callLater(card.focusFirst); }
    onItemChanged: begin()
    function begin() {
        if (!item || item.key !== "power") return;
        if (item.at === playedAt) {
            if (!waiting) fill.target = battery;
            return;
        }
        playedAt = item.at;
        follow.stop();
        if (Theme.reduceMotion) {
            waiting = false;
            land.snap(1);
            fill.snap(battery);
            return;
        }
        land.snap(0);
        fill.snap(0);
        waiting = true;
        play();
    }
    onRevealChanged: play()
    function play() {
        if (!waiting || reveal < 0.5) return;
        waiting = false;
        land.target = 1;
        follow.restart();
    }
    Timer { id: follow; interval: Theme.handoffMs * 3; onTriggered: fill.target = card.battery }
    Spring { id: land; tier: Theme.springLand; epsilon: 0.002 }
    Spring { id: fill; tier: Theme.springFill; epsilon: 0.001 }

    HoverHandler { onHoveredChanged: Moments.cardHeld = hovered || Island.cardKeys }
    function openIt() {
        const open = card.item ? card.item.open : null;
        Moments.dropCard();
        if (open) open();
    }
    TapHandler { onTapped: card.openIt() }
    function focusFirst() { if (Island.cardKeys && visible) card.forceActiveFocus(Qt.TabFocusReason); }
    Connections { target: Island; function onCardKeysChanged() { if (Island.cardKeys) Qt.callLater(card.focusFirst); } }
    activeFocusOnTab: Island.cardKeys
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Escape) Island.cardKeys = false;
        else if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { Island.cardKeys = false; card.openIt(); }
        else return;
        e.accepted = true;
    }
    FocusRing { cornerRadius: Theme.r4 }
    Accessible.role: Accessible.Button
    Accessible.name: card.item ? [card.item.title, card.item.state, Math.round(card.battery * 100) + " percent"].join(", ") : ""
    Accessible.description: card.item ? card.item.detail || "" : ""
    Accessible.onPressAction: card.openIt()

    Rectangle {
        id: tile
        x: Theme.s4
        anchors.verticalCenter: parent.verticalCenter
        width: card.tileSize; height: width
        radius: width / 2
        color: Theme.platter
        Icon {
            visible: card.drawsPlug
            anchors.centerIn: parent
            name: "plug"
            turn: card.item ? card.item.turn || 0 : 0
            ink: card.item && card.item.turn ? Battery.plugInk : Qt.size(1, 1)
            size: Theme.sp(Theme.glyphXL)
            color: Theme.textPrimary
            opacity: Math.min(1, land.value * 2)
            scale: 0.6 + 0.4 * land.value
        }
        BatteryIcon {
            visible: !card.drawsPlug
            x: Math.round((tile.width - bodyW) / 2)
            anchors.verticalCenter: parent.verticalCenter
            bodyH: Theme.sp(Theme.batteryCardH)
            pct: Math.max(0, fill.value) * 100
            numbered: false
            charging: !!card.item && !!card.item.charging
            tone: charging ? Theme.positive : Theme.textPrimary
            glides: false
            opacity: Math.min(1, land.value * 2)
            scale: 0.6 + 0.4 * land.value
        }
    }

    Column {
        id: words
        anchors { left: tile.right; leftMargin: Theme.s3; right: ring.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
        spacing: Theme.s1 / 2
        Label {
            id: title
            width: Math.min(implicitWidth, parent.width)
            elide: Text.ElideRight
            text: card.item ? card.item.title || "" : ""
            size: Theme.tHeadline; weight: Theme.wSemibold
            color: Theme.textPrimary
        }
        Row {
            id: stateRow
            spacing: card.dotSize
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: card.dotSize; height: width
                radius: width / 2
                color: Theme.positive
            }
            Label {
                id: stateLabel
                anchors.verticalCenter: parent.verticalCenter
                text: card.item ? card.item.state || "" : ""
                size: Theme.tSub; weight: Theme.wMedium
                color: Theme.positive
            }
            Label {
                id: detailBeside
                readonly property bool fits: card.stateW + card.besideW <= words.width
                anchors.verticalCenter: parent.verticalCenter
                visible: text !== "" && fits
                text: card.item && card.item.detail ? "·  " + card.item.detail : ""
                size: Theme.tSub
                tabular: true
                color: Theme.textSecondary
            }
        }
        Label {
            visible: detailBeside.text !== "" && !detailBeside.fits
            width: parent.width
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            text: card.item ? card.item.detail || "" : ""
            size: Theme.tSub
            tabular: true
            color: Theme.textSecondary
        }
    }

    StatRing {
        id: ring
        anchors { right: parent.right; rightMargin: Theme.s4; verticalCenter: parent.verticalCenter }
        size: card.ringSize
        stroke: Theme.sp(Theme.s1)
        glides: false
        value: Math.max(0, fill.value)
        text: Math.round(Math.max(0, Math.min(fill.target, fill.value)) * 100) + ""
        color: Theme.positive
        label: ""
    }
}
