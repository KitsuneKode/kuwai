import QtQuick
import QtQuick.Shapes
import qs.config
import qs.components
import qs.services

Item {
    id: root

    readonly property real ratio: OllamaService.contextTotal > 0 ? Math.min(1, OllamaService.contextUsed / OllamaService.contextTotal) : 0
    readonly property color tone: ratio > 0.85 ? Theme.red : ratio > 0.65 ? Theme.orange : Theme.accent

    visible: OllamaService.contextUsed > 0 && !OllamaService.agent
    implicitWidth: row.implicitWidth + 12
    implicitHeight: Theme.sp(22) + 8
    width: implicitWidth
    height: implicitHeight

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Theme.ink(hover.hovered ? 0.08 : 0)
        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
    }
    HoverHandler { id: hover }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6

        Shape {
            id: ring
            width: Theme.sp(16); height: Theme.sp(16)
            anchors.verticalCenter: parent.verticalCenter
            preferredRendererType: Shape.CurveRenderer
            property real shown: root.ratio
            Behavior on shown { NumberAnimation { duration: Theme.glideMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            ShapePath {
                strokeColor: Theme.wash(3)
                strokeWidth: 2
                fillColor: "transparent"
                PathAngleArc { centerX: ring.width / 2; centerY: ring.height / 2; radiusX: Theme.sp(6); radiusY: Theme.sp(6); startAngle: -90; sweepAngle: 360 }
            }
            ShapePath {
                strokeColor: root.tone
                strokeWidth: 2
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                PathAngleArc { centerX: ring.width / 2; centerY: ring.height / 2; radiusX: Theme.sp(6); radiusY: Theme.sp(6); startAngle: -90; sweepAngle: 360 * Math.max(0.02, Math.min(1, ring.shown)) }
            }
        }
        Label {
            text: Math.round(root.ratio * 100) + "%"
            size: Theme.tSub
            color: Theme.textTertiary
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    Rectangle {
        visible: opacity > 0.01
        opacity: hover.hovered ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: hover.hovered ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        anchors.bottom: parent.top
        anchors.bottomMargin: 8
        anchors.right: parent.right
        width: tip.implicitWidth + 24
        height: tip.implicitHeight + 16
        radius: Theme.r1
        color: Theme.sheet(Qt.rgba(0.15, 0.15, 0.18, 0.98))
        border.width: 1
        border.color: Theme.edge(1)
        z: 50
        Column {
            id: tip
            anchors.centerIn: parent
            spacing: 3
            Label {
                text: OllamaService.contextUsed.toLocaleString(Qt.locale(), "f", 0) + " of "
                      + OllamaService.contextTotal.toLocaleString(Qt.locale(), "f", 0) + " tokens"
                size: Theme.tSub
                weight: Theme.wMedium
                color: Theme.textPrimary
            }
            Label {
                text: OllamaService.compactNext ? "Summarises before your next message"
                    : OllamaService.summary ? "Earlier messages are summarised" : "Older messages get summarised at 75%"
                size: Theme.tFootnote
                color: Theme.textTertiary
            }
        }
    }
}
