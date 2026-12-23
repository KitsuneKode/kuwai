import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services

FocusScope {
    id: panel
    Accessible.role: Accessible.Grouping
    Accessible.name: Island.titleOf("meeting")
    readonly property bool holdOpen: true
    focus: true

    property string view: Meeting.startView !== "" ? Meeting.startView : (Meeting.active || Meeting.lastId !== "" ? "now" : "past")
    property real now: Date.now()
    property bool noticeMore: false
    readonly property bool deep: Meeting.detailId !== "" && view === "past"
    readonly property real inset: Theme.s4
    readonly property real gutter: Theme.s2
    readonly property bool hasStatus: view === "now" && (Meeting.active || Meeting.lastId !== "")
    readonly property real ceiling: Math.min(Theme.panelMaxH, Theme.screenSize(Screen, "height", 1080) - 64)

    implicitWidth: Theme.panelS
    implicitHeight: Math.round(Math.min(ceiling, header.height + inset * 2 + Theme.s3 + (hasStatus ? status.height + Theme.s3 : 0) + body.implicitHeight))

    TickListener { every: "second"; running: panel.visible && Meeting.active; triggeredOnStart: true; onTriggered: panel.now = Date.now() }

    Component.onCompleted: {
        Meeting.startView = "";
        Meeting.loadList();
    }
    onDeepChanged: {
        if (deep) { Island.innerBack = () => Meeting.closeDetail(); Island.innerBackLabel = "Meetings"; }
        else if (Island.innerBackLabel === "Meetings") { Island.innerBack = null; Island.innerBackLabel = ""; }
    }
    Component.onDestruction: {
        if (Island.innerBackLabel === "Meetings") { Island.innerBack = null; Island.innerBackLabel = ""; }
        Meeting.closeDetail();
    }
    property string returnTo: ""
    function openMeeting(id, byKeys) {
        panel.returnTo = byKeys ? id : "";
        Meeting.show(id);
    }
    function pick(id) {
        if (id === view) return;
        view = id;
        if (id === "past") Meeting.loadList();
    }
    Keys.onPressed: e => {
        if (!(e.modifiers & Qt.AltModifier)) return;
        if (e.key === Qt.Key_1) pick("now");
        else if (e.key === Qt.Key_2) pick("past");
        else return;
        e.accepted = true;
    }

    readonly property var sections: [
        { id: "now", label: "Now", glyph: "waveform" },
        { id: "past", label: "Meetings", glyph: "clock-counter-clockwise" }
    ]
    readonly property string heading: deep ? Meeting.nameOr(Meeting.detail || Meeting.meetings.find(m => m.id === Meeting.detailId))
        : view === "past" ? "Meetings"
        : Meeting.active ? (Meeting.title || "Meeting")
        : Meeting.lastId !== "" ? (Meeting.lastTitle || "Meeting")
        : "Meeting"

    Item {
        id: header
        x: panel.inset; y: panel.inset
        width: panel.width - 2 * panel.inset
        readonly property real line: Math.max(Theme.sp(26), title.implicitHeight)
        readonly property bool stack: width - tabs.width - Theme.s3 < Theme.sp(160)
        readonly property real firstMid: title.y + title.implicitHeight / Math.max(1, title.lineCount) / 2
        height: stack ? line + Theme.s2 + tabs.height : Math.max(line, tabs.height)
        Label {
            id: title
            y: (header.line - implicitHeight) / 2
            width: header.width - (header.stack ? 0 : tabs.width + Theme.s3)
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            text: panel.heading
            size: Theme.tTitle3; weight: Theme.wSemibold
            Accessible.role: Accessible.Heading
            Accessible.name: panel.heading
        }
        SectionChips {
            id: tabs
            x: header.width - width
            y: header.stack ? header.line + Theme.s2 : Math.max(0, header.firstMid - height / 2)
            model: panel.sections
            current: panel.view
            onPicked: id => panel.pick(id)
        }
    }

    Column {
        id: status
        visible: panel.hasStatus
        x: panel.inset
        y: header.y + header.height + Theme.s3
        width: panel.width - 2 * panel.inset
        spacing: Theme.s2

        Item {
            id: statusRow
            width: parent.width
            readonly property bool stack: statusLine.implicitWidth + Theme.s3 + controls.implicitWidth > width
            height: stack ? statusLine.implicitHeight + Theme.s2 + controls.implicitHeight : Math.max(statusLine.implicitHeight, controls.implicitHeight)
            Row {
                id: statusLine
                y: statusRow.stack ? 0 : (statusRow.height - implicitHeight) / 2
                spacing: Theme.s2
                MeetingMark {
                    visible: Meeting.active
                    anchors.verticalCenter: parent.verticalCenter
                    line: true
                    moving: panel.visible
                    now: panel.now
                    timeTone: Theme.textPrimary
                    Accessible.role: Accessible.StaticText
                    Accessible.name: (Meeting.paused ? "Paused at " : "Recording, ") + Meeting.clock(panel.now) + (Meeting.paused ? "" : " so far")
                }
                Label {
                    visible: !Meeting.active
                    anchors.verticalCenter: parent.verticalCenter
                    text: Meeting.summarizing ? "Saved · summarizing…" : "Saved"
                    size: Theme.tBody; weight: Theme.wSemibold
                    color: Theme.green
                }
            }
            Row {
                id: controls
                x: statusRow.stack ? 0 : statusRow.width - implicitWidth
                y: statusRow.stack ? statusLine.implicitHeight + Theme.s2 : (statusRow.height - implicitHeight) / 2
                spacing: Theme.s2
                Ui.Button {
                    visible: Meeting.active
                    height: Theme.sp(28)
                    size: Theme.tFootnote
                    kind: "quiet"
                    enabled: Meeting.phase === "live" || Meeting.phase === "paused"
                    icon: Meeting.paused ? "play" : "pause"
                    text: Meeting.paused ? "Resume" : "Pause"
                    onClicked: Meeting.togglePause()
                }
                Ui.Button {
                    visible: Meeting.active
                    height: Theme.sp(28)
                    size: Theme.tFootnote
                    enabled: Meeting.phase !== "ending"
                    icon: "stop"
                    text: "Stop"
                    onClicked: Meeting.control("stop")
                }
                Ui.Button {
                    visible: !Meeting.active
                    height: Theme.sp(28)
                    size: Theme.tFootnote
                    kind: "quiet"
                    text: "Record another"
                    onClicked: Meeting.start({})
                }
                Ui.Button {
                    visible: !Meeting.active
                    height: Theme.sp(28)
                    size: Theme.tFootnote
                    text: "Open in Meetings"
                    onClicked: { panel.pick("past"); Meeting.show(Meeting.lastId); }
                }
            }
        }

        Row {
            visible: Meeting.active && Meeting.live
            width: parent.width
            spacing: Theme.s3
            Repeater {
                model: ["You", "Call"]
                Row {
                    required property string modelData
                    required property int index
                    readonly property real level: index === 0 ? Meeting.micLevel : Meeting.callLevel
                    visible: level >= 0 || index === 0
                    spacing: Theme.s2
                    Label { anchors.verticalCenter: parent.verticalCenter; text: parent.modelData; size: Theme.tFootnote; color: Theme.textTertiary }
                    Ui.LevelBar {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.sp(72); height: Theme.s1
                        value: Math.max(0, parent.level)
                        glide: false
                    }
                }
            }
        }
    }

    ScrollFade { flickable: sheet }
    ScrollHint { flickable: sheet; inside: true }
    Flickable {
        id: sheet
        x: panel.inset - panel.gutter
        y: (panel.hasStatus ? status.y + status.height : header.y + header.height) + Theme.s3
        width: panel.width - 2 * (panel.inset - panel.gutter)
        height: panel.height - y - panel.inset
        contentWidth: width
        contentHeight: body.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        property bool follow: true
        onMovementEnded: follow = atYEnd
        function reveal(item) {
            follow = false;
            const top = item.mapToItem(body, 0, 0).y;
            contentY = Math.max(0, Math.min(top, contentHeight - height));
        }
        function rest() {
            follow = true;
            toEnd();
        }
        function toEnd() { contentY = follow && panel.view === "now" && Meeting.active ? Math.max(0, contentHeight - height) : Math.min(contentY, Math.max(0, contentHeight - height)); }
        onContentHeightChanged: toEnd()
        onHeightChanged: toEnd()

        Column {
            id: body
            x: panel.gutter
            width: sheet.width - 2 * panel.gutter
            spacing: Theme.s3

            Loader {
                width: parent.width
                active: panel.view === "now"
                visible: active
                sourceComponent: nowView
            }
            Loader {
                width: parent.width
                active: panel.view === "past" && !panel.deep
                visible: active
                sourceComponent: listView
            }
            Loader {
                width: parent.width
                active: panel.deep
                visible: active
                sourceComponent: detailView
            }
        }
    }

    Component {
        id: nowView
        Column {
            width: parent ? parent.width : 0
            spacing: Theme.s3

            Loader { width: parent.width; active: !Meeting.active && Meeting.lastId === ""; visible: active; sourceComponent: idleState }

            Ui.Notice {
                id: consent
                visible: Meeting.notice
                width: parent.width
                tone: Theme.textPrimary
                icon: "info"
                title: Meeting.noticeWords.title
                detail: Meeting.noticeWords.detail
                more: Meeting.noticeText
                moreShown: panel.noticeMore
                action: "OK"
                actionKind: "quiet"
                onActed: Meeting.ackNotice()
                onMoreShownChanged: { panel.noticeMore = moreShown; Qt.callLater(() => moreShown ? sheet.reveal(consent) : sheet.rest()); }
            }
            Ui.Notice {
                visible: Meeting.active && Meeting.trouble !== ""
                width: parent.width
                icon: "microphone-slash"
                title: "Nothing transcribed yet"
                detail: Meeting.trouble
                detailLines: 3
            }
            Label {
                visible: Meeting.active && Meeting.dictating
                width: parent.width
                wrapMode: Text.Wrap
                text: "Your dictation is in this recording too."
                size: Theme.tFootnote
                color: Theme.textSecondary
            }

            Flow {
                visible: Meeting.speakers.length > 0
                width: parent.width
                spacing: Theme.s2
                Repeater {
                    model: Meeting.speakers
                    Ui.Chip {
                        required property var modelData
                        maxWidth: parent.width
                        text: modelData.name + " · " + modelData.lines
                        tone: modelData.you ? Theme.textPrimary : Theme.textSecondary
                    }
                }
            }

            Loader {
                width: parent.width
                active: !Meeting.active && (Meeting.summary !== null || Meeting.summarizing)
                visible: active
                sourceComponent: summaryCard
                onLoaded: { item.summary = Qt.binding(() => Meeting.summary); item.waiting = Qt.binding(() => Meeting.summarizing && !Meeting.summary); }
            }

            Transcript {
                width: parent.width
                segments: Meeting.segments
                hidden: Meeting.sharing
                listening: Meeting.live
            }

        }
    }

    Component {
        id: idleState
        Column {
            width: parent ? parent.width : 0
            spacing: Theme.s3
            Ui.EmptyState {
                visible: Meeting.enabledState === "missing"
                width: parent.width
                icon: "microphone-slash"
                title: "Shuush isn't installed"
                body: "Install Shuush to record and transcribe meetings here."
            }
            Ui.EmptyState {
                visible: Meeting.enabledState === "off"
                width: parent.width
                icon: "microphone"
                title: "Meetings aren't on"
                body: "Turn them on to record calls with transcripts and summaries. Nothing records until you start it."
                actionLabel: "Turn on"
                onActionTriggered: Meeting.turnOn()
            }
            Ui.EmptyState {
                visible: Meeting.enabledState === "restart"
                width: parent.width
                icon: "microphone"
                title: "Restart dictation to finish"
                body: "Restart dictation once you're not using it."
                actionLabel: "Restart dictation"
                onActionTriggered: Meeting.restartVoxtype()
            }
            Ui.EmptyState {
                visible: Meeting.enabledState === "on" || Meeting.enabledState === "unknown"
                width: parent.width
                icon: "microphone"
                title: "Not recording"
                body: "Calls and calendar invites offer to record. Nothing records until you say so."
                actionLabel: "Start recording"
                onActionTriggered: Meeting.start({})
            }
        }
    }

    Component {
        id: listView
        Column {
            width: parent ? parent.width : 0
            spacing: Theme.s1
            Label {
                visible: Meeting.listBusy && !Meeting.listLoaded
                width: parent.width
                wrapMode: Text.Wrap
                text: "Loading your meetings…"
                size: Theme.tFootnote; color: Theme.textTertiary
            }
            SkeletonRows { visible: Meeting.listBusy && !Meeting.listLoaded; width: parent.width; count: 3; lines: [Theme.sp(170), Theme.sp(120)]; trail: Theme.sp(48) }
            Ui.Notice {
                visible: Meeting.listFailed && !Meeting.listBusy && Meeting.enabledState !== "missing"
                width: parent.width
                tone: Theme.red
                icon: "warning"
                title: "Couldn't load your meetings"
                detail: "Nothing was changed."
                detailLines: 3
                action: "Load meetings again"
                onActed: Meeting.loadList()
            }
            Ui.EmptyState {
                visible: Meeting.enabledState === "missing" && !Meeting.listLoaded
                width: parent.width
                icon: "microphone-slash"
                title: "Shuush isn't installed"
                body: "Install Shuush to record and transcribe meetings here."
            }
            Ui.EmptyState {
                visible: Meeting.listLoaded && Meeting.meetings.length === 0
                width: parent.width
                icon: "clock-counter-clockwise"
                title: "No meetings yet"
                body: "Meetings you record appear here with their transcript and summary."
            }
            Repeater {
                id: meetRows
                model: Meeting.meetings
                delegate: Item {
                    id: rowItem
                    required property var modelData
                    required property int index
                    activeFocusOnTab: true
                    Component.onCompleted: if (panel.returnTo !== "" && panel.returnTo === modelData.id) { panel.returnTo = ""; Qt.callLater(() => rowItem.forceActiveFocus(Qt.TabFocusReason)); }
                    Keys.onPressed: e => {
                        const k = e.key;
                        if (k === Qt.Key_Space || k === Qt.Key_Return || k === Qt.Key_Enter) panel.openMeeting(rowItem.modelData.id, true);
                        else if (k === Qt.Key_Down || k === Qt.Key_Up || k === Qt.Key_Home || k === Qt.Key_End) {
                            const to = k === Qt.Key_Home ? 0 : k === Qt.Key_End ? meetRows.count - 1 : rowItem.index + (k === Qt.Key_Down ? 1 : -1);
                            const it = meetRows.itemAt(Math.max(0, Math.min(meetRows.count - 1, to)));
                            if (it) it.forceActiveFocus(Qt.TabFocusReason);
                        } else return;
                        e.accepted = true;
                    }
                    FocusRing { cornerRadius: Theme.r2 }
                    width: parent.width
                    height: row.height
                    Rectangle { anchors.fill: parent; radius: Theme.r2; color: Theme.wash(1); opacity: rowArea.containsMouse ? 1 : 0 }
                    ListRow {
                        id: row
                        width: parent.width
                        title: Meeting.nameOr(rowItem.modelData)
                        sub: Meeting.rowSub(rowItem.modelData, rowItem.modelData.startedAt ? Dates.day(new Date(rowItem.modelData.startedAt)) + (Theme.textScale < 1.5 ? " · " + Dates.time(new Date(rowItem.modelData.startedAt)) : "") : "")
                        stateText: Meeting.length(rowItem.modelData.secs)
                        lead: Icon {
                            anchors.centerIn: parent
                            name: rowItem.modelData.status === "interrupted" ? "warning" : "file-text"
                            size: Theme.glyphM
                            color: rowItem.modelData.status === "interrupted" ? Theme.orange : Theme.textSecondary
                        }
                    }
                    MouseArea {
                        id: rowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: panel.openMeeting(rowItem.modelData.id, false)
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: row.title + ", " + row.sub
                    Accessible.onPressAction: panel.openMeeting(rowItem.modelData.id, false)
                }
            }
        }
    }

    Component {
        id: detailView
        Column {
            id: dv
            width: parent ? parent.width : 0
            spacing: Theme.s3
            readonly property var m: Meeting.detail
            readonly property var row: Meeting.meetings.find(x => x.id === Meeting.detailId) || null
            readonly property real at: m ? m.startedAt : row ? row.startedAt : 0
            readonly property real secs: m ? m.secs : row ? row.secs : 0

            Label {
                width: parent.width
                wrapMode: Text.Wrap
                text: [dv.at ? Dates.day(new Date(dv.at)) + " · " + Dates.time(new Date(dv.at)) : "", Meeting.length(dv.secs), dv.row && dv.row.speakers > 1 ? dv.row.speakers + " speakers" : ""].filter(x => x).join(" · ")
                size: Theme.tFootnote
                color: Theme.textTertiary
            }
            Flow {
                width: parent.width
                spacing: Theme.s2
                Ui.Button {
                    id: copyBtn
                    Component.onCompleted: if (panel.returnTo !== "") Qt.callLater(() => copyBtn.forceActiveFocus(Qt.TabFocusReason))
                    height: Theme.sp(28); size: Theme.tFootnote
                    icon: "copy"; text: Meeting.done === "copied" && Meeting.doneFor === Meeting.detailId ? "Copied" : "Copy"
                    onClicked: Meeting.copy(Meeting.detailId)
                }
                Ui.Button {
                    height: Theme.sp(28); size: Theme.tFootnote
                    icon: "floppy-disk"; text: Meeting.done === "saved" && Meeting.doneFor === Meeting.detailId ? "Saved in Documents" : "Save as Markdown"
                    onClicked: if (Meeting.done === "saved" && Meeting.doneFor === Meeting.detailId) Meeting.openSaved(); else Meeting.save(Meeting.detailId, dv.m ? dv.m.title : dv.row ? dv.row.title : "", dv.at)
                }
                Ui.Button {
                    height: Theme.sp(28); size: Theme.tFootnote
                    kind: Meeting.armed === Meeting.detailId ? "danger" : "quiet"
                    icon: "trash"
                    text: Meeting.armed === Meeting.detailId ? "Delete for good" : "Delete"
                    onClicked: Meeting.remove(Meeting.detailId)
                }
            }
            Skeleton { visible: Meeting.detailBusy; width: parent.width; height: Theme.sp(96); radius: Theme.r3 }
            Ui.Notice {
                visible: Meeting.detailFailed
                width: parent.width
                tone: Theme.red
                icon: "warning"
                title: "Couldn't open this meeting"
                detail: "It may still be saving another meeting. Try again in a moment."
                action: "Open it again"
                onActed: Meeting.show(Meeting.detailId)
            }
            Loader {
                width: parent.width
                active: !!dv.m && dv.m.summary !== null
                visible: active
                sourceComponent: summaryCard
                onLoaded: item.summary = Qt.binding(() => dv.m ? dv.m.summary : null)
            }
            Ui.Card {
                visible: !!dv.m && dv.m.notes !== ""
                Label { width: parent.width; text: "Notes"; size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.textSecondary }
                Label {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: Meeting.sharing ? "Your notes are hidden while you share your screen." : dv.m ? dv.m.notes : ""
                    size: Meeting.sharing ? Theme.tFootnote : Theme.tSub
                    color: Meeting.sharing ? Theme.textTertiary : Theme.textPrimary
                }
            }
            Transcript {
                width: parent.width
                visible: !!dv.m
                segments: dv.m ? dv.m.segments : []
                hidden: Meeting.sharing
                listening: false
            }
        }
    }

    Component {
        id: summaryCard
        Ui.Card {
            id: sc
            property var summary: null
            property bool waiting: false
            Label { width: parent.width; text: "Summary"; size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.textSecondary }
            Skeleton { visible: sc.waiting; width: parent.width; height: Theme.sp(40); radius: Theme.r1 }
            Label {
                visible: Meeting.sharing && !!sc.summary
                width: parent.width
                wrapMode: Text.Wrap
                text: "The summary is hidden while you share your screen."
                size: Theme.tFootnote; color: Theme.textTertiary
            }
            Label {
                visible: !Meeting.sharing && !!sc.summary && sc.summary.text !== ""
                width: parent.width
                wrapMode: Text.Wrap
                text: sc.summary ? sc.summary.text : ""
                size: Theme.tSub
                lineHeight: Theme.leadRead
            }
            Label {
                visible: !Meeting.sharing && !!sc.summary && sc.summary.actions.length > 0
                width: parent.width
                text: "Action items"
                size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.textSecondary
            }
            Repeater {
                model: sc.summary && !Meeting.sharing ? sc.summary.actions : []
                Row {
                    required property var modelData
                    width: parent.width
                    spacing: Theme.s2
                    Icon {
                        name: parent.modelData.done ? "check-square" : "square"
                        size: Theme.glyphS
                        active: parent.modelData.done
                        color: parent.modelData.done ? Theme.green : Theme.textSecondary
                    }
                    Label {
                        width: parent.width - Theme.glyphS - Theme.s2
                        wrapMode: Text.Wrap
                        text: parent.modelData.text + (parent.modelData.who ? " · " + parent.modelData.who : "")
                        size: Theme.tSub
                    }
                }
            }
        }
    }

    component Transcript: Column {
        id: tr
        property var segments: []
        property bool hidden: false
        property bool listening: false
        spacing: Theme.s3
        Label {
            visible: tr.hidden && tr.segments.length > 0
            width: parent.width
            wrapMode: Text.Wrap
            text: "The transcript is hidden while you share your screen."
            size: Theme.tFootnote; color: Theme.textTertiary
        }
        RowWindow { id: near; scope: tr }
        Repeater {
            model: ScriptModel { values: tr.hidden ? [] : tr.segments; objectProp: "id" }
            LazyRow {
                id: seg
                required property var modelData
                readonly property bool marked: !!modelData.note && !!modelData.note.highlight
                window: near
                stops: false
                name: modelData.who + ", " + Meeting.stamp(modelData.start) + (marked ? ", highlighted" : "") + ": " + modelData.text
                row: Item {
                    width: tr.width
                    height: said.implicitHeight
                    Rectangle {
                        visible: seg.marked
                        x: -Theme.s2; y: -Theme.s1
                        width: parent.width + 2 * Theme.s2; height: parent.height + 2 * Theme.s1
                        radius: Theme.r1
                        color: Theme.tint(Theme.yellow, Theme.tintNotice)
                    }
                    Column {
                        id: said
                        width: parent.width
                        spacing: Theme.s1
                        Row {
                            spacing: Theme.s2
                            Label {
                                width: Math.min(implicitWidth, tr.width - when.implicitWidth - Theme.s2)
                                elide: Text.ElideRight
                                text: seg.modelData.who
                                size: Theme.tFootnote; weight: Theme.wSemibold
                                color: seg.modelData.you ? Theme.textPrimary : Theme.textSecondary
                            }
                            Label {
                                id: when
                                text: Meeting.stamp(seg.modelData.start)
                                size: Theme.tFootnote; color: Theme.textTertiary
                                tabular: true
                            }
                        }
                        Label {
                            width: parent.width
                            wrapMode: Text.Wrap
                            text: seg.modelData.text
                            size: Theme.tSub
                        }
                    }
                    Accessible.role: Accessible.StaticText
                    Accessible.name: seg.name
                }
            }
        }
        Label {
            visible: tr.listening && !tr.hidden
            text: tr.segments.length ? "Listening…" : "The first lines take about half a minute."
            width: parent.width
            wrapMode: Text.Wrap
            size: Theme.tFootnote; color: Theme.textTertiary
        }
    }
}
