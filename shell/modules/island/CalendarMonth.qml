import QtQuick
import qs.config
import qs.components
import qs.services
import "../../services/calendarGrid.mjs" as G

Item {
    id: mv
    property date month: new Date()
    property date selected: new Date()
    property date today: new Date()
    property date now: new Date()
    property bool keyFocus: false
    property bool keyPeek: false
    property int pinPeek: -1
    property var events: Calendar.events
    signal chose(date day)
    signal turn(int by)

    readonly property real cellW: width / 7
    readonly property real cellH: Theme.sp(44)
    readonly property real disc: Theme.sp(32)
    readonly property var days: G.gridDays(month, Dates.lead(month))
    readonly property var counts: G.countsFor(events, days)
    property int hoverIndex: -1
    property int peekIndex: -1
    readonly property int selIndex: days.findIndex(d => G.sameDay(d, selected))
    readonly property int shownPeek: pinPeek >= 0 ? pinPeek : peekIndex >= 0 ? peekIndex : keyPeek && keyFocus && selIndex >= 0 && counts[selIndex] > 0 ? selIndex : -1

    implicitHeight: head.height + Theme.s2 + names.height + Theme.s1 + grid.height

    function toneColor(t) {
        return t === "now" ? Theme.green : t === "past" ? Theme.textTertiary : t === "allDay" ? Theme.textSecondary : Theme.accent;
    }
    onHoverIndexChanged: {
        if (hoverIndex < 0) { peekWait.stop(); peekLeave.restart(); return; }
        peekLeave.stop();
        if (peekIndex >= 0) peekIndex = counts[hoverIndex] > 0 ? hoverIndex : -1;
        else if (counts[hoverIndex] > 0) peekWait.restart();
    }
    Timer { id: peekWait; interval: Theme.tipMs; onTriggered: if (mv.hoverIndex >= 0 && mv.counts[mv.hoverIndex] > 0) mv.peekIndex = mv.hoverIndex }
    Timer { id: peekLeave; interval: Theme.hoverLeaveMs; onTriggered: if (mv.hoverIndex < 0 && !peek.hovered) mv.peekIndex = -1 }

    Item {
        id: head
        width: parent.width
        height: Theme.sp(32)
        Row {
            anchors { left: parent.left; leftMargin: Theme.s1; verticalCenter: parent.verticalCenter }
            spacing: Theme.s2
            Repeater {
                model: Dates.monthYearParts(mv.month)
                Label {
                    required property var modelData
                    text: modelData.text
                    size: Theme.tTitle3
                    weight: modelData.year ? Theme.wRegular : Theme.wSemibold
                    color: modelData.year ? Theme.textSecondary : Theme.textPrimary
                }
            }
        }
        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: Theme.s1
            Repeater {
                model: [{ g: "caret-left", d: -1, n: "Previous month" }, { g: "caret-right", d: 1, n: "Next month" }]
                Rectangle {
                    id: nav
                    required property var modelData
                    width: Theme.sp(32); height: width; radius: width / 2
                    color: navArea.pressed ? Theme.wash(3) : navArea.containsMouse ? Theme.wash(2) : "transparent"
                    scale: navArea.pressed ? Theme.pressScaleSmall : 1
                    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                    Behavior on scale { NumberAnimation { duration: navArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    Icon { anchors.centerIn: parent; color: Theme.textSecondary; name: nav.modelData.g; size: Theme.sp(Theme.glyphS) }
                    MouseArea { id: navArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: mv.turn(nav.modelData.d) }
                    Tip { text: nav.modelData.n + (nav.modelData.d < 0 ? " · PgUp" : " · PgDn"); shown: navArea.containsMouse }
                    Accessible.role: Accessible.Button
                    Accessible.name: nav.modelData.n
                    Accessible.onPressAction: mv.turn(nav.modelData.d)
                }
            }
        }
    }

    Row {
        id: names
        y: head.height + Theme.s2
        Repeater {
            model: Dates.weekOrder()
            Label {
                required property int modelData
                required property int index
                width: mv.cellW
                horizontalAlignment: Text.AlignHCenter
                text: Dates.weekdayNames()[index]
                size: Theme.tFootnote
                weight: Theme.wMedium
                color: Dates.isWeekend(modelData) ? Theme.textTertiary : Theme.textSecondary
            }
        }
    }

    Grid {
        id: grid
        y: names.y + names.height + Theme.s1
        columns: 7
        Repeater {
            model: mv.days
            Item {
                id: day
                required property var modelData
                required property int index
                readonly property bool inMonth: modelData.getMonth() === mv.month.getMonth()
                readonly property bool isToday: G.sameDay(modelData, mv.today)
                readonly property bool isSel: index === mv.selIndex
                readonly property int count: mv.counts[index] || 0
                readonly property var mark: G.marks(count)
                readonly property bool hot: dayArea.containsMouse
                width: mv.cellW
                height: mv.cellH
                Rectangle {
                    id: discBg
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Theme.s1 / 2
                    width: mv.disc; height: width; radius: width / 2
                    color: day.isToday ? Theme.accentFill
                         : day.isSel ? Theme.wash(3)
                         : day.hot ? Theme.wash(1) : "transparent"
                    scale: dayArea.pressed ? Theme.pressScaleSmall : 1
                    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                    Behavior on scale { NumberAnimation { duration: dayArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    FocusRing { focusOf: null; cursor: day.isSel && mv.keyFocus }
                    Label {
                        anchors.centerIn: parent
                        text: day.modelData.getDate()
                        rounded: true
                        tabular: true
                        size: Theme.tBody
                        weight: day.isToday || day.isSel ? Theme.wSemibold : Theme.wRegular
                        color: day.isToday ? Theme.contrastInk(Theme.accentFill) : !day.inMonth ? Theme.textTertiary : Theme.textPrimary
                    }
                }
                Row {
                    visible: day.mark.dots > 0
                    anchors { horizontalCenter: parent.horizontalCenter; top: discBg.bottom; topMargin: Theme.s1 / 2 }
                    spacing: Theme.s1 / 2 + 1
                    Repeater {
                        model: day.mark.dots
                        Rectangle {
                            required property int index
                            readonly property var ev: G.eventsOn(mv.events, day.modelData)[index]
                            width: Theme.sp(5); height: width; radius: width / 2
                            color: !day.inMonth ? Theme.textTertiary : ev ? mv.toneColor(G.tone(ev, mv.now.getTime())) : Theme.textSecondary
                        }
                    }
                }
                Label {
                    visible: day.mark.count !== ""
                    anchors { horizontalCenter: parent.horizontalCenter; top: discBg.bottom; topMargin: -Theme.s1 / 2 }
                    text: day.mark.count
                    size: Theme.tCaption
                    weight: Theme.wSemibold
                    tabular: true
                    color: day.inMonth ? Theme.textSecondary : Theme.textTertiary
                }
                MouseArea {
                    id: dayArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onContainsMouseChanged: {
                        if (containsMouse) mv.hoverIndex = day.index;
                        else if (mv.hoverIndex === day.index) mv.hoverIndex = -1;
                    }
                    onClicked: { mv.peekIndex = -1; peekWait.stop(); mv.chose(day.modelData); }
                }
                Accessible.role: Accessible.Cell
                Accessible.name: Dates.longDate(day.modelData) + (day.isToday ? ", today" : "")
                Accessible.description: day.count > 0 ? day.count + (day.count === 1 ? " event" : " events") : ""
                Accessible.selected: day.isSel
                Accessible.onPressAction: mv.chose(day.modelData)
            }
        }
    }

    DayPeek {
        id: peek
        z: 10
        readonly property int at: mv.shownPeek
        readonly property int rowOf: at >= 0 ? Math.floor(at / 7) : 0
        readonly property int colOf: at >= 0 ? at % 7 : 0
        shown: at >= 0
        day: at >= 0 ? mv.days[at] : mv.selected
        now: mv.now
        events: at >= 0 ? G.eventsOn(mv.events, mv.days[at]) : []
        width: Math.min(mv.width, Theme.sp(240))
        x: Math.max(0, Math.min(mv.width - width, mv.cellW * (colOf + 0.5) - width / 2))
        below: rowOf < 3
        y: below ? grid.y + (rowOf + 1) * mv.cellH : grid.y + rowOf * mv.cellH - height
        onHoveredChanged: if (!hovered && mv.hoverIndex < 0) peekLeave.restart()
        onExpandDay: d => mv.chose(d)
    }
}
