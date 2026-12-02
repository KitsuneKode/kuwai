// The palette, grown out of the island (Super+/, or hold Super): every
// shortcut, every kuwai feature and mode, searchable and runnable.
//
// Data comes from kuwai itself (`hyprctl repl 'return kuwai.palette()'`), so it
// is always the truth of the running config; ↵ runs the chosen entry through
// `hyprctl eval 'kuwai.run(ID)'`. Without kuwai it falls back to `hyprctl binds -j`, read-only.
//
// Type to search (services/shortcutMeta: best match first, synonyms, keys like
// "cmd+t"). Tab / ⇧Tab pick a category · ↑↓ PgUp PgDn choose · ↵ run ·
// ⌃E edit the shortcut in Settings · Esc clears, then closes.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/shortcutMeta.mjs" as SM

FocusScope {
    id: pal
    focus: true
    implicitWidth: Theme.panelL
    implicitHeight: empty ? 64 + emptyState.implicitHeight + 2 * Theme.s5 + 47 : 580
    readonly property bool empty: (loaded || failed) && items.length === 0 && query.trim() === ""
    property bool loaded: false
    property bool failed: false
    function retry() { loaded = false; failed = false; ask.running = true; }

    property var items: []
    property bool runnable: true
    property string query: ""
    property string chip: "All"
    property bool wsOpen: false
    property int current: -1
    property var lastPointer: null
    property bool pointerPicked: false

    // ── Data ─────────────────────────────────────────────────────────────
    readonly property var keyNames: ({
        SUPER: "Super", CTRL: "Ctrl", CONTROL: "Ctrl", ALT: "Alt", SHIFT: "Shift",
        RETURN: "↵", ESCAPE: "Esc", DELETE: "Del", BACKSPACE: "⌫", TAB: "Tab", SPACE: "Space",
        LEFT: "←", RIGHT: "→", UP: "↑", DOWN: "↓", GRAVE: "`", SLASH: "/", BACKSLASH: "\\",
        COMMA: ",", PERIOD: ".", EQUAL: "=", MINUS: "−", BRACKETLEFT: "[", BRACKETRIGHT: "]",
        PRINT: "PrtSc", MOUSE_DOWN: "Scroll ↓", MOUSE_UP: "Scroll ↑", "MOUSE:274": "Middle click",
        XF86AUDIORAISEVOLUME: "Vol +", XF86AUDIOLOWERVOLUME: "Vol −", XF86AUDIOMUTE: "Mute",
        XF86AUDIOMICMUTE: "Mic", XF86MONBRIGHTNESSUP: "Bright +", XF86MONBRIGHTNESSDOWN: "Bright −",
        XF86AUDIOPLAY: "Play", XF86AUDIOPAUSE: "Pause", XF86AUDIONEXT: "Next", XF86AUDIOPREV: "Prev"
    })
    function capsOf(keys) {
        return String(keys).split("+").map(k => k.trim()).filter(k => k).map(k => {
            const u = k.toUpperCase();
            return keyNames[u] || (k.length === 1 ? k.toUpperCase() : k);
        });
    }
    function load(list, live) {
        // One row per action: several key combos for the same thing become
        // alternatives on one row ("⌘⇧V  or  ⌘⌥V"), not duplicate rows.
        const merged = [], byKey = {};
        for (const e of list) {
            const k = (e.kind || "bind") + "|" + (e.group || "") + "|" + (e.text || "");
            if (e.kind === "bind" && byKey[k]) { byKey[k].alt.push(e.keys); continue; }
            const c = Object.assign({ alt: [] }, e);
            merged.push(c);
            if (e.kind === "bind" || !e.kind) byKey[k] = c;
        }
        items = merged.map(e => {
            const parts = String(e.group || "Other").split("|");
            return {
                id: e.id, kind: e.kind || "bind", group: parts[0], sub: parts.slice(1).join(" · "),
                text: e.text ? e.text.charAt(0).toUpperCase() + e.text.slice(1) : "",
                name: e.name || "", on: !!e.on, fixed: !!e.fixed, keys: e.keys || "", altKeys: (e.alt || []).slice(),
                caps: e.keys ? capsOf(e.keys) : [],
                alt: (e.alt || []).slice(0, 1).map(capsOf)
            };
        });
        runnable = live;
        loaded = true;
    }
    Process {
        id: ask
        running: true
        command: ["hyprctl", "repl", "return kuwai.palette()"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { pal.load(JSON.parse(text), true); }
                catch (e) { fallback.running = true; }
            }
        }
    }
    Process {
        id: fallback
        command: ["hyprctl", "binds", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                let all = [];
                try { all = JSON.parse(text); } catch (e) { pal.failed = true; return; }
                const mods = m => [[64, "SUPER"], [4, "CTRL"], [8, "ALT"], [1, "SHIFT"]].filter(([b]) => m & b).map(([, n]) => n);
                pal.load(all.filter(b => b.has_description && b.description).map((b, i) => {
                    const m = b.description.match(/^\[([^\]]+)\]\s*(.*)$/);
                    return { id: "x" + i, kind: "bind", group: m ? m[1] : "Other", text: m ? m[2] : b.description,
                             keys: [...mods(b.modmask), b.key].join(" + ") };
                }), false);
            }
        }
    }

    // ── Results ──────────────────────────────────────────────────────────
    // Browsing: everyday groups first, under headers, workspaces 4–10 folded.
    // Searching: best match first, each row tagged with its group.
    readonly property var chips: SM.chipsOf(items)
    readonly property bool searching: query.trim() !== ""
    readonly property var rows: {
        const ranked = SM.rank(items, query, chip);
        const flat = !searching && chip === "All" ? SM.collapseWorkspaces(ranked, wsOpen) : ranked;
        if (searching) return flat;
        const out = [];
        let last = "";
        for (const e of flat) {
            if (e.group !== last) { out.push({ header: e.group }); last = e.group; }
            out.push(e);
        }
        return out;
    }
    readonly property int count: rows.length ? rows.filter(r => !r.header && r.kind !== "more").length : 0
    onRowsChanged: {
        const keep = rows.findIndex(r => r.kind === "more");
        const wantKeep = keepMore && keep >= 0;
        current = wantKeep ? keep : rows.findIndex(r => !r.header);
        keepMore = false;
        Qt.callLater(() => {
            if (!list) return;
            list.forceLayout();
            if (wantKeep && current >= 0 && current < list.count) list.positionViewAtIndex(current, ListView.Contain);
            else list.positionViewAtBeginning();
        });
    }
    property bool keepMore: false
    onChipChanged: chipList.positionViewAtIndex(Math.max(0, chips.findIndex(c => c.id === chip)), ListView.Contain)
    function stepChip(d) {
        if (!chips.length) return;
        const i = Math.max(0, chips.findIndex(c => c.id === chip));
        chip = chips[(i + d + chips.length) % chips.length].id;
    }
    function move(d) {
        if (!count && !rows.some(r => r.kind === "more")) return;
        let i = current;
        do { i = (i + d + rows.length) % rows.length; } while (rows[i].header);
        current = i;
        list.positionViewAtIndex(current, ListView.Contain);
        if (current <= 1) list.positionViewAtBeginning();
    }
    function page(d) {
        for (let n = 0; n < 8; n++) move(d);
    }
    function run(e) {
        if (!e || e.header) return;
        if (e.kind === "more") { keepMore = true; wsOpen = !wsOpen; return; }
        if (!runnable) return;
        Island.close();
        // Over Hyprland's socket (no process); ids are kuwai's own: b12, f:name, m:name.
        if (/^(b\d+|[fm]:[A-Za-z0-9_]+)$/.test(e.id)) Hyprland.dispatch("kuwai.run('" + e.id + "')");
    }
    function canEdit(e) { return !!e && !e.header && e.kind === "bind" && !e.fixed && runnable; }
    function edit(e) { if (canEdit(e)) Island.openShortcuts(e.text); }

    component ShortcutMark: Rectangle {
        id: mk
        property var entry: null
        readonly property var meta: SM.iconOf(entry || {})
        readonly property string art: {
            if (!entry) return "";
            const b = meta.brand ? Kittymux.brand(meta.brand) : "";
            if (b) return b;
            for (const a of meta.apps) { const s = NotifAdapters.entryIcon(a); if (s) return s; }
            for (const a of meta.apps) { const s = NotifAdapters.iconForApp(a); if (s) return s; }
            return "";
        }
        readonly property bool showsArt: artImg.status === Image.Ready
        width: Theme.sp(24); height: width
        radius: Theme.r1
        color: showsArt ? "transparent" : Theme.wash(1)
        border.width: showsArt ? 0 : 1
        border.color: Theme.edge(0)
        Image {
            id: artImg
            anchors.fill: parent
            visible: mk.showsArt
            source: mk.art
            sourceSize: Qt.size(mk.width * 2, mk.height * 2)
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            smooth: true; mipmap: true
        }
        Icon {
            visible: !mk.showsArt
            anchors.centerIn: parent
            name: mk.meta.glyph
            size: Theme.sp(14)
            color: Theme.textSecondary
        }
    }

    // ── Search ───────────────────────────────────────────────────────────
    Item {
        id: searchBar
        x: 20; y: 12
        width: parent.width - 40; height: 40
        Text { id: lens; anchors.verticalCenter: parent.verticalCenter; text: "\u{f0349}"; font.family: Theme.fontGlyph; font.pixelSize: Theme.glyphM; color: Theme.textTertiary }
        TextInput {
            id: field
            anchors { left: lens.right; leftMargin: 12; right: parent.right; verticalCenter: parent.verticalCenter }
            focus: true
            font.family: Theme.fontText
            font.pixelSize: Theme.sp(Theme.glyphM)
            color: Theme.textPrimary
            selectionColor: Qt.alpha(Theme.accent, 0.4)
            onTextChanged: pal.query = text
            Keys.onPressed: event => {
                const k = event.key;
                const ctrl = !!(event.modifiers & Qt.ControlModifier);
                if (k === Qt.Key_Down) pal.move(1);
                else if (k === Qt.Key_Up) pal.move(-1);
                else if (k === Qt.Key_PageDown) pal.page(1);
                else if (k === Qt.Key_PageUp) pal.page(-1);
                else if (k === Qt.Key_Tab) pal.stepChip(1);
                else if (k === Qt.Key_Backtab) pal.stepChip(-1);
                else if (ctrl && k === Qt.Key_E) pal.edit(pal.rows[pal.current]);
                else if (k === Qt.Key_Return || k === Qt.Key_Enter) pal.run(pal.rows[pal.current]);
                else if (k === Qt.Key_Escape) { if (text) text = ""; else if (pal.chip !== "All") pal.chip = "All"; else Island.back(); }
                else return;
                event.accepted = true;
            }
            Label {
                visible: !field.text
                anchors.verticalCenter: parent.verticalCenter
                text: pal.items.length ? "Search " + pal.items.length + " shortcuts, apps, features and modes" : "Search shortcuts, features and modes"
                size: Theme.tTitle3; color: Theme.textTertiary
            }
        }
    }

    ListView {
        id: chipList
        visible: pal.chips.length > 1
        x: 16; y: 58
        width: parent.width - 32
        height: Theme.sp(28)
        orientation: ListView.Horizontal
        spacing: Theme.s1
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: pal.chips
        onCountChanged: positionViewAtIndex(Math.max(0, pal.chips.findIndex(c => c.id === pal.chip)), ListView.Contain)
        delegate: Rectangle {
            id: chipItem
            required property var modelData
            readonly property bool on: pal.chip === modelData.id
            height: chipList.height
            width: chipRow.implicitWidth + Theme.s3 * 2
            radius: Theme.r1
            color: on ? Theme.wash(3) : chipArea.containsMouse ? Theme.wash(1) : "transparent"
            border.width: 1
            border.color: on ? Theme.edge(2) : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
            Row {
                id: chipRow
                anchors.centerIn: parent
                spacing: Theme.s1
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: chipItem.modelData.label
                    size: Theme.tFootnote; weight: chipItem.on ? Theme.wSemibold : Theme.wMedium
                    color: chipItem.on ? Theme.textPrimary : Theme.textSecondary
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: String(chipItem.modelData.count)
                    size: Theme.tCaption; tabular: true
                    color: Theme.textTertiary
                }
            }
            MouseArea {
                id: chipArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { pal.chip = chipItem.modelData.id; field.forceActiveFocus(); }
            }
            Accessible.role: Accessible.PageTab
            Accessible.name: chipItem.modelData.label + ", " + chipItem.modelData.count
            Accessible.selected: chipItem.on
            Accessible.onPressAction: pal.chip = chipItem.modelData.id
        }
    }
    Rectangle { id: topRule; x: 0; y: chipList.visible ? chipList.y + chipList.height + Theme.s2 : 63; width: parent.width; height: 1; color: Theme.wash(1) }

    ScrollFade { flickable: list }

    ScrollHint { flickable: list; inside: true }

    SkeletonRows {
        visible: !pal.loaded && !pal.failed
        x: 8; y: topRule.y + 1
        width: parent.width - 16
        count: 8
        rowH: 40
        mark: 0
        inset: 14
        lines: [Theme.sp(200)]
        trail: Theme.sp(90)
    }
    ListView {
        id: list
        x: 8; y: topRule.y + 1
        width: parent.width - 16
        height: parent.height - y - 47
        clip: true
        reuseItems: true
        cacheBuffer: 400
        currentIndex: -1
        highlightFollowsCurrentItem: false
        property Item selRow: null
        FluidHighlight {
            parent: list.contentItem
            target: list.selRow && list.selRow.lit ? list.selRow : null
            instant: !pal.pointerPicked
            inset: 2
            radius: Theme.r2
            fill: Theme.wash(2)
            edge: Theme.edge(0)
        }
        boundsBehavior: Flickable.StopAtBounds
        model: pal.rows

        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property bool header: !!modelData.header
            readonly property bool more: modelData.kind === "more"
            readonly property bool on: index === pal.current
            readonly property bool toggles: modelData.kind === "feature" || modelData.kind === "mode"
            readonly property string tag: pal.searching ? [modelData.group, modelData.sub].filter(x => x).join(" · ")
                : more ? modelData.sub + " · " + modelData.count + " shortcuts" : (modelData.sub || "")
            width: list.width
            height: header ? Theme.sp(32) : Theme.sp(tag ? 46 : 40)

            readonly property bool lit: on && !header
            onLitChanged: if (lit) list.selRow = row
            Component.onCompleted: if (lit) list.selRow = row

            Label {
                visible: row.header
                x: 14; anchors.bottom: parent.bottom; anchors.bottomMargin: 7
                text: row.modelData.header || ""
                size: Theme.tSub; weight: Theme.wSemibold; color: Theme.textTertiary
            }

            ShortcutMark {
                id: mark
                visible: !row.header
                entry: row.header ? null : row.modelData
                anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
            }

            Column {
                visible: !row.header
                anchors { left: mark.right; leftMargin: Theme.s3; right: trail.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
                spacing: 1
                Label { width: parent.width; elide: Text.ElideRight; text: row.modelData.text || ""; size: Theme.tBody; weight: Theme.wSemibold }
                Label { visible: row.tag !== ""; width: parent.width; elide: Text.ElideRight; text: row.tag; size: Theme.tFootnote; color: Theme.textTertiary }
            }

            MouseArea {
                anchors.fill: parent
                enabled: !row.header
                hoverEnabled: true
                cursorShape: pal.runnable || row.more ? Qt.PointingHandCursor : Qt.ArrowCursor
                // Only a pointer that really moves picks (rows appearing under a
                // resting pointer must not steal the keyboard's selection).
                onPositionChanged: mouse => {
                    const g = mapToGlobal(mouse.x, mouse.y);
                    const was = pal.lastPointer;
                    pal.lastPointer = g;
                    if (was && (g.x !== was.x || g.y !== was.y) && pal.current !== row.index) {
                        pal.pointerPicked = true;
                        pal.current = row.index;
                        pal.pointerPicked = false;
                    }
                }
                onClicked: pal.run(row.modelData)
            }

            Row {
                id: trail
                visible: !row.header
                anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                spacing: 4
                Rectangle {
                    id: editBtn
                    visible: row.lit && pal.canEdit(row.modelData)
                    anchors.verticalCenter: parent.verticalCenter
                    height: Theme.sp(22)
                    width: editRow.implicitWidth + Theme.s2 * 2
                    radius: Theme.r1
                    color: editArea.containsMouse ? Theme.wash(3) : Theme.wash(1)
                    border.width: 1
                    border.color: Theme.edge(1)
                    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                    Row {
                        id: editRow
                        anchors.centerIn: parent
                        spacing: Theme.s1
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "pencil-simple"; size: Theme.sp(12); color: Theme.textSecondary }
                        Label { anchors.verticalCenter: parent.verticalCenter; text: "Edit"; size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textSecondary }
                    }
                    MouseArea {
                        id: editArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pal.edit(row.modelData)
                    }
                    Tip { text: "Change it in Settings  Ctrl+E"; shown: editArea.containsMouse; below: true }
                    Accessible.role: Accessible.Button
                    Accessible.name: "Edit the shortcut for " + (row.modelData.text || "")
                    Accessible.onPressAction: pal.edit(row.modelData)
                }
                Item { visible: editBtn.visible; width: Theme.s1; height: 1 }
                Repeater {
                    model: row.modelData.kind === "bind" ? (row.modelData.caps || []) : []
                    KeyCap { required property var modelData; anchors.verticalCenter: parent.verticalCenter; text: modelData }
                }
                Label {
                    visible: row.modelData.kind === "bind" && (row.modelData.alt || []).length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: 4; rightPadding: 4
                    text: "or"; size: Theme.tFootnote; color: Theme.textTertiary
                }
                Repeater {
                    model: row.modelData.kind === "bind" && row.modelData.alt && row.modelData.alt.length ? row.modelData.alt[0] : []
                    KeyCap { required property var modelData; anchors.verticalCenter: parent.verticalCenter; text: modelData }
                }
                Icon {
                    visible: row.more
                    anchors.verticalCenter: parent.verticalCenter
                    name: row.modelData.open ? "caret-up" : "caret-down"
                    size: Theme.sp(14)
                    color: Theme.textTertiary
                }
                Rectangle {
                    visible: row.toggles
                    anchors.verticalCenter: parent.verticalCenter
                    height: Theme.sp(22)
                    radius: Theme.r1
                    width: stateRow.implicitWidth + Theme.s3 * 2
                    color: row.modelData.on ? Qt.alpha(Theme.accent, 0.22) : Theme.wash(1)
                    border.width: 1
                    border.color: row.modelData.on ? Qt.alpha(Theme.accent, 0.45) : Theme.edge(0)
                    Row {
                        id: stateRow
                        anchors.centerIn: parent
                        spacing: Theme.s1 + 2
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 6; height: 6; radius: 3
                            color: row.modelData.on ? (row.modelData.kind === "mode" ? Theme.accent : Theme.green) : Theme.textTertiary
                        }
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.modelData.kind === "mode" ? (row.modelData.on ? "Current" : "Switch") : (row.modelData.on ? "On" : "Off")
                            size: Theme.tFootnote; weight: Theme.wMedium
                            color: row.modelData.on ? Theme.textPrimary : Theme.textSecondary
                        }
                    }
                }
            }
            Accessible.role: row.header ? Accessible.StaticText : Accessible.ListItem
            Accessible.name: row.header ? row.modelData.header : (row.modelData.text || "")
                + (row.modelData.kind === "feature" ? (row.modelData.on ? ", on" : ", off") : row.modelData.kind === "mode" && row.modelData.on ? ", current" : "")
            Accessible.description: [row.tag, row.modelData.kind === "bind" ? (row.modelData.caps || []).join(" ") : ""].filter(x => x).join(". ")
            Accessible.selected: row.on
            Accessible.onPressAction: if (!row.header) pal.run(row.modelData)
        }

        Label {
            visible: pal.count === 0 && pal.query.trim() !== ""
            anchors.centerIn: parent
            text: "Nothing matches “" + pal.query.trim() + "”" + (pal.chip !== "All" ? " in " + pal.chip : "")
            size: Theme.tBody; color: Theme.textTertiary
        }
        Ui.EmptyState {
            id: emptyState
            visible: pal.empty
            anchors.centerIn: parent
            width: Math.min(parent.width - 40, Theme.sp(300))
            glyph: "\u{f030c}"
            title: "No shortcuts to show"
            body: "Hyprland didn't list its key bindings."
            actionLabel: "Try again"
            onActionTriggered: pal.retry()
        }
    }

    // ── Footer ───────────────────────────────────────────────────────────
    Rectangle { x: 0; y: parent.height - 46; width: parent.width; height: 1; color: Theme.wash(1) }
    Row {
        id: keysFoot
        anchors { left: parent.left; leftMargin: 20; bottom: parent.bottom; bottomMargin: 14 }
        spacing: 16
        Repeater {
            model: pal.runnable ? [["↑↓", "Choose"], ["↵", "Run"], ["Tab", "Category"], ["⌃E", "Edit"], ["Esc", "Close"]] : [["↑↓", "Choose"], ["Tab", "Category"], ["Esc", "Close"]]
            Row {
                required property var modelData
                spacing: 6
                KeyCap { anchors.verticalCenter: parent.verticalCenter; text: parent.modelData[0] }
                Label { anchors.verticalCenter: parent.verticalCenter; text: parent.modelData[1]; size: Theme.tFootnote; color: Theme.textTertiary }
            }
        }
    }
    Label {
        anchors { right: parent.right; rightMargin: 20; bottom: parent.bottom; bottomMargin: 15 }
        // Only where it fits beside the keys (at 200 % it ran into "Close").
        visible: pal.width - 20 - implicitWidth > keysFoot.x + keysFoot.width + Theme.s3
        text: pal.query ? pal.count + (pal.count === 1 ? " match" : " matches") : "Hold Super anywhere to open this"
        size: Theme.tSub; color: Theme.textTertiary
    }
}
