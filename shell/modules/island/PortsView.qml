import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/ports.mjs" as P
import "../../services/keynav.mjs" as Nav
import "../../services/rowFilter.mjs" as F

FocusScope {
    id: pv
    property real maxHeight: 400
    readonly property bool stackMetrics: Theme.textScale >= 1.5
    readonly property real rowH: Theme.sp(Theme.rowMin) + (stackMetrics ? Theme.sp(28) + Theme.s2 : 0)
    readonly property real portW: Theme.sp(56)
    readonly property real cpuW: Theme.sp(48)
    readonly property real memW: Theme.sp(72)
    readonly property real scopeW: cpuW
    readonly property real openW: portW
    readonly property real stopW: Theme.sp(104)
    readonly property real trailW: portW + scopeW + cpuW + memW + Theme.s2 * 3
    readonly property real headY: Theme.sp(24) + Theme.s2
    readonly property int placeholders: Math.max(2, Math.min(5, Math.floor((maxHeight - headY) / rowH)))
    readonly property real placeholderH: placeholders * rowH
    readonly property string phase: Ports.phase
    readonly property bool shaped: phase === "ready" || phase === "loading"
    readonly property real topY: shaped ? headY : 0
    readonly property real listMax: Math.max(2 * rowH, maxHeight - headY)
    property bool keyboard: false
    property string selKey: ""
    property Item hoverRow: null
    readonly property int selIndex: Ports.shown.indexOf(selKey)
    property real sheen: 0
    property bool filterOpen: false
    readonly property bool filterShown: filterOpen || Ports.filter !== ""
    readonly property bool noMatch: phase === "ready" && Ports.count === 0 && Ports.filter !== ""

    implicitWidth: parent ? parent.width : Theme.panelM
    implicitHeight: phase === "ready" ? topY + (noMatch ? rowH : list.height) : topY + stage.height
    height: implicitHeight
    focus: true
    activeFocusOnTab: true
    Accessible.role: Accessible.List
    Accessible.name: "Open ports"
    FocusRing { cornerRadius: Theme.r2 }

    Component.onCompleted: Ports.watch()
    Component.onDestruction: { Ports.setFilter(""); Ports.unwatch(); }
    Binding { target: Ports; property: "hold"; value: pv.hoverRow !== null || pv.keyboard }

    NumberAnimation on sheen {
        running: pv.phase === "loading" && pv.visible && !Theme.reduceMotion
        from: 0; to: 1
        duration: Theme.shimmerMs
        loops: Animation.Infinite
    }

    function openFilter(typed) {
        filterOpen = true;
        filterField.take(typed === "");
        if (typed !== "") filterField.insert(filterField.cursorPosition, typed);
    }
    function leaveFilter() {
        filterOpen = false;
        pv.forceActiveFocus(Qt.TabFocusReason);
    }
    function fieldKey(e) {
        Island.noteKey();
        if (Nav.navigates(e.key) && e.key !== Qt.Key_Home && e.key !== Qt.Key_End) {
            if (Ports.count > 0) moveTo(Nav.move(e.key, selIndex, Ports.count, { page: Math.max(1, Math.floor(list.height / pv.rowH) - 1) }));
            e.accepted = true;
        } else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && Ports.count > 0) {
            moveTo(selIndex >= 0 ? selIndex : 0);
            e.accepted = true;
        } else if (e.key === Qt.Key_Escape && filterField.text === "") {
            leaveFilter();
            e.accepted = true;
        }
    }

    function moveTo(at) {
        if (at < 0 || at >= Ports.count) return;
        keyboard = true;
        if (pv.Window.activeFocusItem !== pv) pv.forceActiveFocus(Qt.TabFocusReason);
        selKey = Ports.shown[at];
        list.positionViewAtIndex(at, ListView.Contain);
    }
    function move(by) {
        if (Ports.count === 0) return;
        moveTo(Math.max(0, Math.min(Ports.count - 1, (selIndex < 0 ? (by > 0 ? -1 : Ports.count) : selIndex) + by)));
    }

    property bool holdForce: false
    property Item heldPill: null
    function act(action) {
        const item = list.itemAtIndex(selIndex);
        if (!item || !item.stopPill) return;
        holdForce = action === "force";
        heldPill = item.stopPill;
        heldPill.begin();
    }
    function letGo() {
        if (heldPill) heldPill.end();
        heldPill = null;
    }
    onActiveFocusChanged: if (!activeFocus) letGo()
    Keys.onReleased: e => {
        if ((e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) && !e.isAutoRepeat && heldPill) { letGo(); e.accepted = true; }
    }

    function openSel() {
        const item = list.itemAtIndex(selIndex);
        if (item && item.openable) Ports.openUrl(item.port, item.host);
    }

    Keys.onPressed: e => {
        Island.noteKey();
        const plain = !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier));
        if (plain && Nav.navigates(e.key) && Ports.count > 0) moveTo(Nav.move(e.key, selIndex, Ports.count, { page: Math.max(1, Math.floor(list.height / pv.rowH) - 1) }));
        else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && plain && pv.Window.activeFocusItem === pv && selIndex >= 0) openSel();
        else if ((e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) && pv.phase === "ready" && selIndex >= 0) { if (!e.isAutoRepeat) act((e.modifiers & Qt.ShiftModifier) ? "force" : "stop"); }
        else if (e.key === Qt.Key_O && (e.modifiers & Qt.ControlModifier)) openSel();
        else if (e.key === Qt.Key_Escape && Ports.armedKey !== "") { letGo(); Ports.letGo(Ports.armedKey); }
        else if (e.key === Qt.Key_Escape && pv.filterShown) { filterField.clear(); filterOpen = false; }
        else {
            const start = pv.phase === "ready" ? F.starts({ text: e.text, ctrl: !!(e.modifiers & Qt.ControlModifier), alt: !!(e.modifiers & Qt.AltModifier), meta: !!(e.modifiers & Qt.MetaModifier), f: e.key === Qt.Key_F }) : "";
            if (start === "") return;
            openFilter(start === "type" ? e.text : "");
        }
        e.accepted = true;
    }

    Item {
        id: head
        visible: pv.shaped
        width: parent.width
        height: Theme.sp(24)
        Skeleton {
            visible: pv.phase === "loading"
            x: Theme.rowInset
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.sp(72); height: Theme.sp(10)
            phase: pv.sheen
        }
        Label {
            visible: pv.phase === "ready" && !pv.filterShown
            x: Theme.rowInset
            anchors.verticalCenter: parent.verticalCenter
            text: Ports.countText
            size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.textTertiary
            opacity: Ports.refreshing ? 0.6 : 1
            Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }
        }
        Ui.SearchField {
            id: filterField
            visible: pv.filterShown
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(Theme.sp(96), (cols.visible ? cols.x - Theme.s2 : parent.width) - matchCount.width - Theme.s2)
            height: parent.height
            tabbable: false
            placeholder: "Filter ports"
            name: "Filter ports"
            description: Ports.countText
            onTextChanged: Ports.setFilter(text)
            onTypingChanged: if (!typing && text === "") pv.filterOpen = false
            onKeyPressed: e => pv.fieldKey(e)
        }
        Label {
            id: matchCount
            visible: pv.filterShown
            anchors { left: filterField.right; leftMargin: Theme.s2; verticalCenter: parent.verticalCenter }
            text: Ports.filter !== "" ? Ports.countText : ""
            size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.textTertiary; tabular: true
        }
        Row {
            id: cols
            visible: pv.phase === "ready" && (!pv.filterShown || parent.width - implicitWidth > Theme.sp(220))
            height: parent.height
            anchors { right: parent.right; rightMargin: Theme.rowInset; verticalCenter: parent.verticalCenter }
            spacing: Theme.s2
            Item {
                width: pv.portW; height: parent.height
                Label {
                    anchors.centerIn: parent
                    text: "Port" + (Ports.sortKey === "port" ? (Ports.sortDir < 0 ? " ↓" : " ↑") : "")
                    size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.textTertiary
                }
                Accessible.role: Accessible.Button
                Accessible.name: "Sort by port"
                Accessible.description: Ports.sortKey === "port" ? (Ports.sortDir < 0 ? "sorted descending" : "sorted ascending") : ""
                Accessible.onPressAction: Ports.chooseSort("port")
                activeFocusOnTab: true
                Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { Ports.chooseSort("port"); e.accepted = true; } }
                FocusRing { cornerRadius: Theme.r1 }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Ports.chooseSort("port") }
            }
            Item { width: pv.scopeW; height: parent.height }
            Item {
                width: pv.cpuW; height: parent.height
                Label {
                    anchors.centerIn: parent
                    text: "CPU" + (Ports.sortKey === "cpu" ? (Ports.sortDir < 0 ? " ↓" : " ↑") : "")
                    size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.textTertiary
                }
                HoverHandler { id: portsCpuHover }
                Tip { text: "100% is the whole machine busy"; shown: portsCpuHover.hovered; below: true }
                Accessible.role: Accessible.Button
                Accessible.name: "Sort by CPU"
                Accessible.description: Ports.sortKey === "cpu" ? (Ports.sortDir < 0 ? "sorted descending" : "sorted ascending") : ""
                Accessible.onPressAction: Ports.chooseSort("cpu")
                activeFocusOnTab: true
                Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { Ports.chooseSort("cpu"); e.accepted = true; } }
                FocusRing { cornerRadius: Theme.r1 }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Ports.chooseSort("cpu") }
            }
            Item {
                width: pv.memW; height: parent.height
                Label {
                    anchors.centerIn: parent
                    text: "Memory" + (Ports.sortKey === "memory" ? (Ports.sortDir < 0 ? " ↓" : " ↑") : "")
                    size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.textTertiary
                }
                Accessible.role: Accessible.Button
                Accessible.name: "Sort by memory"
                Accessible.description: Ports.sortKey === "memory" ? (Ports.sortDir < 0 ? "sorted descending" : "sorted ascending") : ""
                Accessible.onPressAction: Ports.chooseSort("memory")
                activeFocusOnTab: true
                Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { Ports.chooseSort("memory"); e.accepted = true; } }
                FocusRing { cornerRadius: Theme.r1 }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Ports.chooseSort("memory") }
            }
        }
    }

    Column {
        id: stage
        y: pv.topY
        width: parent.width
        opacity: pv.phase !== "ready" ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        height: pv.phase !== "ready" ? implicitHeight : 0

        Column {
            visible: pv.phase === "loading"
            width: parent.width
            Repeater {
                model: pv.placeholders
                Item {
                    width: parent.width
                    height: pv.rowH
                    Skeleton { x: Theme.rowInset; anchors.verticalCenter: parent.verticalCenter; width: Theme.rowMark; height: width; radius: Theme.r1; phase: pv.sheen }
                    Column {
                        x: Theme.rowInset + Theme.rowMark + Theme.rowGap
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.s1 + 2
                        Skeleton { width: Theme.sp(150); height: Theme.sp(12); phase: pv.sheen }
                        Skeleton { width: Theme.sp(110); height: Theme.sp(10); phase: pv.sheen }
                    }
                    Skeleton { anchors { right: parent.right; rightMargin: Theme.rowInset; verticalCenter: parent.verticalCenter } width: pv.trailW; height: Theme.sp(12); phase: pv.sheen }
                }
            }
        }

        Ui.EmptyState {
            visible: pv.phase === "empty"
            width: parent.width
            topPadding: Theme.s5; bottomPadding: Theme.s5
            glyph: "\u{f048d}"
            title: "No local servers"
            body: "Your development servers listening on this machine show up here."
        }

        Item {
            visible: pv.phase === "error"
            width: parent.width
            height: errorNotice.height + Theme.s5
            Ui.Notice {
                id: errorNotice
                y: Theme.s2
                glyph: "\u{f0026}"
                title: "Can't read listening ports"
                detail: "The port list isn't available right now."
                action: "Read ports again"
                onActed: Ports.retry()
            }
        }
    }

    Label {
        visible: pv.noMatch
        x: Theme.rowInset
        y: pv.topY
        width: parent.width - Theme.rowInset * 2
        height: pv.rowH
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        text: "No ports match \u201c" + Ports.filter + "\u201d"
        size: Theme.tSub; color: Theme.textTertiary
    }

    ScrollFade { flickable: list }
    ScrollHint { flickable: list; inside: true }
    ListView {
        id: list
        y: pv.topY
        opacity: pv.phase === "ready" ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        width: parent.width
        height: pv.phase === "ready" ? Math.min(contentHeight, pv.listMax) : 0
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: Ports.rows
        remove: Transition {
            enabled: !Theme.reduceMotion
            ParallelAnimation {
                NumberAnimation { property: "opacity"; to: 0; duration: Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                NumberAnimation { property: "height"; to: 0; duration: Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
            }
        }
        displaced: Transition {
            enabled: !Theme.reduceMotion
            NumberAnimation { property: "y"; duration: Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        }

        FluidHighlight {
            parent: list.contentItem
            radius: Theme.r2
            target: pv.keyboard ? list.itemAtIndex(pv.selIndex) : pv.hoverRow
            ring: pv.keyboard
        }

        delegate: Item {
            id: row
            required property int index
            required property string key
            required property int port
            required property string host
            required property string proc
            required property string title
            required property int pid
            required property int start
            required property string agent
            required property string parentApp
            required property real cpu
            required property string memText
            required property string monogram
            required property string scope
            required property string sub
            required property bool openable
            required property string note
            readonly property var entry: DesktopEntries.heuristicLookup(proc) || (parentApp !== "" ? DesktopEntries.heuristicLookup(parentApp) : null)
            readonly property string iconPath: entry && entry.icon ? NotifAdapters.iconSource(entry.icon) : ""
            readonly property bool lit: pv.hoverRow === row || (pv.keyboard && pv.selKey === key)
            readonly property bool armed: Ports.armedKey === key
            readonly property Item stopPill: {
                const active = pv.stackMetrics ? stackedLoader.item : trailLoader.item;
                return active ? active.stopPill : null;
            }
            readonly property bool stuck: P.noteWarns(note)
            readonly property bool holdsKeys: {
                for (let p = row.Window.activeFocusItem; p; p = p.parent) if (p === row) return true;
                return false;
            }
            readonly property bool offered: !Ports.busy && (lit || armed || stuck || holdsKeys)
            width: list.width
            height: pv.rowH
            clip: true
            Accessible.role: Accessible.ListItem
            Accessible.selected: pv.keyboard && pv.selKey === key
            Accessible.name: title + ", port " + port + ", " + (cpu < 0 ? "" : Math.round(cpu) + "% CPU, ") + memText + (scope === "lan" ? ", on this network" : ", local")

            ListRow {
                anchors.fill: parent
                minHeight: pv.rowH
                lead: Item {
                    anchors.fill: parent
                    IconImage { anchors.fill: parent; visible: row.iconPath !== ""; source: row.iconPath; asynchronous: true }
                    Rectangle {
                        visible: row.iconPath === ""
                        anchors.fill: parent
                        radius: Theme.r1
                        color: Theme.pill
                        Label { anchors.centerIn: parent; text: row.monogram; size: Theme.tFootnote; weight: Theme.wBold; color: Theme.textSecondary }
                    }
                }
                title: row.title
                titleWeight: Theme.wMedium
                titleSize: Theme.tBody
                sub: row.note !== "" ? row.note : row.sub
                subColor: row.stuck ? Theme.orange : Theme.textTertiary
                forceStacked: false
                trail: Loader {
                    id: trailLoader
                    visible: !pv.stackMetrics
                    active: visible
                    sourceComponent: portTrail
                    width: visible ? pv.trailW : 0
                    height: Theme.sp(28)
                }
                Loader {
                    id: stackedLoader
                    visible: pv.stackMetrics
                    active: visible
                    sourceComponent: portTrail
                    width: pv.width - Theme.rowInset * 2 - Theme.rowMark - Theme.rowGap
                    height: visible ? Theme.sp(28) : 0
                }
            }


            Component {
                id: portTrail
                Item {
                    readonly property Item stopPill: stopBtn
                    width: parent ? parent.width : pv.trailW
                    height: parent ? parent.height : Theme.sp(28)
                    Row {
                        id: nums
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.s2
                        opacity: row.offered ? 0 : 1
                        Rectangle {
                            width: pv.portW; height: Theme.sp(22)
                            radius: Theme.r1
                            color: Theme.pill
                            Label { anchors.centerIn: parent; text: ":" + row.port; size: Theme.tFootnote; weight: Theme.wMedium; tabular: true; color: Theme.textSecondary }
                        }
                        Item {
                            width: pv.scopeW; height: Theme.sp(22)
                            Rectangle {
                                visible: row.scope === "lan"
                                anchors.centerIn: parent
                                width: lanText.implicitWidth + Theme.s3; height: Theme.sp(20)
                                radius: Theme.r1
                                color: Theme.tint(Theme.orange, Theme.tintNotice)
                                Label {
                                    id: lanText
                                    anchors.centerIn: parent
                                    text: "LAN"
                                    size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.orange
                                }
                            }
                        }
                        Label {
                            width: pv.cpuW; horizontalAlignment: Text.AlignRight
                            text: P.cpuText(row.cpu)
                            size: Theme.tSub; weight: Theme.wMedium; tabular: true; color: Theme.textPrimary
                        }
                        Label {
                            width: pv.memW; horizontalAlignment: Text.AlignRight
                            text: row.memText
                            size: Theme.tSub; tabular: true; color: Theme.textSecondary
                        }
                    }
                    Row {
                        id: acts
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.s2
                        visible: row.offered
                        Rectangle {
                            width: pv.portW; height: Theme.sp(22)
                            radius: Theme.r1
                            color: Theme.pill
                            Label { anchors.centerIn: parent; text: ":" + row.port; size: Theme.tFootnote; weight: Theme.wMedium; tabular: true; color: Theme.textSecondary }
                        }
                        Item {
                            width: pv.scopeW; height: Theme.sp(28)
                            Rectangle {
                                visible: row.scope === "lan"
                                anchors.centerIn: parent
                                width: actLanText.implicitWidth + Theme.s3; height: Theme.sp(20)
                                radius: Theme.r1
                                color: Theme.tint(Theme.orange, Theme.tintNotice)
                                Label {
                                    id: actLanText
                                    anchors.centerIn: parent
                                    text: "LAN"
                                    size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.orange
                                }
                            }
                        }
                        Item {
                            width: pv.openW; height: Theme.sp(28)
                            Ui.Button {
                                anchors.fill: parent
                                visible: row.openable
                                size: Theme.tFootnote
                                kind: "quiet"
                                text: "Open"
                                label: "Open " + row.title + " on port " + row.port
                                onClicked: Ports.openUrl(row.port, row.host)
                            }
                        }
                        Ui.HoldPill {
                            id: stopBtn
                            width: pv.stopW
                            implicitHeight: Theme.sp(28)
                            size: Theme.tFootnote
                            readonly property string action: pv.holdForce && pv.heldPill === stopBtn ? "force" : "stop"
                            text: action === "force" ? "Hold to quit" : "Hold to stop"
                            Accessible.name: (action === "force" ? "Hold to force quit " : "Hold to stop ") + row.title + " on port " + row.port
                            onHoldingChanged: if (holding) Ports.holdRow(row.key, action); else if (!fired) Ports.letGo(row.key)
                            onConfirmed: { Ports.confirmRow(row.key, action, row.title); if (pv.heldPill === stopBtn) { pv.heldPill = null; pv.holdForce = false; } }
                        }
                    }
                }
            }

            HoverHandler {
                onHoveredChanged: {
                    if (hovered) { pv.keyboard = false; pv.selKey = row.key; pv.hoverRow = row; }
                    else if (pv.hoverRow === row) pv.hoverRow = null;
                }
            }
        }
    }
}
