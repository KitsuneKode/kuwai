import QtQuick
import QtQuick.Shapes
import qs.config
import qs.components
import qs.components.ui
import "../../services/drawGestures.mjs" as Draw

Item {
    id: guide
    property var points: []
    property var actions: []
    property string phase: "draw"
    property string code: ""
    property alias prompt: card
    readonly property bool holding: hold.holding
    signal accepted()
    signal dismissed()
    readonly property var polyline: points.map(p => Qt.point(p.x, p.y))
    readonly property var start: points[0] || Qt.point(0, 0)
    readonly property var tip: points[points.length - 1] || start
    readonly property int slot: Draw.strokes.findIndex(d => d.code === code)
    readonly property var choice: slot >= 0 ? actions[slot] : null
    readonly property bool asking: phase === "ask"
    readonly property bool narrow: width < Theme.sp(520) || height < Theme.sp(220)
    readonly property color ink: Theme.lively(Theme.accent)
    function bound(n, room) { return Math.max(Theme.s2, Math.min(n, room - Theme.s2)); }
    function caption() {
        if (phase === "miss") return choice ? "Too quick · Try again" : "No matching stroke";
        if (code === "cancel") return "Canceled · Nothing ran";
        if (code === "D") return "↓   Turn left or right";
        if (!choice) return "No matching stroke";
        const name = choice.text === "Clipboard" ? "Clipboard history" : choice.text;
        return Draw.strokes[slot].arrows + "   " + name + (choice.confirm && !asking ? " · Confirm" : "");
    }

    Shape {
        anchors.fill: parent
        visible: guide.points.length > 1 && !guide.asking
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: "transparent"
            strokeColor: Theme.shadow(0.65)
            strokeWidth: Theme.s1 + 2 / Theme.pixelRatio(guide)
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathPolyline { path: guide.polyline }
        }
        ShapePath {
            fillColor: "transparent"
            strokeColor: guide.ink
            strokeWidth: Theme.s1
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathPolyline { path: guide.polyline }
        }
    }
    Rectangle {
        visible: !guide.asking
        width: Draw.home * 2
        height: width
        radius: width / 2
        x: guide.start.x - radius
        y: guide.start.y - radius
        border.width: Theme.s1 / 2
        border.color: guide.ink
        color: Theme.tint(guide.ink, Theme.tintNotice)
    }

    Item {
        id: card
        visible: !!guide.code && guide.phase !== "hints"
        width: Math.min(guide.width - Theme.s4, Math.max(Math.ceil(titleSize.advanceWidth) + Theme.s1, guide.asking ? cancel.implicitWidth + Theme.s2 + hold.implicitWidth : 0) + Theme.s3 * 2)
        height: body.implicitHeight + Theme.s2 * 2
        x: guide.bound(guide.tip.x + Theme.s4 + width + Theme.s2 > guide.width ? guide.tip.x - Theme.s4 - width : guide.tip.x + Theme.s4, guide.width - width)
        y: guide.bound(guide.tip.y + Theme.s4 + height + Theme.s2 > guide.height ? guide.tip.y - Theme.s4 - height : guide.tip.y + Theme.s4, guide.height - height)
        GlassCard {
            anchors.fill: parent
            level: "menu"
            radius: Theme.r3
            edgeColor: guide.asking ? Theme.orange : Theme.menuEdge
        }
        TextMetrics { id: titleSize; font: title.font; text: title.text }
        Column {
            id: body
            x: Theme.s3
            y: Theme.s2
            width: parent.width - Theme.s3 * 2
            spacing: Theme.s2
            Label {
                id: title
                width: parent.width
                text: guide.caption()
                size: Theme.tBody
                weight: Theme.wSemibold
                wrapMode: Text.Wrap
            }
            Flow {
                id: controls
                visible: guide.asking
                width: parent.width
                spacing: Theme.s2
                Button { id: cancel; text: "Cancel"; size: Theme.tSub; onClicked: guide.dismissed() }
                HoldPill { id: hold; text: "Hold to run"; size: Theme.tSub; onConfirmed: guide.accepted() }
            }
        }
    }
    Loader {
        active: guide.phase === "hints"
        sourceComponent: Item {
            width: Math.min(guide.width - Theme.s4, Theme.sp(500))
            height: guide.narrow ? stack.implicitHeight : Theme.sp(196)
            x: guide.bound(guide.start.x - width / 2, guide.width - width)
            y: guide.bound(guide.start.y - (guide.narrow ? stack.before * stack.step + stack.clearance : height / 2), guide.height - height)
            Item {
                id: stack
                width: parent.width
                readonly property real step: Theme.sp(34) + Theme.s4
                readonly property real clearance: Draw.home + Theme.s2
                readonly property int before: Math.max(0, Math.min(Draw.strokes.length, Math.floor((guide.start.y - clearance - Theme.s2) / step)))
                implicitHeight: guide.narrow ? step * Draw.strokes.length + clearance * 2 : Theme.sp(196)
                Repeater {
                    model: Draw.strokes
                    Item {
                        id: node
                        required property int index
                        required property var modelData
                        readonly property var entry: guide.actions[index]
                        width: stack.width
                        height: guide.narrow ? stack.step : stack.height
                        y: guide.narrow ? index * stack.step + (index >= stack.before ? stack.clearance * 2 : 0) : 0
                        Item {
                            id: tag
                            TextMetrics { id: extent; font: word.font; text: word.text }
                            width: Math.min(Math.ceil(extent.advanceWidth) + Theme.s1 + Theme.s3 * 2, guide.narrow ? node.width : node.width / 2 - Theme.s5)
                            height: word.implicitHeight + Theme.s2 * 2
                            x: guide.narrow || node.index === 0 ? (node.width - width) / 2 : node.index % 2 ? 0 : node.width - width
                            y: guide.narrow ? (node.height - height) / 2 : node.index === 0 ? 0 : node.index < 3 ? (node.height - height) / 2 : node.height - height
                            GlassCard { anchors.fill: parent; level: "menu"; radius: Theme.r2; edgeColor: Theme.menuEdge }
                            Label {
                                id: word
                                anchors.centerIn: parent
                                width: parent.width - Theme.s3 * 2
                                text: node.modelData.arrows + "   " + (node.entry ? node.entry.text : "Off")
                                size: Theme.tSub
                                weight: Theme.wMedium
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
    }
}
