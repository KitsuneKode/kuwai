import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/running.mjs" as R
import "../../services/tileMarks.mjs" as Marks
import "../../services/keynav.mjs" as Nav

Item {
    id: row
    required property string key
    required property int index
    required property Item panel
    readonly property bool heading: key[0] === "#"
    readonly property var info: Running.rows[key] || null
    readonly property var job: Running.jobs[key] || null
    readonly property var next: R.next(info || undefined, job, job && job.byKey ? Running.rows[job.byKey] : null)
    readonly property bool warns: R.jobWarns(job)
    readonly property bool open: panel.openKey === key && !!info
    readonly property bool picked: panel.keyboard && panel.selKey === key
    readonly property Item place: heading ? headLine : plate
    readonly property real leadH: heading ? headLine.height : panel.rowH
    onHeightChanged: if (selected) Qt.callLater(panel.reveal)
    readonly property bool selected: panel.selKey === key
    onSelectedChanged: mark()
    Component.onCompleted: mark()
    function mark() { if (selected) panel.selRow = row; else if (panel.selRow === row) panel.selRow = null; }
    readonly property bool lit: picked || panel.hoverRow === row
    readonly property string name: info ? R.title(info) : ""
    readonly property string words: job && !job.process ? R.jobText(job) : info ? R.sub(info, panel.mode) : ""
    width: ListView.view ? ListView.view.width : 0
    height: heading ? headLine.height : panel.rowH + (detail.item ? detail.item.height : 0)
    opacity: job && job.phase === "gone" ? 0.75 : 1
    Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.colorMs } }

    Accessible.role: heading && !folds ? Accessible.Heading : Accessible.ListItem
    Accessible.name: said
    readonly property string said: heading ? headText : info ? [name, words, info.section === "system" && info.about ? R.lockText(info) : "", panel.ports ? "" : R.cpuText(info.cpu, Running.cpus) + " processor",
        panel.ports ? "" : R.memText(R.footprint(info)) + " memory", ...info.ports.slice(0, 2).map(p => "port " + p.port + ", " + R.reachText(p).toLowerCase())].filter(Boolean).join(", ") : ""
    Accessible.selected: picked
    Accessible.description: heading ? "" : open ? "Details shown" : "Press for details"
    Accessible.onPressAction: heading ? (folds && Running.toggleSystem()) : press()

    readonly property bool folds: key === "#system" && panel.canFold
    readonly property string headText: heading ? R.headText(key) : ""

    function act() {
        const does = next.act, of = does === "keeper" ? job.byKey : key;
        panel.goHome();
        if (does === "force") Running.force(of, "");
        else if (does !== "") Running.ask(of, "");
    }
    function press() { panel.selKey = key; panel.toggle(key); }
    function controls() {
        const out = [], walk = it => {
            for (const c of it.children) {
                if (!c.visible) continue;
                if (c.runningStep === true) out.push(c);
                else walk(c);
            }
        };
        walk(row);
        return out;
    }
    function focusFirst() {
        const all = controls();
        if (all.length) all[0].forceActiveFocus(Qt.TabFocusReason);
    }
    function hop(by) {
        const all = controls(), at = all.findIndex(c => c.activeFocus) + by;
        if (at < 0 || at >= all.length) { panel.goHome(); if (at >= all.length) panel.step(Qt.Key_Down); return; }
        all[at].forceActiveFocus(Qt.TabFocusReason);
    }
    Keys.onPressed: e => {
        Island.noteKey();
        if (e.key === Qt.Key_Down || e.key === Qt.Key_Right) hop(1);
        else if (e.key === Qt.Key_Up || e.key === Qt.Key_Left) hop(-1);
        else if (e.key === Qt.Key_Escape) panel.goHome();
        else if (Nav.activates(e.key)) return;
        else if (!panel.starts(e)) return;
        e.accepted = true;
    }

    Rectangle {
        anchors.fill: parent
        visible: row.open
        radius: Theme.r2
        color: Theme.card
    }
    Item {
        id: headLine
        readonly property bool chosen: row.heading && row.picked
        visible: row.heading
        width: parent.width
        height: visible ? Theme.sp(30) : 0
        Label {
            id: headWord
            x: Theme.rowInset
            anchors { bottom: parent.bottom; bottomMargin: Theme.s1 }
            text: row.headText
            size: Theme.tFootnote; weight: Theme.wSemibold; color: row.lit && row.folds ? Theme.textSecondary : Theme.textTertiary
        }
        Icon {
            visible: row.folds
            anchors { left: headWord.right; leftMargin: Theme.s1; verticalCenter: headWord.verticalCenter }
            name: Running.systemOpen ? "caret-down" : "caret-right"
            size: Theme.sp(Theme.tCaption)
            color: Theme.textTertiary
        }
    }

    MouseArea {
        width: parent.width
        height: row.leadH
        enabled: !row.heading || row.folds
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        Accessible.ignored: true
        onClicked: row.heading ? Running.toggleSystem() : row.press()
    }

    Item {
        id: plate
        readonly property bool chosen: !row.heading && row.picked
        visible: !row.heading
        width: parent.width
        height: row.panel.rowH
    }
    ListRow {
        id: line
        visible: !row.heading
        width: parent.width
        height: minHeight
        minHeight: row.panel.lineH
        markSize: row.panel.markW
        lead: Item {
            anchors.fill: parent
            readonly property string logo: row.info ? R.logo(row.info.label) : ""
            readonly property var entry: row.info && row.info.section === "app" && row.info.id ? DesktopEntries.heuristicLookup(row.info.id) : null
            readonly property string path: logo ? Theme.mark(Qt.resolvedUrl("../../assets/" + logo)) : entry && entry.icon ? NotifAdapters.iconSource(entry.icon) : ""
            IconImage { anchors.fill: parent; visible: parent.path !== ""; source: parent.path; asynchronous: true }
            Ui.MarkTile {
                readonly property string sign: row.info ? R.sign(row.info) : ""
                readonly property var byName: Marks.letterMark(row.name)
                visible: parent.path === ""
                anchors.fill: parent
                size: Math.round(parent.width)
                icon: sign
                letter: sign ? "" : byName.letter
                tone: sign ? Marks.toneOf(sign) : byName.tone
            }
        }
        title: row.name
        titleWeight: Theme.wMedium
        titleSize: Theme.tBody
        sub: row.words
        subColor: row.warns ? Theme.orange : Theme.textTertiary
        forceStacked: false
        trail: Item { width: row.panel.stacked ? 0 : tail.width; height: Theme.sp(28) }
    }
    Item {
        id: tail
        visible: !row.heading
        anchors { right: parent.right; rightMargin: Theme.rowInset }
        y: row.panel.stacked ? line.height - Theme.s1 : (line.height - height) / 2
        width: side.width + (side.width > 0 ? Theme.s2 : 0) + nums.width
        height: Theme.sp(28)
        Row {
            id: side
            height: parent.height
            spacing: Theme.s2
            Loader {
                id: button
                readonly property bool wanted: row.next.act !== "" && (row.lit || row.open || row.warns || activeFocus)
                readonly property bool runningStep: true
                visible: wanted
                active: wanted
                focus: true
                sourceComponent: row.next.hold ? holdFace : pressFace
            }
            RunningPort {
                visible: !!row.info && row.info.ports.length > 0 && !row.warns && (row.panel.ports || !row.panel.tight || !button.wanted)
                anchors.verticalCenter: parent.verticalCenter
                ports: row.info ? row.info.ports : []
                spelled: row.panel.ports && (!row.panel.tight || !button.wanted)
                slot: row.panel.portW
            }
        }
        Row {
            id: nums
            anchors.right: parent.right
            height: parent.height
            spacing: Theme.s2
            Label {
                visible: !row.panel.ports && !row.warns
                width: row.panel.cpuW; horizontalAlignment: Text.AlignRight
                anchors.verticalCenter: parent.verticalCenter
                readonly property string heat: row.info ? R.tone(row.info.cpu, Running.cpus) : ""
                text: row.info ? R.cpuText(row.info.cpu, Running.cpus) : ""
                size: Theme.tSub; weight: Theme.wMedium; tabular: true
                color: heat === "red" ? Theme.red : heat === "orange" ? Theme.orange : Theme.textPrimary
            }
            Label {
                visible: !row.panel.ports && !row.warns
                width: row.panel.memW; horizontalAlignment: Text.AlignRight
                anchors.verticalCenter: parent.verticalCenter
                text: row.info ? R.memText(R.footprint(row.info)) : ""
                size: Theme.tSub; tabular: true; color: Theme.textSecondary
            }
            Icon {
                width: row.panel.caretW
                anchors.verticalCenter: parent.verticalCenter
                name: row.open ? "caret-down" : "caret-right"
                size: Theme.sp(Theme.tCaption)
                color: Theme.textTertiary
            }
        }
    }
    Component {
        id: pressFace
        Ui.Button {
            focus: true
            height: Theme.sp(28); implicitHeight: height; size: Theme.tFootnote
            text: row.next.text
            label: row.next.said
            onClicked: row.act()
        }
    }
    Component {
        id: holdFace
        Ui.HoldPill {
            focus: true
            implicitHeight: Theme.sp(28); size: Theme.tFootnote
            text: row.next.text
            Accessible.name: row.next.said
            onConfirmed: row.act()
        }
    }
    Loader {
        id: detail
        y: row.panel.rowH
        width: parent.width
        active: row.open
        sourceComponent: RunningDetail { info: row.info; key: row.key; panel: row.panel; width: row.width }
    }
    readonly property bool pointed: over.hovered && panel.pointing && !(heading && !folds)
    onPointedChanged: {
        if (pointed) { panel.keyboard = false; panel.selKey = key; panel.hoverRow = row; }
        else if (panel.hoverRow === row) panel.hoverRow = null;
    }
    HoverHandler { id: over }
}
