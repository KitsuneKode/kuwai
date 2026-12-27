// Settings, grown out of the island (Super+, or the launcher's "Settings"):
// a sidebar of sections and grouped rows, like System Settings. Every row is
// a real setting (config/Settings, ~/.config/kuwai/settings.json); changes
// apply at once, nothing to save. Keys: ↑↓ section, type (or / or Ctrl+F)
// to search every row of every page, Esc clears the search, then closes.
//
//   ▣ Island           Island                     Undo  Reset page
//   ▣ Notifications    ┌──────────────────────────────────────────┐
//   ▣ Launcher         │ Shape                 [ Island | Notch ] │
//   ▣ Agents           │ Workspaces at rest                  (●) │
//   ▣ About            └──────────────────────────────────────────┘
import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "settingsTarget.mjs" as Target
import "../../services/rowKeys.mjs" as RowKeys
import "../../services/keynav.mjs" as Nav
import "../../services/announce.mjs" as Said

FocusScope {
    id: settings
    property bool windowed: false
    readonly property bool compact: windowed && width < Math.max(Theme.panelM, Theme.sp(Theme.panelS))
    property bool browsing: false
    onCompactChanged: browsing = false
    function selectPage(index) {
        current = index;
        if (compact) { browsing = false; searchBox.take(false); }
    }
    readonly property bool holdOpen: true
    focus: true

    implicitWidth: Theme.panelL
    implicitHeight: Math.min(520, Island.room(false))

    readonly property string kuwai: Paths.bin + "/kuwai"
    readonly property var sections: SettingsIndex.sections   // services/SettingsIndex (the launcher searches it too)
    property int current: Math.max(0, SettingsIndex.sections.findIndex(x => x.id === "island"))
    property string initialPage: ""
    property bool pageReady: false
    property string searchText: ""
    onSearchTextChanged: if (searchBox.text !== searchText) searchBox.text = searchText
    readonly property Item search: searchBox.input

    // ── Search ── every row of every page (SettingsIndex.find): the sidebar
    // lists what matches; ↑↓ and Enter (or a click) go there, the page
    // scrolls to the row and it lights once. The search stays until cleared,
    // so the next result is one key away.
    readonly property string query: search.text.trim()
    readonly property var results: query ? SettingsIndex.find(query, 14) : []
    property int pick: 0
    function resultName(r) { return (r.row ? r.row.label + ", in " : "") + r.section.label; }
    property string target: ""            // the row the search points at
    property string targetGroup: ""       // and its group (Lock is in On power and On battery)
    property string targetKey: ""
    onResultsChanged: { pick = 0; if (results.length) show(0, false); else if (query !== "") { target = ""; targetKey = ""; } }
    onQueryChanged: { if (compact) browsing = !!query; sideFlick.contentY = 0; if (!query) { target = ""; targetKey = ""; markLater.restart(); } }
    property bool goPending: false
    function revealCurrent() { if (query) revealPick(); else sideFlick.reveal(current); }
    function revealPick() {
        const row = query ? resRep.itemAt(pick) : null;
        if (row) sideFlick.revealAt(row.y, row.height);
    }
    function show(i, go) {
        const r = results[i];
        if (!r) return;
        pick = i;
        if (go && compact) browsing = false;
        if (r.section.elsewhere) {
            target = targetKey = "";
            markLater.restart();
            if (go) SettingsIndex.openPlace(Array.from(r.row.go));
            return;
        }
        target = r.row ? r.row.label : "";
        targetKey = r.row ? (r.row.key || "") : "";
        targetGroup = r.row ? r.row.group : "";
        goPending = go;
        revealLater.restart();
        const si = sections.findIndex(x => x.id === r.section.id);
        if (si >= 0 && si !== current) current = si;     // onCurrentChanged marks once the page is in
        else markLater.restart();
    }
    // Once the page is built and laid out (a frame or two after it loads).
    Timer { id: markLater; interval: 32; onTriggered: settings.markFound() }
    // The page's rows: the target one found (a wash), scrolled to, pulsed when gone to.
    function markFound() {
        if (!page.item) return;
        const go = goPending;
        goPending = false;
        const rows = [];
        const walk = (it, group) => {
            for (const c of it.children) {
                const g = c.hasOwnProperty("title") && typeof c.title === "string" ? c.title : group;
                if (c.hasOwnProperty("found") && c.hasOwnProperty("detail")) {
                    c.found = false;
                    rows.push({ row: c, group: g });
                }
                walk(c, g);
            }
        };
        walk(page.item, "");
        const hit = Target.visibleTarget(rows, settings.target, settings.targetKey, settings.targetGroup, Settings.schema.settings);
        if (!hit) return;
        hit.found = true;
        const y = hit.mapToItem(page, 0, 0).y;
        const to = Math.max(0, Math.min(pageFlick.contentHeight + pageFlick.bottomMargin - pageFlick.height, y - pageFlick.height * 0.3));
        if (Theme.reduceMotion) pageFlick.contentY = to;
        else { scrollTo.to = to; scrollTo.restart(); }
        if (go) {
            hit.pulse();
            const stop = settings.firstStop(hit);
            if (stop) stop.forceActiveFocus(Qt.TabFocusReason);
        }
    }
    readonly property string pageId: (sections[current] || { id: "" }).id
    readonly property var changedHere: Settings.changedOn(pageId)
    function undo() { return Settings.undo() > 0; }
    function firstStop(it) {
        if (!it || !it.visible || it.enabled === false) return null;
        for (const c of it.children) {
            if (!c.visible || c.enabled === false || c.opacity <= 0.01) continue;
            if (c.activeFocusOnTab) return c;
            const d = settings.firstStop(c);
            if (d) return d;
        }
        return null;
    }
    function inPage(it) {
        for (let p = it; p; p = p.parent) if (p === page) return true;
        return false;
    }
    property KeyPath pagePath: KeyPath { scope: page; home: search }
    NumberAnimation { id: scrollTo; target: pageFlick; property: "contentY"; duration: Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    function goTo(page) {
        if (!page) return;
        settings.browsing = false;
        const i = sections.findIndex(x => x.id === SettingsIndex.page(page));
        const row = Island.settingsRow;
        Island.settingsRow = null;
        if (!row && !query) {
            goPending = false;
            target = targetGroup = targetKey = "";
            markLater.restart();
        }
        if (row && i >= 0) {
            target = row.label;
            targetKey = row.key || "";
            targetGroup = row.group || "";
            goPending = true;
            markLater.restart();
        }
        const keyed = settings.inPage(settings.Window.window ? settings.Window.window.activeFocusItem : null);
        if (i >= 0) current = i;
        if (keyed) Qt.callLater(() => settings.pagePath.enter(true));
        if (page) Island.settingsPage = "";
    }
    onInitialPageChanged: if (initialPage) { goTo(initialPage); Qt.callLater(() => { if (!settings.query) sideFlick.reveal(current); }); }
    Component.onDestruction: { Settings.keepers--; if (Settings.keepers <= 0) Settings.history = []; }
    Component.onCompleted: {
        Settings.keepers++;
        SettingsIndex.readInputs();
        Account.load();
        goTo(initialPage || Island.settingsPage);
        pageReady = true;
        Qt.callLater(() => { if (!settings.query) sideFlick.reveal(current); });
    }
    function reopened() { goTo(Island.settingsPage); }
    Connections {
        target: Island
        function onSettingsPageChanged() {
            if (Island.panel === "settings" && settings.enabled) settings.goTo(Island.settingsPage);
        }
    }

    // ↑ ↓ choose a section from the search or the sidebar; → or ↵ goes into
    // the page, where arrows go to the nearest control. PgUp / PgDn scroll the
    // page. Typing anywhere searches.
    function sideItem(i) { const e = sideRep.itemAt(i); return e ? e.item : null; }
    readonly property var keyMap: ({ move: moveButton, field: page.item && page.item.typeTarget ? page.item.typeTarget : search,
        more: [{ k: ["↑", "↓"], t: "Sections" }, { k: ["→"], t: "Into the page" }, { k: ["/"], t: "Search" }, { k: ["Ctrl", "Z"], t: "Undo a change" }] })
    property ListKeys sideKeys: ListKeys {
        count: settings.sections.length
        current: settings.current
        page: 1
        activate: false
        onMoved: i => settings.current = i
    }
    function finishPage() { if (page.status === Loader.Loading) page.asynchronous = false; }
    Keys.onPressed: event => {
        finishPage();
        if (searchBox.shortcut(event)) return;
        if (event.key === Qt.Key_Escape && searchBox.text) {
            searchBox.clear();
            searchBox.take(false);
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Escape && compact && browsing) {
            browsing = false;
            searchBox.take(false);
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Z && event.modifiers === Qt.ControlModifier && settings.undo()) { event.accepted = true; return; }
        if (search.activeFocus && settings.sideKeys.handle(event)) { event.accepted = true; return; }
        if (event.key === Qt.Key_PageDown) pageFlick.contentY = Math.min(Math.max(0, pageFlick.contentHeight + pageFlick.bottomMargin - pageFlick.height), pageFlick.contentY + pageFlick.height * 0.85);
        else if (event.key === Qt.Key_PageUp) pageFlick.contentY = Math.max(0, pageFlick.contentY - pageFlick.height * 0.85);
        else return;
        event.accepted = true;
    }
    Spring {
        id: pageSpring
        tier: Theme.springModerate
        target: 1
        epsilon: 0.005
        Component.onCompleted: settle()
    }
    onCurrentChanged: {
        scrollTo.stop();
        pageFlick.contentY = 0;
        if (!query) sideFlick.reveal(current);
        markLater.restart();
        pageSpring.replay(0.4);
    }
    // A control reached with Tab scrolls into view.
    readonly property Item focusedItem: Window.activeFocusItem
    onFocusedItemChanged: {
        const f = focusedItem;
        if (!f || !page.item) return;
        let p = f; while (p && p !== page.item) p = p.parent;
        if (!p) return;
        const y = f.mapToItem(page, 0, 0).y;
        if (y < pageFlick.contentY + 8) pageFlick.contentY = Math.max(0, y - 16);
        else if (y + f.height > pageFlick.contentY + pageFlick.height - 8)
            pageFlick.contentY = Math.min(pageFlick.contentHeight + pageFlick.bottomMargin - pageFlick.height, y + f.height - pageFlick.height + 16);
    }

    // ── Sidebar ──────────────────────────────────────────────────────────
    Rectangle {
        id: side
        width: settings.compact ? settings.width : Math.min(Theme.sp(240), Math.round(settings.width * 0.38))
        height: settings.compact && !settings.browsing ? searchBox.y + searchBox.height + Theme.s2 : parent.height
        color: Theme.wash(0)
        // The search sits where the title was (System Settings): the panel
        // says "Settings" in its own header row (Accessible name below).
        Button {
            id: pages
            visible: settings.compact
            x: Theme.s2
            anchors.verticalCenter: searchBox.verticalCenter
            kind: "quiet"
            icon: settings.browsing ? "caret-left" : "list-bullets"
            label: settings.browsing ? "Back to the page" : "Show pages"
            onClicked: {
                settings.browsing = !settings.browsing;
                searchBox.take(false);
                if (settings.browsing) revealLater.restart();
            }
        }
        SearchField {
            id: searchBox
            x: settings.compact ? pages.x + pages.width + Theme.s2 : 10
            y: Theme.s3
            width: parent.width - x - (settings.compact ? moveButton.width + Theme.s4 : 10)
            focus: true
            name: "Search settings"
            onTextChanged: if (settings.searchText !== text) settings.searchText = text
            description: !settings.query ? "Type to find any setting"
                : [Said.results(settings.results.length), settings.results[settings.pick] ? settings.resultName(settings.results[settings.pick]) + ", " + (settings.pick + 1) + " of " + settings.results.length : ""].filter(Boolean).join(", ")
            onKeyPressed: event => {
                if (!settings.query && !search.canUndo && !search.canRedo && event.key === Qt.Key_Z && event.modifiers === Qt.ControlModifier) event.accepted = settings.undo();
                else if (settings.query && (event.key === Qt.Key_Down || event.key === Qt.Key_Up)) {
                    if (settings.compact) settings.browsing = true;
                    const n = settings.results.length;
                    if (n) settings.show((settings.pick + (event.key === Qt.Key_Down ? 1 : n - 1)) % n, false);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    if (settings.results.length) settings.show(settings.pick, true);
                    else if (settings.compact) settings.browsing = false;
                    event.accepted = true;
                }
            }
        }
        // Scrolls (13 sections didn't fit: About was out of reach), and keeps
        // the current one in view as ↑ ↓ move.
        Flickable {
          id: sideFlick
          visible: !settings.compact || settings.browsing
          x: 10; y: searchBox.y + searchBox.height + 10     // under the search, which grows with Text size (it was 54: the first row sat on it at 200 %)
          width: parent.width - 20
          height: visible ? parent.height - y - Theme.s5 : 0
          bottomMargin: Theme.s2
          contentHeight: settings.query ? resCol.implicitHeight : sideCol.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight + bottomMargin > height
          Timer { id: revealLater; interval: 0; onTriggered: settings.revealCurrent() }
          function reveal(i) {
              const it = i === 0 ? meRow : settings.sideItem(i - 1);
              if (it) revealAt(it.mapToItem(sideCol, 0, 0).y, it.height);
          }
          function revealAt(y, h) {
              const end = Math.max(0, contentHeight + bottomMargin - height);
              const clear = Theme.sp(24);
              if (y - clear < contentY) contentY = Math.max(0, y - clear);
              else if (y + h + clear > contentY + height) contentY = Math.min(end, y + h + clear - height);
          }
          onHeightChanged: if (!moving) revealLater.restart()
          onContentHeightChanged: if (!moving) revealLater.restart()
        Item {
            id: sideWrap
            visible: !settings.query
            width: parent.width
            height: sideCol.implicitHeight
            FluidHighlight {
                z: 0
                target: settings.query || settings.current < 0 ? null : settings.current === 0 ? meRow : sideRep.count > 0 ? settings.sideItem(settings.current - 1) : null
                lit: target !== null
                radius: Theme.r2
                fill: Theme.tint(Theme.accent, 0.22)
                edge: Qt.alpha(Theme.accent, 0.38)
                glideKeys: true
            }
        Column {
            id: sideCol
            z: 1
            width: parent.width
            spacing: 2
            Accessible.role: Accessible.PageTabList
            Accessible.name: "Settings"
            activeFocusOnTab: !settings.query
            function keyPlace() { return settings.current === 0 ? meRow : sideRep.count > 0 ? settings.sideItem(settings.current - 1) : null; }
            property ListKeys keys: ListKeys {
                count: settings.sections.length
                current: settings.current
                activate: false
                leaves: true
                onMoved: i => settings.current = i
            }
            Keys.onPressed: e => {
                settings.finishPage();
                if (settings.compact && (e.key === Qt.Key_Right || Nav.activates(e.key))) {
                    settings.selectPage(settings.current);
                    e.accepted = true;
                    return;
                }
                if (keys.handle(e) || ((e.key === Qt.Key_Right || Nav.activates(e.key)) && settings.pagePath.enter(true))) e.accepted = true;
            }

            AccountRow {
                id: meRow
                width: parent.width
                on: settings.current === 0
                onPicked: settings.selectPage(0)
                FocusRing { focusOf: sideCol; visible: shown && meRow.on }
            }
            Item { width: 1; height: Theme.s2 }
            Repeater {
                id: sideRep
                model: settings.sections.slice(1)
                Column {
                    id: entry
                    required property var modelData
                    required property int index
                    readonly property alias item: item
                    width: parent.width
                    SectionLabel {
                        visible: !!entry.modelData.group
                        width: entry.width - x
                        topPadding: Theme.s3
                        bottomPadding: Theme.s1
                        text: entry.modelData.group || ""
                    }
                    Rectangle {
                        id: item
                        readonly property int at: entry.index + 1
                        readonly property bool on: settings.current === at
                        width: parent.width
                        height: Math.max(36, sideLabel.implicitHeight + 10, chip.height + Theme.s2)
                        radius: Theme.r2
                        color: !on && itemArea.containsMouse ? Theme.rowHover : "transparent"
                        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                        Rectangle {
                            id: chip
                            x: 8; anchors.verticalCenter: parent.verticalCenter
                            width: Theme.sp(24); height: Theme.sp(24); radius: Theme.r1
                            color: item.on ? Theme.accentFill : Theme.wash(2)
                            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                            Icon { anchors.centerIn: parent; nerd: entry.modelData.glyph; size: Theme.sp(Theme.tBody); color: item.on ? Theme.contrastInk(Theme.accentFill) : Theme.textSecondary }
                        }
                        Label { id: sideLabel; anchors { left: chip.right; leftMargin: 10; right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        wrapMode: Text.Wrap; maximumLineCount: 2
                        text: entry.modelData.label; size: Theme.tBody; weight: Theme.wMedium; color: item.on ? Theme.textPrimary : Theme.textSecondary }
                        MouseArea { id: itemArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: settings.selectPage(item.at) }
                        FocusRing { focusOf: sideCol; visible: shown && item.on }
                        Accessible.role: Accessible.PageTab
                        Accessible.name: entry.modelData.label
                        Accessible.selected: item.on
                        Accessible.onPressAction: settings.selectPage(item.at)
                    }
                }
            }
        }
        }
        // What the search found: the row's name, and where it lives.
        Column {
            id: resCol
            visible: !!settings.query
            width: parent.width
            spacing: 2
            Accessible.role: Accessible.List
            Accessible.name: "Search results"
            Repeater {
                id: resRep
                model: ScriptModel { values: RowKeys.withKeys(settings.results, RowKeys.settingRowKey); objectProp: "rowKey" }
                Rectangle {
                    id: res
                    required property var modelData
                    required property int index
                    readonly property bool on: settings.pick === index
                    width: parent.width
                    height: Math.max(Theme.sp(44), resText.implicitHeight + 12)
                    radius: Theme.r2
                    color: on ? Theme.tint(Theme.accent, 0.22) : resArea.containsMouse ? Theme.rowHover : "transparent"
                    border.width: 1
                    border.color: on ? (Theme.contrast ? Theme.chosenEdge : Qt.alpha(Theme.accent, 0.38)) : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                    Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }
                    Rectangle {
                        id: resChip
                        x: 8; anchors.verticalCenter: parent.verticalCenter
                        width: Theme.sp(22); height: Theme.sp(22); radius: Theme.r1
                        color: Theme.wash(2)
                        Icon { anchors.centerIn: parent; nerd: res.modelData.section.glyph; size: Theme.sp(Theme.tSub); color: Theme.textSecondary }
                    }
                    Column {
                        id: resText
                        anchors { left: resChip.right; leftMargin: 10; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        spacing: 1
                        Label {
                            width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                            text: res.modelData.row ? res.modelData.row.label : res.modelData.section.label
                            size: Theme.tBody; weight: res.on ? Theme.wMedium : Theme.wRegular
                        }
                        Label {
                            width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                            text: res.modelData.section.elsewhere ? "Opens " + res.modelData.section.label : res.modelData.row ? res.modelData.section.label + (res.modelData.row.group ? " · " + res.modelData.row.group : "") : "Page"
                            size: Theme.tFootnote; color: Theme.textTertiary
                        }
                    }
                    MouseArea { id: resArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: settings.show(res.index, true) }
                    Accessible.role: Accessible.ListItem
                    Accessible.name: settings.resultName(res.modelData)
                    Accessible.selected: res.on
                    Accessible.onPressAction: settings.show(res.index, true)
                }
            }
            // Nothing: say so, and what to try.
            Column {
                visible: settings.results.length === 0
                x: 12; topPadding: 14
                width: parent.width - 24
                spacing: 4
                Label { text: "No Results"; size: Theme.tBody; weight: Theme.wMedium; color: Theme.textSecondary }
                Label { width: parent.width; wrapMode: Text.Wrap; text: "Nothing matches “" + settings.query + "”. Try one shorter word."; size: Theme.tFootnote; color: Theme.textTertiary }
            }
        }
        }
        ScrollFade { flickable: sideFlick }
        ScrollHint { flickable: sideFlick; anchors { right: parent.right; top: sideFlick.top; bottom: sideFlick.bottom; rightMargin: 2 } }
    }
    PanelMoveButton {
        id: moveButton
        panel: "settings"
        windowed: settings.windowed
        parent: settings.compact ? side : changes
        x: settings.compact ? side.width - width - Theme.s2 : 0
        y: settings.compact ? searchBox.y + (searchBox.height - height) / 2 : 0
    }
    Rectangle { visible: !settings.compact; x: side.width; width: 1; height: parent.height; color: Theme.edge(0) }

    // ── Content ──────────────────────────────────────────────────────────
    Item {
        id: content
        visible: !settings.compact || !settings.browsing
        readonly property real start: settings.compact ? 0 : side.width + 1
        width: Math.min(parent.width - start, Theme.sp(Theme.panelXL))
        x: start + Math.round((parent.width - start - width) / 2)
        y: settings.compact ? searchBox.y + searchBox.height + Theme.s2 : 0
        height: parent.height - y

        Label { id: heading; x: 28; y: 20; width: parent.width - 56 - (changes.below ? 0 : changes.width + Theme.s3); wrapMode: Text.Wrap; text: (settings.sections[settings.current] || {}).label || ""; size: Theme.tTitle2; weight: Theme.wSemibold }

        Row {
            id: changes
            anchors { right: parent.right; rightMargin: 28 }
            readonly property bool below: (undoIt.visible || resetHere.visible) && parent.width - width < Theme.sp(Theme.panelS / 2)
            y: below ? heading.y + heading.height + Theme.s1 : heading.y + (Theme.sp(Theme.tTitle2) * 1.3 - height) / 2
            spacing: Theme.s2
            Button {
                id: undoIt
                visible: Settings.history.length > 0
                height: Theme.sp(Theme.rowMark); size: Theme.tSub
                icon: "arrow-u-up-left"
                kind: settings.compact ? "quiet" : "secondary"
                text: settings.compact ? "" : "Undo"
                label: "Undo: " + Settings.undoLabel
                onClicked: settings.undo()
                Tip { text: "Put back " + Settings.undoLabel; shown: undoIt.hovered && !settings.compact; below: true }
            }
            Button {
                id: resetHere
                visible: settings.changedHere.length > 1
                height: Theme.sp(Theme.rowMark); size: Theme.tSub
                kind: "quiet"
                text: "Reset page"
                label: "Reset " + settings.changedHere.length + " changed settings on this page"
                onClicked: Settings.resetAll(settings.changedHere)
            }
        }
        readonly property real headerBottom: Math.max(heading.y + heading.height, changes.y + changes.height)
        Label {
            id: saveStatus
            x: 28; y: content.headerBottom + Theme.s2
            width: parent.width - 56
            visible: text !== ""
            text: Settings.error || (Settings.pending ? "Saving changes…" : "")
            wrapMode: Text.Wrap
            size: Theme.tFootnote
            color: Settings.error ? Theme.red : Theme.textSecondary
            Accessible.role: Accessible.StaticText
            Accessible.name: text
        }
        Column {
            id: rollbackBanner
            visible: Display.screenRollbackActive
            x: Theme.s5 + Theme.s1
            y: saveStatus.visible ? saveStatus.y + saveStatus.height + Theme.s2 : content.headerBottom + Theme.s3
            width: parent.width - (Theme.s5 + Theme.s1) * 2
            spacing: Theme.s2
            Notice {
                width: parent.width
                icon: "monitor"
                tone: Theme.orange
                title: Display.screenRollbackTitle
                detail: Display.screenRollbackDetail
                action: "Keep"
                onActed: Display.keepScreenChange()
                otherAction: "Revert now"
                onOtherActed: Display.revertScreenChange()
            }
        }
        Flickable {
            id: pageFlick
            x: 28; y: rollbackBanner.visible ? rollbackBanner.y + rollbackBanner.height + Theme.s3 : saveStatus.visible ? saveStatus.y + saveStatus.height + 12 : Math.max(62, content.headerBottom + Theme.s4)
            width: parent.width - 56
            height: parent.height - y - Theme.s2
            bottomMargin: Theme.s5
            contentHeight: page.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Loader {
                id: page
                active: settings.pageReady
                asynchronous: settings.pageId === "island" && !settings.goPending && !settings.query
                onLoaded: if (settings.target || settings.goPending) markLater.restart()
                width: parent.width
                opacity: Theme.reduceMotion ? 1 : Math.max(0, Math.min(1, pageSpring.value))
                transform: Translate { y: Theme.reduceMotion ? 0 : (1 - Math.max(0, Math.min(1, pageSpring.value))) * Theme.s2 }
                sourceComponent: ({ account: accountPage, appearance: appearancePage, lock: lockPage, saver: saverPage, island: islandPage, notifs: notifPage, launcher: launcherPage, agents: agentsPage, displays: displaysPage, sound: soundPage, keyboard: keyboardPage, shortcuts: shortcutsPage, pointer: pointerPage, dictation: dictationPage, time: timePage, motion: motionPage, power: powerPage, updates: updatesPage, about: aboutPage })[settings.pageId]
            }
        }
        ScrollFade { flickable: pageFlick }
        ScrollHint { flickable: pageFlick; anchors { right: parent.right; top: pageFlick.top; bottom: pageFlick.bottom; rightMargin: 10 } }
    }

    // ── Pages ────────────────────────────────────────────────────────────
    Component {
        id: islandPage
        SettingsIslandPage { settings: settings }
    }
    Component {
        id: lockPage
        SettingsLockPage { settings: settings }
    }
    Component {
        id: notifPage
        SettingsNotificationsPage {}
    }
    Component {
        id: agentsPage
        SettingsAgentsPage {}
    }
    Component {
        id: motionPage
        Column {
            spacing: 18
            SettingsGroup {
                SettingsRow {
                    label: "Reduce motion"
                    detail: Theme.envReduce ? "On for this session"
                        : Theme.hyprStill && !Theme.userReduce ? "On in Gaming and Battery modes"
                        : "Fades instead of slides"
                    Toggle { on: Theme.reduceMotion; enabled: !Theme.envReduce && !(Theme.hyprStill && !Theme.userReduce); onToggled: Theme.setReduceMotion(!Theme.reduceMotion) }
                }
            }
            SettingsAids {}
            SettingsGroup {
                title: "Seeing"
                SettingsRow {
                    key: "highContrast"
                    label: "Increase contrast"; detail: "Brighter text, stronger edges, solid glass"
                    Toggle { on: Settings.highContrast; label: "Increase contrast"; onToggled: Settings.set("highContrast", !Settings.highContrast) }
                }
                SettingsRow {
                    key: "reduceTransparency"
                    label: "Reduce transparency"; detail: "Make glass surfaces opaque"
                    Toggle { on: Settings.reduceTransparency; label: "Reduce transparency"; onToggled: Settings.set("reduceTransparency", !Settings.reduceTransparency) }
                }
                SettingsRow {
                    key: "largerTargets"
                    label: "Larger controls"; detail: "Give buttons, sliders and switches more room"
                    Toggle { on: Settings.largerTargets; label: "Larger controls"; onToggled: Settings.set("largerTargets", !Settings.largerTargets) }
                }
                SettingsRow {
                    key: "focusZoom"
                    label: "Magnify keyboard focus"; detail: "Show a larger copy of the focused control"
                    Toggle { on: Settings.focusZoom; label: "Magnify keyboard focus"; onToggled: Settings.set("focusZoom", !Settings.focusZoom) }
                }
                SettingsRow {
                    key: "holdDuration"
                    label: "Hold duration"; detail: "Time to hold a button to confirm an action"
                    Segmented {
                        label: "Hold duration"
                        options: [{ id: "600", label: "0.6 s" }, { id: "800", label: "0.8 s" }, { id: "1200", label: "1.2 s" }, { id: "2000", label: "2 s" }]
                        current: String(Settings.holdDuration)
                        onPicked: id => Settings.set("holdDuration", Number(id))
                    }
                }
                SettingsRow {
                    key: "textScale"
                    label: "Text size"; detail: "Every label in the shell"
                    Segmented {
                        options: [{ id: "1", label: "100%" }, { id: "1.1", label: "110%" }, { id: "1.2", label: "120%" }, { id: "1.5", label: "150%" }, { id: "2", label: "200%" }]
                        current: String(Settings.textScale)
                        onPicked: id => Settings.set("textScale", Number(id))
                    }
                }
            }
        }
    }
    Component {
        id: appearancePage
        SettingsAppearancePage {}
    }
    // Keyboard: layouts (kuwai keyboard), the key that switches between them,
    // and an input method for other scripts (kuwai feature input_method).
    // Read back from kuwai's state file, so the CLI and this page agree.
    Component {
        id: keyboardPage
        SettingsKeyboardPage { settings: settings }
    }
    Component {
        id: accountPage
        AccountPage {}
    }
    Component {
        id: shortcutsPage
        ShortcutsPage { query: Island.shortcutsQuery }
    }
    Component {
        id: dictationPage
        DictationPage {}
    }
    Component {
        id: soundPage
        SoundPage {}
    }
    Component {
        id: pointerPage
        SettingsPointerPage { settings: settings }
    }
    Component {
        id: displaysPage
        SettingsDisplaysPage { settings: settings }
    }
    Component {
        id: powerPage
        SettingsPowerPage {}
    }
    Component {
        id: saverPage
        SettingsSaverPage { settings: settings }
    }
    Component {
        id: timePage
        SettingsTimePage {}
    }
    Component {
        id: launcherPage
        SettingsLauncherPage {}
    }
    Component {
        id: updatesPage
        Column {
            spacing: 18
            SettingsVersionGroup {}
            SettingsGroup {
                title: "Checking"
                SettingsRow {
                    key: "updatesCheckHours"
                    label: "Check every"; detail: Settings.updatesCheckHours > 0 ? Settings.updatesCheckHours + (Settings.updatesCheckHours === 1 ? " hour" : " hours") : "Only when you open Software Update"
                    Segmented {
                        options: [{ id: "0", label: "Never" }, { id: "1", label: "1 h" }, { id: "3", label: "3 h" }, { id: "12", label: "12 h" }]
                        current: String(Settings.updatesCheckHours)
                        onPicked: id => Settings.set("updatesCheckHours", parseInt(id))
                    }
                }
                SettingsRow {
                    key: "updatesAnnounce"
                    label: "Say when updates appear"; detail: "A short note from the island"
                    Toggle { on: Settings.updatesAnnounce; onToggled: Settings.set("updatesAnnounce", !Settings.updatesAnnounce) }
                }
                SettingsRow {
                    key: "updatesFlatpak"
                    label: "Include Flatpak apps"; detail: "Sandboxed and signed"
                    Toggle { on: Settings.updatesFlatpak; onToggled: Settings.set("updatesFlatpak", !Settings.updatesFlatpak) }
                }
                SettingsRow {
                    key: "updatesPruneCache"
                    label: "Prune the package cache after updating"; detail: "Keeps one older version of each"
                    Toggle { on: Settings.updatesPruneCache; onToggled: Settings.set("updatesPruneCache", !Settings.updatesPruneCache) }
                }
            }
            SettingsGroup {
                title: "AUR"
                SettingsRow {
                    key: "updatesAutoRoutine"
                    label: "Approve version bumps by themselves"
                    detail: "Established, unflagged packages only"
                    Toggle { on: Settings.updatesAutoRoutine; onToggled: Settings.set("updatesAutoRoutine", !Settings.updatesAutoRoutine) }
                }
                SettingsRow {
                    label: "Trusted packages"; detail: Updates.trusted.length ? Updates.trusted.join(", ") : "None yet"
                    Button { height: Theme.sp(30); size: Theme.tSub; visible: Updates.trusted.length > 0; text: "Open Software Update"; onClicked: Island.open("updates", Island.screen, Island.via, "island") }
                }
            }
        }
    }
    Component {
        id: aboutPage
        Column {
            spacing: 18
            SettingsGroup {
                SettingsRow { label: "Shell"; Label { text: "Quickshell " + (Quickshell.version || ""); size: Theme.tBody; color: Theme.textSecondary } }
                SettingsRow {
                    label: "Restart the shell"; detail: "Reloads everything; notifications stay"
                    Button { height: Theme.sp(30); size: Theme.tSub; text: "Restart"; onClicked: Quickshell.execDetached([settings.kuwai, "restart"]) }
                }
                SettingsRow {
                    label: "Guided setup"; detail: "Sign-in screen, system tuning, feeds and wallpaper, one step at a time"
                    Button { height: Theme.sp(30); size: Theme.tSub; text: "Open"; Accessible.name: "Open guided setup"
                        onClicked: { Island.close(); Apps.run([Paths.bin + "/kuwai-term", "--title", "Guided setup", "--", settings.kuwai, "setup"]); } }
                }
            }
            SettingsFileGroup { settings: settings }
            MachineGroups { width: parent.width }
        }
    }
}
