import QtQuick
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/calendarGrid.mjs" as G

Item {
    id: peek
    property bool shown: false
    property bool below: true
    property date day: new Date()
    property date now: new Date()
    property var events: []
    property bool expanded: false
    signal expandDay(date day)
    readonly property bool hovered: peekHover.hovered
    readonly property bool floats: true
    readonly property int fits: Theme.textScale >= 1.5 ? 2 : 4
    readonly property var list: expanded ? events : events.slice(0, fits)
    onShownChanged: if (!shown) expanded = false
    onDayChanged: expanded = false
    HoverHandler { id: peekHover }
    height: body.implicitHeight + Theme.s2 * 2
    visible: k > 0.01
    opacity: k
    property real k: shown ? 1 : 0
    Behavior on k { NumberAnimation { duration: peek.shown ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    transform: [
        Scale { origin.x: peek.width / 2; origin.y: peek.below ? 0 : peek.height; xScale: Theme.reduceMotion ? 1 : 0.96 + 0.04 * peek.k; yScale: xScale },
        Translate { y: Theme.reduceMotion ? 0 : (1 - peek.k) * (peek.below ? -Theme.s1 : Theme.s1) }
    ]
    Accessible.role: Accessible.ToolTip
    Accessible.name: Dates.longDate(day) + ": " + events.length + (events.length === 1 ? " event" : " events")

    Rectangle {
        anchors.fill: parent
        radius: Theme.r3
        color: Theme.raisedGround
        border.width: 1
        border.color: Theme.menuEdge
    }
    Column {
        id: body
        x: Theme.s3
        y: Theme.s2
        width: peek.width - Theme.s3 * 2
        spacing: Theme.s2
        Label {
            width: parent.width
            elide: Text.ElideRight
            text: Dates.day(peek.day, peek.now)
            size: Theme.tFootnote
            weight: Theme.wSemibold
            color: Theme.textSecondary
        }
        Repeater {
            model: peek.list
            Row {
                id: ev
                required property var modelData
                readonly property string tone: G.tone(modelData, peek.now.getTime())
                spacing: Theme.s2
                Rectangle {
                    width: 3
                    height: evText.implicitHeight
                    radius: 1.5
                    color: ev.tone === "now" ? Theme.green : ev.tone === "past" ? Theme.textTertiary : ev.tone === "allDay" ? Theme.textSecondary : Theme.accent
                }
                Column {
                    id: evText
                    width: body.width - 3 - Theme.s2
                    Label {
                        width: parent.width
                        elide: Text.ElideRight
                        text: ev.modelData.title
                        size: Theme.tSub
                        weight: Theme.wMedium
                        color: ev.tone === "past" ? Theme.textSecondary : Theme.textPrimary
                    }
                    Label {
                        width: parent.width
                        elide: Text.ElideRight
                        text: Calendar.timeOf(ev.modelData)
                        size: Theme.tCaption
                        tabular: true
                        color: Theme.textTertiary
                    }
                }
            }
        }
        Ui.Button {
            visible: !peek.expanded && peek.events.length > peek.fits
            kind: "quiet"
            height: Theme.sp(Theme.hitMin)
            size: Theme.tCaption
            text: "+" + (peek.events.length - peek.fits) + " more"
            label: "Show all " + peek.events.length + " events"
            onClicked: { peek.expanded = true; peek.expandDay(peek.day); }
        }
    }
}
