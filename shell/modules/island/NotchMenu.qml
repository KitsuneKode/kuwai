import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../config/islandScreens.mjs" as IslandScreens
import "../../components/ui/contextMenu.mjs" as MenuLogic

FocusScope {
    id: root

    required property string screenName
    property bool shown: true
    property bool jobActive: Caffeine.jobActive
    property real jobDeadline: Caffeine.jobDeadline
    readonly property bool lockPaused: jobActive || Caffeine.holdsUnlocked
    readonly property string holdDetail: jobActive ? "Until work ends or " + Dates.time(new Date(jobDeadline))
        : Caffeine.presenting ? "Presentation · alerts paused" : Caffeine.holdsUnlocked ? Caffeine.endsText : "Pauses automatic lock"
    property bool byKeys: false
    property int current: -1
    property int hiddenCount: 0
    property var hiddenItems: []
    signal showHidden()
    signal showOneHidden(string key)
    signal closed()

    readonly property real topPad: Theme.s4
    readonly property real sidePad: Theme.s3
    readonly property real bottomPad: Theme.s5
    readonly property real innerPad: Theme.s1
    readonly property real footerH: Theme.sp(34)

    implicitWidth: Theme.sp(304)
    implicitHeight: Math.min(Theme.panelMaxH, topPad + rows.implicitHeight + 2 * innerPad + Theme.s2 + footerH + 2 * innerPad + bottomPad)

    readonly property var screenPrefs: typeof Settings.islandFor === "function"
        ? Settings.islandFor(root.screenName)
        : ({ rest: Settings.islandRest, tucked: Settings.islandTucked, shape: Settings.islandStyle || "notch", notch: Settings.islandStyle !== "floating", split: Settings.islandSplit !== false, activities: "all", customized: false })

    readonly property bool perScreen: typeof Settings.setIslandScreen === "function" && Quickshell.screens.length > 1 && root.screenName !== ""

    readonly property var listEntries: {
        const p = root.screenPrefs;
        const list = [
            { kind: "item", id: "settings", text: "Settings", icon: "gear-six", enabled: true },
            { kind: "item", id: "controls", text: "Controls", icon: "sliders-horizontal", enabled: true },
            { kind: "item", id: "theme", text: "Themes & Wallpapers", icon: "palette", enabled: true },
            { kind: "item", id: "notes", text: "Quick Notes", icon: "note-pencil", enabled: true },
            { kind: "item", id: "keys", text: "Keyboard Shortcuts", icon: "keyboard", enabled: true },
            { kind: "separator", id: "sep-island" },
            { kind: "item", id: "island-style", text: "Bar detail", icon: "arrows-left-right", detail: p.tucked ? "Hidden" : p.rest === "full" ? "Everything" : "Minimal", enabled: true },
            { kind: "checkbox", id: "island-tuck", text: root.perScreen ? "Hide on this screen" : "Tuck bar", icon: p.tucked ? "eye" : "eye-slash", checked: p.tucked, enabled: Settings.bar === "island" },
            { kind: "item", id: "island-shape", text: "Shape", icon: "app-window", detail: p.notch ? "Notch" : "Island", enabled: Settings.bar === "island" },
            { kind: "item", id: "island-activities", text: "Live activities", icon: "sparkle", detail: p.activities === "focused" ? "Focused" : p.activities === "quiet" ? "Quiet" : "All", enabled: Settings.bar === "island" }
        ];
        if (p.customized)
            list.push({ kind: "item", id: "island-reset-screen", text: "Match all screens", icon: "arrow-counter-clockwise", enabled: true });
        if (root.hiddenItems.length > 0) {
            for (const h of root.hiddenItems.slice(0, 4))
                list.push({ kind: "item", id: "show-one:" + h.key, text: "Show " + (h.name || h.title), icon: h.icon || "eye", enabled: true });
            if (root.hiddenItems.length > 1)
                list.push({ kind: "item", id: "show-hidden", text: "Show all hidden", icon: "eye", enabled: true });
        } else if (root.hiddenCount > 0) {
            list.push({ kind: "item", id: "show-hidden", text: "Show all hidden", icon: "eye", enabled: true });
        }
        list.push({ kind: "separator", id: "sep-toggles" });
        list.push({ kind: "checkbox", id: "dnd", text: "Do Not Disturb", icon: "moon-stars", checked: Notifs.dnd, enabled: true });
        list.push({ kind: "checkbox", id: "caffeine", text: "Caffeine", detail: root.lockPaused ? "" : Caffeine.needsPower ? "Plug in" : Caffeine.mode === "normal" ? Caffeine.endsText : "", icon: "coffee", checked: Caffeine.mode === "normal", enabled: !root.lockPaused && !Caffeine.needsPower });
        list.push({ kind: "checkbox", id: "caffeine-stay", text: "Keep unlocked", detail: root.holdDetail, icon: "sun", checked: root.lockPaused, enabled: true });
        list.push({ kind: "item", id: "idle", text: "Dim, lock & screen off", icon: "monitor", enabled: true });
        return list;
    }

    readonly property var footerEntries: [
        { kind: "item", id: "updates", text: "Updates", icon: "arrow-circle-up", badge: Updates.total > 0 ? String(Updates.total) : "", accent: Updates.running || Updates.total > 0, enabled: true },
        { kind: "item", id: "lock", text: "Lock", icon: "lock", enabled: true },
        { kind: "item", id: "power", text: "Power", icon: "power", enabled: true }
    ]

    readonly property var entries: listEntries.concat(footerEntries)

    function trigger(id) {
        root.shown = false;
        if (id === "settings") Island.open("settings", root.screenName, "pointer", "island");
        else if (id === "controls") Notifs.toggleCenter("controls", "pointer", root.screenName);
        else if (id === "theme") Island.open("theme", root.screenName, "pointer", "island");
        else if (id === "notes") Notes.show(root.screenName);
        else if (id === "keys") Island.open("keys", root.screenName, "pointer", "island");
        else if (id === "island-style") {
            const perScreen = typeof Settings.setIslandScreen === "function" && typeof Quickshell !== "undefined" && Quickshell.screens.length > 1 && root.screenName !== "";
            if (perScreen) {
                const cur = Settings.islandFor(root.screenName);
                Settings.setIslandScreen(root.screenName, "look", cur.rest === "full" ? "minimal" : "full");
            } else {
                Settings.set("islandTucked", false);
                Settings.set("islandRest", Settings.islandRest === "full" ? "minimal" : "full");
            }
        } else if (id === "island-tuck") {
            if (Settings.bar === "island") {
                const perScreen = typeof Settings.setIslandScreen === "function" && typeof Quickshell !== "undefined" && Quickshell.screens.length > 1 && root.screenName !== "";
                if (perScreen) {
                    const cur = Settings.islandFor(root.screenName);
                    Settings.setIslandScreen(root.screenName, "look", cur.tucked ? (Settings.islandRest === "full" ? "full" : "minimal") : "hidden");
                } else Settings.set("islandTucked", !Settings.islandTucked);
            }
        } else if (id === "island-shape") {
            if (Settings.bar === "island") {
                const perScreen = typeof Settings.setIslandScreen === "function" && typeof Quickshell !== "undefined" && Quickshell.screens.length > 1 && root.screenName !== "";
                if (perScreen) {
                    const cur = Settings.islandFor(root.screenName);
                    Settings.setIslandScreen(root.screenName, "shape", cur.notch ? "floating" : "notch");
                } else Settings.set("islandStyle", Settings.islandStyle === "floating" ? "notch" : "floating");
            }
        } else if (id === "island-activities") {
            if (Settings.bar === "island" && typeof Settings.setIslandScreen === "function" && root.screenName !== "") {
                const cur = Settings.islandFor(root.screenName);
                Settings.setIslandScreen(root.screenName, "activities", IslandScreens.nextActivities(cur.activities));
            }
        } else if (id === "island-reset-screen") {
            if (typeof Settings.resetIslandScreen === "function" && root.screenName !== "") Settings.resetIslandScreen(root.screenName);
        } else if (id.startsWith("show-one:")) root.showOneHidden(id.slice(9));
        else if (id === "show-hidden") root.showHidden();
        else if (id === "dnd") Notifs.toggleUserDnd();
        else if (id === "caffeine") Caffeine.toggle();
        else if (id === "caffeine-stay") { if (Caffeine.holdsUnlocked) Caffeine.stop(); else Caffeine.stay("on"); }
        else if (id === "idle") { Island.settingsPage = "power"; Island.open("settings", root.screenName, root.byKeys ? "key" : "pointer", "island"); }
        else if (id === "updates") Island.open("updates", root.screenName, "pointer", "island");
        else if (id === "lock") Island.lock();
        else if (id === "power") Island.open("power", root.screenName, "pointer", "island");
    }

    function choose(i) {
        const e = entries[i];
        if (!MenuLogic.actionable(e)) return;
        trigger(e.id);
    }

    function ensureVisible(idx) {
        if (idx < 0 || idx >= root.listEntries.length || idx >= rep.count) return;
        const it = rep.itemAt(idx);
        if (!it) return;
        if (it.y < flick.contentY) flick.contentY = it.y;
        else if (it.y + it.height > flick.contentY + flick.height)
            flick.contentY = Math.max(0, it.y + it.height - flick.height);
    }

    focus: true
    Component.onCompleted: forceActiveFocus()
    onShownChanged: if (!shown) closed()

    Accessible.role: Accessible.PopupMenu
    Accessible.name: "Island menu"

    Keys.onPressed: e => {
        e.accepted = true;
        const key = e.key;
        const footerStart = root.listEntries.length;
        if (key === Qt.Key_Escape || key === Qt.Key_Menu) root.shown = false;
        else if (key === Qt.Key_Tab || key === Qt.Key_Backtab) {
            root.byKeys = true;
            const back = key === Qt.Key_Backtab || (e.modifiers & Qt.ShiftModifier);
            root.current = root.current >= footerStart ? (back ? MenuLogic.last(root.listEntries) : MenuLogic.first(root.listEntries))
                : back ? root.entries.length - 1 : footerStart;
            root.ensureVisible(root.current);
        }
        else if (key === Qt.Key_Down) { root.byKeys = true; root.current = MenuLogic.step(root.entries, root.current, 1); root.ensureVisible(root.current); }
        else if (key === Qt.Key_Up) { root.byKeys = true; root.current = MenuLogic.step(root.entries, root.current, -1); root.ensureVisible(root.current); }
        else if (key === Qt.Key_Right && root.current >= footerStart) {
            root.byKeys = true;
            root.current = footerStart + ((root.current - footerStart + 1) % root.footerEntries.length);
        } else if (key === Qt.Key_Left && root.current >= footerStart) {
            root.byKeys = true;
            const len = root.footerEntries.length;
            root.current = footerStart + ((root.current - footerStart + len - 1) % len);
        } else if (key === Qt.Key_Home || key === Qt.Key_PageUp) { root.byKeys = true; root.current = MenuLogic.first(root.entries); root.ensureVisible(root.current); }
        else if (key === Qt.Key_End || key === Qt.Key_PageDown) { root.byKeys = true; root.current = MenuLogic.last(root.entries); root.ensureVisible(root.current); }
        else if (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space) { if (root.current >= 0) root.choose(root.current); }
        else if (e.text && e.text.length === 1 && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            root.byKeys = true;
            root.current = MenuLogic.typeahead(root.entries, root.current, e.text);
            root.ensureVisible(root.current);
        }
    }

    Item {
        id: sheet
        anchors {
            fill: parent
            topMargin: root.topPad
            leftMargin: root.sidePad
            rightMargin: root.sidePad
            bottomMargin: root.bottomPad
        }

        Rectangle {
            id: listTray
            anchors {
                top: parent.top
                left: parent.left
                right: parent.right
                bottom: footerTray.top
                bottomMargin: Theme.s2
            }
            radius: Theme.r3
            color: Theme.card
            border.width: 1
            border.color: Theme.cardEdge

            Flickable {
                id: flick
                anchors { fill: parent; margins: root.innerPad }
                contentHeight: rows.implicitHeight
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                FluidHighlight {
                    parent: flick.contentItem
                    radius: Theme.r2
                    ring: root.byKeys
                    target: root.current >= 0 && root.current < root.listEntries.length && root.current < rep.count ? rep.itemAt(root.current) : null
                }

                Column {
                    id: rows
                    width: flick.width
                    Repeater {
                        id: rep
                        model: root.listEntries
                        Item {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property bool sep: modelData.kind === "separator"
                            readonly property bool isCheck: modelData.kind === "checkbox"
                            readonly property bool isEnabled: modelData.enabled !== false
                            readonly property bool activeOn: isCheck && !!modelData.checked
                            width: rows.width
                            readonly property bool below: modelData.id === "caffeine-stay" || (!!modelData.detail &&
                                titleLabel.implicitWidth + detailLabel.implicitWidth + leadIcon.width + (isCheck ? togglePill.width : 0) + Theme.s2 * 6 > width)
                            height: sep ? Theme.s2 + 1 : Math.max(Theme.controlMin, below ? Theme.sp(50) : Theme.sp(32))
                            opacity: isEnabled ? 1 : Theme.contrast ? 0.62 : 0.45

                            Rectangle {
                                visible: row.sep
                                anchors.verticalCenter: parent.verticalCenter
                                x: Theme.s2
                                width: parent.width - 2 * Theme.s2
                                height: 1
                                color: Theme.menuEdge
                            }

                            Item {
                                visible: !row.sep
                                anchors.fill: parent
                                Icon {
                                    id: leadIcon
                                    anchors { left: parent.left; leftMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                                    name: row.modelData.icon || ""
                                    size: Theme.sp(Theme.glyphS)
                                    color: row.activeOn ? Theme.accent : Theme.textSecondary
                                    active: row.activeOn
                                }
                                Label {
                                    id: titleLabel
                                    x: leadIcon.x + leadIcon.width + Theme.s2
                                    width: Math.max(0, (row.below ? trailSlot.x : detailLabel.x) - x - Theme.s2)
                                    y: Math.round((parent.height - height - (row.below ? detailLabel.height : 0)) / 2)
                                    text: row.modelData.text || ""
                                    size: Theme.tBody
                                    weight: row.activeOn ? Theme.wMedium : Theme.wRegular
                                    color: Theme.textPrimary
                                    elide: Text.ElideRight
                                }
                                Label {
                                    id: detailLabel
                                    visible: !!row.modelData.detail
                                    readonly property real endX: trailSlot.x - (row.isCheck && visible ? Theme.s2 : 0)
                                    x: row.below ? titleLabel.x : endX - width
                                    width: Math.max(0, row.below ? endX - titleLabel.x : Math.min(implicitWidth, endX - titleLabel.x))
                                    y: row.below ? titleLabel.y + titleLabel.height : Math.round((parent.height - height) / 2)
                                    text: row.modelData.detail || ""
                                    elide: Text.ElideRight
                                    size: Theme.tFootnote
                                    weight: Theme.wMedium
                                    color: Theme.textSecondary
                                }
                                Item {
                                    id: trailSlot
                                    anchors { right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                                    width: row.isCheck ? togglePill.width : 0
                                    height: parent.height

                                    Rectangle {
                                        id: togglePill
                                        visible: row.isCheck
                                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                        width: Theme.sp(28)
                                        height: Theme.sp(16)
                                        radius: height / 2
                                        color: row.activeOn ? (Theme.contrast ? Theme.switchOn : Theme.accent) : Theme.switchRest
                                        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                                        Rectangle {
                                            width: parent.height - Theme.s1
                                            height: width
                                            radius: width / 2
                                            y: Theme.s1 / 2
                                            x: row.activeOn ? parent.width - width - Theme.s1 / 2 : Theme.s1 / 2
                                            color: Theme.switchKnob
                                            Behavior on x { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                z: -1
                                anchors.fill: parent
                                visible: rowArea.containsMouse && root.current !== row.index
                                color: Theme.rowHover
                                radius: Theme.r2
                            }
                            MouseArea {
                                id: rowArea
                                anchors.fill: parent
                                enabled: !row.sep && row.isEnabled
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onContainsMouseChanged: {
                                    if (containsMouse && !root.byKeys) root.current = row.index;
                                    else if (root.current === row.index && !root.byKeys) root.current = -1;
                                }
                                onClicked: root.choose(row.index)
                            }

                            Accessible.role: row.sep ? Accessible.Separator : Accessible.MenuItem
                            Accessible.name: row.modelData.text || ""
                            Accessible.description: row.modelData.detail || ""
                            Accessible.checkable: row.isCheck
                            Accessible.checked: row.activeOn
                            Accessible.selected: root.current === row.index
                            Accessible.ignored: row.sep
                            Accessible.onPressAction: if (!row.sep && row.isEnabled) root.choose(row.index)
                        }
                    }
                }
            }
            ScrollFade { flickable: flick }
        }

        Rectangle {
            id: footerTray
            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
            }
            height: root.footerH + 2 * root.innerPad
            radius: Theme.r3
            color: Theme.card
            border.width: 1
            border.color: Theme.cardEdge

            Row {
                id: footerRow
                anchors { fill: parent; margins: root.innerPad }
                spacing: Theme.s1

                Repeater {
                    model: root.footerEntries
                    Rectangle {
                        id: pill
                        required property var modelData
                        required property int index
                        readonly property int entryIndex: root.listEntries.length + index
                        readonly property bool selected: root.current === entryIndex
                        readonly property bool accented: !!modelData.accent
                        width: (footerRow.width - (root.footerEntries.length - 1) * footerRow.spacing) / root.footerEntries.length
                        height: footerRow.height
                        radius: Theme.r2
                        color: accented
                            ? Theme.tint(Theme.accent, selected ? 0.28 : 0.16)
                            : selected ? (root.byKeys ? Theme.wash(3) : Theme.rowHover) : pillArea.containsMouse ? Theme.rowHover : "transparent"
                        border.width: selected && root.byKeys ? 2 : 0
                        border.color: Theme.edge(4)
                        scale: pillArea.pressed ? Theme.pressScaleSmall : 1
                        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                        Behavior on scale { NumberAnimation { duration: pillArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

                        Row {
                            anchors.centerIn: parent
                            spacing: Theme.s1
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: pill.modelData.icon || ""
                                size: Theme.sp(Theme.tSub)
                                color: pill.accented ? Theme.accent : (pill.selected ? Theme.textPrimary : Theme.textSecondary)
                                active: pill.accented || pill.selected
                            }
                            Label {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, pill.width - Theme.s5)
                                elide: Text.ElideRight
                                text: pill.modelData.badge ? pill.modelData.text + " " + pill.modelData.badge : pill.modelData.text
                                size: Theme.tFootnote
                                weight: Theme.wMedium
                                color: pill.accented ? Theme.accent : Theme.textPrimary
                            }
                        }

                        MouseArea {
                            id: pillArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onContainsMouseChanged: {
                                if (containsMouse && !root.byKeys) root.current = pill.entryIndex;
                                else if (root.current === pill.entryIndex && !root.byKeys) root.current = -1;
                            }
                            onClicked: root.choose(pill.entryIndex)
                        }

                        Accessible.role: Accessible.MenuItem
                        Accessible.name: pill.modelData.badge ? pill.modelData.text + ", " + pill.modelData.badge + " available" : pill.modelData.text
                        Accessible.selected: pill.selected
                        Accessible.onPressAction: root.choose(pill.entryIndex)
                    }
                }
            }
        }
    }
}
