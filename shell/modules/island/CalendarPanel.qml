import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/links.mjs" as Links
import "../../services/meeting.mjs" as MeetingLogic
import "../../services/calendarGrid.mjs" as G
import "../../services/calendarSync.mjs" as Sync
import "../../services/keynav.mjs" as Nav

FocusScope {
    id: cal
    focus: true
    Accessible.role: Accessible.Grouping
    Accessible.name: "Calendar"
    Accessible.description: Qt.formatDate(cal.selected, "dddd d MMMM yyyy")

    property date today: new Date()
    property date now: new Date()
    TickListener {
        every: "minute"
        running: cal.visible
        triggeredOnStart: true
        onTriggered: cal.now = new Date()
    }
    readonly property Item clockItem: calClock
    property bool clockHidden: false
    property date selected: today
    property date month: new Date(today.getFullYear(), today.getMonth(), 1)
    property bool keyed: false
    property bool dayExpanded: false
    property int pinPeek: -1
    readonly property bool keyFocus: monthView.activeFocus && (keyed || Island.via === "key")

    readonly property int cell: Theme.sp(44)
    implicitWidth: Math.max(cell * 7 + Theme.s4 * 2, Theme.sp(430))
    readonly property real innerW: width - Theme.s4 * 2
    readonly property real cellW: innerW / 7

    readonly property var tabs: ["calendar", "timers", "alarms", "reminders"]
    property string tab: "calendar"
    readonly property bool holdOpen: tab !== "calendar"
    readonly property var tabOptions: [
        { id: "calendar", label: "Calendar" },
        { id: "timers", label: "Timers", badge: Timers.timers.length },
        { id: "alarms", label: "Alarms", badge: Alarms.armed.length, alert: Alarms.ringing !== null },
        { id: "reminders", label: "Reminders", badge: Reminders.items.length }
    ]
    function nextTab(cur, d) {
        const i = tabs.indexOf(cur);
        return tabs[((i < 0 ? 0 : i) + d + tabs.length) % tabs.length];
    }
    function pick(t, how) {
        if (tabs.indexOf(t) < 0 || t === tab) return;
        tab = t;
        swap.replay(0);
        Qt.callLater(() => focusTab(how));
    }
    function takeIslandTab() {
        if (Island.calendarTab === "") return;
        const t = Island.calendarTab;
        Island.calendarTab = "";
        pick(t, Island.via);
    }
    Connections {
        target: Island
        function onCalendarTabChanged() { cal.takeIslandTab(); }
    }
    Component.onCompleted: takeIslandTab()
    function focusTab(how) {
        const f = ({ timers: timersPage, alarms: alarmsPage, reminders: remindField })[tab];
        if (f) f.take(how === "key" ? Qt.TabFocusReason : Qt.MouseFocusReason);
        else monthView.forceActiveFocus(how === "key" ? Qt.TabFocusReason : Qt.OtherFocusReason);
    }
    Spring { id: swap; tier: Theme.springModerate; epsilon: 0.002; target: 1; value: 1 }

    function addReminder() {
        if (Reminders.add(remindField.text)) remindField.clear();
    }
    readonly property real ceiling: Math.min(Theme.panelMaxH, Theme.screenSize(Screen, "height", 1080) - 64)
    implicitHeight: Math.min(col.implicitHeight + Theme.s4 + Theme.s5, ceiling)

    function sameDay(a, b) { return G.sameDay(a, b); }
    function apply(r) {
        month = r.month;
        selected = r.selected;
        dayExpanded = false;
    }
    function move(how) {
        const day = monthView.selIndex % 7;
        if (how === "weekStart" || how === "weekEnd") select(G.addDays(selected, how === "weekStart" ? -day : 6 - day));
        else step(how);
    }
    function step(how) { apply(G.navigate(how, month, selected, today)); }
    function select(d) { apply(G.selectDay(month, d)); }
    function shiftMonth(n) { apply(G.shiftMonth(month, selected, n)); }
    function week(d) { return G.isoWeek(d); }
    readonly property var keyMoves: ({ [Qt.Key_Left]: "left", [Qt.Key_Right]: "right", [Qt.Key_Up]: "up", [Qt.Key_Down]: "down",
                                       [Qt.Key_PageUp]: "prevMonth", [Qt.Key_BracketLeft]: "prevMonth",
                                       [Qt.Key_PageDown]: "nextMonth", [Qt.Key_BracketRight]: "nextMonth", [Qt.Key_Home]: "weekStart", [Qt.Key_End]: "weekEnd" })
    readonly property var keyMap: ({ home: tab === "calendar" ? monthView : tabStrip, letters: tab === "calendar" ? [{ k: "T", t: "Today", run: () => { keyed = true; move("today"); } }] : [],
        more: (tab === "calendar" ? [{ k: ["PgUp", "PgDn"], t: "Another month" }, { k: ["Home", "End"], t: "The week's first, last day" }] : []).concat([{ k: ["Alt", "1–4"], t: "Calendar, Timers, Alarms, Reminders" }]) })

    Keys.onPressed: event => {
        Island.noteKey();
        const k = event.key;
        const ctrl = !!(event.modifiers & Qt.ControlModifier);
        if (ctrl && (k === Qt.Key_Backtab || (k === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier)))) pick(nextTab(tab, -1), "key");
        else if (ctrl && k === Qt.Key_Tab) pick(nextTab(tab, 1), "key");
        else if (k === Qt.Key_Tab || k === Qt.Key_Backtab) return;
        else if ((event.modifiers & Qt.AltModifier) && k >= Qt.Key_1 && k <= Qt.Key_4) pick(tabs[k - Qt.Key_1], "key");
        else if (tab !== "calendar" || Nav.chorded(event.modifiers) || !keyMoves[k] || !(monthView.activeFocus || cal.Window.activeFocusItem === cal)) return;
        else if (!keyFocus) { keyed = true; monthView.forceActiveFocus(Qt.TabFocusReason); }
        else { keyed = true; move(keyMoves[k]); }
        event.accepted = true;
    }

    ScrollFade { flickable: calFlick }
    ScrollHint { flickable: calFlick; anchors { right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: 4 } }
    Flickable {
        id: calFlick
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: col.implicitHeight + Theme.s4 + Theme.s5
        interactive: contentHeight > height + 1
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: col
            x: Theme.s4; y: Theme.s4
            width: cal.innerW
            spacing: Theme.s3

            Item {
                width: cal.innerW
                height: Math.max(calClock.height, dateLabel.implicitHeight)
                IslandClock {
                    id: calClock
                    opacity: cal.clockHidden ? 0 : 1
                    now: cal.now; size: Theme.tClock
                    rounded: false; weight: Theme.wMedium
                    color: Theme.clockInk
                    anchors.verticalCenter: parent.verticalCenter
                }
                Label {
                    id: dateLabel
                    anchors { left: calClock.right; leftMargin: Theme.s3; right: parent.right; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    text: Dates.longDate(cal.now)
                    size: Theme.tBody; weight: Theme.wMedium
                    color: Theme.textSecondary
                }
            }

            Segmented {
                id: tabStrip
                width: cal.innerW
                options: cal.tabOptions
                current: cal.tab
                onPicked: id => cal.pick(id, "pointer")
            }

            Column {
                id: calPage
                visible: cal.tab === "calendar"
                width: cal.innerW
                spacing: Theme.s3
                opacity: Math.min(1, swap.value)
                transform: Translate { y: (1 - Math.min(1, swap.value)) * Theme.s2 }

                CalendarMonth {
                    id: monthView
                    focus: true
                    activeFocusOnTab: true
                    function keyArrived() { cal.keyed = true; }
                    Accessible.role: Accessible.Table
                    Accessible.name: "Days"
                    Accessible.description: cal.Accessible.description
                    width: cal.innerW
                    month: cal.month
                    selected: cal.selected
                    today: cal.today
                    now: cal.now
                    keyFocus: cal.keyFocus
                    keyPeek: cal.keyed
                    pinPeek: cal.pinPeek
                    onChose: d => { cal.keyed = false; cal.select(d); monthView.forceActiveFocus(Qt.MouseFocusReason); }
                    onTurn: by => cal.shiftMonth(by)
                }

                Rectangle { width: cal.innerW; height: 1; color: Theme.wash(2) }

                Item {
                    width: cal.innerW
                    height: Math.max(dayTitle.implicitHeight, weekLabel.implicitHeight)
                    Label {
                        id: dayTitle
                        readonly property string rel: Dates.relativeDay(cal.selected, cal.now)
                        anchors { left: parent.left; right: weekLabel.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                        elide: Text.ElideRight
                        text: (rel ? rel + " · " : "") + Dates.longDate(cal.selected)
                        size: Theme.tBody
                        weight: Theme.wSemibold
                    }
                    Label {
                        id: weekLabel
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: "Week " + cal.week(cal.selected)
                        size: Theme.tFootnote
                        tabular: true
                        color: Theme.textTertiary
                    }
                }

                Column {
                    id: dayList
                    width: cal.innerW
                    spacing: Theme.s2
                    readonly property var dayEvents: Calendar.eventsOn(cal.selected)
                    readonly property int fits: Theme.textScale >= 1.5 ? 2 : 5
                    readonly property var shownEvents: cal.dayExpanded ? dayEvents : dayEvents.slice(0, fits)
                    Repeater {
                        model: Calendar.troubled
                        Ui.Notice {
                            required property var modelData
                            readonly property var note: Sync.noteOf(modelData)
                            width: dayList.width
                            icon: note.icon
                            title: note.title
                            detail: Calendar.syncing ? "Syncing…" : note.detail
                            tone: note.severe ? Theme.red : Theme.orange
                            action: Calendar.syncing ? "" : "Sync again"
                            onActed: Calendar.retry()
                        }
                    }
                    SkeletonRows {
                        visible: Calendar.configured && !Calendar.read && dayList.dayEvents.length === 0
                        width: parent.width
                        count: 2
                        rowH: Theme.sp(40)
                        mark: 0
                        inset: 0
                        lines: [Theme.sp(150), Theme.sp(90)]
                    }
                    Row {
                        visible: Calendar.configured && Calendar.read && !Calendar.blind && dayList.dayEvents.length === 0
                        spacing: Theme.s2
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "calendar-check"
                            size: Theme.sp(Theme.glyphS)
                            color: Theme.textTertiary
                        }
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            text: G.sameDay(cal.selected, cal.today) ? "Nothing else today" : "Nothing scheduled"
                            size: Theme.tSub
                            color: Theme.textSecondary
                        }
                    }
                    Ui.Notice {
                        visible: !Calendar.configured
                        width: parent.width
                        icon: "calendar-blank"
                        tone: Theme.textSecondary
                        title: "No calendars yet"
                        detail: "Paste iCal links or .ics paths, one per line"
                        action: "Add a calendar"
                        onActed: { Apps.run(["sh", "-c", 'mkdir -p "$(dirname "$1")" && touch "$1" && xdg-open "$1"', "sh", Calendar.listPath]); Island.close(); }
                    }
                    Repeater {
                        model: dayList.shownEvents
                        Row {
                            id: evRow
                            required property var modelData
                            required property int index
                            readonly property string tone: G.tone(modelData, cal.now.getTime())
                            readonly property bool past: tone === "past"
                            spacing: Theme.s3
                            Rectangle {
                                width: 3; height: evCol.implicitHeight; radius: 1.5
                                color: evRow.tone === "now" ? Theme.green : evRow.past ? Theme.textTertiary : evRow.tone === "allDay" ? Theme.textSecondary : Theme.accent
                            }
                            Column {
                                id: evCol
                                width: cal.innerW - 3 - Theme.s3 - (joinCall.visible ? joinCall.width + Theme.s3 : 0)
                                spacing: 1
                                Label {
                                    width: parent.width; elide: Text.ElideRight
                                    wrapMode: Text.Wrap; maximumLineCount: 2
                                    text: evRow.modelData.title; size: Theme.tBody; weight: Theme.wMedium
                                    color: evRow.past ? Theme.textSecondary : Theme.textPrimary
                                }
                                Label {
                                    width: parent.width; elide: Text.ElideRight
                                    text: (evRow.tone === "now" ? "Now · " : "") + Calendar.timeOf(evRow.modelData) + (evRow.modelData.location ? " · " + evRow.modelData.location : "")
                                    size: Theme.tFootnote; color: Theme.textTertiary
                                    tabular: true
                                }
                            }
                            Ui.Button {
                                id: joinCall
                                readonly property string url: MeetingLogic.callLink([evRow.modelData.call, evRow.modelData.location, evRow.modelData.description, evRow.modelData.url].filter(Boolean).join(" "))
                                visible: Links.safeLink(url)
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Join"
                                label: "Join " + evRow.modelData.title
                                agentRef: "calendar/join-" + evRow.index
                                agentUntrusted: true
                                agentHidden: Notifs.sharing
                                icon: "video-camera"
                                onClicked: if (Links.safeLink(url)) Apps.open(url)
                            }
                        }
                    }
                    Ui.Button {
                        visible: !cal.dayExpanded && dayList.dayEvents.length > dayList.fits
                        kind: "quiet"
                        size: Theme.tFootnote
                        text: "+" + (dayList.dayEvents.length - dayList.fits) + " more"
                        label: "Show all " + dayList.dayEvents.length + " events"
                        onClicked: cal.dayExpanded = true
                    }
                }
            }

            CalendarTimers {
                id: timersPage
                visible: cal.tab === "timers"
                width: cal.innerW
                opacity: Math.min(1, swap.value)
                transform: Translate { y: (1 - Math.min(1, swap.value)) * Theme.s2 }
            }

            CalendarAlarms {
                id: alarmsPage
                visible: cal.tab === "alarms"
                shownNow: visible
                width: cal.innerW
                opacity: Math.min(1, swap.value)
                transform: Translate { y: (1 - Math.min(1, swap.value)) * Theme.s2 }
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
                            placeholder: "Call mom tomorrow 5pm"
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
                        text: spec ? spec.text + " · " + Reminders.when(spec.at) : "Try “Walk in 20m” or “Standup Fri 10:30”"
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
