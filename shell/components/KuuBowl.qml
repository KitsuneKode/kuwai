import QtQuick
import QtQuick.Shapes
import qs.config
import "kuuBowl.mjs" as Bowl

Item {
    id: root
    property string pose: "listen"
    property bool verified: false
    property bool ring: false
    property bool moving: true
    property bool bare: false
    readonly property bool animate: moving && visible && !Theme.reduceMotion
    readonly property real unit: height / Theme.kuuPillH
    readonly property color ink: Theme.textPrimary
    readonly property var tones: ({ ink: root.ink, orange: Theme.orange, green: Theme.green, red: Theme.red })
    implicitWidth: Math.round(Theme.sp(bare ? Theme.kuuPillH : Theme.kuuPillW))
    implicitHeight: Math.round(Theme.sp(Theme.kuuPillH))

    property string was: ""
    property var way: Bowl.plan(Bowl.shape(pose), "", pose, { still: true })
    property real clock: 0
    readonly property var now: Bowl.at(way, clock)
    onPoseChanged: go()
    Component.onCompleted: was = pose
    function go() {
        run.stop();
        way = Bowl.plan(now.bowl, was, pose, { still: !animate, ring: ring });
        was = pose;
        clock = 0;
        if (way.ms > 0) run.start();
    }
    NumberAnimation { id: run; target: root; property: "clock"; from: 0; to: root.way.ms; duration: root.way.ms }

    GlassCard { visible: !root.bare; anchors.fill: parent; level: "island"; radius: height / 2 }
    Shape {
        anchors.centerIn: parent
        width: 0; height: 0
        scale: root.unit
        rotation: root.now.bowl[6]
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: root.ink
            strokeWidth: 2.2
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: Bowl.path(root.now.bowl) }
        }
        ShapePath {
            strokeColor: Qt.alpha(root.tones.green, root.now.ring > 0 ? 1 - root.now.ring : 0)
            strokeWidth: 1.1
            fillColor: "transparent"
            PathAngleArc { centerX: 0; centerY: root.now.bowl[3] - 1; radiusX: 10 + 13 * root.now.ring; radiusY: 1 + 3 * root.now.ring; startAngle: 0; sweepAngle: 360 }
        }
        ShapePath {
            strokeColor: "transparent"
            fillColor: root.tones[Bowl.tone(root.pose, root.verified)]
            PathAngleArc { centerX: root.now.bowl[4]; centerY: root.now.bowl[5]; radiusX: root.now.bowl[7]; radiusY: root.now.bowl[7]; startAngle: 0; sweepAngle: 360 }
        }
    }
}
