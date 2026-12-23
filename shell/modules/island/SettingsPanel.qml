// Settings, grown out of the island (Super+, or the launcher's "Settings"):
// a sidebar of sections and grouped rows, like System Settings. Every row is
// a real setting (config/Settings, ~/.config/kuwai/settings.json); changes
// apply at once, nothing to save. Keys: ↑↓ section, type (or / or Ctrl+F)
// to search every row of every page, Esc clears the search, then closes.
//
//   ▣ Bar & Island     Bar & Island
//   ▣ Clock & Date     ┌──────────────────────────────────────────┐
//   ▣ Notifications    │ Top bar              [ Waybar | Island ] │
//   ▣ Motion           │ Workspaces at rest                  (●) │
//   ▣ About            └──────────────────────────────────────────┘
import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/rowKeys.mjs" as RowKeys

FocusScope {
    id: settings
    readonly property bool holdOpen: true
    focus: true

    implicitWidth: Theme.panelL
    implicitHeight: Math.min(520, Island.room(false))

    readonly property string kuwai: Paths.bin + "/kuwai"
    readonly property var sections: SettingsIndex.sections   // services/SettingsIndex (the launcher searches it too)
    property int current: Math.max(0, SettingsIndex.sections.findIndex(x => x.id === "bar"))
    property string initialPage: ""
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
    property string target: ""            // the row the search points at
    property string targetGroup: ""       // and its group (Lock is in On power and On battery)
    property string targetKey: ""
    onResultsChanged: { pick = 0; if (results.length) show(0, false); else if (query !== "") { target = ""; targetKey = ""; } }
    onQueryChanged: { sideFlick.contentY = 0; if (!query) { target = ""; targetKey = ""; markLater.restart(); } }
    property bool goPending: false
    function show(i, go) {
        const r = results[i];
        if (!r) return;
        pick = i;
        target = r.row ? r.row.label : "";
        targetKey = r.row ? (r.row.key || "") : "";
        targetGroup = r.row ? r.row.group : "";
        goPending = go;
        sideFlick.revealAt(i * (Theme.sp(44) + 2), Theme.sp(44));
        const si = sections.findIndex(x => x.id === r.section.id);
        if (si >= 0 && si !== current) current = si;     // onCurrentChanged marks once the page is in
        else markLater.restart();
    }
    // Once the page is built and laid out (a frame or two after it loads).
    Timer { id: markLater; interval: 32; onTriggered: settings.markFound() }
    // The page's rows: the target one found (a wash), scrolled to, pulsed when gone to.
    function markFound() {
        const go = goPending;
        goPending = false;
        if (!page.item) return;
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
        const hit = settings.foundRow(rows, settings.target, settings.targetKey, settings.targetGroup);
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
    function foundRow(rows, label, key, group) {
        if (label === "" && key === "") return null;
        const inGroup = x => group === "" || x.group === group;
        const tiers = key !== "" ? [x => x.row.key === key && inGroup(x), x => x.row.key === key, x => x.row.label === label && inGroup(x)]
            : [x => x.row.label === label && inGroup(x)];
        for (const tier of tiers) {
            const found = rows.find(tier);
            if (found) return found.row;
        }
        return null;
    }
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
        const i = sections.findIndex(x => x.id === page);
        const keyed = settings.inPage(settings.Window.window ? settings.Window.window.activeFocusItem : null);
        if (i >= 0) current = i;
        if (keyed) Qt.callLater(() => settings.pagePath.enter(true));
        if (page) Island.settingsPage = "";
    }
    onInitialPageChanged: if (initialPage) { goTo(initialPage); Qt.callLater(() => { if (!settings.query) sideFlick.reveal(current); }); }
    Component.onCompleted: { Account.load(); goTo(initialPage || Island.settingsPage); Qt.callLater(() => { if (!settings.query) sideFlick.reveal(current); }); }
    Connections { target: Island; function onSettingsPageChanged() { settings.goTo(Island.settingsPage); } }

    // ↑ ↓ sections · Tab / ⇧Tab the page's controls (Tab used to switch
    // sections, so no control was reachable without a mouse) · PgUp / PgDn
    // scroll the page · Esc back (IslandBar).
    Keys.onPressed: event => {
        // Typing anywhere in Settings searches (not Space: it presses the
        // focused control). / and Ctrl+F go to the field too.
        const mods = event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier);
        if (searchBox.shortcut(event)) return;
        if (!search.activeFocus && !mods && event.text.length === 1 && event.text > " " && event.text !== "\u007f") {
            const into = page.item && page.item.typeTarget ? page.item.typeTarget : search;
            into.forceActiveFocus(); into.insert(into.cursorPosition, event.text); event.accepted = true; return;
        }
        const held = settings.Window.window ? settings.Window.window.activeFocusItem : null;
        if ((event.key === Qt.Key_Down || event.key === Qt.Key_Up) && settings.inPage(held)) settings.pagePath.step(held, event.key === Qt.Key_Down);
        else if (event.key === Qt.Key_Down) current = (current + 1) % sections.length;
        else if (event.key === Qt.Key_Up) current = (current + sections.length - 1) % sections.length;
        else if (event.key === Qt.Key_PageDown) pageFlick.contentY = Math.min(Math.max(0, pageFlick.contentHeight + pageFlick.bottomMargin - pageFlick.height), pageFlick.contentY + pageFlick.height * 0.85);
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
        width: Math.min(Theme.sp(212), Math.round(settings.width * 0.38))
        height: parent.height
        color: Theme.wash(0)
        // The search sits where the title was (System Settings): the panel
        // says "Settings" in its own header row (Accessible name below).
        SearchField {
            id: searchBox
            x: 10; y: 12
            width: parent.width - 20
            focus: true
            name: "Search settings"
            onTextChanged: if (settings.searchText !== text) settings.searchText = text
            description: !settings.query ? "Type to find any setting"
                : settings.results.length === 1 ? "1 result" : settings.results.length + " results"
            onKeyPressed: event => {
                if (settings.query && (event.key === Qt.Key_Down || event.key === Qt.Key_Up)) {
                    const n = settings.results.length;
                    if (n) settings.show((settings.pick + (event.key === Qt.Key_Down ? 1 : n - 1)) % n, false);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    if (settings.results.length) settings.show(settings.pick, true);
                    event.accepted = true;
                }
            }
        }
        // Scrolls (13 sections didn't fit: About was out of reach), and keeps
        // the current one in view as ↑ ↓ move.
        Flickable {
          id: sideFlick
          x: 10; y: searchBox.y + searchBox.height + 10     // under the search, which grows with Text size (it was 54: the first row sat on it at 200 %)
          width: parent.width - 20
          height: parent.height - y - Theme.s5
          bottomMargin: Theme.s2
          contentHeight: settings.query ? resCol.implicitHeight : sideCol.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight + bottomMargin > height
          function reveal(i) {
              const it = i === 0 ? meRow : sideRep.itemAt(i - 1);
              if (it) revealAt(it.y, it.height);
          }
          function revealAt(y, h) {
              const end = Math.max(0, contentHeight + bottomMargin - height);
              if (y - Theme.s5 < contentY) contentY = Math.max(0, y - Theme.s5);
              else if (y + h + Theme.s5 > contentY + height) contentY = Math.min(end, y + h + Theme.s5 - height);
          }
        Item {
            id: sideWrap
            visible: !settings.query
            width: parent.width
            height: sideCol.implicitHeight
            FluidHighlight {
                z: 0
                target: settings.query || settings.current < 0 ? null : settings.current === 0 ? meRow : sideRep.count > 0 ? sideRep.itemAt(settings.current - 1) : null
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
            Keys.onPressed: e => {
                if (e.key === Qt.Key_Home || e.key === Qt.Key_End) { settings.current = e.key === Qt.Key_Home ? 0 : settings.sections.length - 1; e.accepted = true; }
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { if (settings.pagePath.enter(true)) e.accepted = true; }
            }

            AccountRow {
                id: meRow
                width: parent.width
                on: settings.current === 0
                onPicked: settings.current = 0
                FocusRing { focusOf: sideCol; visible: shown && meRow.on }
            }
            Item { width: 1; height: Theme.s2 }
            Repeater {
                id: sideRep
                model: settings.sections.slice(1)
                Rectangle {
                    id: item
                    required property var modelData
                    required property int index
                    readonly property int at: index + 1
                    readonly property bool on: settings.current === at
                    width: parent.width
                    height: Math.max(36, sideLabel.implicitHeight + 10)
                    radius: Theme.r2
                    color: !on && itemArea.containsMouse ? Theme.rowHover : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                    Rectangle {
                        id: chip
                        x: 8; anchors.verticalCenter: parent.verticalCenter
                        width: Theme.sp(24); height: Theme.sp(24); radius: Theme.r1
                        color: item.on ? Theme.accent : Theme.wash(2)
                        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                        Icon { anchors.centerIn: parent; nerd: item.modelData.glyph; size: Theme.sp(Theme.tBody); color: item.on ? Theme.accentInk : Theme.textSecondary }
                    }
                    Label { id: sideLabel; anchors { left: chip.right; leftMargin: 10; right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    wrapMode: Text.Wrap; maximumLineCount: 2
                    text: item.modelData.label; size: Theme.tBody; weight: Theme.wMedium; color: item.on ? Theme.textPrimary : Theme.textSecondary }
                    MouseArea { id: itemArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: settings.current = item.at }
                    FocusRing { focusOf: sideCol; visible: shown && item.on }
                    Accessible.role: Accessible.PageTab
                    Accessible.name: item.modelData.label
                    Accessible.selected: item.on
                    Accessible.onPressAction: settings.current = item.at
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
                    border.color: on ? Qt.alpha(Theme.accent, 0.38) : "transparent"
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
                            width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                            text: res.modelData.row ? res.modelData.section.label + (res.modelData.row.group ? " · " + res.modelData.row.group : "") : "Page"
                            size: Theme.tFootnote; color: Theme.textTertiary
                        }
                    }
                    MouseArea { id: resArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: settings.show(res.index, true) }
                    Accessible.role: Accessible.ListItem
                    Accessible.name: (res.modelData.row ? res.modelData.row.label + ", in " : "") + res.modelData.section.label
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
                Label { width: parent.width; wrapMode: Text.Wrap; text: "Nothing in Settings matches “" + settings.query + "”. Try a shorter word."; size: Theme.tFootnote; color: Theme.textTertiary }
            }
        }
        }
        ScrollFade { flickable: sideFlick }
        ScrollHint { flickable: sideFlick; anchors { right: parent.right; top: sideFlick.top; bottom: sideFlick.bottom; rightMargin: 2 } }
    }
    Rectangle { x: side.width; width: 1; height: parent.height; color: Theme.edge(0) }

    // ── Content ──────────────────────────────────────────────────────────
    Item {
        id: content
        x: side.width + 1
        width: parent.width - x
        height: parent.height

        Label { id: heading; x: 28; y: 20; width: parent.width - 56; wrapMode: Text.Wrap; text: (settings.sections[settings.current] || {}).label || ""; size: Theme.tTitle2; weight: Theme.wSemibold }

        Label {
            id: saveStatus
            x: 28; y: heading.y + heading.height + 8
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
            y: saveStatus.visible ? saveStatus.y + saveStatus.height + Theme.s2 : heading.y + heading.height + Theme.s3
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
            }
            Row {
                spacing: Theme.s2
                Button { height: Theme.sp(Theme.rowMark); size: Theme.tSub; text: "Revert now"; onClicked: Display.revertScreenChange() }
            }
        }
        Flickable {
            id: pageFlick
            x: 28; y: rollbackBanner.visible ? rollbackBanner.y + rollbackBanner.height + Theme.s3 : saveStatus.visible ? saveStatus.y + saveStatus.height + 12 : Math.max(62, heading.y + heading.height + 16)
            width: parent.width - 56
            height: parent.height - y - Theme.s2
            bottomMargin: Theme.s5
            contentHeight: page.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Loader {
                id: page
                width: parent.width
                opacity: Theme.reduceMotion ? 1 : Math.max(0, Math.min(1, pageSpring.value))
                transform: Translate { y: Theme.reduceMotion ? 0 : (1 - Math.max(0, Math.min(1, pageSpring.value))) * Theme.s2 }
                sourceComponent: [accountPage, barPage, clockPage, notifPage, agentsPage, assistantPage, appearancePage, motionPage, keyboardPage, shortcutsPage, pointerPage, displaysPage, islandRestPage, dictationPage, soundPage, workspacesPage, powerPage, saverPage, timePage, clipboardPage, updatesPage, aboutPage][settings.current]
            }
        }
        ScrollFade { flickable: pageFlick }
        ScrollHint { flickable: pageFlick; anchors { right: parent.right; top: pageFlick.top; bottom: pageFlick.bottom; rightMargin: 10 } }
    }

    // ── Pages ────────────────────────────────────────────────────────────
    Component {
        id: barPage
        SettingsBarPage { settings: settings }
    }
    Component {
        id: clockPage
        Column {
            spacing: 18
            SettingsGroup {
                SettingsRow {
                    key: "clock24"
                    label: "24-hour time"
                    Toggle { on: Settings.clock24; onToggled: Settings.set("clock24", !Settings.clock24) }
                }
                SettingsRow {
                    key: "showSeconds"
                    label: "Show seconds"; detail: "Wakes the clock every second"
                    Toggle { on: Settings.showSeconds; onToggled: Settings.set("showSeconds", !Settings.showSeconds) }
                }
            }
        }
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
        id: assistantPage
        Column {
            spacing: 18
            SettingsGroup {
                SettingsRow {
                    label: "Local assistant"; detail: Settings.assistantOptIn ? "Opens with " + KeyBinds.chordFor("SUPER+CTRL+SHIFT+A") : "Off"
                    Toggle {
                        on: Settings.assistantOptIn
                        onToggled: {
                            Settings.set("assistantOptIn", !Settings.assistantOptIn);
                            if (Settings.assistantOptIn) Settings.set("seenAssistantPrompt", true);
                        }
                    }
                }
                SettingsRow {
                    key: "assistantTerminal"
                    label: "Include the terminal's last command"
                    detail: "Last command and output, secrets removed"
                    Toggle { on: Settings.assistantTerminal; onToggled: Settings.set("assistantTerminal", !Settings.assistantTerminal) }
                }
                SettingsRow {
                    label: "Crash diagnosis"
                    detail: "Crashes offer Diagnose, on this computer"
                }
            }
        }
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
                        options: [{ id: "1", label: "100 %" }, { id: "1.1", label: "110 %" }, { id: "1.2", label: "120 %" }, { id: "1.5", label: "150 %" }, { id: "2", label: "200 %" }]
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
        SettingsPointerPage {}
    }
    Component {
        id: displaysPage
        SettingsDisplaysPage {}
    }
    Component {
        id: islandRestPage
        SettingsIslandPage {}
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
        Column {
            spacing: 18
            SettingsGroup {
                title: "Reminders"
                SettingsRow {
                    visible: Reminders.items.length === 0
                    label: "None"; detail: "Try \"remind me in 20m tea\" in the launcher"
                }
                Repeater {
                    model: Reminders.items
                    SettingsRow {
                        id: remRow
                        required property var modelData
                        label: modelData.text; detail: Reminders.when(modelData.at)
                        Button { height: Theme.sp(30); size: Theme.tSub; text: "Remove"; label: "Remove " + remRow.modelData.text; onClicked: Reminders.cancel(remRow.modelData.id) }
                    }
                }
            }
            SettingsGroup {
                title: "Alarms"
                SettingsRow {
                    visible: Alarms.items.length === 0
                    label: "None"; detail: "Set one in the clock's Alarms tab, or type \"alarm 7:30\" in the launcher"
                }
                Repeater {
                    model: Alarms.items
                    SettingsRow {
                        id: alRow
                        required property var modelData
                        label: modelData.label; detail: modelData.on === false ? Alarms.timeOf(modelData) + " · Off" : Dates.weekdayTime(modelData.at)
                        Button { height: Theme.sp(30); size: Theme.tSub; text: "Remove"; label: "Remove " + alRow.modelData.label; onClicked: Alarms.cancel(alRow.modelData.id) }
                    }
                }
                SettingsRow {
                    label: "Wake from sleep"
                    detail: Alarms.canWake ? "Wakes a minute before an alarm" : "Alarms ring when it next wakes"
                }
            }
            SettingsGroup {
                title: "Notes and focus"
                SettingsRow { label: "Quick note"; detail: KeyBinds.chordFor("SUPER+CTRL+J") + ", or \"note …\" in the launcher"
                    Button { height: Theme.sp(30); size: Theme.tSub; text: "Open"; onClicked: Notes.open() } }
                SettingsRow { label: "Pomodoro"; detail: "\"pomodoro\" in the launcher" }
            }
        }
    }
    Component {
        id: workspacesPage
        Column {
            spacing: 18
            SettingsGroup {
                title: "With more than one screen"
                SettingsRow {
                    label: "Workspaces"
                    detail: Island.desktops ? "Every screen switches at once"
                                            : "Each screen switches on its own"
                    Segmented {
                        options: [{ id: "per_screen", label: "Per screen" }, { id: "desktops", label: "All together" }]
                        current: Island.desktops ? "desktops" : "per_screen"
                        onPicked: id => Quickshell.execDetached([Paths.bin + "/kuwai", "feature", "desktops", id === "desktops" ? "on" : "off"])
                    }
                }
                SettingsRow {
                    label: "Workspaces shown"; detail: "At least " + Settings.workspaceCount + " · set in Bar & Island"
                    Button { height: Theme.sp(30); size: Theme.tSub; text: "Change"; onClicked: settings.goTo("bar") }
                }
            }
            SettingsGroup {
                title: "Keys"
                SettingsRow { label: "Go to 1–10"; detail: KeyBinds.chordFor("SUPER+1") + "…" + KeyBinds.capsFor("SUPER+0").slice(-1).join("") + " · press it again to go back or find it on another screen" }
                SettingsRow { label: "Previous / next"; detail: KeyBinds.chordFor("SUPER+CTRL+LEFT") + " " + KeyBinds.capsFor("SUPER+CTRL+RIGHT").slice(-1).join("") }
                SettingsRow { label: "Move a window there"; detail: KeyBinds.chordFor("SUPER+SHIFT+1") + "…" + KeyBinds.capsFor("SUPER+SHIFT+0").slice(-1).join("") }
                SettingsRow { label: "Focus another screen"; detail: KeyBinds.chordFor("SUPER+ALT+COMMA") + " " + KeyBinds.capsFor("SUPER+ALT+PERIOD").slice(-1).join("") }
                SettingsRow { label: "Window to the other screen"; detail: KeyBinds.chordFor("SUPER+CTRL+ALT+LEFT") + " " + KeyBinds.capsFor("SUPER+CTRL+ALT+RIGHT").slice(-1).join("") }
                SettingsRow { label: "See everything"; detail: KeyBinds.chordFor("SUPER+TAB") + " or " + KeyBinds.chordFor("SUPER+CTRL+UP") }
            }
        }
    }
    Component {
        id: clipboardPage
        Column {
            spacing: 18
            SettingsGroup {
                title: "Order"
                SettingsRow {
                    key: "clipPinsFirst"
                    label: "Pinned first"; detail: "Off: pins sit in time order"
                    Toggle { on: Settings.clipPinsFirst; onToggled: Settings.set("clipPinsFirst", !Settings.clipPinsFirst) }
                }
            }
            SettingsGroup {
                title: "Search"
                SettingsRow {
                    label: "Filters you can type"; detail: "@pin @image @link @code @today and more"
                }
            }
        }
    }
    Component {
        id: updatesPage
        Column {
            spacing: 18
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
            }
            MachineGroups { width: parent.width }
        }
    }
}
