import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/links.mjs" as Links
import "../../services/sizes.mjs" as Sizes
import "../../services/readline.mjs" as Readline

FocusScope {
    id: pv
    property var list: null
    signal found(var packages)
    property int sel: -1
    property bool keyboard: false
    property ListKeys keys: ListKeys {
        count: pv.shown.length
        current: pv.sel
        page: Math.max(1, Math.floor(rows.height / Theme.sp(46)) - 1)
        onMoved: i => { pv.keyboard = true; pv.sel = i; rows.positionViewAtIndex(i, ListView.Contain); }
        onActivated: i => { const n = pv.shown[i].name; pv.open = pv.open === n ? "" : n; rows.positionViewAtIndex(i, ListView.Contain); }
    }
    onShownChanged: sel = Math.min(sel, shown.length - 1)
    property bool pinned: false
    property string filter: ""
    property string kind: "all"
    property string open: ""
    readonly property var shown: {
        const q = filter.trim().toLowerCase();
        return (list || []).filter(p => (kind === "all" || (kind === "aur" && p.aur) || (kind === "held" && Updates.isHeld(p.name)))
            && (!q || p.name.indexOf(q) >= 0 || String(p.desc || "").toLowerCase().indexOf(q) >= 0));
    }
    function mb(b) { return Sizes.bytes(b); }
    function load() { if (!pinned && !reader.running) reader.running = true; }
    onVisibleChanged: if (visible && !list) load()
    Process {
        id: reader
        command: [Paths.bin + "/kuwai-pkgs", "installed"]
        stdout: StdioCollector { onStreamFinished: { try { const d = JSON.parse(text); if (Array.isArray(d)) pv.found(d); } catch (e) {} } }
    }

    Column {
        id: head
        x: Theme.s5; y: Theme.s4
        width: pv.width - Theme.s5 * 2
        spacing: Theme.s3
        Item {
            width: parent.width; height: Math.max(Theme.sp(30), title.implicitHeight)
            Label { id: title; anchors.verticalCenter: parent.verticalCenter; text: "Your packages"; size: Theme.tTitle3; weight: Theme.wSemibold }
            Label {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: !pv.list ? "Reading…" : pv.shown.length + " of " + pv.list.length + (Object.keys(Updates.held).length ? " · " + Object.keys(Updates.held).length + " held" : "")
                size: Theme.tFootnote; color: Theme.textTertiary
                tabular: true
            }
        }
        Rectangle {
            width: parent.width; height: Theme.sp(34); radius: Theme.r2
            color: Theme.wash(1)
            border.width: 1; border.color: field.activeFocus ? Theme.accent : Theme.cardEdge
            TextInput {
                id: field
                focus: true
                activeFocusOnTab: true
                Accessible.role: Accessible.EditableText
                Accessible.name: "Filter packages"
                Accessible.description: pv.sel >= 0 && pv.shown[pv.sel] ? pv.shown[pv.sel].name : ""
                Keys.onPressed: e => {
                    if (e.key === Qt.Key_Home || e.key === Qt.Key_End || e.key === Qt.Key_Space) return;
                    if (pv.keys.handle(e)) e.accepted = true;
                    else Readline.handleKey(field, e);
                }
                anchors { fill: parent; leftMargin: Theme.s3; rightMargin: Theme.s3 }
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                color: Theme.textPrimary
                font.family: Theme.fontText; font.pixelSize: Theme.sp(Theme.tBody)
                selectByMouse: true
                onTextChanged: pv.filter = text
                Keys.onEscapePressed: event => { if (text) { text = ""; event.accepted = true; } else event.accepted = false; }
            }
            Label {
                visible: field.text === ""
                anchors { left: parent.left; leftMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                text: "Filter by name or description"
                size: Theme.tBody; color: Theme.textTertiary
            }
        }
        Segmented {
            width: parent.width
            options: [{ id: "all", label: "Installed" }, { id: "aur", label: "AUR" }, { id: "held", label: "Held" }]
            current: pv.kind
            onPicked: id => pv.kind = id
        }
    }

    SkeletonRows {
        visible: !pv.list
        anchors { left: parent.left; right: parent.right; top: head.bottom; topMargin: Theme.s3; leftMargin: Theme.s5; rightMargin: Theme.s5 }
        count: 7
        rowH: Theme.sp(46)
        mark: Theme.sp(30)
        markRadius: Theme.sp(15)
        inset: Theme.s2
        lines: [Theme.sp(140), Theme.sp(240)]
        trail: Theme.sp(28)
    }
    ListView {
        id: rows
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: note.top; topMargin: Theme.s3; leftMargin: Theme.s5; rightMargin: Theme.s5; bottomMargin: Theme.s2 }
        clip: true
        spacing: Theme.s1
        boundsBehavior: Flickable.StopAtBounds
        model: ScriptModel { values: pv.shown; objectProp: "name" }
        property Item hoverRow: null
        FluidHighlight { parent: rows.contentItem; target: pv.keyboard ? rows.itemAtIndex(pv.sel) : rows.hoverRow; ring: pv.keyboard; radius: Theme.r2 }
        delegate: Rectangle {
            id: row
            required property var modelData
            required property int index
            readonly property bool expanded: pv.open === modelData.name
            readonly property bool held: Updates.isHeld(modelData.name)
            width: rows.width
            height: Math.max(Theme.sp(46), top.implicitHeight + Theme.s2 * 2) + (expanded ? more.implicitHeight + Theme.s2 : 0)
            radius: Theme.r2
            color: expanded ? Theme.wash(1) : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
            HoverHandler {
                id: rowHover
                onHoveredChanged: {
                    if (hovered && !row.expanded) { pv.keyboard = false; rows.hoverRow = row; }
                    else if (rows.hoverRow === row) rows.hoverRow = null;
                }
            }
            onExpandedChanged: if (expanded && rows.hoverRow === row) rows.hoverRow = null
            TapHandler { onTapped: { pv.sel = row.index; pv.open = row.expanded ? "" : row.modelData.name; } }
            Accessible.role: Accessible.ListItem
            Accessible.selected: pv.sel === row.index
            Accessible.expandable: true
            Accessible.expanded: row.expanded
            Accessible.name: row.modelData.name + " " + row.modelData.version + (row.held ? ", held" : "")
            Accessible.onPressAction: pv.open = row.expanded ? "" : row.modelData.name
            Column {
                id: top
                x: Theme.s3; y: Theme.s2
                width: parent.width - x - lock.width - Theme.s3 * 2
                spacing: 1
                Row {
                    width: parent.width
                    spacing: Theme.s2
                    Label { id: nm; width: Math.min(implicitWidth, parent.width - ver.width - (aurChip.visible ? aurChip.width + Theme.s2 : 0) - Theme.s2); elide: Text.ElideRight; text: row.modelData.name; size: Theme.tBody; weight: Theme.wMedium }
                    Label { id: ver; anchors.baseline: nm.baseline; text: row.modelData.version; size: Theme.tFootnote; color: Theme.textTertiary; tabular: true }
                    Chip { id: aurChip; visible: row.modelData.aur; anchors.verticalCenter: nm.verticalCenter; text: "AUR" }
                }
                Label {
                    width: parent.width; elide: Text.ElideRight
                    text: (row.held ? "Held at " + (Updates.held[row.modelData.name].version || row.modelData.version) + " · " : "") + (row.modelData.desc || "")
                    size: Theme.tFootnote; color: Theme.textSecondary
                }
            }
            Rectangle {
                id: lock
                anchors { right: parent.right; rightMargin: Theme.s3; top: parent.top; topMargin: Theme.s2 }
                width: Theme.sp(30); height: width; radius: width / 2
                color: row.held ? Theme.pillHover : lockHover.hovered ? Theme.pillHover : Theme.pill
                Icon {
                    anchors.centerIn: parent
                    color: row.held ? Theme.textPrimary : Theme.textSecondary
                    name: row.held ? "lock" : "lock-open"
                    size: Theme.glyphM
                }
                HoverHandler { id: lockHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: Updates.setHeld(row.modelData.name, !row.held) }
                activeFocusOnTab: row.expanded
                Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { Updates.setHeld(row.modelData.name, !row.held); e.accepted = true; } }
                FocusRing { cornerRadius: lock.radius }
                Accessible.role: Accessible.CheckBox
                Accessible.checkable: true
                Accessible.checked: row.held
                Accessible.name: (row.held ? "Unpin " : "Keep at " + row.modelData.version + ": ") + row.modelData.name
                Accessible.onPressAction: Updates.setHeld(row.modelData.name, !row.held)
            }
            Column {
                id: more
                visible: row.expanded
                x: Theme.s3; y: top.y + top.implicitHeight + Theme.s2
                width: parent.width - Theme.s3 * 2
                spacing: Theme.s1
                Repeater {
                    model: !row.expanded ? [] : [
                        ["Size", pv.mb(row.modelData.size || 0)],
                        ["Installed", row.modelData.installed || ""],
                        ["License", (row.modelData.licenses || []).join(", ")],
                        ["Needs", (row.modelData.depends || []).length ? (row.modelData.depends || []).length + ": " + row.modelData.depends.slice(0, 8).join(", ") + (row.modelData.depends.length > 8 ? "…" : "") : "nothing"],
                        ["Needed by", (row.modelData.requiredBy || []).join(", ") || "nothing you installed depends on it"]
                    ].filter(x => x[1])
                    delegate: Row {
                        required property var modelData
                        width: more.width
                        spacing: Theme.s2
                        Label { width: Theme.sp(76); text: modelData[0]; size: Theme.tFootnote; color: Theme.textTertiary }
                        Label { width: parent.width - Theme.sp(76) - Theme.s2; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight; text: modelData[1]; size: Theme.tFootnote; color: Theme.textSecondary }
                    }
                }
                Row {
                    spacing: Theme.s2
                    Button {
                        visible: Links.webLink(row.modelData.url || "") !== ""
                        height: Theme.sp(28); size: Theme.tFootnote
                        text: "Project page"
                        onClicked: { Apps.open(Links.webLink(row.modelData.url)); Island.close(); }
                    }
                    Button {
                        height: Theme.sp(28); size: Theme.tFootnote
                        text: row.held ? "Unpin" : "Pin at " + row.modelData.version
                        onClicked: Updates.setHeld(row.modelData.name, !row.held)
                    }
                }
            }
        }
    }
    ScrollFade { flickable: rows }
    ScrollHint { flickable: rows; inside: true }
    Label {
        id: note
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Theme.s5; rightMargin: Theme.s5; bottomMargin: Theme.s4 }
        wrapMode: Text.Wrap
        text: "Pinned packages stay at their current version across updates. Other system packages update together, and nothing changes if a pinned package would break a dependency."
        size: Theme.tCaption; color: Theme.textTertiary
    }
}
