// The clock's panel, grown out of the island's clock: Calendar · Timers ·
// Alarms · Reminders (Ctrl+Tab, Ctrl+Shift+Tab or Alt+1–4). The calendar is a month at a
// time, today a white disc; ←→ day, ↑↓ week, PgUp/PgDn (or [ ]) month, T today.
//
//   October 2026                          ‹  ›
//   Mon Tue Wed Thu Fri Sat Sun        (the locale's order and first day)
//    28  29  30   1   2   3   4
//   …
//   Thursday, October 29 · Week 44     (dates through config/Dates)
import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services

FocusScope {
    id: cal
    focus: true
    Accessible.role: Accessible.Table
    Accessible.name: "Calendar"
    Accessible.description: Qt.formatDate(cal.selected, "dddd d MMMM yyyy")

    property date today: new Date()
    // The island's clock lands here (IslandBar's flyer); IslandBar keeps it ticking.
    property date now: new Date()
    // On the minute, while it shows (the clock and what's "now" froze while open).
    Timer {
        running: cal.visible
        interval: 60000 - (Date.now() % 60000) + 50
        onTriggered: { cal.now = new Date(); interval = 60000 - (Date.now() % 60000) + 50; restart(); }
    }
    readonly property Item clockItem: calClock
    property bool clockHidden: false
    property date selected: today
    // The month shown: its first day.
    property date month: new Date(today.getFullYear(), today.getMonth(), 1)

    readonly property int cell: Theme.sp(40)
    implicitWidth: Math.max(cell * 7 + 44, Theme.sp(430))
    readonly property real innerW: width - 44
    readonly property real cellW: innerW / 7

    readonly property var tabs: ["calendar", "timers", "alarms", "reminders"]
    property string tab: "calendar"
    readonly property bool holdOpen: tab !== "calendar"
    readonly property var plainTimers: Timers.timers.filter(t => !t.pomo)
    readonly property var tabOptions: [
        { id: "calendar", label: "Calendar" },
        { id: "timers", label: "Timers", badge: Timers.timers.length },
        { id: "alarms", label: "Alarms", badge: Alarms.items.length, alert: Alarms.ringing !== null },
        { id: "reminders", label: "Reminders", badge: Reminders.items.length }
    ]
    function nextTab(cur, d) {
        const i = tabs.indexOf(cur);
        return tabs[((i < 0 ? 0 : i) + d + tabs.length) % tabs.length];
    }
    function pick(t) {
        if (tabs.indexOf(t) < 0 || t === tab) return;
        tab = t;
        swap.replay(0);
        Qt.callLater(focusTab);
    }
    function takeIslandTab() {
        if (Island.calendarTab === "") return;
        const t = Island.calendarTab;
        Island.calendarTab = "";
        pick(t);
    }
    Connections {
        target: Island
        function onCalendarTabChanged() { cal.takeIslandTab(); }
    }
    Component.onCompleted: takeIslandTab()
    function focusTab() {
        const f = ({ timers: timerField, alarms: alarmField, reminders: remindField })[tab];
        if (f) f.take();
        else cal.forceActiveFocus();
    }
    Spring { id: swap; tier: Theme.springModerate; epsilon: 0.002; target: 1; value: 1 }

    readonly property var presets: [{ secs: 300, label: "5 min" }, { secs: 600, label: "10 min" }, { secs: 900, label: "15 min" }, { secs: 1500, label: "25 min" }, { secs: 2700, label: "45 min" }]
    function timerSpec(input) {
        const m = /^\s*((?:\d+(?:\.\d+)?\s*(?:hours?|hrs?|h|minutes?|mins?|min|m|seconds?|secs?|sec|s)(?=\d|\s|$)\s*)+|\d+:\d{1,2}|\d+(?:\.\d+)?)(?:\s+(.*))?$/i.exec(String(input || ""));
        if (!m) return null;
        const secs = Timers.parse(m[1].trim());
        return secs > 0 ? { secs: secs, name: (m[2] || "").trim() } : null;
    }
    function startTimer() {
        const t = timerSpec(timerField.text);
        if (!t) return;
        Timers.start(t.secs, t.name);
        timerField.clear();
    }
    function addAlarm() {
        if (Alarms.add(alarmField.text)) alarmField.clear();
    }
    function addReminder() {
        if (Reminders.add(remindField.text)) remindField.clear();
    }
    // As tall as it needs, up to what the island gives; past that (a large
    // Text size, a long day) it scrolls, with the shell's fade.
    readonly property real ceiling: Math.min(Theme.panelMaxH, Theme.screenSize(Screen, "height", 1080) - 64)
    implicitHeight: Math.min(col.implicitHeight + 40, ceiling)

    function sameDay(a, b) { return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate(); }
    function addDays(d, n) { return new Date(d.getFullYear(), d.getMonth(), d.getDate() + n); }
    function select(d) {
        selected = d;
        if (d.getMonth() !== month.getMonth() || d.getFullYear() !== month.getFullYear())
            month = new Date(d.getFullYear(), d.getMonth(), 1);
    }
    function shiftMonth(n) {
        month = new Date(month.getFullYear(), month.getMonth() + n, 1);
        const last = new Date(month.getFullYear(), month.getMonth() + 1, 0).getDate();
        selected = new Date(month.getFullYear(), month.getMonth(), Math.min(selected.getDate(), last));
    }
    // ISO week number.
    function week(d) {
        const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
        const day = t.getUTCDay() || 7;
        t.setUTCDate(t.getUTCDate() + 4 - day);
        const y0 = new Date(Date.UTC(t.getUTCFullYear(), 0, 1));
        return Math.ceil(((t - y0) / 86400000 + 1) / 7);
    }
    // The 42 days on the grid, from the locale's first day of the week.
    readonly property var days: {
        const lead = Dates.lead(month);
        const start = addDays(month, -lead);
        const out = [];
        for (let i = 0; i < 42; i++) out.push(addDays(start, i));
        return out;
    }

    Keys.onPressed: event => {
        Island.noteKey();
        const k = event.key;
        const ctrl = !!(event.modifiers & Qt.ControlModifier);
        if (ctrl && (k === Qt.Key_Backtab || (k === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier)))) pick(nextTab(tab, -1));
        else if (ctrl && k === Qt.Key_Tab) pick(nextTab(tab, 1));
        else if (k === Qt.Key_Tab || k === Qt.Key_Backtab) return;
        else if ((event.modifiers & Qt.AltModifier) && k >= Qt.Key_1 && k <= Qt.Key_4) pick(tabs[k - Qt.Key_1]);
        else if (tab !== "calendar") return;
        else if (k === Qt.Key_Left) select(addDays(selected, -1));
        else if (k === Qt.Key_Right) select(addDays(selected, 1));
        else if (k === Qt.Key_Up) select(addDays(selected, -7));
        else if (k === Qt.Key_Down) select(addDays(selected, 7));
        else if (k === Qt.Key_PageUp || k === Qt.Key_BracketLeft) shiftMonth(-1);
        else if (k === Qt.Key_PageDown || k === Qt.Key_BracketRight) shiftMonth(1);
        else if (k === Qt.Key_T) select(today);
        else return;
        event.accepted = true;
    }

    ScrollFade { flickable: calFlick }
    ScrollHint { flickable: calFlick; anchors { right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: 4 } }
    Flickable {
        id: calFlick
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: col.implicitHeight + 40
        interactive: contentHeight > height + 1
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: col
            x: 22; y: 20
            spacing: 10

            Row {
                spacing: 10
                IslandClock {
                    id: calClock
                    opacity: cal.clockHidden ? 0 : 1   // not visible: the Row would close up under the flying clock
                    now: cal.now; size: Theme.tClock
                    rounded: false; weight: Theme.wMedium
                    color: Theme.clockInk
                    anchors.verticalCenter: parent.verticalCenter
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Dates.longDate(cal.now)
                    size: Theme.tBody; weight: Theme.wMedium
                    color: Theme.textTertiary
                }
            }

            Segmented {
                id: tabStrip
                width: cal.innerW
                options: cal.tabOptions
                current: cal.tab
                onPicked: id => cal.pick(id)
            }

            Column {
                id: calPage
                visible: cal.tab === "calendar"
                spacing: 10
                opacity: Math.min(1, swap.value)
                transform: Translate { y: (1 - Math.min(1, swap.value)) * Theme.s2 }

                Item {
                    width: cal.innerW
                    height: Theme.sp(30)
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 7
                        // Month and year in the locale's order (2026年 11月 in Japanese);
                        // the month carries the weight, the year recedes.
                        Repeater {
                            model: Dates.monthYearParts(cal.month)
                            Label {
                                required property var modelData
                                text: modelData.text; size: Theme.tTitle2
                                weight: modelData.year ? Theme.wRegular : Theme.wSemibold
                                color: modelData.year ? Theme.textTertiary : Theme.textPrimary
                            }
                        }
                    }
                    Row {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: 4
                        Repeater {
                            model: [{ g: "caret-left", d: -1 }, { g: "caret-right", d: 1 }]
                            Rectangle {
                                id: nav
                                required property var modelData
                                width: Theme.sp(28); height: width; radius: width / 2
                                color: navArea.containsMouse ? Theme.pillHover : "transparent"
                                scale: navArea.pressed ? Theme.pressScaleSmall : 1
                                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                                Behavior on scale { NumberAnimation { duration: navArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                                Icon { anchors.centerIn: parent; color: Theme.textSecondary; nerd: nav.modelData.g; size: Theme.sp(Theme.glyphS) }
                                MouseArea { id: navArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: cal.shiftMonth(nav.modelData.d) }
                                Accessible.role: Accessible.Button
                                Accessible.name: nav.modelData.d < 0 ? "Previous month" : "Next month"
                                Accessible.onPressAction: cal.shiftMonth(nav.modelData.d)
                            }
                        }
                    }
                }

                Row {
                    Repeater {
                        model: Dates.weekOrder()
                        Label {
                            required property int modelData
                            required property int index
                            width: cal.cellW
                            horizontalAlignment: Text.AlignHCenter
                            text: Dates.weekdayNames()[index]
                            size: Theme.tFootnote
                            weight: Theme.wMedium
                            color: Dates.isWeekend(modelData) ? Theme.textTertiary : Theme.textSecondary
                        }
                    }
                }

                Grid {
                    columns: 7
                    Repeater {
                        model: cal.days
                        Item {
                            id: day
                            required property var modelData
                            readonly property bool inMonth: modelData.getMonth() === cal.month.getMonth()
                            readonly property bool isToday: cal.sameDay(modelData, cal.today)
                            readonly property bool isSel: cal.sameDay(modelData, cal.selected)
                            width: cal.cellW; height: cal.cell - 6
                            Rectangle {
                                anchors.centerIn: parent
                                width: Theme.sp(32); height: width; radius: width / 2
                                color: day.isToday ? "white" : dayArea.containsMouse ? Theme.pill : "transparent"
                                border.width: day.isSel && !day.isToday ? 1.5 : 0
                                border.color: Qt.rgba(1, 1, 1, 0.55)
                                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                                FocusRing { focusOf: cal; cursor: day.isSel && day.Window.activeFocusItem === cal }
                            }
                            Label {
                                anchors.centerIn: parent
                                text: day.modelData.getDate()
                                rounded: true
                                size: Theme.tBody
                                weight: day.isToday ? Theme.wSemibold : Theme.wRegular
                                color: day.isToday ? Theme.inkOnLight : !day.inMonth ? Theme.textTertiary : Theme.textPrimary   // another month's days: tertiary (at 38 % white they read 3.6:1)
                                tabular: true
                            }
                            // Something on that day: a small dot under the number.
                            Rectangle {
                                visible: Calendar.events.length > 0 && Calendar.eventsOn(day.modelData).length > 0
                                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 1 }
                                width: 4; height: 4; radius: 2
                                color: day.inMonth ? Theme.textSecondary : Theme.wash(5)
                            }
                            MouseArea { id: dayArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: cal.select(day.modelData) }
                            Accessible.role: Accessible.Cell
                            Accessible.name: Dates.longDate(day.modelData) + (day.isToday ? ", today" : "")
                            Accessible.description: Calendar.events.length > 0 && Calendar.eventsOn(day.modelData).length > 0 ? Calendar.eventsOn(day.modelData).length + (Calendar.eventsOn(day.modelData).length === 1 ? " event" : " events") : ""
                            Accessible.selected: day.isSel
                            Accessible.onPressAction: cal.select(day.modelData)
                        }
                    }
                }

                Rectangle { width: cal.innerW; height: 1; color: Theme.wash(2) }

                Item {
                    width: cal.innerW
                    height: Theme.sp(22)
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Dates.longDate(cal.selected)     // the header's shape
                        size: Theme.tBody
                        weight: Theme.wMedium
                    }
                    Label {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: (cal.sameDay(cal.selected, cal.today) ? "Today · " : "") + "Week " + cal.week(cal.selected)
                        size: Theme.tFootnote
                        color: Theme.textTertiary
                    }
                }

                // ── That day's events (services/Calendar) ────────────────────────
                Column {
                    width: cal.innerW
                    spacing: 8
                    readonly property var dayEvents: Calendar.eventsOn(cal.selected)
                    SkeletonRows {
                        visible: Calendar.configured && !Calendar.read && parent.dayEvents.length === 0
                        width: parent.width
                        count: 2
                        rowH: Theme.sp(40)
                        mark: 0
                        inset: 0
                        lines: [Theme.sp(150), Theme.sp(90)]
                    }
                    Label {
                        visible: Calendar.configured && Calendar.read && parent.dayEvents.length === 0
                        text: "No events"
                        size: Theme.tFootnote; color: Theme.textTertiary
                    }
                    Ui.EmptyState {
                        visible: !Calendar.configured
                        width: parent.width
                        glyph: "calendar-blank"
                        title: "No calendars yet"
                        body: "Add one: paste an iCal link or the path of an .ics file, one per line."
                        actionLabel: "Add a calendar"
                        onActionTriggered: { Apps.run(["sh", "-c", 'mkdir -p "$(dirname "$1")" && touch "$1" && xdg-open "$1"', "sh", Calendar.listPath]); Island.close(); }
                    }
                    // As many as the island has room for: five, fewer as the text grows;
                    // the rest as "+N more".
                    readonly property int fits: Theme.textScale >= 1.5 ? 1 : Theme.textScale > 1 ? 3 : 5
                    Repeater {
                        model: parent.dayEvents.slice(0, parent.fits)
                        Row {
                            id: evRow
                            required property var modelData
                            // The panel's clock (it was the real one: a day you were looking
                            // at ahead read as past). Past: quieter in colour, not faded (a
                            // faded time line fell under 3:1).
                            readonly property bool past: modelData.end < cal.now.getTime()
                            readonly property bool onNow: modelData.start <= cal.now.getTime() && !past
                            spacing: 10
                            Rectangle { width: 3; height: evCol.implicitHeight; radius: 1.5; color: evRow.onNow ? Theme.green : evRow.past ? Theme.textTertiary : Theme.textSecondary }
                            Column {
                                id: evCol
                                width: cal.innerW - 13
                                spacing: 1
                                Label {
                                    width: parent.width; elide: Text.ElideRight
                                    wrapMode: Text.Wrap; maximumLineCount: 2
                                    text: evRow.modelData.title; size: Theme.tBody; weight: Theme.wMedium
                                    color: evRow.past ? Theme.textTertiary : Theme.textPrimary
                                }
                                Label {
                                    width: parent.width; elide: Text.ElideRight
                                    text: Calendar.timeOf(evRow.modelData) + (evRow.modelData.location ? " · " + evRow.modelData.location : "")
                                    size: Theme.tFootnote; color: Theme.textTertiary
                                }
                            }
                        }
                    }
                    Label {
                        visible: parent.dayEvents.length > parent.fits
                        text: "+" + (parent.dayEvents.length - parent.fits) + " more"
                        size: Theme.tFootnote; color: Theme.textTertiary
                    }
                }
            }

            Column {
                id: timersPage
                visible: cal.tab === "timers"
                width: cal.innerW
                spacing: Theme.s3
                opacity: Math.min(1, swap.value)
                transform: Translate { y: (1 - Math.min(1, swap.value)) * Theme.s2 }

                Row {
                    spacing: Theme.s2
                    Repeater {
                        model: cal.presets
                        Rectangle {
                            id: preset
                            required property var modelData
                            width: (cal.innerW - Theme.s2 * (cal.presets.length - 1)) / cal.presets.length
                            height: Theme.sp(34)
                            radius: Theme.r2
                            color: presetArea.containsMouse ? Theme.wash(3) : Theme.wash(1)
                            border.width: 1
                            border.color: Theme.edge(1)
                            scale: presetArea.pressed ? Theme.pressScale : 1
                            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                            Behavior on scale { NumberAnimation { duration: presetArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                            Label {
                                anchors.centerIn: parent
                                text: preset.modelData.label
                                size: Theme.tSub
                                weight: Theme.wMedium
                                tabular: true
                            }
                            MouseArea { id: presetArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Timers.start(preset.modelData.secs, "") }
                            activeFocusOnTab: true
                            Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { if (!e.isAutoRepeat) Timers.start(preset.modelData.secs, ""); e.accepted = true; } }
                            FocusRing { cornerRadius: parent.radius }
                            Accessible.role: Accessible.Button
                            Accessible.name: "Start a " + preset.modelData.label + " timer"
                            Accessible.onPressAction: Timers.start(preset.modelData.secs, "")
                        }
                    }
                }

                Column {
                    width: cal.innerW
                    spacing: Theme.s1
                    Row {
                        spacing: Theme.s2
                        Ui.Field {
                            id: timerField
                            width: cal.innerW - timerGo.width - Theme.s2
                            placeholder: "12m tea, 1h30m or 1:30"
                            name: "Timer length and name"
                            onAccepted: cal.startTimer()
                            takesEscape: true
                            onEscaped: { if (text !== "") clear(); else Island.back(); }
                        }
                        Ui.Button {
                            id: timerGo
                            text: "Start"
                            enabled: cal.timerSpec(timerField.text) !== null
                            onClicked: cal.startTimer()
                        }
                    }
                    Label {
                        readonly property var spec: cal.timerSpec(timerField.text)
                        visible: timerField.text.trim() !== ""
                        width: cal.innerW
                        elide: Text.ElideRight
                        text: spec ? Timers.label(spec.secs) + (spec.name ? " · " + spec.name : "") : "Type a length: 10m, 1h30m, 90s or 1:30"
                        size: Theme.tFootnote
                        color: spec ? Theme.textSecondary : Theme.textTertiary
                    }
                }

                Rectangle {
                    width: cal.innerW
                    height: Theme.sp(56)
                    radius: Theme.r3
                    color: Timers.pomo ? Qt.alpha(Theme.accent, Theme.tintChip) : Theme.wash(1)
                    border.width: 1
                    border.color: Theme.edge(1)
                    Icon {
                        id: pomoIcon
                        x: Theme.s3
                        anchors.verticalCenter: parent.verticalCenter
                        name: "timer"
                        style: Timers.pomo ? "fill" : "auto"
                        size: Theme.sp(Theme.glyphM)
                        color: Timers.pomo ? Theme.accent : Theme.textSecondary
                    }
                    Column {
                        anchors { left: pomoIcon.right; leftMargin: Theme.s3; right: pomoGo.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                        Label {
                            width: parent.width
                            elide: Text.ElideRight
                            text: Timers.pomo ? Timers.pomo.label : "Pomodoro"
                            size: Theme.tBody
                            weight: Theme.wMedium
                        }
                        Label {
                            width: parent.width
                            elide: Text.ElideRight
                            text: Timers.pomo ? Timers.clock(Timers.remaining(Timers.pomo)) + " left · round " + Timers.pomo.pomo.round + " of 4" : "25 min focus · 5 min break × 4"
                            size: Theme.tFootnote
                            color: Theme.textTertiary
                            tabular: true
                        }
                    }
                    Ui.Button {
                        id: pomoGo
                        anchors { right: parent.right; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                        text: Timers.pomo ? "Stop" : "Start"
                        onClicked: { if (Timers.pomo) Timers.stopPomo(); else Timers.startPomo(); }
                    }
                }

                Label {
                    visible: cal.plainTimers.length === 0
                    text: "No timers running"
                    size: Theme.tFootnote
                    color: Theme.textTertiary
                }
                Repeater {
                    model: cal.plainTimers
                    Item {
                        id: timerRow
                        required property var modelData
                        width: cal.innerW
                        height: Theme.sp(44)
                        Column {
                            anchors { left: parent.left; right: timerLeft.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                            spacing: Theme.s1
                            Label {
                                width: parent.width
                                elide: Text.ElideRight
                                text: timerRow.modelData.label
                                size: Theme.tBody
                                weight: Theme.wMedium
                            }
                            Rectangle {
                                width: parent.width
                                height: 3
                                radius: 1.5
                                color: Theme.wash(2)
                                Rectangle {
                                    width: parent.width * Timers.fraction(timerRow.modelData)
                                    height: parent.height
                                    radius: parent.radius
                                    color: Theme.accent
                                }
                            }
                        }
                        Label {
                            id: timerLeft
                            anchors { right: timerX.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                            text: Timers.clock(Timers.remaining(timerRow.modelData))
                            size: Theme.tTitle3
                            weight: Theme.wMedium
                            tabular: true
                        }
                        Ui.Button {
                            id: timerX
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            kind: "quiet"
                            icon: "x"
                            label: "Cancel " + timerRow.modelData.label
                            onClicked: Timers.cancel(timerRow.modelData.id)
                        }
                    }
                }
            }

            Column {
                id: alarmsPage
                visible: cal.tab === "alarms"
                width: cal.innerW
                spacing: Theme.s3
                opacity: Math.min(1, swap.value)
                transform: Translate { y: (1 - Math.min(1, swap.value)) * Theme.s2 }

                Rectangle {
                    visible: Alarms.ringing !== null
                    width: cal.innerW
                    height: Theme.sp(56)
                    radius: Theme.r3
                    color: Qt.alpha(Theme.orange, Theme.tintNotice)
                    border.width: 1
                    border.color: Qt.alpha(Theme.orange, 0.4)
                    Icon {
                        id: ringIcon
                        x: Theme.s3
                        anchors.verticalCenter: parent.verticalCenter
                        name: "alarm"
                        style: "fill"
                        size: Theme.sp(Theme.glyphM)
                        color: Theme.orange
                    }
                    Label {
                        anchors { left: ringIcon.right; leftMargin: Theme.s3; right: ringBtns.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                        elide: Text.ElideRight
                        text: Alarms.ringing ? Alarms.ringing.label + " · ringing" : ""
                        size: Theme.tBody
                        weight: Theme.wMedium
                    }
                    Row {
                        id: ringBtns
                        anchors { right: parent.right; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                        spacing: Theme.s2
                        Ui.Button { kind: "quiet"; text: "Snooze"; onClicked: Alarms.snooze(9) }
                        Ui.Button {
                            id: ringStop
                            primary: true; text: "Stop"; onClicked: Alarms.stop()
                            readonly property bool ringingHere: Alarms.ringing !== null && cal.tab === "alarms"
                            onRingingHereChanged: if (ringingHere) Qt.callLater(() => ringStop.forceActiveFocus(Qt.TabFocusReason))
                            Component.onCompleted: if (ringingHere) Qt.callLater(() => ringStop.forceActiveFocus(Qt.TabFocusReason))
                        }
                    }
                }

                Column {
                    width: cal.innerW
                    spacing: Theme.s1
                    Row {
                        spacing: Theme.s2
                        Ui.Field {
                            id: alarmField
                            width: cal.innerW - alarmGo.width - Theme.s2
                            placeholder: "7:30 gym or 6am"
                            name: "Alarm time and name"
                            onAccepted: cal.addAlarm()
                            takesEscape: true
                            onEscaped: { if (text !== "") clear(); else Island.back(); }
                        }
                        Ui.Button {
                            id: alarmGo
                            text: "Add"
                            enabled: Alarms.parse(alarmField.text) !== null
                            onClicked: cal.addAlarm()
                        }
                    }
                    Label {
                        readonly property var spec: Alarms.parse(alarmField.text)
                        visible: alarmField.text.trim() !== ""
                        width: cal.innerW
                        elide: Text.ElideRight
                        text: spec ? "Rings " + Dates.weekdayTime(spec.at) + (spec.label !== "Alarm" ? " · " + spec.label : "") : "Type a time: 7:30, 6am or 18:05"
                        size: Theme.tFootnote
                        color: spec ? Theme.textSecondary : Theme.textTertiary
                    }
                }

                Label {
                    visible: Alarms.items.length === 0
                    text: "No alarms set"
                    size: Theme.tFootnote
                    color: Theme.textTertiary
                }
                Repeater {
                    model: Alarms.items
                    Item {
                        id: alarmRow
                        required property var modelData
                        width: cal.innerW
                        height: Theme.sp(44)
                        Label {
                            id: alarmTime
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            text: Dates.time(alarmRow.modelData.at)
                            size: Theme.tTitle3
                            weight: Theme.wMedium
                            tabular: true
                        }
                        Column {
                            anchors { left: alarmTime.right; leftMargin: Theme.s3; right: alarmX.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                            Label {
                                width: parent.width
                                elide: Text.ElideRight
                                text: alarmRow.modelData.label
                                size: Theme.tBody
                                weight: Theme.wMedium
                            }
                            Label {
                                width: parent.width
                                elide: Text.ElideRight
                                text: Dates.weekdayTime(alarmRow.modelData.at)
                                size: Theme.tFootnote
                                color: Theme.textTertiary
                            }
                        }
                        Ui.Button {
                            id: alarmX
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            kind: "quiet"
                            icon: "trash"
                            label: "Remove the " + Dates.time(alarmRow.modelData.at) + " alarm"
                            onClicked: Alarms.cancel(alarmRow.modelData.id)
                        }
                    }
                }
                Label {
                    width: cal.innerW
                    wrapMode: Text.Wrap
                    text: Alarms.canWake ? "Wakes the laptop from sleep" : "Rings while awake · run kuwai setup for sleep wake"
                    size: Theme.tCaption
                    color: Theme.textTertiary
                }
            }

            Column {
                id: remindersPage
                visible: cal.tab === "reminders"
                width: cal.innerW
                spacing: Theme.s3
                opacity: Math.min(1, swap.value)
                transform: Translate { y: (1 - Math.min(1, swap.value)) * Theme.s2 }

                Column {
                    width: cal.innerW
                    spacing: Theme.s1
                    Row {
                        spacing: Theme.s2
                        Ui.Field {
                            id: remindField
                            width: cal.innerW - remindGo.width - Theme.s2
                            placeholder: "in 20m stretch, tomorrow 9am dentist"
                            name: "Reminder, with when"
                            onAccepted: cal.addReminder()
                            takesEscape: true
                            onEscaped: { if (text !== "") clear(); else Island.back(); }
                        }
                        Ui.Button {
                            id: remindGo
                            text: "Add"
                            enabled: Reminders.parse(remindField.text) !== null
                            onClicked: cal.addReminder()
                        }
                    }
                    Label {
                        readonly property var spec: Reminders.parse(remindField.text)
                        visible: remindField.text.trim() !== ""
                        width: cal.innerW
                        elide: Text.ElideRight
                        text: spec ? spec.text + " · " + Reminders.when(spec.at) : "Say when: in 20m, at 5, 5pm or tomorrow 9am"
                        size: Theme.tFootnote
                        color: spec ? Theme.textSecondary : Theme.textTertiary
                    }
                }

                Label {
                    visible: Reminders.items.length === 0
                    text: "Nothing to be reminded of"
                    size: Theme.tFootnote
                    color: Theme.textTertiary
                }
                Repeater {
                    model: Reminders.items
                    Item {
                        id: remindRow
                        required property var modelData
                        readonly property bool due: modelData.at <= cal.now.getTime()
                        width: cal.innerW
                        height: Math.max(Theme.sp(44), remindText.implicitHeight + Theme.s2)
                        Column {
                            id: remindText
                            anchors { left: parent.left; right: remindBtns.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                            Label {
                                width: parent.width
                                elide: Text.ElideRight
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                text: remindRow.modelData.text
                                size: Theme.tBody
                                weight: Theme.wMedium
                            }
                            Label {
                                width: parent.width
                                elide: Text.ElideRight
                                text: (remindRow.due ? "Due · " : "") + Reminders.when(remindRow.modelData.at)
                                size: Theme.tFootnote
                                color: remindRow.due ? Theme.orange : Theme.textTertiary
                            }
                        }
                        Row {
                            id: remindBtns
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            Ui.Button {
                                visible: remindRow.due
                                kind: "quiet"
                                text: "Snooze 10 min"
                                size: Theme.tSub
                                onClicked: Reminders.snooze(remindRow.modelData, 10)
                            }
                            Ui.Button {
                                kind: "quiet"
                                icon: remindRow.due ? "check" : "trash"
                                label: (remindRow.due ? "Done: " : "Remove: ") + remindRow.modelData.text
                                onClicked: { if (remindRow.due) Reminders.settle(remindRow.modelData.id); else Reminders.cancel(remindRow.modelData.id); }
                            }
                        }
                    }
                }
            }
        }
    }
}
