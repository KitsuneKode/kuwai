import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.components.ui
import qs.components
import qs.services
import "../island/panelSwipe.mjs" as PanelSwipe

PanelWindow {
    id: win
    required property var osd
    required property QtObject hudState

    readonly property var shownScreen: hudState.shownScreen
    readonly property bool leaving: leave.running
    screen: shownScreen
    visible: hudState.mapped

    anchors.top: true
    readonly property bool inIsland: Settings.bar === "island"
    readonly property bool notch: inIsland && Settings.islandFor(shownScreen ? shownScreen.name : "").notch
    readonly property string shownScreenName: shownScreen ? shownScreen.name : ""
    readonly property real islandW: Math.max(Island.restWidths[shownScreenName] || 0, Island.restShapes[shownScreenName] ? Island.restShapes[shownScreenName].w : 0) || 220
    margins.top: inIsland ? 0 : Theme.barGap
    readonly property real cardW: Theme.sp(316)
    readonly property real cardH: Math.max(74, osdCol.implicitHeight + 36)
    implicitWidth: Math.max(cardW, inIsland ? islandW : 0) + 36
    implicitHeight: cardH + 36
    exclusionMode: inIsland ? ExclusionMode.Ignore : ExclusionMode.Normal
    color: "transparent"

    WlrLayershell.namespace: "kuwai-osd"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    mask: Region { item: card.reveal > 0.6 ? card : null }

    function resetForMove() {
        enter.stop(); leave.stop();
        card.reveal = 0;
    }

    function showNow(ms) {
        linger.interval = ms || 1600;
        leave.stop();
        if (card.reveal < 1 && !enter.running) enter.start();
        if (!cardHover.hovered) linger.restart();
    }

    function dismiss() { linger.stop(); osdWheelSnap.stop(); cardArea.wheelSum = 0; cardArea.swiping = false; card.pullY = 0; leave.start(); }

    function doStretch(direction) {
        trackScale.origin.x = direction > 0 ? 0 : track.width;
        rubber.restart();
    }

    Component.onCompleted: {
        if (hudState.mapped) showNow(hudState.holdMs);
        if (hudState.pendingStretch) {
            doStretch(hudState.pendingStretch);
            hudState.pendingStretch = 0;
        }
    }

NumberAnimation { id: enter; target: card; property: "reveal"; to: 1; duration: Theme.hudInMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
NumberAnimation {
    id: leave; target: card; property: "reveal"; to: 0; duration: Theme.hudOutMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut
    onFinished: hudState.mapped = false
}
Timer { id: linger; interval: 1600; onTriggered: leave.start() }

GlassCard {
    id: card
    property real reveal: 0
    property real pullY: 0
    Behavior on pullY { enabled: !cardArea.swiping && !osdWheelSnap.running; NumberAnimation { duration: Theme.settleMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    onRevealChanged: if (reveal <= 0.01) pullY = 0
    width: win.inIsland ? win.islandW + (win.cardW - win.islandW) * reveal : win.cardW
    height: Math.max(34, (win.inIsland ? 34 + (win.cardH - 34) * reveal : win.cardH) - Math.max(0, pullY))
    radius: win.inIsland ? 14 + (30 - 14) * reveal : height / 2.9
    tint: win.notch ? "transparent" : win.inIsland ? Qt.rgba(0, 0, 0, 0.9) : Theme.glassTint
    rimColor: win.notch ? "transparent" : spec.rim
    sheen: win.notch ? 0 : spec.sheen
    darkRing: win.notch ? 0 : spec.darkRing
    NotchShape {
        visible: win.notch
        z: -1
        readonly property real grownT: Math.max(0, Math.min(1, (card.height - 34) / 24))
        x: -ear
        w: card.width
        h: card.height
        ear: 9 + 5 * grownT
        radius: 14 + 16 * grownT
        fill: Theme.satelliteFill
        expand: card.reveal
        capH: 34
    }
    x: (win.width - width) / 2
    y: win.inIsland ? (win.notch ? 0 : 6) : 10 - (1 - reveal) * (Theme.reduceMotion ? 0 : 6)
    opacity: win.inIsland ? Math.min(1, reveal * 4) : Math.min(1, reveal * 1.4)
    readonly property real inner: win.inIsland ? Math.max(0, Math.min(1, (reveal - 0.45) / 0.45)) : 1
    scale: (Theme.reduceMotion ? 1 : 0.97 + 0.03 * reveal) * (cardArea.pressed && !cardArea.dragging ? 0.98 : 1)
    transformOrigin: Item.Top
    Behavior on scale { enabled: !enter.running && !leave.running; NumberAnimation { duration: Theme.pressMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

    HoverHandler {
        id: cardHover
        onHoveredChanged: {
            if (hovered) { linger.stop(); if (leave.running) { leave.stop(); enter.start(); } }
            else linger.restart();
        }
    }

    MouseArea {
        id: cardArea
        property bool dragging: false
        property real wheelAcc: 0
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property real pressY: 0
        property bool flicked: false
        property bool swiping: false
        property real wheelSum: 0
        onPressed: mouse => { pressY = mouse.y; flicked = false; swiping = false; }
        onPositionChanged: mouse => {
            if (!pressed || dragging) return;
            const up = pressY - mouse.y;
            if (up > 6) {
                swiping = true;
                flicked = true;
                card.pullY = PanelSwipe.pullFor(up, win.cardH - 34);
            } else if (swiping) {
                card.pullY = 0;
            }
        }
        onReleased: {
            if (!swiping) return;
            swiping = false;
            if (card.pullY >= 24) hudState.dismiss();
            else card.pullY = 0;
        }
        onCanceled: { swiping = false; card.pullY = 0; }
        onClicked: mouse => {
            if (flicked) return;
            if (mouse.button === Qt.RightButton) hudState.dismiss();
            else osd.openPage();
        }
        Accessible.role: Accessible.Button
        Accessible.name: osd.title + (osd.valueText ? ", " + osd.valueText : "") + (osd.muted ? ", muted" : "")
        Accessible.description: "Opens the full page"
        Accessible.onPressAction: osd.openPage()
        onWheel: wheel => {
            if (!osd.showTrack) {
                const devType = wheel.device ? wheel.device.type : 0;
                const touch = PanelSwipe.isTouchpadWheel(devType, wheel.pixelDelta.y, wheel.pixelDelta.x, wheel.phase, wheel.angleDelta.y, wheel.angleDelta.x);
                if (!touch) return;
                const phased = wheel.phase !== Qt.NoScrollPhase;
                const up = PanelSwipe.wheelUpDelta(wheel.pixelDelta.y, wheel.angleDelta.y, wheel.inverted, SessionState.trackpadNatural, phased, true);
                if (up === 0) return;
                wheelSum = Math.max(0, wheelSum + up);
                if (wheelSum > 0) {
                    card.pullY = PanelSwipe.pullFor(wheelSum, win.cardH - 34);
                    if (wheelSum >= 28) { wheelSum = 0; osdWheelSnap.stop(); hudState.dismiss(); }
                    else osdWheelSnap.restart();
                } else {
                    osdWheelSnap.stop();
                    card.pullY = 0;
                }
                return;
            }
            const d = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : -wheel.angleDelta.x;
            wheelAcc += d;
            while (Math.abs(wheelAcc) >= 120) {
                osd.nudge(wheelAcc > 0 ? 1 : -1);
                wheelAcc -= wheelAcc > 0 ? 120 : -120;
            }
        }
        Timer { id: osdWheelSnap; interval: 80; onTriggered: { cardArea.wheelSum = 0; if (!cardArea.swiping) card.pullY = 0; } }
    }

    Rectangle {
        id: platter
        opacity: card.inner
        width: Theme.sp(44); height: width; radius: Theme.r4
        anchors.left: parent.left
        anchors.leftMargin: 15
        anchors.verticalCenter: parent.verticalCenter
        color: osd.kind !== "brightness" && platterArea.containsMouse ? Theme.pillHover : osd.muted ? Theme.platterDim : Theme.platter
        scale: platterArea.pressed ? Theme.pressScaleSmall : 1
        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        Behavior on scale { NumberAnimation { duration: platterArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        MouseArea {
            id: platterArea
            anchors.fill: parent
            enabled: osd.kind !== "brightness"
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: osd.toggleMute()
        }
        Accessible.role: osd.kind !== "brightness" ? Accessible.CheckBox : Accessible.Graphic
        Accessible.name: osd.kind !== "brightness" ? "Mute " + osd.title : osd.title
        Accessible.checkable: osd.kind !== "brightness"
        Accessible.checked: osd.muted
        Accessible.onPressAction: if (osd.kind !== "brightness") osd.toggleMute()
        Accessible.onToggleAction: if (osd.kind !== "brightness") osd.toggleMute()

        Image {
            id: artPic
            anchors.fill: parent
            anchors.margins: 3
            visible: osd.artImage !== "" && osd.kind === "volume" && status === Image.Ready
            source: hudState.mapped && osd.kind === "volume" ? osd.artImage : ""
            sourceSize: Qt.size(96, 96)
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            cache: false
            smooth: true; mipmap: true
        }
        Icon {
            anchors.centerIn: parent
            visible: !artPic.visible
            nerd: osd.glyph
            size: Theme.sp(Theme.glyphL)
            color: osd.muted ? Theme.textDim : Theme.textPrimary
        }
    }

    Column {
        id: osdCol
        opacity: card.inner
        anchors.left: platter.right
        anchors.leftMargin: 13
        anchors.right: parent.right
        anchors.rightMargin: 18
        anchors.verticalCenter: parent.verticalCenter
        spacing: 9

        Item {
            width: parent.width
            height: titleText.implicitHeight

            Label {
                id: titleText
                anchors.left: parent.left
                anchors.right: accessoryRow.left
                anchors.rightMargin: 8
                text: osd.title
                elide: Text.ElideRight
                size: Theme.tBody; weight: Theme.wMedium
            }

            Icon {
                id: chevron
                anchors.right: parent.right
                anchors.verticalCenter: titleText.verticalCenter
                name: "caret-right"
                size: Theme.sp(14)
                color: Theme.textSecondary
                opacity: cardHover.hovered ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            }

            Row {
                id: accessoryRow
                anchors.right: chevron.opacity > 0 ? chevron.left : parent.right
                anchors.rightMargin: chevron.opacity > 0 ? 4 : 0
                anchors.verticalCenter: titleText.verticalCenter
                spacing: 4
                Icon {
                    visible: osd.linkGlyph !== ""
                    nerd: osd.linkGlyph
                    size: Theme.sp(14)
                    color: Theme.textSecondary
                }
                BatteryIcon {
                    visible: osd.accessoryLevel >= 0
                    anchors.verticalCenter: parent.verticalCenter
                    pct: Math.round(Math.max(0, osd.accessoryLevel) * 100)
                    tone: Battery.accessoryTone(osd.accessoryLevel)
                    glides: false
                }
            }
        }

        Label {
            visible: !osd.showTrack
            width: parent.width
            text: osd.subtitle
            elide: Text.ElideRight
            size: Theme.tSub
            color: Theme.textSecondary
        }

        Item {
            visible: osd.showTrack
            width: parent.width
            height: 12

            Item {
                id: track
                readonly property real value: osd.level
                readonly property real from: 0
                readonly property real to: 1
                Accessible.role: Accessible.Slider
                Accessible.name: osd.title + (osd.valueText ? ", " + osd.valueText : "")
                Accessible.onIncreaseAction: osd.nudge(1)
                Accessible.onDecreaseAction: osd.nudge(-1)
                anchors.left: parent.left
                anchors.right: valueLabel.left
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                height: 6
                transform: Scale { id: trackScale; xScale: 1 }

                LevelBar {
                    anchors.fill: parent
                    value: osd.level
                    glide: !cardArea.dragging
                    dim: osd.muted
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.topMargin: -10
                    anchors.bottomMargin: -10
                    cursorShape: Qt.PointingHandCursor
                    preventStealing: true
                    onPressed: mouse => { cardArea.dragging = true; osd.setLevel(mouse.x / width); }
                    onPositionChanged: mouse => { if (pressed) osd.setLevel(mouse.x / width); }
                    onReleased: cardArea.dragging = false
                    onCanceled: cardArea.dragging = false
                }
            }

            Label {
                id: valueLabel
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(widest.advanceWidth, current.advanceWidth)
                horizontalAlignment: Text.AlignRight
                TextMetrics { id: widest; font: valueLabel.font; text: "100" }
                TextMetrics { id: current; font: valueLabel.font; text: valueLabel.text }
                text: osd.valueText
                size: Theme.tSub; weight: Theme.wMedium; rounded: true; tabular: true
                color: Theme.textSecondary
            }
        }
    }
}

SequentialAnimation {
    id: rubber
    NumberAnimation { target: trackScale; property: "xScale"; to: 1.035; duration: Theme.kickMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    NumberAnimation { target: trackScale; property: "xScale"; to: 1.0; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
}
}
