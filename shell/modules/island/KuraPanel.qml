import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/kuraClient.mjs" as K
import "../../services/links.mjs" as Links
import "../../services/readline.mjs" as Readline
import "../../services/rowKeys.mjs" as RowKeys

FocusScope {
    id: kura
    focus: true

    implicitWidth: Theme.panelXL
    implicitHeight: Math.min(Theme.panelMaxH - Theme.s5 * 2, Theme.sp(500))

    readonly property var hits: Kura.shown
    readonly property bool failed: Kura.phase === "error" || !!Kura.problem
    readonly property bool waiting: !failed && Kura.phase !== "missing" && !Kura.answered
    readonly property var keyedHits: RowKeys.withKeys(hits, h => "kura:" + h.id + ":" + h.path)
    property int current: 0
    property bool navigated: false
    property bool pointerPicked: false
    property bool lookOpen: false
    property bool dupsOpen: false
    property string addMode: ""
    property var gridOverride: null
    property int chipSel: -1
    property real nowMs: Date.now()
    readonly property bool grid: K.layout(Kura.gridAuto, gridOverride) === "grid"
    readonly property var sel: current >= 0 && current < hits.length ? hits[current] : null
    readonly property bool hasQuery: !Kura.empty
    readonly property bool recents: Kura.empty
    readonly property var scopeInfo: K.scopeOf(Kura.scope)
    readonly property string recentTitle: Kura.scope === "all" ? "Recent" : "Recent " + scopeInfo.noun
    readonly property real headH: recents ? Theme.sp(28) : 0
    readonly property bool holdOpen: lookOpen || dupsOpen || Kura.canUndo
    readonly property string selThumb: K.thumbOf(sel, Kura.thumbs)
    readonly property bool selDupsShown: dupsOpen && !!sel && Kura.dups.path === sel.path
    readonly property real gutter: Theme.s4
    readonly property real searchH: Theme.sp(48)
    readonly property real chipsH: Math.max(Theme.sp(34), chipLine.implicitHeight + Theme.s2 * 2)
    readonly property real footH: Theme.sp(40)
    readonly property real bodyY: searchH + chipsH + Theme.s1
    readonly property real bodyH: height - bodyY - footH
    readonly property real listW: Math.round((width - gutter * 2 - Theme.s3) * 0.54)
    readonly property real paneX: gutter + listW + Theme.s3
    readonly property real paneW: width - paneX - gutter
    readonly property int rowH: Theme.sp(52)
    readonly property int cols: Math.max(2, Math.floor(listW / Theme.sp(128)))
    readonly property real cellW: Math.floor(listW / cols)
    readonly property real cellH: Math.round(cellW * 0.78) + Theme.sp(36)
    readonly property int pageRows: Math.max(1, Math.floor(bodyH / (grid ? cellH : rowH)) - 1)
    readonly property var addOptions: ({
        kind: [["PDF", "pdf"], ["Image", "images"], ["Screenshot", "screenshots"], ["Document", "docs"], ["Video", "video"], ["Audio", "music"], ["Archive", "archive"], ["Code", "code"]],
        source: [["WhatsApp", "from whatsapp"], ["Telegram", "from telegram"], ["Downloads", "from downloads"], ["Screenshots", "from screenshots"], ["Browser", "from browser"], ["Desktop", "from desktop"], ["Discord", "from discord"]],
        when: [["Today", "today"], ["Yesterday", "yesterday"], ["Last week", "last week"], ["Last month", "last month"], ["Last year", "last year"]]
    })
    readonly property var addTitles: ({ kind: "Kind", source: "Source", when: "When" })

    Component.onCompleted: {
        Kura.hold();
        Kura.takePrefill();
        input.text = Kura.field;
        input.cursorPosition = Kura.field.length;
        if (hasQuery) Island.pushLayer("kura-query", "", () => { Kura.clear(); }, false);
        if (lookOpen) Island.pushLayer("kura-look", "", () => { kura.lookOpen = false; }, false);
        if (dupsOpen && sel) Kura.findDups(sel);
    }
    Component.onDestruction: {
        Island.popLayer("kura-look");
        Island.popLayer("kura-dups");
        Island.popLayer("kura-query");
        Kura.release();
    }
    onHasQueryChanged: hasQuery ? Island.pushLayer("kura-query", "", () => { Kura.clear(); }, false) : Island.popLayer("kura-query")
    onLookOpenChanged: lookOpen ? Island.pushLayer("kura-look", "", () => { kura.lookOpen = false; }, false) : Island.popLayer("kura-look")
    onDupsOpenChanged: {
        if (dupsOpen) {
            Island.pushLayer("kura-dups", "", () => { kura.dupsOpen = false; }, false);
            if (sel && Kura.dups.path !== sel.path) Kura.findDups(sel);
        } else {
            Island.popLayer("kura-dups");
            Kura.closeDups();
        }
    }
    onSelChanged: {
        snipFlick.contentY = 0;
        if (!sel) { lookOpen = false; dupsOpen = false; return; }
        if (dupsOpen && Kura.dups.path !== sel.path) Kura.findDups(sel);
    }

    Connections {
        target: Kura
        function onShownIdChanged() { kura.nowMs = Date.now(); kura.current = kura.hits.length ? 0 : -1; kura.reveal(); }
        function onShownChanged() { if (kura.current >= kura.hits.length) kura.current = kura.hits.length - 1; if (kura.current < 0 && kura.hits.length) kura.current = 0; }
        function onGridAutoChanged() { kura.gridOverride = null; }
        function onRefolded(at) {
            if (input.text !== Kura.field) input.text = Kura.field;
            input.cursorPosition = Math.max(0, Math.min(at, input.text.length));
        }
    }

    function reveal() {
        if (current < 0) return;
        if (grid) gridView.positionViewAtIndex(current, GridView.Contain);
        else listView.positionViewAtIndex(current, ListView.Contain);
    }
    function go(key) {
        const next = K.step(key, current, hits.length, { cols: grid ? cols : 1, page: pageRows });
        if (next < 0) return;
        current = next;
        navigated = true;
        pointerPicked = false;
        reveal();
    }
    function pick(i) {
        current = i;
        pointerPicked = true;
    }
    function openSel() { if (sel) Kura.open(sel); }
    function trashSel() {
        if (!sel) return;
        const at = current;
        Kura.trash(sel);
        current = Math.min(at, hits.length - 1);
    }
    function toggleAdd(mode) { addMode = addMode === mode ? "" : mode; }
    function addWord(raw) {
        addMode = "";
        Kura.addWord(raw);
        input.forceActiveFocus();
    }
    function ageOf(hit) { return hit ? K.ageLabel(hit.mtime, nowMs) : ""; }
    function metaOf(hit) {
        if (!hit) return "";
        const parts = Theme.textScale >= 1.5 && hit.onDisk ? [] : [K.whereOf(hit, Kura.home)];
        if (hit.size > 0 && hit.onDisk) parts.push(K.sizeLabel(hit.size));
        const age = ageOf(hit);
        if (age) parts.push(age);
        return parts.join("  ·  ");
    }

    function keys(event) {
        Island.noteKey();
        const k = event.key;
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
        if (input.inputMethodComposing) return;
        const free = navigated || input.text === "";
        if (chipSel >= 0) {
            if (k === Qt.Key_Left) { chipSel = Math.max(0, chipSel - 1); event.accepted = true; return; }
            if (k === Qt.Key_Right) { chipSel = chipSel + 1 >= Kura.folded.length ? -1 : chipSel + 1; event.accepted = true; return; }
            if (k === Qt.Key_Delete || k === Qt.Key_Backspace) {
                const c = Kura.folded[chipSel];
                if (c) Kura.removeChip(c.id);
                chipSel = Math.min(chipSel, Kura.folded.length - 1);
                event.accepted = true;
                return;
            }
            chipSel = -1;
        }
        if (k === Qt.Key_Backspace && ctrl && input.text === "" && sel && !event.isAutoRepeat) { trashSel(); event.accepted = true; return; }
        if (k === Qt.Key_Backspace && !ctrl && input.cursorPosition === 0 && input.selectedText === "" && Kura.folded.length) {
            Kura.unfold();
            event.accepted = true;
            return;
        }
        if (k === Qt.Key_Left && !ctrl && input.cursorPosition === 0 && input.selectedText === "" && Kura.folded.length && !(grid && free && input.text !== "")) {
            if (!grid || !free || current <= 0) { chipSel = Kura.folded.length - 1; event.accepted = true; return; }
        }
        if (grid && free && (k === Qt.Key_Left || k === Qt.Key_Right) && !ctrl && !shift) {
            go(k === Qt.Key_Left ? "left" : "right");
            event.accepted = true;
            return;
        }
        if (k === Qt.Key_Escape) { event.accepted = false; return; }
        const alt = (event.modifiers & Qt.AltModifier) !== 0;
        if (alt && k >= Qt.Key_1 && k < Qt.Key_1 + K.SCOPES.length) { Kura.setScope(K.SCOPES[k - Qt.Key_1].id); event.accepted = true; return; }
        if (k === Qt.Key_Down) go("down");
        else if (k === Qt.Key_Up) go("up");
        else if (k === Qt.Key_PageDown) go("pagedown");
        else if (k === Qt.Key_PageUp) go("pageup");
        else if (k === Qt.Key_Home && !shift && !input.length) go("home");
        else if (k === Qt.Key_End && !shift && !input.length) go("end");
        else if (k === Qt.Key_Tab || k === Qt.Key_Backtab) { gridOverride = !grid; Qt.callLater(kura.reveal); }
        else if (k === Qt.Key_Space && sel && (shift || free || lookOpen)) lookOpen = !lookOpen;
        else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && failed) Kura.tryAgain();
        else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && sel) { if (shift) Kura.reveal(sel); else openSel(); }
        else if (ctrl && k === Qt.Key_C && sel && (shift || input.selectedText === "")) { if (shift) Kura.copyPath(sel); else Kura.copyUri(sel); }
        else if (ctrl && k === Qt.Key_S && sel) Kura.shelve(sel);
        else if (ctrl && k === Qt.Key_D && sel) dupsOpen = !dupsOpen;
        else if (ctrl && k === Qt.Key_Z && !input.length && !input.canUndo && !input.canRedo && Kura.canUndo) Kura.undoTrash();
        else if (!Readline.handleKey(input, event)) return;
        event.accepted = true;
    }

    Item {
        id: search
        x: kura.gutter
        width: parent.width - kura.gutter * 2
        height: kura.searchH
        Icon {
            id: lens
            anchors.verticalCenter: parent.verticalCenter
            name: "magnifying-glass"
            size: Theme.sp(Theme.glyphM)
            color: input.text !== "" ? Theme.accentText : Theme.textTertiary
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        }
        FocusRing { focusOf: input; gap: -Theme.s1 }
        LineInput {
            id: input
            anchors { left: lens.right; leftMargin: Theme.s3; right: parent.right; verticalCenter: parent.verticalCenter }
            focus: true
            maximumLength: 300
            font.family: Theme.fontText
            font.pixelSize: Theme.sp(Theme.tTitle3)
            font.variableAxes: Theme.axesFor(Theme.sp(Theme.tTitle3))
            font.letterSpacing: Theme.tracking(Theme.sp(Theme.tTitle3), false)
            color: Theme.textPrimary
            selectionColor: Qt.alpha(Theme.accent, 0.45)
            selectedTextColor: Theme.textPrimary
            renderType: Text.NativeRendering
            cursorDelegate: SpringCaret { color: Theme.accent }
            Accessible.name: "Search files"
            Spoken { id: choice; live: input.activeFocus; typed: input.text; text: kura.sel ? kura.sel.name : "" }
            onTextChanged: { kura.navigated = false; Kura.setField(text, cursorPosition); }
            onCursorPositionChanged: Kura.setCursor(cursorPosition)
            Keys.onPressed: event => kura.keys(event)
            Label {
                visible: input.text === "" && !input.inputMethodComposing
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                elide: Text.ElideRight
                text: Kura.folded.length ? "Narrow it down" : "Search files: pdf from whatsapp last week"
                size: Theme.tTitle3
                color: Theme.textSecondary
            }
        }
    }

    Item {
        id: chipsRow
        x: kura.gutter
        y: kura.searchH
        width: parent.width - kura.gutter * 2
        height: kura.chipsH
        Flow {
            id: chipLine
            y: Theme.s2
            width: parent.width
            spacing: Theme.s2
            Repeater {
                model: K.SCOPES
                KuraChip {
                    required property var modelData
                    required property int index
                    text: modelData.label
                    selected: Kura.scope === modelData.id
                    option: !selected
                    onPicked: { Kura.setScope(modelData.id); input.forceActiveFocus(); }
                    Accessible.description: "Alt+" + (index + 1)
                }
            }
            Item {
                width: 1
                height: Theme.sp(24)
                Rectangle { anchors.centerIn: parent; width: 1; height: Theme.sp(16); color: Theme.edge(1) }
            }
            Repeater {
                model: Kura.folded
                KuraChip {
                    required property var modelData
                    required property int index
                    text: modelData.label
                    removable: true
                    chosen: kura.chipSel === index
                    maxWidth: Math.min(Theme.sp(220), chipLine.width)
                    onRemoveRequested: { kura.chipSel = -1; Kura.removeChip(modelData.id); input.forceActiveFocus(); }
                }
            }
            Item {
                visible: Kura.folded.length > 0
                width: 1
                height: Theme.sp(24)
                Rectangle { anchors.centerIn: parent; width: 1; height: Theme.sp(16); color: Theme.edge(1) }
            }
            Repeater {
                model: kura.addMode === "" ? ["kind", "source", "when"] : []
                KuraChip {
                    required property string modelData
                    text: kura.addTitles[modelData]
                    adds: true
                    onPicked: kura.toggleAdd(modelData)
                }
            }
            KuraChip {
                visible: kura.addMode !== ""
                text: kura.addTitles[kura.addMode] || ""
                removable: true
                quiet: true
                onRemoveRequested: kura.addMode = ""
                onPicked: kura.addMode = ""
            }
            Repeater {
                model: kura.addMode !== "" ? kura.addOptions[kura.addMode] : []
                KuraChip {
                    required property var modelData
                    text: modelData[0]
                    option: true
                    onPicked: kura.addWord(modelData[1])
                }
            }
        }
    }
    Rectangle { x: 0; y: kura.bodyY - 1; width: parent.width; height: 1; color: Theme.edge(0) }

    Item {
        id: body
        visible: !look.visible
        x: kura.gutter
        y: kura.bodyY
        width: kura.listW
        height: kura.bodyH

        ListView {
            id: listView
            anchors.fill: parent
            visible: !kura.grid && kura.hits.length > 0
            topMargin: Theme.s2
            bottomMargin: Theme.s2
            clip: true
            model: ScriptModel { values: kura.grid ? [] : kura.keyedHits; objectProp: "rowKey" }
            boundsBehavior: Flickable.StopAtBounds
            currentIndex: -1
            highlightFollowsCurrentItem: false
            header: recentHead
            property Item selRow: null
            FluidHighlight {
                parent: listView.contentItem
                target: listView.selRow && listView.selRow.lit ? listView.selRow : null
                instant: !kura.pointerPicked
                radius: Theme.r2
                fill: Theme.tint(Theme.accent, 0.18)
                edge: Qt.alpha(Theme.accent, 0.36)
            }
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property bool lit: index === kura.current
                readonly property string thumb: K.thumbOf(modelData, Kura.thumbs)
                width: listView.width
                height: Math.max(kura.rowH, line.implicitHeight)
                onLitChanged: if (lit) listView.selRow = row
                Component.onCompleted: if (lit) listView.selRow = row
                ListRow {
                    id: line
                    width: parent.width
                    lead: Item {
                        anchors.fill: parent
                        ClippingRectangle {
                            anchors.fill: parent
                            visible: row.thumb !== ""
                            radius: Theme.r1
                            color: Theme.pill
                            ProgressiveImage {
                                anchors.fill: parent
                                thumb: row.thumb
                                sourceSize: Qt.size(Theme.rowMark, Theme.rowMark)
                                fallback: false
                            }
                            ImageEdge { radius: Theme.r1 }
                        }
                        Icon {
                            visible: row.thumb === ""
                            anchors.centerIn: parent
                            name: K.iconOf(row.modelData)
                            size: Theme.sp(Theme.glyphL)
                            color: Theme.textSecondary
                        }
                    }
                    title: row.modelData.name
                    titleSize: Theme.tCallout
                    titleWeight: Theme.wMedium
                    sub: kura.metaOf(row.modelData)
                    subSize: Theme.tFootnote
                    forceStacked: true
                    trail: KindPill {
                        visible: text !== ""
                        text: K.pillOf(row.modelData)
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { kura.pick(row.index); input.forceActiveFocus(); }
                    onDoubleClicked: { kura.pick(row.index); kura.openSel(); }
                }
                Accessible.role: Accessible.ListItem
                Accessible.name: row.modelData.name
                Accessible.selected: row.lit
                Accessible.onPressAction: kura.pick(row.index)
            }
        }
        ScrollFade { flickable: listView }
        ScrollHint { flickable: listView; inside: true }

        GridView {
            id: gridView
            anchors.fill: parent
            visible: kura.grid && kura.hits.length > 0
            topMargin: Theme.s2
            bottomMargin: Theme.s2
            clip: true
            model: ScriptModel { values: kura.grid ? kura.keyedHits : []; objectProp: "rowKey" }
            cellWidth: kura.cellW
            cellHeight: kura.cellH
            boundsBehavior: Flickable.StopAtBounds
            currentIndex: -1
            header: recentHead
            delegate: Item {
                id: tile
                required property var modelData
                required property int index
                readonly property bool lit: index === kura.current
                readonly property string thumb: K.thumbOf(modelData, Kura.thumbs)
                width: kura.cellW
                height: kura.cellH
                Rectangle {
                    id: frame
                    x: Theme.s1
                    y: Theme.s1
                    width: parent.width - Theme.s2
                    height: Math.round(kura.cellW * 0.78) - Theme.s1
                    radius: Theme.r2 + Theme.s1
                    color: tile.lit ? Theme.tint(Theme.accent, 0.18) : "transparent"
                    border.width: tile.lit ? Theme.focusRingW : 0
                    border.color: Qt.alpha(Theme.accent, 0.7)
                    ClippingRectangle {
                        anchors.fill: parent
                        anchors.margins: Theme.s1
                        radius: Theme.r2
                        color: Theme.wash(1)
                        ProgressiveImage {
                            anchors.fill: parent
                            thumb: tile.thumb
                            sourceSize: Qt.size(kura.cellW, kura.cellW)
                        }
                        Icon {
                            visible: tile.thumb === ""
                            anchors.centerIn: parent
                            name: K.iconOf(tile.modelData)
                            size: Theme.sp(Theme.glyphXL)
                            color: Theme.textTertiary
                        }
                        ImageEdge { radius: Theme.r2 }
                    }
                }
                Label {
                    anchors { left: parent.left; right: parent.right; leftMargin: Theme.s2; rightMargin: Theme.s2; top: frame.bottom; topMargin: Theme.s1 }
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    text: tile.modelData.name
                    size: Theme.tFootnote
                    color: tile.lit ? Theme.textPrimary : Theme.textSecondary
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { kura.pick(tile.index); input.forceActiveFocus(); }
                    onDoubleClicked: { kura.pick(tile.index); kura.openSel(); }
                }
                Accessible.role: Accessible.ListItem
                Accessible.name: tile.modelData.name
                Accessible.selected: tile.lit
                Accessible.onPressAction: kura.pick(tile.index)
            }
        }
        ScrollFade { flickable: gridView }
        ScrollHint { flickable: gridView; inside: true }
        Component {
            id: recentHead
            Item {
                width: kura.listW
                height: kura.headH
                Label {
                    visible: kura.recents
                    anchors { left: parent.left; leftMargin: Theme.s2; right: parent.right; bottom: parent.bottom; bottomMargin: Theme.s1 }
                    elide: Text.ElideRight
                    text: kura.recentTitle
                    size: Theme.tFootnote
                    weight: Theme.wSemibold
                    extraTracking: 0.4
                    color: Theme.textTertiary
                }
            }
        }

        SkeletonRows {
            visible: kura.hits.length === 0 && kura.waiting
            anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: Theme.s3 }
        }
        Ui.EmptyState {
            visible: kura.hits.length === 0 && !kura.waiting
            x: (kura.width - width) / 2 - body.x
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(kura.width - Theme.s5 * 2, Theme.sp(320))
            icon: Kura.phase === "missing" ? "files" : kura.failed ? "warning" : "magnifying-glass"
            title: Kura.phase === "missing" ? "File search isn’t available"
                 : Kura.problem ? "Search failed"
                 : Kura.phase === "error" ? "File search stopped"
                 : Kura.empty && Kura.scope !== "all" ? "No recent " + kura.scopeInfo.noun
                 : Kura.empty ? "Nothing indexed yet" : "No files match"
            body: Kura.phase === "missing" ? "Its search engine isn’t installed on this computer."
                : Kura.problem ? Kura.problem
                : Kura.phase === "error" ? "It quit before answering."
                : Kura.empty && Kura.scope !== "all" ? "They show up here once Shiori has read them."
                : Kura.empty ? "Files you download and save show up here." : "Try fewer words, or remove a filter."
            actionLabel: kura.failed ? "Start it again" : Kura.phase !== "ready" ? "" : !Kura.empty ? "Clear search" : Kura.scope !== "all" ? "Show all" : ""
            onActionTriggered: kura.failed ? Kura.tryAgain() : !Kura.empty ? Kura.clear() : Kura.setScope("all")
        }
    }

    Item {
        id: pane
        x: kura.paneX
        y: kura.bodyY + Theme.s2
        width: kura.paneW
        height: kura.bodyH - Theme.s2 * 2
        visible: !!kura.sel && !look.visible
        readonly property bool compact: height - actions.height < Theme.sp(100)
        readonly property real heroWant: Math.min(height * (kura.selDupsShown ? 0.34 : 0.46), height - facts.implicitHeight - actions.height - Theme.s3 * 2 - Theme.sp(36))

        ClippingRectangle {
            id: hero
            visible: pane.heroWant >= Theme.sp(56)
            width: parent.width
            height: visible ? Math.round(pane.heroWant) : 0
            radius: Theme.r2
            color: Theme.wash(1)
            Repeater {
                model: kura.selThumb !== "" ? [kura.selThumb] : []
                ProgressiveImage {
                    required property string modelData
                    anchors.fill: parent
                    thumb: modelData
                    sourceSize: Qt.size(Math.round(hero.width), Math.round(hero.height))
                    fillMode: Image.PreserveAspectFit
                }
            }
            Icon {
                visible: kura.selThumb === ""
                anchors.centerIn: parent
                name: kura.sel ? K.iconOf(kura.sel) : "file"
                style: "duotone"
                size: Theme.sp(Theme.glyphXL) * 2
                color: Theme.textTertiary
            }
            ImageEdge { radius: Theme.r2 }
        }

        Column {
            id: facts
            anchors { left: parent.left; right: parent.right; top: hero.visible ? hero.bottom : parent.top; topMargin: hero.visible ? Theme.s3 : 0 }
            spacing: Theme.s2
            Label {
                id: paneName
                width: parent.width
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                maximumLineCount: pane.height - actions.height < Theme.sp(72) || kura.selDupsShown ? 1 : 2
                elide: Text.ElideRight
                text: kura.sel ? kura.sel.name : ""
                size: Theme.tHeadline
                weight: Theme.wSemibold
                HoverHandler { id: nameHover }
                Tip { text: kura.sel ? kura.sel.name : ""; shown: nameHover.hovered && paneName.truncated }
            }
            Row {
                width: parent.width
                spacing: Theme.s2
                KuraChip {
                    id: originPill
                    visible: !!kura.sel && kura.sel.originLabel !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    text: kura.sel ? kura.sel.originLabel : ""
                    icon: kura.sel && kura.sel.origin && Links.safeLink(kura.sel.origin.url) ? "arrow-square-out" : ""
                    maxWidth: Theme.sp(160)
                    origin: true
                    onPicked: Kura.openOrigin(kura.sel)
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, parent.width - (originPill.visible ? originPill.width + Theme.s2 : 0))
                    elide: Text.ElideRight
                    text: kura.sel ? [kura.sel.size > 0 && kura.sel.onDisk ? K.sizeLabel(kura.sel.size) : "", kura.ageOf(kura.sel)].filter(x => x).join("  ·  ") : ""
                    size: Theme.tFootnote
                    color: Theme.textSecondary
                    tabular: true
                }
            }
            Label {
                id: folderLine
                visible: !pane.compact && (!kura.selDupsShown || pane.height - actions.height >= Theme.sp(120))
                width: parent.width
                elide: Text.ElideMiddle
                text: K.whereOf(kura.sel, Kura.home)
                size: Theme.tFootnote
                color: Theme.textTertiary
                HoverHandler { id: folderHover }
                Tip { text: kura.sel && kura.sel.onDisk ? kura.sel.path : ""; shown: folderHover.hovered && folderLine.truncated && !!kura.sel && kura.sel.onDisk }
            }
        }

        Item {
            id: lower
            anchors { left: parent.left; right: parent.right; top: facts.bottom; topMargin: Theme.s3; bottom: actions.top; bottomMargin: Theme.s2 }
            clip: true
            Flickable {
                id: snipFlick
                readonly property real lineH: snippet.lineCount > 0 ? snippet.implicitHeight / snippet.lineCount : Theme.sp(18)
                visible: !kura.selDupsShown && snippet.text !== "" && height >= lineH
                width: parent.width
                height: Math.max(0, Math.floor(parent.height / lineH)) * lineH
                contentWidth: width
                contentHeight: snippet.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height
                Label {
                    id: snippet
                    width: snipFlick.width
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    readonly property var marks: kura.sel ? K.snippetMarks(kura.sel) : []
                    textFormat: marks.length ? Text.StyledText : Text.PlainText
                    text: !kura.sel ? "" : marks.length ? K.marked(K.tidySnippet(kura.sel.snippet), marks, String(Theme.accentText)) : K.tidySnippet(kura.sel.snippet)
                    size: Theme.tSub
                    color: Theme.textSecondary
                }
            }
            ScrollFade { flickable: snipFlick }
            Column {
                visible: kura.selDupsShown
                width: parent.width
                spacing: Theme.s1
                Label {
                    id: dupsHead
                    text: Kura.dups.failed ? "Couldn’t check for copies" : Kura.dups.loading ? "Looking for copies…" : Kura.dups.paths.length === 0 ? "No other copies" : Kura.dups.paths.length === 1 ? "1 other copy" : Kura.dups.paths.length + " other copies"
                    size: Theme.tFootnote
                    weight: Theme.wSemibold
                    color: Theme.textTertiary
                }
                Repeater {
                    model: Kura.dups.paths.slice(0, Math.max(0, Math.floor((lower.height - dupsHead.height) / (dupsHead.height + Theme.s1))))
                    Label {
                        required property string modelData
                        width: parent.width
                        elide: Text.ElideMiddle
                        text: K.folderOf(modelData, Kura.home) + "/" + K.nameOf(modelData)
                        size: Theme.tFootnote
                        color: Theme.textSecondary
                    }
                }
            }
        }

        Row {
            id: actions
            anchors { left: parent.left; bottom: parent.bottom }
            spacing: Theme.s2
            readonly property bool disk: !!kura.sel && kura.sel.onDisk
            Ui.Button {
                text: actions.disk ? "Open" : "Copy text"
                size: Theme.tSub
                onClicked: kura.openSel()
            }
            Ui.Button {
                visible: actions.disk
                kind: "quiet"
                icon: "folder-open"
                label: "Show in folder"
                onClicked: if (kura.sel) Kura.reveal(kura.sel)
            }
            Ui.Button {
                visible: actions.disk
                kind: "quiet"
                icon: "copy"
                label: "Copy file"
                onClicked: if (kura.sel) Kura.copyUri(kura.sel)
            }
            Ui.Button {
                visible: actions.disk
                kind: "quiet"
                icon: "tray-arrow-down"
                label: "Keep on the shelf"
                onClicked: if (kura.sel) Kura.shelve(kura.sel)
            }
            Ui.Button {
                visible: actions.disk
                kind: "quiet"
                icon: "trash"
                label: "Move to Trash"
                onClicked: kura.trashSel()
            }
        }
    }

    Rectangle {
        id: look
        visible: kura.lookOpen && !!kura.sel
        x: Theme.s2
        y: kura.bodyY + Theme.s1
        width: parent.width - Theme.s2 * 2
        height: kura.bodyH - Theme.s1
        radius: Theme.r3
        color: Theme.glassSolid
        border.width: 1
        border.color: Theme.edge(1)
        Accessible.role: Accessible.Pane
        Accessible.name: "Quick Look"
        MouseArea { anchors.fill: parent; onClicked: kura.lookOpen = false }
        ClippingRectangle {
            id: lookImage
            visible: kura.selThumb !== ""
            anchors { fill: parent; margins: Theme.s3; bottomMargin: Theme.s3 + lookName.height + Theme.s2 }
            radius: Theme.r2
            color: "transparent"
            Image {
                id: lookPicture
                anchors.fill: parent
                readonly property string full: kura.lookOpen && kura.sel && (kura.sel.kind === "image" || kura.sel.kind === "screenshot") ? kura.sel.path : ""
                readonly property string want: full !== "" ? full : kura.lookOpen ? kura.selThumb : ""
                property bool fellBack: false
                onWantChanged: { fellBack = false; source = want !== "" ? "file://" + want : ""; }
                Component.onCompleted: source = want !== "" ? "file://" + want : ""
                onStatusChanged: if (status === Image.Error && !fellBack && full !== "" && kura.selThumb !== "") { fellBack = true; source = "file://" + kura.selThumb; }
                sourceSize: Qt.size(Math.round(lookImage.width * 1.5), Math.round(lookImage.height * 1.5))
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
            }
        }
        Label {
            visible: kura.selThumb === ""
            anchors { fill: parent; margins: Theme.s5; bottomMargin: Theme.s5 + lookName.height }
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            elide: Text.ElideRight
            maximumLineCount: Math.max(1, Math.floor(height / Theme.sp(20)))
            text: kura.sel ? (K.tidySnippet(kura.sel.snippet) || "No preview for this file.") : ""
            size: Theme.tBody
            color: Theme.textSecondary
        }
        Label {
            id: lookName
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.s3 }
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideMiddle
            text: kura.sel ? kura.sel.name : ""
            size: Theme.tSub
            weight: Theme.wMedium
        }
    }

    Rectangle { x: 0; y: parent.height - kura.footH; width: parent.width; height: 1; color: Theme.edge(0) }
    Item {
        id: foot
        x: kura.gutter
        y: parent.height - kura.footH
        width: parent.width - kura.gutter * 2
        height: kura.footH
        KeyHints {
            visible: !Kura.canUndo
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: Theme.sp(22)
            clip: true
            hints: kura.failed ? [["↩", "Start it again"], ["esc", "Back"]]
                : kura.hits.length === 0 && !kura.waiting ? (kura.recents ? [["⌥1–" + K.SCOPES.length, "Filter"], ["esc", "Back"]] : [["esc", "Back"]])
                : Theme.textScale >= 1.5
                ? [["↩", "Open"], ["space", "Look"], ["esc", "Back"]]
                : kura.recents ? [["↩", kura.sel && !kura.sel.onDisk ? "Copy" : "Open"], ["⇧↩", "Show in folder"], ["space", "Look"], ["⌥1–" + K.SCOPES.length, "Filter"], ["tab", kura.grid ? "List" : "Grid"], ["esc", "Back"]]
                : [["↩", "Open"], ["⇧↩", "Show in folder"], ["space", "Look"], ["tab", kura.grid ? "List" : "Grid"], ["⌃D", "Copies"], ["⌃S", "Shelf"], ["esc", "Back"]]
        }
        Label {
            visible: Kura.canUndo
            anchors { left: parent.left; right: undo.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
            elide: Text.ElideMiddle
            text: Kura.undoLabel
            size: Theme.tSub
            color: Theme.textSecondary
        }
        Ui.Button {
            id: undo
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            visible: Kura.canUndo
            kind: "secondary"
            size: Theme.tSub
            text: "Undo"
            onClicked: Kura.undoTrash()
            Accessible.description: "Control+Z"
        }
    }
}
