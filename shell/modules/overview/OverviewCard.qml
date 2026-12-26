import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "overview.mjs" as Lay

Item {
    id: card
    required property string modelData
    property var view
    readonly property string address: modelData
    readonly property var rec: view.byAddr[address] || null
    readonly property var home: view.rectOf[address] || null
    readonly property var from: rec ? view.flightOf(rec) : null
    readonly property real p: view.p
    readonly property real q: Math.max(0, Math.min(1, p))
    readonly property bool chosen: view.chosenAddr === address
    readonly property bool dragging: grab.drag.active
    property point held: Qt.point(0, 0)
    property real lift: dragging ? Math.min(1, view.tileW * 0.8 / Math.max(1, width)) : 1
    Behavior on lift { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.glideMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    readonly property bool hoveredLive: hover.hovered && view.pointerMoved
    readonly property string title: rec ? (rec.title || rec.cls || "Window") : ""
    readonly property string badge: rec && (view.filter !== "" || rec.ws !== view.viewWs) ? view.spaceText(rec) : ""

    visible: !!rec && !!home
    width: home ? home.w : 0
    height: home ? home.h + view.titleH : 0
    x: !home ? 0 : from ? Lay.lerp(from.x, home.x, p) : home.x
    y: !home ? 0 : from ? Lay.lerp(from.y, home.y, p) : home.y
    z: dragging ? 10 : from && p < 1 ? Lay.stackLevel(rec) : 0
    opacity: from ? 1 : q
    scale: from || Theme.reduceMotion ? 1 : Lay.lerp(Theme.pressScaleSmall, 1, q)
    Behavior on x { enabled: view.reflowing; NumberAnimation { duration: Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }
    Behavior on y { enabled: view.reflowing; NumberAnimation { duration: Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }

    transform: Scale { origin.x: card.held.x; origin.y: card.held.y; xScale: card.lift; yScale: card.lift }

    onHoveredLiveChanged: if (hoveredLive && !view.dragging) view.selectAddress(address)
    onDraggingChanged: view.dragging = dragging
    function rebind() {
        x = Qt.binding(() => !home ? 0 : from ? Lay.lerp(from.x, home.x, p) : home.x);
        y = Qt.binding(() => !home ? 0 : from ? Lay.lerp(from.y, home.y, p) : home.y);
    }
    Component.onCompleted: view.cards[address] = card
    Component.onDestruction: if (view && view.cards[address] === card) delete view.cards[address]

    Drag.active: dragging
    Drag.keys: ["kuwai-window"]
    Drag.source: card
    Drag.hotSpot: held

    ClippingRectangle {
        id: shot
        width: parent.width
        height: home ? home.h : 0
        radius: Theme.r2
        color: Theme.wash(1)
        transform: Scale {
            xScale: card.from && card.home ? Lay.lerp(card.from.w / Math.max(1, card.home.w), 1, card.p) : 1
            yScale: card.from && card.home ? Lay.lerp(card.from.h / Math.max(1, card.home.h), 1, card.p) : 1
        }

        Column {
            anchors.centerIn: parent
            spacing: Theme.s2
            visible: !cap.hasContent
            opacity: card.q
            IconImage {
                anchors.horizontalCenter: parent.horizontalCenter
                implicitSize: Math.min(Theme.sp(Theme.glyphXL * 2), shot.height * 0.4)
                source: card.view.iconFor(card.rec)
                visible: source !== ""
                asynchronous: true
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, shot.width - Theme.s4)
                elide: Text.ElideRight
                text: card.rec ? card.view.appName(card.rec) : ""
                size: Theme.tFootnote
                color: Theme.textSecondary
            }
        }
        ScreencopyView {
            id: cap
            anchors.fill: parent
            captureSource: card.view.here && card.rec && card.rec.t ? card.rec.t.wayland : null
            live: card.view.here
        }
        Chip {
            visible: card.badge !== ""
            anchors { right: parent.right; top: parent.top; margins: Theme.s2 }
            text: card.badge
            tone: Theme.textPrimary
            maxWidth: shot.width - Theme.s4
            color: Theme.glassTintElevated
        }
    }
    Rectangle {
        anchors.fill: shot
        anchors.margins: -border.width - 1
        radius: Theme.r2 + border.width + 1
        color: "transparent"
        opacity: card.q
        border.width: card.chosen || card.dragging ? 2 : 1
        border.color: card.chosen || card.dragging ? Theme.accent : card.hoveredLive ? Theme.edge(4) : Theme.edge(1)
    }

    Row {
        id: caption
        y: shot.height + Theme.s3
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Theme.s2
        opacity: Math.max(0, Math.min(1, card.p * 2 - 1))
        readonly property real room: Math.max(card.width, Theme.sp(Theme.panelS / 4)) - icon.width - spacing
        IconImage {
            id: icon
            anchors.verticalCenter: parent.verticalCenter
            implicitSize: Theme.sp(Theme.glyphM)
            source: card.view.iconFor(card.rec)
            visible: source !== ""
            asynchronous: true
        }
        Label {
            id: name
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, caption.room)
            elide: Text.ElideRight
            text: card.title
            size: Theme.tSub
            weight: card.chosen ? Theme.wMedium : Theme.wRegular
            color: card.chosen ? Theme.textPrimary : Theme.textSecondary
        }
    }
    Tip { parent: caption; text: card.title; shown: card.hoveredLive && name.truncated && !card.dragging }

    MouseArea {
        id: grab
        anchors.fill: shot
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        cursorShape: Qt.PointingHandCursor
        drag.target: card.view.here ? card : null
        drag.threshold: Theme.s5
        onPressed: mouse => {
            card.held = Qt.point(mouse.x, mouse.y);
            if (mouse.button === Qt.MiddleButton) drag.target = null;
        }
        onReleased: {
            if (card.dragging) { card.Drag.drop(); card.view.reflow(); }
            drag.target = Qt.binding(() => card.view.here ? card : null);
            card.rebind();
        }
        onCanceled: { drag.target = Qt.binding(() => card.view.here ? card : null); card.rebind(); }
        onClicked: mouse => {
            if (mouse.button === Qt.MiddleButton) { if (card.view.pointerMoved && card.p >= 1) card.view.closeWindow(card.rec); }
            else card.view.focusWindow(card.rec);
        }
    }
    HoverHandler { id: hover }

    Button {
        visible: card.hoveredLive && !card.dragging && card.p >= 1
        x: -width / 3
        y: -height / 3
        z: 3
        kind: "secondary"
        icon: "x"
        label: "Close " + card.title
        onClicked: card.view.closeWindow(card.rec)
    }

    Accessible.role: Accessible.ListItem
    Accessible.name: card.title
    Accessible.description: card.rec ? card.view.appName(card.rec) + ", " + card.view.spaceText(card.rec) : ""
    Accessible.selected: card.chosen
    Accessible.onPressAction: card.view.focusWindow(card.rec)
}
