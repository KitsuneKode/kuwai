import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services

FocusScope {
    id: st
    property real maxHeight: Theme.panelMaxH - Theme.sp(120)
    readonly property string view: ScreenTime.view
    readonly property bool inAppDetail: ScreenTime.selectedApp !== ""
    readonly property bool ready: !st.inAppDetail && st.view === "ready"
    readonly property real rowH: Theme.sp(Theme.rowMin)
    readonly property real timeW: Theme.sp(60)
    readonly property real barTrackW: Theme.sp(64)
    property real sheen: 0
    property int hoverIndex: -1
    property int appHoverIndex: -1
    property int appKeyIndex: -1
    property string lastKey: ""
    property bool openedByKeys: false
    property real listScrollY: 0
    function openApp(key, byKeys) {
        st.lastKey = key;
        st.openedByKeys = byKeys;
        st.listScrollY = bodyFlick.contentY;
        ScreenTime.openApp(key);
    }

    implicitWidth: parent ? parent.width : Theme.panelM
    implicitHeight: Math.min(bodyCol.implicitHeight, Math.max(Theme.sp(180), st.maxHeight))
    height: implicitHeight
    focus: true

    function scrollTo(y) {
        bodyFlick.contentY = Math.max(0, Math.min(Math.max(0, bodyFlick.contentHeight - bodyFlick.height), y));
    }
    function revealSpan(item, dy, h) {
        if (!item || bodyFlick.height <= 0) return;
        const top = item.mapToItem(bodyCol, 0, dy).y;
        const pad = Theme.s2;
        if (top - pad < bodyFlick.contentY) st.scrollTo(top - pad);
        else if (top + h + pad > bodyFlick.contentY + bodyFlick.height) st.scrollTo(top + h + pad - bodyFlick.height);
    }
    function reveal(item) {
        if (item) st.revealSpan(item, 0, item.height);
    }
    function inBody(item) {
        for (let p = item; p; p = p.parent) if (p === bodyCol) return true;
        return false;
    }
    readonly property Item focusItem: Window.activeFocusItem
    onFocusItemChanged: {
        if (!st.focusItem || !st.inBody(st.focusItem)) return;
        if (st.focusItem === appListCol && st.appKeyIndex >= 0) st.revealSpan(appListCol, st.appKeyIndex * st.rowH, st.rowH);
        else st.reveal(st.focusItem);
    }
    onAppKeyIndexChanged: if (appListCol.activeFocus && st.appKeyIndex >= 0) st.revealSpan(appListCol, st.appKeyIndex * st.rowH, st.rowH)

    function syncInnerBack() {
        if (inAppDetail && visible) {
            Island.innerBack = () => ScreenTime.closeApp();
            Island.innerBackLabel = "Screen Time";
        } else if (Island.innerBackLabel === "Screen Time") {
            Island.innerBack = null;
            Island.innerBackLabel = "";
        }
    }
    onInAppDetailChanged: {
        syncInnerBack();
        if (inAppDetail) {
            bodyFlick.contentY = 0;
            if (openedByKeys) Qt.callLater(() => { if (appDetail.item) appDetail.item.back.forceActiveFocus(Qt.TabFocusReason); });
            return;
        }
        Qt.callLater(() => {
            if (st.inAppDetail) return;
            appListCol.forceLayout();
            bodyCol.forceLayout();
            st.scrollTo(st.listScrollY);
            if (!st.openedByKeys) return;
            const at = ScreenTime.appList.shown.findIndex(r => r.key === st.lastKey);
            appListCol.selectIndex(Math.max(0, at));
            if (appListCol.visible) {
                appListCol.forceActiveFocus(Qt.TabFocusReason);
                st.revealSpan(appListCol, st.appKeyIndex * st.rowH, st.rowH);
            }
            st.openedByKeys = false;
        });
    }
    onVisibleChanged: syncInnerBack()
    Component.onCompleted: { ScreenTime.watch(); syncInnerBack(); }
    Component.onDestruction: {
        ScreenTime.unwatch();
        if (Island.innerBackLabel === "Screen Time") { Island.innerBack = null; Island.innerBackLabel = ""; }
    }

    function toneColor(name) {
        if (name === "accent") return Theme.accent;
        if (name === "indigo") return Theme.indigo;
        if (name === "cyan") return Theme.cyan;
        if (name === "green") return Theme.green;
        if (name === "mint") return Theme.mint;
        if (name === "pink") return Theme.pink;
        if (name === "orange") return Theme.orange;
        if (name === "purple") return Theme.purple;
        return Theme.gray;
    }

    NumberAnimation on sheen {
        running: st.view === "loading" && st.visible && !Theme.reduceMotion
        from: 0; to: 1
        duration: Theme.shimmerMs
        loops: Animation.Infinite
    }

    ScrollFade { flickable: bodyFlick }
    ScrollHint { flickable: bodyFlick; inside: true }

    Flickable {
        id: bodyFlick
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: bodyCol.implicitHeight
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: bodyCol
            width: bodyFlick.width
            spacing: Theme.s3
            Item {
                id: summaryBar
                width: parent.width
                visible: !st.inAppDetail && (st.view === "ready" || st.view === "loading" || st.view === "empty")
                readonly property bool stacked: controlsRow.width + Theme.s2 + Theme.sp(150) > width
                height: stacked
                    ? totalCol.implicitHeight + Theme.s2 + controlsRow.height
                    : Math.max(totalCol.implicitHeight, controlsRow.height)

                Column {
                    id: totalCol
                    width: summaryBar.stacked ? summaryBar.width : summaryBar.width - controlsRow.width - Theme.s2
                    y: summaryBar.stacked ? 0 : Math.round((summaryBar.height - implicitHeight) / 2)
                    spacing: Theme.s1 / 2

                    Skeleton {
                        visible: st.view === "loading"
                        width: Theme.sp(96); height: Theme.sp(24)
                        phase: st.sheen
                    }
                    Item {
                        id: heroRow
                        visible: st.view === "ready" || st.view === "empty"
                        width: parent.width
                        readonly property bool hasDelta: ScreenTime.delta.text !== ""
                        readonly property bool badgeBeside: heroTotalLbl.implicitWidth + Theme.s2 + deltaBadge.width <= width
                        height: hasDelta && !badgeBeside
                            ? heroTotalLbl.implicitHeight + Theme.s1 + deltaBadge.height
                            : heroTotalLbl.implicitHeight
                        Label {
                            id: heroTotalLbl
                            width: Math.min(implicitWidth, parent.width)
                            elide: Text.ElideRight
                            text: ScreenTime.totalText
                            size: Theme.tTitle1; weight: Theme.wSemibold; rounded: true; tabular: true
                        }
                        Rectangle {
                            id: deltaBadge
                            visible: heroRow.hasDelta
                            readonly property color dTone: st.toneColor(ScreenTime.delta.tone)
                            x: heroRow.badgeBeside ? heroTotalLbl.implicitWidth + Theme.s2 : 0
                            y: heroRow.badgeBeside ? Math.round((heroTotalLbl.implicitHeight - height) / 2) : heroTotalLbl.implicitHeight + Theme.s1
                            height: Math.max(Theme.sp(20), deltaLbl.implicitHeight + Theme.s1)
                            width: Math.min(heroRow.width, deltaLbl.implicitWidth + Theme.s2 * 2)
                            radius: height / 2
                            color: Theme.tint(dTone, Theme.tintChip)
                            Label {
                                id: deltaLbl
                                anchors.centerIn: parent
                                width: Math.min(implicitWidth, parent.width - Theme.s2)
                                elide: Text.ElideRight
                                text: ScreenTime.delta.text
                                size: Theme.tCaption; weight: Theme.wMedium; tabular: true
                                color: parent.dTone
                            }
                        }
                    }
                    Label {
                        visible: st.view === "ready" || st.view === "empty"
                        width: parent.width
                        elide: Text.ElideRight
                        text: ScreenTime.subText
                        size: Theme.tFootnote; color: ScreenTime.paused ? Theme.orange : Theme.textTertiary
                    }
                }

                Row {
                    id: controlsRow
                    x: summaryBar.stacked ? 0 : summaryBar.width - width
                    y: summaryBar.stacked ? totalCol.implicitHeight + Theme.s2 : Math.round((summaryBar.height - height) / 2)
                    spacing: Theme.s1

                    Ui.Button {
                        visible: st.view === "ready" && ScreenTime.mode === "day"
                        anchors.verticalCenter: parent.verticalCenter
                        kind: "quiet"
                        icon: "caret-left"
                        label: "Previous day"
                        tone: Theme.textSecondary
                        onClicked: ScreenTime.prevDay()
                    }

                    Ui.Button {
                        visible: st.view === "ready" && ScreenTime.mode === "day" && ScreenTime.canNextDay
                        anchors.verticalCenter: parent.verticalCenter
                        kind: "quiet"
                        icon: "caret-right"
                        label: "Next day"
                        tone: Theme.textSecondary
                        onClicked: ScreenTime.nextDay()
                    }

                    Segmented {
                        id: rangeSeg
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, Theme.sp(136))
                        label: "Range"
                        options: [{ id: "day", label: "Day" }, { id: "week", label: "Week" }]
                        current: ScreenTime.mode
                        onPicked: id => ScreenTime.setMode(id)
                    }

                    Ui.Button {
                        anchors.verticalCenter: parent.verticalCenter
                        kind: "quiet"
                        icon: ScreenTime.paused ? "play" : "pause"
                        label: ScreenTime.paused ? "Resume tracking" : "Pause tracking"
                        tone: ScreenTime.paused ? Theme.orange : Theme.textSecondary
                        onClicked: ScreenTime.togglePause()
                    }
                }
            }
            Column {
                visible: !st.inAppDetail && st.view === "loading"
                width: parent.width
                spacing: Theme.s3
                Skeleton { width: parent.width; height: Theme.sp(42); radius: Theme.r2; phase: st.sheen }
                Skeleton { width: parent.width; height: Theme.sp(98); radius: Theme.r2; phase: st.sheen }
                Repeater {
                    model: 3
                    Item {
                        width: parent.width; height: st.rowH
                        Skeleton { x: Theme.rowInset; anchors.verticalCenter: parent.verticalCenter; width: Theme.rowMark; height: width; radius: Theme.r1; phase: st.sheen }
                        Column {
                            x: Theme.rowInset + Theme.rowMark + Theme.rowGap
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.s1
                            Skeleton { width: Theme.sp(130); height: Theme.sp(12); phase: st.sheen }
                            Skeleton { width: Theme.sp(76); height: Theme.sp(10); phase: st.sheen }
                        }
                        Skeleton { anchors { right: parent.right; rightMargin: Theme.rowInset; verticalCenter: parent.verticalCenter } width: st.timeW; height: Theme.sp(12); phase: st.sheen }
                    }
                }
            }

            Ui.EmptyState {
                visible: !st.inAppDetail && st.view === "paused"
                width: parent.width
                topPadding: Theme.s5; bottomPadding: Theme.s5
                icon: "pause-circle"
                title: "Screen time is paused"
                body: "Resume tracking to record active time in your apps."
                actionLabel: "Resume"
                actionKind: "primary"
                onActionTriggered: ScreenTime.togglePause()
            }

            Ui.EmptyState {
                visible: !st.inAppDetail && st.view === "empty"
                width: parent.width
                topPadding: Theme.s5; bottomPadding: Theme.s5
                icon: "hourglass"
                title: "No screen time yet"
                body: "Apps you spend time in show up here as you use them."
            }

            Item {
                visible: !st.inAppDetail && st.view === "error"
                width: parent.width
                height: errNotice.height + Theme.s4
                Ui.Notice {
                    id: errNotice
                    y: Theme.s2
                    icon: "warning-circle"
                    title: "Can't read screen time"
                    detail: "Your screen time history isn't available right now."
                    action: "Read it again"
                    onActed: ScreenTime.retry()
                }
            }
            Ui.Card {
                id: chartCard
                visible: st.ready && ScreenTime.chart.bars.length > 0
                width: parent.width

                Column {
                    width: parent.width
                    spacing: Theme.s2

                    Item {
                        id: chartHead
                        width: parent.width
                        readonly property bool stacked: chartTitle.implicitWidth + Theme.s2 + chartMetaRow.width > width
                        height: stacked
                            ? chartTitle.implicitHeight + Theme.s1 + chartMetaRow.height
                            : Math.max(chartTitle.implicitHeight, chartMetaRow.height)
                        Label {
                            id: chartTitle
                            width: Math.min(implicitWidth, parent.width)
                            y: chartHead.stacked ? 0 : Math.round((chartHead.height - height) / 2)
                            elide: Text.ElideRight
                            text: ScreenTime.mode === "week" ? "Daily activity" : (ScreenTime.dayLabel === "Today" ? "Today by hour" : ScreenTime.dayLabel + " by hour")
                            size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary
                        }
                        Row {
                            id: chartMetaRow
                            x: chartHead.stacked ? 0 : chartHead.width - width
                            y: chartHead.stacked ? chartTitle.implicitHeight + Theme.s1 : Math.round((chartHead.height - height) / 2)
                            spacing: Theme.s2

                            Rectangle {
                                id: agentToggle
                                visible: ScreenTime.chart.hasAgents || !ScreenTime.showAgents
                                anchors.verticalCenter: parent.verticalCenter
                                height: Math.max(Theme.sp(22), agentToggleLbl.implicitHeight + Theme.s1)
                                width: agentToggleRow.implicitWidth + Theme.s2 * 2
                                radius: height / 2
                                color: agentToggleHover.hovered ? Theme.pillHover : (ScreenTime.showAgents ? Theme.tint(Theme.purple, Theme.tintChip) : Theme.pill)
                                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                                Row {
                                    id: agentToggleRow
                                    anchors.centerIn: parent
                                    spacing: Theme.s1
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Theme.s1 + Theme.s1 / 2; height: width; radius: width / 2
                                        color: ScreenTime.showAgents ? Theme.purple : Theme.textTertiary
                                    }
                                    Label {
                                        id: agentToggleLbl
                                        text: "Agents"
                                        size: Theme.tCaption; weight: Theme.wMedium
                                        color: ScreenTime.showAgents ? Theme.textPrimary : Theme.textTertiary
                                    }
                                }
                                HoverHandler { id: agentToggleHover }
                                MouseArea {
                                    anchors.fill: parent
                                    anchors.margins: -Theme.s1
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: ScreenTime.toggleAgents()
                                }
                                activeFocusOnTab: visible
                                Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { ScreenTime.toggleAgents(); e.accepted = true; } }
                                FocusRing {}
                                Accessible.role: Accessible.CheckBox
                                Accessible.name: "Show agent time"
                                Accessible.checkable: true
                                Accessible.checked: ScreenTime.showAgents
                                Accessible.onPressAction: ScreenTime.toggleAgents()
                            }

                            Label {
                                visible: ScreenTime.chart.avgLabel !== ""
                                anchors.verticalCenter: parent.verticalCenter
                                text: ScreenTime.chart.avgLabel
                                size: Theme.tCaption; color: Theme.cyan; tabular: true
                            }

                            Label {
                                anchors.verticalCenter: parent.verticalCenter
                                text: ScreenTime.chart.peakLabel !== "" ? "Peak " + ScreenTime.chart.peakLabel : ""
                                size: Theme.tCaption; color: Theme.textTertiary; tabular: true
                            }
                        }
                    }

                    Item {
                        id: chartStage
                        width: parent.width
                        height: Theme.sp(68)

                        Column {
                            anchors.fill: parent
                            spacing: 0
                            Repeater {
                                model: 3
                                Item {
                                    width: parent.width
                                    height: chartStage.height / 3
                                    Rectangle {
                                        anchors.top: parent.top
                                        width: parent.width; height: 1
                                        color: Theme.wash(1)
                                    }
                                }
                            }
                        }

                        Row {
                            id: avgLine
                            visible: ScreenTime.chart.avgRatio > 0
                            z: 2
                            width: parent.width
                            height: 1
                            y: Math.round(chartStage.height * (1 - ScreenTime.chart.avgRatio))
                            spacing: Theme.s1
                            clip: true
                            Repeater {
                                model: Math.max(1, Math.ceil(avgLine.width / (Theme.s1 * 2 + Theme.s1 / 2)))
                                Rectangle {
                                    width: Theme.s1 + Theme.s1 / 2; height: 1
                                    color: Qt.alpha(Theme.cyan, Theme.edgeAsk)
                                }
                            }
                        }

                        Row {
                            id: barsRow
                            anchors.fill: parent
                            z: 1
                            spacing: ScreenTime.mode === "week" ? Theme.s2 : Theme.s1 / 2
                            readonly property int count: Math.max(1, ScreenTime.chart.bars.length)
                            readonly property real cellW: Math.max(Theme.s1, (width - spacing * (count - 1)) / count)
                            readonly property var bars: ScreenTime.chart.bars
                            activeFocusOnTab: bars.length > 0
                            Accessible.role: Accessible.List
                            Accessible.name: ScreenTime.mode === "week" ? "Days" : "Hours"
                            Accessible.description: st.hoverIndex >= 0 && bars[st.hoverIndex] ? bars[st.hoverIndex].tip : ""
                            onActiveFocusChanged: {
                                if (activeFocus && st.hoverIndex < 0) {
                                    const used = bars.map(b => b.seconds > 0 || b.agentSeconds > 0).lastIndexOf(true);
                                    st.hoverIndex = used >= 0 ? used : bars.length - 1;
                                }
                                else if (!activeFocus) st.hoverIndex = -1;
                            }
                            property ListKeys keys: ListKeys {
                                axis: "horizontal"
                                count: barsRow.bars.length
                                current: st.hoverIndex
                                activate: ScreenTime.mode === "week"
                                skip: i => !barsRow.bars[i] || (ScreenTime.mode === "week" && barsRow.bars[i].date === "")
                                onMoved: i => st.hoverIndex = i
                                onActivated: i => ScreenTime.selectDate(barsRow.bars[i].date)
                            }
                            Keys.onPressed: e => { if (keys.handle(e)) e.accepted = true; }

                            Repeater {
                                model: ScreenTime.chart.bars
                                Item {
                                    id: barSlot
                                    required property var modelData
                                    required property int index
                                    readonly property bool hovered: barHover.hovered
                                    readonly property bool dimmed: st.hoverIndex >= 0 && st.hoverIndex !== index
                                    readonly property bool splitAgent: ScreenTime.showAgents && modelData.agentRatio > 0
                                    readonly property real activeH: modelData.ratio > 0 ? Math.max(Theme.s1, height * modelData.ratio) : 0
                                    readonly property real agentH: splitAgent ? Math.max(Theme.s1, height * modelData.agentRatio) : 0
                                    width: barsRow.cellW
                                    height: chartStage.height

                                    HoverHandler {
                                        id: barHover
                                        onHoveredChanged: {
                                            if (hovered) st.hoverIndex = barSlot.index;
                                            else if (st.hoverIndex === barSlot.index) st.hoverIndex = -1;
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        enabled: ScreenTime.mode === "week" && barSlot.modelData.date !== ""
                                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                        onClicked: ScreenTime.selectDate(barSlot.modelData.date)
                                    }
                                    Accessible.role: Accessible.ListItem
                                    Accessible.name: barSlot.modelData.tip
                                    Accessible.selected: barsRow.activeFocus && st.hoverIndex === barSlot.index
                                    Accessible.onPressAction: if (ScreenTime.mode === "week" && barSlot.modelData.date !== "") ScreenTime.selectDate(barSlot.modelData.date)
                                    Tip { text: barSlot.modelData.tip; shown: barHover.hovered || (barsRow.activeFocus && st.hoverIndex === barSlot.index) }
                                    FocusRing { focusOf: barsRow; visible: shown && st.hoverIndex === barSlot.index; cornerRadius: Theme.r1 / 2 }

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: Theme.r1 / 2
                                        color: barSlot.hovered ? Theme.wash(2) : Theme.wash(0)
                                        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                                    }

                                    Item {
                                        anchors { left: parent.left; bottom: parent.bottom }
                                        width: barSlot.splitAgent ? Math.max(Theme.s1 / 2, Math.floor(parent.width * 0.66)) : parent.width
                                        height: barSlot.activeH
                                        clip: true
                                        opacity: barSlot.dimmed ? 0.45 : 1.0
                                        Behavior on height { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.glideMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                                        Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }

                                        Column {
                                            anchors.fill: parent
                                            spacing: 1
                                            Repeater {
                                                model: barSlot.modelData.segments
                                                Rectangle {
                                                    required property var modelData
                                                    required property int index
                                                    width: parent.width
                                                    height: Math.max(2, Math.round(barSlot.activeH * modelData.ratio))
                                                    radius: index === 0 ? Theme.r1 / 2 : Theme.s1 / 2
                                                    color: barSlot.hovered ? Theme.textPrimary : Theme.lively(st.toneColor(modelData.tone))
                                                    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                                                }
                                            }
                                        }
                                    }

                                    Rectangle {
                                        visible: barSlot.splitAgent
                                        anchors { right: parent.right; bottom: parent.bottom }
                                        width: Math.max(Theme.s1 / 2, Math.floor(parent.width * 0.26))
                                        height: barSlot.agentH
                                        radius: Theme.r1 / 2
                                        color: barSlot.hovered ? Theme.textPrimary : Theme.lively(Theme.purple)
                                        opacity: barSlot.dimmed ? 0.45 : 0.92
                                        Behavior on height { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.glideMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                                        Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }
                                    }
                                }
                            }
                        }
                    }

                    Row {
                        width: parent.width
                        spacing: barsRow.spacing
                        Repeater {
                            model: ScreenTime.chart.bars
                            Item {
                                required property var modelData
                                width: barsRow.cellW
                                height: tickLbl.implicitHeight
                                Label {
                                    id: tickLbl
                                    visible: ScreenTime.mode === "week" || modelData.showTick
                                    width: ScreenTime.mode === "week" ? parent.width : Math.max(parent.width, Theme.sp(26))
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    text: modelData.label
                                    size: Theme.tCaption; color: Theme.textTertiary; tabular: true
                                }
                            }
                        }
                    }

                    Label {
                        visible: ScreenTime.gapText !== ""
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: ScreenTime.gapText
                        size: Theme.tCaption; color: Theme.orange
                    }
                }
            }
            Item {
                visible: st.ready && ScreenTime.categories.length > 0
                width: parent.width
                height: Theme.s1 + Theme.s1 / 2
                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: Theme.wash(1)
                    clip: true
                    Row {
                        anchors.fill: parent
                        spacing: Theme.s1 / 2
                        Repeater {
                            model: ScreenTime.categories
                            Rectangle {
                                required property var modelData
                                width: Math.max(0, parent.width - parent.spacing * (ScreenTime.categories.length - 1)) * modelData.ratio
                                height: parent.height
                                radius: height / 2
                                color: Theme.lively(st.toneColor(modelData.tone))
                                opacity: ScreenTime.categoryFilter === "" || ScreenTime.categoryFilter === modelData.id ? 1.0 : 0.3
                            }
                        }
                    }
                }
            }

            Flow {
                id: catFlow
                visible: st.ready && ScreenTime.categories.length > 0
                width: parent.width
                spacing: Theme.s2
                property int cursor: -1
                activeFocusOnTab: true
                Accessible.role: Accessible.List
                Accessible.name: "Categories"
                onActiveFocusChanged: if (activeFocus && cursor < 0) cursor = Math.max(0, ScreenTime.categories.findIndex(c => c.id === ScreenTime.categoryFilter))
                property ListKeys keys: ListKeys {
                    axis: "horizontal"
                    count: ScreenTime.categories.length
                    current: catFlow.cursor
                    onMoved: i => catFlow.cursor = i
                    onActivated: i => ScreenTime.toggleCategory(ScreenTime.categories[i].id)
                }
                Keys.onPressed: e => { if (keys.handle(e)) e.accepted = true; }

                Repeater {
                    model: ScreenTime.categories
                    Rectangle {
                        id: chip
                        required property var modelData
                        required property int index
                        readonly property bool selected: ScreenTime.categoryFilter === modelData.id
                        readonly property color tone: st.toneColor(modelData.tone)
                        height: Theme.sp(26)
                        radius: height / 2
                        width: Math.min(catFlow.width, chipLbl.implicitWidth + Theme.s4 + Theme.s2)
                        color: selected ? tone : chipHover.hovered ? Theme.pillHover : Theme.tint(tone, Theme.tintChip)
                        Behavior on color { ColorAnimation { duration: Theme.colorMs } }

                        Label {
                            id: chipLbl
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, parent.width - Theme.s4)
                            elide: Text.ElideRight
                            text: chip.modelData.text
                            size: Theme.tFootnote; weight: chip.selected ? Theme.wSemibold : Theme.wMedium
                            color: chip.selected ? Theme.contrastInk(chip.tone) : Theme.textPrimary
                            tabular: true
                        }
                        HoverHandler { id: chipHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ScreenTime.toggleCategory(chip.modelData.id)
                        }
                        FocusRing { focusOf: catFlow; visible: shown && catFlow.cursor === chip.index }
                        Accessible.role: Accessible.CheckBox
                        Accessible.name: chip.modelData.text
                        Accessible.checkable: true
                        Accessible.selected: catFlow.activeFocus && catFlow.cursor === chip.index
                        Accessible.checked: chip.selected
                        Accessible.onPressAction: ScreenTime.toggleCategory(chip.modelData.id)
                    }
                }
            }
            Label {
                visible: appListCol.visible
                width: parent.width
                elide: Text.ElideRight
                text: ScreenTime.listTitle
                size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary
            }

            Column {
                id: appListCol
                visible: st.ready && ScreenTime.rows.length > 0
                width: parent.width
                spacing: 0
                readonly property var shown: ScreenTime.appList.shown
                activeFocusOnTab: true
                Accessible.role: Accessible.List
                Accessible.name: "Apps"
                property string cursorKey: ""
                function selectIndex(i) {
                    const row = shown[i];
                    cursorKey = row ? row.key : "";
                    st.appKeyIndex = row ? i : -1;
                }
                function keepSelection() {
                    if (!shown.length) { selectIndex(-1); return; }
                    const kept = cursorKey ? shown.findIndex(row => row.key === cursorKey) : -1;
                    selectIndex(kept >= 0 ? kept : 0);
                }
                onShownChanged: if (activeFocus || cursorKey) keepSelection()
                onActiveFocusChanged: if (activeFocus) keepSelection()
                property ListKeys keys: ListKeys {
                    count: appListCol.shown.length
                    current: st.appKeyIndex
                    labels: i => appListCol.shown[i] ? appListCol.shown[i].label : ""
                    onMoved: i => appListCol.selectIndex(i)
                    onActivated: i => { if (appListCol.shown[i]) st.openApp(appListCol.shown[i].key, true); }
                }
                Keys.onPressed: e => { if (keys.handle(e)) e.accepted = true; }

                Repeater {
                    model: appListCol.shown

                    delegate: Item {
                        id: appRow
                        required property int index
                        required property var modelData
                        readonly property var entry: modelData.key !== "" ? DesktopEntries.heuristicLookup(modelData.key) : null
                        readonly property string displayName: entry && entry.name ? entry.name : modelData.label
                        readonly property string iconPath: entry && entry.icon ? NotifAdapters.iconSource(entry.icon) : ""
                        readonly property color barTone: st.toneColor(modelData.tone)
                        width: appListCol.width
                        height: st.rowH
                        Accessible.role: Accessible.ListItem
                        Accessible.name: displayName + ", " + modelData.timeText + ", " + modelData.subText
                        Accessible.selected: appListCol.activeFocus && st.appKeyIndex === index
                        Accessible.onPressAction: st.openApp(modelData.key, false)
                        FocusRing { focusOf: appListCol; visible: shown && st.appKeyIndex === appRow.index; cornerRadius: Theme.r1; gap: 0 }

                        Rectangle {
                            anchors.fill: parent
                            radius: Theme.r1
                            color: rowHover.hovered ? Theme.rowHover : "transparent"
                            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                        }

                        HoverHandler { id: rowHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: st.openApp(appRow.modelData.key, false)
                        }

                        ListRow {
                            anchors.fill: parent
                            minHeight: st.rowH
                            lead: Item {
                                anchors.fill: parent
                                IconImage { anchors.fill: parent; visible: appRow.iconPath !== ""; source: appRow.iconPath; asynchronous: true }
                                Rectangle {
                                    visible: appRow.iconPath === ""
                                    anchors.fill: parent
                                    radius: Theme.r1
                                    color: Theme.pill
                                    Label {
                                        anchors.centerIn: parent
                                        text: appRow.displayName.slice(0, 1).toUpperCase()
                                        size: Theme.tBody; weight: Theme.wSemibold; color: Theme.textSecondary
                                    }
                                }
                            }
                            title: appRow.displayName
                            titleWeight: Theme.wMedium
                            titleSize: Theme.tBody
                            sub: appRow.modelData.subText
                            subColor: appRow.modelData.overLimit ? Theme.orange : Theme.textTertiary
                            forceStacked: false
                            trail: Row {
                                spacing: Theme.s2
                                Rectangle {
                                    visible: Theme.textScale < 1.5
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: st.barTrackW
                                    height: Theme.s1 + Theme.s1 / 2
                                    radius: height / 2
                                    color: Theme.wash(1)
                                    Rectangle {
                                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                        width: Math.max(Theme.s1, parent.width * appRow.modelData.ratio)
                                        radius: parent.radius
                                        color: Theme.lively(appRow.barTone)
                                    }
                                }
                                Label {
                                    width: st.timeW
                                    horizontalAlignment: Text.AlignRight
                                    text: appRow.modelData.timeText
                                    size: Theme.tSub; weight: Theme.wMedium; tabular: true
                                    color: appRow.modelData.overLimit ? Theme.orange : Theme.textPrimary
                                }
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "caret-right"
                                    size: Theme.tFootnote
                                    color: Theme.textTertiary
                                }
                            }
                        }
                    }
                }


                Ui.Button {
                    visible: ScreenTime.appList.restCount > 0
                    width: parent.width
                    kind: "quiet"
                    icon: "caret-down"
                    text: ScreenTime.appList.restCount > ScreenTime.pageSize ? "Show next " + ScreenTime.pageSize + " · " + ScreenTime.appList.restCount + " remaining" : "Show " + ScreenTime.appList.restText
                    elideText: true
                    onClicked: {
                        const start = appListCol.shown.length;
                        ScreenTime.moreApps();
                        appListCol.forceLayout();
                        bodyCol.forceLayout();
                        appListCol.selectIndex(start);
                        appListCol.forceActiveFocus(Qt.TabFocusReason);
                        st.revealSpan(appListCol, start * st.rowH, st.rowH);
                    }
                }
            }
            Rectangle {
                id: kpiStrip
                visible: st.ready
                width: parent.width
                height: kpiRow.implicitHeight + Theme.s2 * 2
                radius: Theme.r2
                color: Theme.card
                border.width: 1
                border.color: Theme.cardEdge

                Grid {
                    id: kpiRow
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Theme.s2; rightMargin: Theme.s2 }
                    readonly property int count: Math.max(1, ScreenTime.kpis.length)
                    columns: width / count < Theme.sp(88) ? Math.ceil(count / 2) : count
                    rowSpacing: Theme.s2
                    readonly property real cellW: Math.floor(width / Math.max(1, columns))

                    Repeater {
                        model: ScreenTime.kpis
                        Item {
                            id: kpiCell
                            required property int index
                            required property var modelData
                            readonly property bool activeToggle: ScreenTime.showAgents
                            width: kpiRow.cellW
                            height: kpiCol.implicitHeight

                            Rectangle {
                                visible: kpiCell.index % kpiRow.columns > 0
                                x: 0; y: Theme.s1 / 2
                                width: 1; height: parent.height - Theme.s1
                                color: Theme.edge(0)
                            }

                            Column {
                                id: kpiCol
                                anchors { left: parent.left; right: parent.right; leftMargin: Theme.s2; rightMargin: Theme.s1 }
                                spacing: Theme.s1 / 2

                                Row {
                                    width: parent.width
                                    spacing: Theme.s1
                                    Rectangle {
                                        visible: kpiCell.modelData.id === "agents"
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Theme.s1 + Theme.s1 / 2; height: width; radius: width / 2
                                        color: kpiCell.activeToggle ? Theme.purple : Theme.textTertiary
                                    }
                                    Label {
                                        width: parent.width - (kpiCell.modelData.id === "agents" ? Theme.s2 + Theme.s1 : 0)
                                        elide: Text.ElideRight
                                        text: kpiCell.modelData.label
                                        size: Theme.tCaption; color: Theme.textTertiary
                                    }
                                }
                                Label {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: kpiCell.modelData.value
                                    size: Theme.tSub; weight: Theme.wSemibold; tabular: true
                                    color: kpiCell.modelData.id === "agents" && kpiCell.modelData.hasData
                                        ? (kpiCell.activeToggle ? Theme.purple : Theme.textSecondary)
                                        : (kpiCell.modelData.id === "focus" && kpiCell.modelData.hasData ? st.toneColor(kpiCell.modelData.tone) : Theme.textPrimary)
                                }
                            }

                            Accessible.role: Accessible.StaticText
                            Accessible.name: kpiCell.modelData.label + " " + kpiCell.modelData.value
                        }
                    }
                }
            }

            Label {
                visible: st.ready && ScreenTime.insightText !== ""
                width: parent.width
                wrapMode: Text.WordWrap
                text: ScreenTime.insightText
                size: Theme.tCaption; color: Theme.textSecondary; tabular: true
            }
            Flow {
                visible: st.ready && ScreenTime.showAgents && ScreenTime.agentBreakdown.length > 0
                width: parent.width
                spacing: Theme.s1
                Repeater {
                    model: ScreenTime.agentBreakdown
                    Rectangle {
                        required property var modelData
                        height: Math.max(Theme.sp(22), agChipLbl.implicitHeight + Theme.s1)
                        width: Math.min(bodyCol.width, agChipLbl.implicitWidth + Theme.s3 + Theme.s2)
                        radius: height / 2
                        color: Theme.tint(Theme.purple, Theme.tintChip)
                        Row {
                            anchors.centerIn: parent
                            spacing: Theme.s1
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Theme.s1; height: width; radius: width / 2
                                color: Theme.purple
                            }
                            Label {
                                id: agChipLbl
                                width: Math.min(implicitWidth, bodyCol.width - Theme.s3 - Theme.s2)
                                elide: Text.ElideRight
                                text: modelData.text
                                size: Theme.tCaption; weight: Theme.wMedium; color: Theme.textPrimary; tabular: true
                            }
                        }
                    }
                }
            }

            Label {
                visible: st.ready
                width: parent.width
                wrapMode: Text.WordWrap
                text: ScreenTime.ruleText
                size: Theme.tCaption; color: Theme.textTertiary
            }
            OnceLoader {
              id: appDetail
              wanted: st.inAppDetail
              width: parent.width
              sourceComponent: Column {
                id: appDetailCol
                readonly property alias back: backBtn
                spacing: Theme.s3
                readonly property var entry: ScreenTime.selectedApp !== "" ? DesktopEntries.heuristicLookup(ScreenTime.selectedApp) : null
                readonly property string displayName: entry && entry.name ? entry.name : ScreenTime.appData.label
                readonly property string iconPath: entry && entry.icon ? NotifAdapters.iconSource(entry.icon) : ""
                readonly property color appTone: st.toneColor(ScreenTime.appCategoryTone)

                Item {
                    id: detailHead
                    width: parent.width
                    readonly property real fixedW: backBtn.width + Theme.rowMark + Theme.s2 * 2
                    readonly property bool stacked: width - fixedW - detailSeg.width - Theme.s2 < Theme.sp(120)
                    height: stacked ? headRow.height + Theme.s2 + detailSeg.height : Math.max(headRow.height, detailSeg.height)

                    Row {
                        id: headRow
                        width: parent.width
                        y: detailHead.stacked ? 0 : Math.round((detailHead.height - height) / 2)
                        spacing: Theme.s2

                        Ui.Button {
                            id: backBtn
                            anchors.verticalCenter: parent.verticalCenter
                            kind: "quiet"
                            icon: "caret-left"
                            label: "Back to Screen Time"
                            onClicked: ScreenTime.closeApp()
                        }

                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.rowMark; height: Theme.rowMark
                            IconImage { anchors.fill: parent; visible: appDetailCol.iconPath !== ""; source: appDetailCol.iconPath; asynchronous: true }
                            Rectangle {
                                visible: appDetailCol.iconPath === ""
                                anchors.fill: parent
                                radius: Theme.r1
                                color: Theme.tint(appDetailCol.appTone, Theme.tintChip)
                                Label {
                                    anchors.centerIn: parent
                                    text: appDetailCol.displayName.slice(0, 1).toUpperCase()
                                    size: Theme.tBody; weight: Theme.wSemibold; color: appDetailCol.appTone
                                }
                            }
                        }

                        Column {
                            width: Math.max(Theme.sp(60), detailHead.width - detailHead.fixedW - (detailHead.stacked ? 0 : detailSeg.width + Theme.s2))
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.s1 / 2
                            Label {
                                width: parent.width
                                elide: Text.ElideRight
                                text: appDetailCol.displayName
                                size: Theme.tHeadline; weight: Theme.wSemibold
                            }
                            Label {
                                width: parent.width
                                elide: Text.ElideRight
                                text: ScreenTime.appData.overLimit
                                    ? ScreenTime.appCategoryLabel + " · Over " + ScreenTime.appLimitText + " limit"
                                    : ScreenTime.appCategoryLabel
                                size: Theme.tCaption
                                color: ScreenTime.appData.overLimit ? Theme.orange : Theme.textTertiary
                            }
                        }
                    }

                    Segmented {
                        id: detailSeg
                        x: detailHead.stacked ? 0 : detailHead.width - width
                        y: detailHead.stacked ? headRow.height + Theme.s2 : Math.round((detailHead.height - height) / 2)
                        width: Math.min(implicitWidth, Theme.sp(124))
                        label: "Range"
                        options: [{ id: "day", label: "Day" }, { id: "week", label: "Week" }]
                        current: ScreenTime.mode
                        onPicked: id => ScreenTime.setMode(id)
                    }
                }

                Rectangle {
                    width: parent.width
                    height: appKpiRow.implicitHeight + Theme.s2 * 2
                    radius: Theme.r2
                    color: Theme.card
                    border.width: 1
                    border.color: Theme.cardEdge

                    Row {
                        id: appKpiRow
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Theme.s2; rightMargin: Theme.s2 }
                        readonly property real cellW: Math.floor(width / 3)

                        Repeater {
                            model: [
                                { label: ScreenTime.appTitles.kpi, value: ScreenTime.appTodayText, warn: ScreenTime.appData.overLimit },
                                { label: "Daily avg", value: ScreenTime.appAvgText, warn: false },
                                { label: "Sessions", value: String(ScreenTime.appData.sessionCount), warn: false },
                            ]
                            Item {
                                required property int index
                                required property var modelData
                                width: appKpiRow.cellW
                                height: appKpiCol.implicitHeight
                                Rectangle {
                                    visible: index > 0
                                    x: 0; y: Theme.s1 / 2
                                    width: 1; height: parent.height - Theme.s1
                                    color: Theme.edge(0)
                                }
                                Column {
                                    id: appKpiCol
                                    anchors { left: parent.left; right: parent.right; leftMargin: Theme.s2; rightMargin: Theme.s1 }
                                    spacing: Theme.s1 / 2
                                    Label { width: parent.width; elide: Text.ElideRight; text: modelData.label; size: Theme.tCaption; color: Theme.textTertiary }
                                    Label { width: parent.width; elide: Text.ElideRight; text: modelData.value; size: Theme.tSub; weight: Theme.wSemibold; tabular: true; color: modelData.warn ? Theme.orange : Theme.textPrimary }
                                }
                            }
                        }
                    }
                }

                Ui.Card {
                    visible: ScreenTime.appChart.bars.length > 0
                    width: parent.width

                    Column {
                        width: parent.width
                        spacing: Theme.s2

                        Row {
                            width: parent.width
                            spacing: Theme.s2
                            Label {
                                width: Math.max(Theme.sp(60), parent.width - appPeakLbl.width - Theme.s2)
                                elide: Text.ElideRight
                                text: ScreenTime.appTitles.chart
                                size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary
                            }
                            Label {
                                id: appPeakLbl
                                width: Math.min(implicitWidth, parent.width / 2)
                                elide: Text.ElideRight
                                text: ScreenTime.appChart.limitLabel !== "" ? ScreenTime.appChart.limitLabel : (ScreenTime.appChart.peakLabel !== "" ? "Peak " + ScreenTime.appChart.peakLabel : "")
                                size: Theme.tCaption
                                color: ScreenTime.appChart.limitLabel !== "" ? Theme.orange : Theme.textTertiary
                                tabular: true
                            }
                        }

                        Item {
                            id: appChartStage
                            width: parent.width
                            height: Theme.sp(58)

                            Row {
                                id: limitLine
                                visible: ScreenTime.appChart.limitRatio > 0
                                z: 2
                                width: parent.width; height: 1
                                y: Math.round(appChartStage.height * (1 - ScreenTime.appChart.limitRatio))
                                spacing: Theme.s1; clip: true
                                Repeater {
                                    model: Math.max(1, Math.ceil(limitLine.width / (Theme.s1 * 2 + Theme.s1 / 2)))
                                    Rectangle { width: Theme.s1 + Theme.s1 / 2; height: 1; color: Theme.orange }
                                }
                            }

                            Row {
                                id: appBarsRow
                                anchors.fill: parent
                                z: 1
                                spacing: ScreenTime.mode === "week" ? Theme.s2 : Theme.s1 / 2
                                readonly property int count: Math.max(1, ScreenTime.appChart.bars.length)
                                readonly property real cellW: Math.max(Theme.s1, (width - spacing * (count - 1)) / count)

                                Repeater {
                                    model: ScreenTime.appChart.bars
                                    Item {
                                        id: appBarSlot
                                        required property var modelData
                                        required property int index
                                        width: appBarsRow.cellW
                                        height: appChartStage.height
                                        HoverHandler {
                                            id: aHover
                                            onHoveredChanged: {
                                                if (hovered) st.appHoverIndex = appBarSlot.index;
                                                else if (st.appHoverIndex === appBarSlot.index) st.appHoverIndex = -1;
                                            }
                                        }
                                        Tip { text: appBarSlot.modelData.tip; shown: aHover.hovered }
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: Theme.r1 / 2
                                            color: aHover.hovered ? Theme.wash(2) : Theme.wash(0)
                                        }
                                        Rectangle {
                                            anchors.bottom: parent.bottom
                                            width: parent.width
                                            height: appBarSlot.modelData.ratio > 0 ? Math.max(Theme.s1, parent.height * appBarSlot.modelData.ratio) : 0
                                            radius: Theme.r1 / 2
                                            color: aHover.hovered ? Theme.textPrimary : (appBarSlot.modelData.overLimit ? Theme.orange : appDetailCol.appTone)
                                            opacity: st.appHoverIndex >= 0 && st.appHoverIndex !== appBarSlot.index ? 0.45 : 1.0
                                            Behavior on height { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.glideMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                                        }
                                    }
                                }
                            }
                        }

                        Row {
                            width: parent.width
                            spacing: appBarsRow.spacing
                            Repeater {
                                model: ScreenTime.appChart.bars
                                Item {
                                    required property var modelData
                                    width: appBarsRow.cellW
                                    height: aTick.implicitHeight
                                    Label {
                                        id: aTick
                                        visible: ScreenTime.mode === "week" || modelData.showTick
                                        width: ScreenTime.mode === "week" ? parent.width : Math.max(parent.width, Theme.sp(26))
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                        text: modelData.label
                                        size: Theme.tCaption; color: Theme.textTertiary; tabular: true
                                    }
                                }
                            }
                        }
                    }
                }

                Column {
                    width: parent.width
                    spacing: Theme.s1
                    Label {
                        text: "Daily limit"
                        size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary
                    }
                    Flow {
                        id: limFlow
                        onActiveFocusChanged: if (activeFocus && cursor < 0) cursor = Math.max(0, options.findIndex(o => ScreenTime.appLimitPreset === o.id))
                        width: parent.width
                        spacing: Theme.s1
                        property int cursor: -1
                        readonly property var options: ScreenTime.limitPresets
                        activeFocusOnTab: ScreenTime.appReady || ScreenTime.staged
                        Accessible.role: Accessible.List
                        Accessible.name: "Daily limit"
                        property ListKeys keys: ListKeys {
                            axis: "horizontal"
                            count: limFlow.options.length
                            current: limFlow.cursor
                            onMoved: i => limFlow.cursor = i
                            onActivated: i => ScreenTime.setAppLimit(ScreenTime.selectedApp, limFlow.options[i].id)
                        }
                        Keys.onPressed: e => { if (keys.handle(e)) e.accepted = true; }
                        Repeater {
                            model: limFlow.options
                            Rectangle {
                                id: limChip
                                required property var modelData
                                required property int index
                                FocusRing { focusOf: limFlow; visible: shown && limFlow.cursor === limChip.index }
                                readonly property bool selected: ScreenTime.appLimitPreset === modelData.id
                                width: limLbl.implicitWidth + Theme.s3 * 2
                                height: Math.max(Theme.sp(26), limLbl.implicitHeight + Theme.s1 * 2)
                                radius: height / 2
                                color: selected ? Theme.orange : limHover.hovered ? Theme.pillHover : Theme.pill
                                Label {
                                    id: limLbl
                                    anchors.centerIn: parent
                                    text: limChip.modelData.label
                                    size: Theme.tFootnote; weight: limChip.selected ? Theme.wSemibold : Theme.wMedium
                                    color: limChip.selected ? Theme.contrastInk(Theme.orange) : Theme.textPrimary
                                    tabular: true
                                }
                                HoverHandler { id: limHover }
                                MouseArea {
                                    anchors.fill: parent
                                    enabled: ScreenTime.appReady || ScreenTime.staged
                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: ScreenTime.setAppLimit(ScreenTime.selectedApp, limChip.modelData.id)
                                }
                                Accessible.role: Accessible.RadioButton
                                Accessible.name: "Limit " + limChip.modelData.label
                                Accessible.checked: limChip.selected
                                Accessible.selected: limFlow.activeFocus && limFlow.cursor === limChip.index
                                Accessible.onPressAction: ScreenTime.setAppLimit(ScreenTime.selectedApp, limChip.modelData.id)
                            }
                        }
                    }
                }

                Column {
                    width: parent.width
                    spacing: Theme.s1
                    Label {
                        text: "Category"
                        size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary
                    }
                    Flow {
                        id: catPickFlow
                        onActiveFocusChanged: if (activeFocus && cursor < 0) cursor = Math.max(0, options.findIndex(o => ScreenTime.appData.category === o.id))
                        width: parent.width
                        spacing: Theme.s1
                        property int cursor: -1
                        readonly property var options: ScreenTime.categoryOptions
                        activeFocusOnTab: ScreenTime.appReady || ScreenTime.staged
                        Accessible.role: Accessible.List
                        Accessible.name: "Category"
                        property ListKeys keys: ListKeys {
                            axis: "horizontal"
                            count: catPickFlow.options.length
                            current: catPickFlow.cursor
                            onMoved: i => catPickFlow.cursor = i
                            onActivated: i => ScreenTime.setAppCategory(ScreenTime.selectedApp, catPickFlow.options[i].id)
                        }
                        Keys.onPressed: e => { if (keys.handle(e)) e.accepted = true; }
                        Repeater {
                            model: catPickFlow.options
                            Rectangle {
                                id: catPick
                                required property var modelData
                                required property int index
                                FocusRing { focusOf: catPickFlow; visible: shown && catPickFlow.cursor === catPick.index }
                                readonly property bool selected: ScreenTime.appData.category === modelData.id
                                readonly property color tone: st.toneColor(modelData.tone)
                                width: Math.min(catPickFlow.width, catPickLbl.implicitWidth + Theme.s3 * 2)
                                height: Math.max(Theme.sp(26), catPickLbl.implicitHeight + Theme.s1 * 2)
                                radius: height / 2
                                color: selected ? tone : catPickHover.hovered ? Theme.pillHover : Theme.tint(tone, Theme.tintChip)
                                Label {
                                    id: catPickLbl
                                    anchors.centerIn: parent
                                    text: catPick.modelData.label
                                    size: Theme.tCaption; weight: catPick.selected ? Theme.wSemibold : Theme.wMedium
                                    color: catPick.selected ? Theme.contrastInk(catPick.tone) : Theme.textPrimary
                                }
                                HoverHandler { id: catPickHover }
                                MouseArea {
                                    anchors.fill: parent
                                    enabled: ScreenTime.appReady || ScreenTime.staged
                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: ScreenTime.setAppCategory(ScreenTime.selectedApp, catPick.modelData.id)
                                }
                                Accessible.role: Accessible.RadioButton
                                Accessible.name: "Category " + catPick.modelData.label
                                Accessible.checked: catPick.selected
                                Accessible.selected: catPickFlow.activeFocus && catPickFlow.cursor === catPick.index
                                Accessible.onPressAction: ScreenTime.setAppCategory(ScreenTime.selectedApp, catPick.modelData.id)
                            }
                        }
                    }
                }

                Column {
                    visible: ScreenTime.appData.todaySessions.length > 0
                    width: parent.width
                    spacing: Theme.s1
                    Label {
                        text: ScreenTime.appTitles.sessions
                        size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary
                    }
                    Repeater {
                        model: ScreenTime.appData.todaySessions.slice(0, 4)
                        Row {
                            required property var modelData
                            width: parent.width
                            Label {
                                width: parent.width - sessDur.implicitWidth - Theme.s2
                                elide: Text.ElideRight
                                text: modelData.startLabel + " – " + modelData.endLabel
                                size: Theme.tFootnote; color: Theme.textSecondary; tabular: true
                            }
                            Label {
                                id: sessDur
                                text: modelData.durationText
                                size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textPrimary; tabular: true
                            }
                        }
                    }
                }
              }
            }
        }
    }
}
