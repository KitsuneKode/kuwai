import QtQuick
import qs.config
import qs.components
import qs.services

Item {
    id: sat

    required property var bar
    property bool shown: false
    property bool warn: false
    property string seat: "beside"
    property real edge: 0
    property real topY: 0
    property real h: 34
    property real under: 0
    property bool moving: true

    FontMetrics { id: metrics; font.family: Theme.fontText; font.pixelSize: Theme.tBody * Theme.textScale }
    readonly property real ph: Math.max(h - 6, metrics.height + Theme.s2)
    readonly property real gap: Theme.s2
    readonly property real minimumTarget: Theme.s5 + Theme.s4
    readonly property real naturalW: Math.max(ph, row.implicitWidth + Theme.s4 + Theme.s1)
    readonly property real w: Math.max(1, wv.value)
    readonly property real progress: Math.max(0, Math.min(1, sv.value))
    readonly property real room: seat === "beside" ? (w + gap) * progress : 0
    readonly property real off: -w * 0.6 + (w * 0.6 + gap) * progress
    readonly property bool out: (Theme.reduceMotion ? fade : sv.value) > 0.02
    readonly property alias inputTarget: hitTarget
    readonly property alias hovered: satHover.hovered

    Spring { id: wv; tier: sat.naturalW > wv.value ? Theme.surfaceIn : Theme.surfaceOut; epsilon: 0.25; target: sat.naturalW; Component.onCompleted: settle() }
    Spring { id: sv; tier: sat.shown ? Theme.surfaceIn : Theme.surfaceOut; epsilon: 0.002; target: sat.shown ? 1 : 0; Component.onCompleted: settle() }
    onShownChanged: if (shown && !out) wv.settle()
    property real fade: shown ? 1 : 0
    Behavior on fade { enabled: Theme.reduceMotion; NumberAnimation { duration: sat.shown ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

    x: seat === "beside" ? edge - off - w : Math.round((parent.width - w) / 2)
    y: seat === "below" ? under + gap * progress - ph * 0.6 * (1 - progress) : topY + Math.round((h - ph) / 2)
    width: w
    height: ph
    visible: out
    enabled: shown && progress >= 0.995
    opacity: Theme.reduceMotion ? fade : Math.min(1, sv.value * 2)
    scale: Theme.reduceMotion ? 1 : 0.86 + 0.14 * sv.value
    transformOrigin: seat === "beside" ? Item.Right : Item.Top

    Accessible.role: Accessible.Button
    Accessible.name: (DictationLive.commanding || DictationLive.phase.startsWith("do-") || DictationLive.phase === "did" ? "Command, " : "Dictation, ")
        + (DictationLive.writing ? "writing" : DictationLive.said || "listening")
    Accessible.description: (sat.warn ? (Island.authPending !== "" ? "A password prompt is open. " : "An urgent message is open. ") : "")
        + (DictationLive.phase === "recovered" ? "Click to bring it back" : "Click for more, right-click to cancel")
    Accessible.onPressAction: sat.activate()

    function activate() {
        if (DictationLive.phase === "recovered") DictationLive.bringBack();
        else DictationLive.open(bar.screenName);
    }

    Item {
        id: hitTarget
        width: sat.width
        height: Math.max(sat.minimumTarget, sat.height)
        y: Math.max(-sat.y, (sat.height - height) / 2)
    }
    HoverHandler { id: satHover; parent: hitTarget; enabled: sat.enabled; cursorShape: Qt.PointingHandCursor }
    TapHandler {
        parent: hitTarget
        enabled: sat.enabled
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        gesturePolicy: TapHandler.WithinBounds
        onTapped: (point, button) => {
            if (button === Qt.RightButton) {
                if (DictationLive.phase === "do-ask") DictationLive.dismiss();
                else if (Activities.voxActive) DictationLive.cancel();
                return;
            }
            sat.activate();
        }
    }

    Rectangle {
        anchors { fill: parent; margins: -3 }
        radius: sat.ph / 2 + 3
        color: "transparent"
        border.width: 3
        border.color: Theme.tint(Theme.dictation.warn, 0.22)
        opacity: sat.warn ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    }
    Rectangle {
        anchors.fill: parent
        radius: sat.ph / 2
        color: Theme.satelliteFill
        border.width: sat.warn ? 1.5 : 1
        border.color: sat.warn ? Qt.alpha(Theme.dictation.warn, 0.9) : Theme.edge(Theme.contrast ? 3 : 0)
        Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }
    }
    Item {
        anchors.fill: parent
        clip: true
        Row {
            id: row
            readonly property real arrive: Theme.reduceMotion ? 1 : Math.max(0, Math.min(1, (sv.value - (sat.shown ? 0.45 : 0.6)) / 0.35))
            readonly property real grown: Math.max(0, Math.min(1.05, (sv.value - 0.45) / 0.55))
            x: Math.round((sat.w - implicitWidth) / 2)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.sp(Theme.s2)
            opacity: arrive
            scale: Theme.reduceMotion ? 1 : 0.7 + 0.3 * grown
            DictationMark {
                anchors.verticalCenter: parent.verticalCenter
                lead: true
                moving: sat.moving && sat.shown
            }
            DictationMark {
                anchors.verticalCenter: parent.verticalCenter
                lead: false
                moving: sat.moving && sat.shown
                room: Math.min(Theme.sp(Theme.s5 * 10), Math.max(Theme.sp(120), sat.bar.screenW - Theme.sp(80)))
            }
        }
    }
}
