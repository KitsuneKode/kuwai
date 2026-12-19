import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/kuraClient.mjs" as K
import "launcherModes.mjs" as Modes
import "launcher"

Item {
    id: row
    readonly property ListView list: ListView.view
    readonly property Item launcher: list.parent
    required property var modelData
    required property int index
    readonly property var menu: rowMenu
    readonly property bool on: index === launcher.current
    readonly property bool header: modelData.kind === "header" || modelData.kind === "tips"
    readonly property bool card: !!modelData.card
    readonly property bool tips: modelData.kind === "tips"
    readonly property bool dock: modelData.kind === "dock"
    width: list.width
    height: tips ? Theme.sp(84) : header ? Theme.sp(30) : card ? Theme.sp(78) : dock ? tiles.implicitHeight + Theme.s2 : launcher.rowH

    readonly property bool lit: on && !header && !dock
    onLitChanged: if (lit) list.selRow = row
    Component.onCompleted: if (lit) list.selRow = row

    Rectangle {
        anchors.fill: parent
        anchors.margins: Theme.s1 / 2
        radius: Theme.r2
        visible: rowArea.containsMouse && !row.on
        color: Theme.rowHover
    }

    Label {
        visible: row.header && !row.tips
        x: 14; anchors.bottom: parent.bottom; anchors.bottomMargin: 6
        text: row.modelData.name
        size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.textTertiary
        extraTracking: 0.4
    }

    Item {
        visible: row.card
        anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
        Label {
            id: cardSub
            y: 12
            width: parent.width - cardNote.implicitWidth - 12
            elide: Text.ElideRight
            text: row.modelData.sub || ""
            size: Theme.tSub; color: Theme.textTertiary
            tabular: true
        }
        Label {
            id: cardNote
            anchors { right: parent.right; baseline: cardSub.baseline }
            text: row.modelData.note || ""
            size: Theme.tFootnote; color: Theme.textTertiary
        }
        Label {
            anchors { left: parent.left; right: parent.right; rightMargin: 90; top: cardSub.bottom; topMargin: 2 }
            elide: Text.ElideRight
            text: row.card ? row.modelData.name : ""
            size: Theme.tTitle1; weight: Theme.wSemibold; rounded: true
            tabular: true
        }
    }
    Column {
        visible: row.tips
        anchors { left: parent.left; leftMargin: 14; right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
        spacing: 8
        Flow {
            width: parent.width
            spacing: 6
            Label { visible: row.tips && row.modelData.tips.length > 0; text: "Try"; size: Theme.tSub; weight: Theme.wSemibold; color: Theme.textTertiary; topPadding: 4 }
            Repeater {
                model: row.tips ? row.modelData.tips : []
                Rectangle {
                    required property string modelData
                    required property int index
                    readonly property bool chosen: !launcher.selectable && launcher.tipSel === index && launcher.tipsRow === row.modelData
                    width: tipText.implicitWidth + 16; height: Theme.sp(24); radius: height / 2
                    color: tipArea.containsMouse || chosen ? Theme.pillHover : Theme.pill
                    border.width: chosen ? Theme.focusRingW : 1
                    border.color: chosen ? Theme.focusRing : tipArea.containsMouse ? Theme.edge(2) : Theme.edge(1)
                    Label { id: tipText; anchors.centerIn: parent; text: parent.modelData; size: Theme.tSub; color: Theme.textSecondary; tabular: true }
                    MouseArea {
                        id: tipArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: launcher.tryTip(parent.modelData)
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: "Try " + modelData
                    Accessible.selected: chosen
                    Accessible.onPressAction: launcher.tryTip(modelData)
                }
            }
        }
        Label { visible: text !== ""; width: parent.width; elide: Text.ElideRight; text: row.modelData.sub || ""; size: Theme.tFootnote; color: Theme.textTertiary }
    }

    ListRow {
        z: 1
        visible: !row.header && !row.card && !row.dock
        width: parent.width
        minHeight: launcher.rowH
        lead: Item {
            id: iconBox
            anchors.fill: parent
            readonly property string path: row.modelData.icon ? NotifAdapters.iconSource(row.modelData.icon) : ""
            IconImage { anchors.fill: parent; visible: iconBox.path !== ""; source: iconBox.path; asynchronous: true }
            Loader {
                z: 1
                anchors.fill: parent
                id: rowPreview
                readonly property string path: row.modelData.kind === "kura" ? K.thumbOf(row.modelData.hit, Kura.peekThumbs) : ""
                active: path !== ""
                sourceComponent: ClippingRectangle {
                    radius: Theme.r1
                    color: Theme.pill
                    ProgressiveImage {
                        anchors.fill: parent
                        thumb: rowPreview.path
                        sourceSize: Qt.size(Theme.rowMark, Theme.rowMark)
                        fallback: false
                    }
                    ImageEdge { radius: Theme.r1 }
                }
            }
            Rectangle {
                visible: iconBox.path === ""
                anchors.fill: parent; radius: Theme.r1
                color: Theme.pill
                border.width: 1
                border.color: Theme.edge(1)
                ShazamMark {
                    visible: row.modelData.brand === "shazam"
                    anchors.centerIn: parent
                    size: Theme.sp(Theme.glyphL)
                }
                Icon {
                    visible: !!row.modelData.mark || row.modelData.kind === "setting"
                    anchors.centerIn: parent
                    name: row.modelData.mark || (row.modelData.kind === "setting" ? row.modelData.glyph || "gear" : "")
                    size: Theme.sp(Theme.glyphM)
                    color: Theme.textSecondary
                }
                Text {
                    visible: !row.modelData.mark && !row.modelData.brand && row.modelData.kind !== "setting"
                    textFormat: Text.PlainText
                    anchors.centerIn: parent
                    text: row.modelData.glyph || "\u{f0b2a}"
                    font.family: row.modelData.kind === "calc" ? Theme.fontRounded : row.modelData.kind === "emoji" ? "Noto Color Emoji" : row.modelData.kind === "symbol" ? Theme.fontText : Theme.fontGlyph
                    font.pixelSize: row.modelData.kind === "calc" ? 18 : row.modelData.kind === "emoji" ? 22 : row.modelData.kind === "symbol" ? Theme.sp(Theme.tTitle3) : 17
                    color: Theme.textSecondary
                }
            }
        }
        titleFormat: row.modelData.pos && row.modelData.pos.length ? Text.StyledText : Text.PlainText
        title: row.modelData.pos && row.modelData.pos.length ? launcher.marked(row.modelData.name, row.modelData.pos) : (row.modelData.name || "")
        titleSize: row.modelData.kind === "calc" ? 17 : Theme.tCallout
        titleWeight: Theme.wMedium
        titleRounded: row.modelData.kind === "calc"
        sub: row.modelData.sub || ""
        subSize: Theme.tSub
        forceStacked: false
        trailOpacity: row.on || (row.modelData.kind === "kura" && !!row.modelData.pill) ? 1 : 0
        trail: Item {
            readonly property bool showPill: row.modelData.kind === "kura" && !!row.modelData.pill && !row.on
            implicitWidth: row.modelData.kind === "kura" ? Math.max(kuraPill.implicitWidth, hint.implicitWidth) : hint.implicitWidth
            implicitHeight: Math.max(showPill ? kuraPill.implicitHeight : 0, hint.implicitHeight)
            KindPill {
                id: kuraPill
                visible: parent.showPill
                anchors.centerIn: parent
                text: row.modelData.pill || ""
            }
            Row {
                id: hint
                visible: !parent.showPill
                anchors.centerIn: parent
                spacing: 8
            readonly property bool proc: row.modelData.kind === "proc"
            readonly property bool removes: row.modelData.kind === "pkg" && Modes.commitOf(row.modelData) === "hold"
            readonly property bool held: removes || (proc && (row.modelData.end === "hold" || (row.on && launcher.holdForce)))
            Icon {
                visible: hint.proc && row.modelData.end === "none"
                anchors.verticalCenter: parent.verticalCenter
                name: "lock-simple"
                size: Theme.sp(Theme.glyphS)
                color: Theme.textTertiary
            }
            Label {
                visible: !hint.held && !(hint.proc && row.modelData.end === "none")
                anchors.verticalCenter: parent.verticalCenter
                text: Modes.verbOf(row.modelData)
                size: Theme.tSub
                color: Theme.textSecondary
            }
            KeyCap { visible: !hint.held && !(hint.proc && row.modelData.end === "none"); anchors.verticalCenter: parent.verticalCenter; text: "↵" }
            HoldPill {
                id: endPill
                visible: row.on && (hint.removes || (hint.proc && row.modelData.end !== "none" && (hint.held || holding)))
                activeFocusOnTab: false
                anchors.verticalCenter: parent.verticalCenter
                implicitHeight: Theme.sp(28)
                size: Theme.tSub
                text: launcher.holdForce && row.on ? "Hold to force quit" : Theme.textScale >= 1.5 ? "Hold" : hint.removes ? "Hold to remove" : "Hold to end"
                settledText: hint.removes ? "Removing" : ""
                enabled: hint.removes || (hint.proc && row.modelData.end !== "none")
                readonly property bool mine: row.lit
                onMineChanged: if (mine) launcher.holdPill = endPill; else if (launcher.holdPill === endPill) { end(); launcher.holdPill = null; }
                Component.onCompleted: if (mine) launcher.holdPill = endPill
                Component.onDestruction: if (launcher.holdPill === endPill) launcher.holdPill = null
                onHoldingChanged: if (!holding && !fired) launcher.holdForce = false
                onActiveFocusChanged: if (activeFocus) launcher.focusField()
                onConfirmed: {
                    if (hint.removes) { launcher.runPkg(row.modelData, true); return; }
                    launcher.endProc(row.modelData, launcher.holdForce, true);
                    launcher.holdForce = false;
                }
            }
            }
        }
    }
    Grid {
        id: tiles
        visible: row.dock
        anchors { left: parent.left; leftMargin: 6; verticalCenter: parent.verticalCenter }
        spacing: Theme.s1
        columns: Math.max(4, Math.min(8, Math.floor((list.width - Theme.s2) / (Theme.sp(72) + spacing))))
        Repeater {
            model: row.dock ? row.modelData.items : []
            delegate: Item {
                id: tile
                required property var modelData
                required property int index
                readonly property bool chosen: row.on && launcher.dockSel === index
                width: Math.floor((list.width - Theme.s3 - (tiles.columns - 1) * tiles.spacing) / tiles.columns)
                height: 60 + Theme.sp(32)
                Accessible.role: Accessible.Button
                Tip { shown: tileArea.containsMouse && tileName.truncated; text: tile.modelData.name; below: true }
                Accessible.description: (Settings.launcherPins || []).includes(modelData.entry.id) ? "Pinned" : ""
                Accessible.name: modelData.name + " (Alt+" + (index + 1) + ")"
                Rectangle {
                    anchors.fill: parent
                    radius: Theme.r2
                    color: tile.chosen ? Qt.alpha(Theme.accent, 0.18) : Theme.wash(2)
                    border.width: 1
                    border.color: tile.chosen ? Qt.alpha(Theme.accent, 0.38) : Theme.edge(1)
                    opacity: tile.chosen ? 1 : tileArea.containsMouse ? 0.85 : 0
                }
                Item {
                    id: tileIcon
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 10; width: 36; height: 36
                    readonly property string path: tile.modelData.icon ? NotifAdapters.iconSource(tile.modelData.icon) : ""
                    IconImage { anchors.fill: parent; visible: tileIcon.path !== ""; source: tileIcon.path; asynchronous: true }
                    Label { visible: tileIcon.path === ""; anchors.centerIn: parent; text: (tile.modelData.name || "?").charAt(0); size: Theme.tTitle3; weight: Theme.wSemibold; color: Theme.textSecondary }
                }
                Icon {
                    visible: (Settings.launcherPins || []).includes(tile.modelData.entry.id)
                    anchors { right: parent.right; top: parent.top; margins: Theme.s1 }
                    name: "push-pin"
                    size: Theme.glyphS
                    color: Theme.accentText
                }
                Label {
                    id: tileName
                    anchors { left: parent.left; right: parent.right; leftMargin: 4; rightMargin: 4; top: tileIcon.bottom; topMargin: 7 }
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    lineHeight: 0.95
                    elide: Text.ElideRight
                    text: tile.modelData.name
                    size: Theme.tFootnote
                    color: tile.chosen ? Theme.textPrimary : Theme.textSecondary
                }
                MouseArea {
                    id: tileArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton) {
                            launcher.current = row.index;
                            launcher.dockSel = tile.index;
                            rowMenu.popup();
                        } else launcher.run(tile.modelData);
                    }
                }
                Accessible.selected: tile.chosen
                Accessible.onPressAction: launcher.run(tile.modelData)
            }
        }
    }
    MouseArea {
        id: rowArea
        anchors.fill: parent
        enabled: !row.header && !row.dock
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: row.activate()
    }
    function activate() {
        if (Modes.commitOf(modelData) === "hold") launcher.current = index;
        else launcher.run(modelData);
    }
    ContextMenu {
        id: rowMenu
        target: row
        bounds: launcher
        enabled: !row.header && !row.tips
        readonly property var app: row.dock ? row.modelData.items[launcher.dockSel]?.entry : row.modelData.kind === "app" ? row.modelData.entry : null
        readonly property bool pinned: !!app && (Settings.launcherPins || []).includes(app.id)
        readonly property bool full: !!app && !pinned && launcher.installedPins.length >= 8
        trigger.enabled: rowMenu.enabled && !row.dock
        readonly property bool vault: row.modelData.kind === "vault"
        title: vault ? "Bitwarden" : rowMenu.app?.name || row.modelData.name || ""
        readonly property bool proc: row.modelData.kind === "proc"
        readonly property bool file: row.modelData.kind === "file"
        readonly property bool kura: row.modelData.kind === "kura"
        readonly property bool todo: row.modelData.kind === "todoDone" || row.modelData.kind === "todoReopen"
        readonly property bool endable: proc && row.modelData.end !== "none"
        ContextMenuItem {
            visible: !rowMenu.proc || rowMenu.endable
            text: rowMenu.vault ? "Copy password" : row.dock && rowMenu.app ? "Open " + rowMenu.app.name : Modes.verbOf(row.modelData) || "Open"
            glyph: row.modelData.kind === "todoDone" ? "\u{f012c}" : row.modelData.kind === "todoReopen" ? "\u{f054c}" : rowMenu.proc ? "\u{f0156}" : "\u{f03cc}"
            shortcut: Modes.commitOf(row.modelData) === "hold" ? "Hold ↵" : "↵"
            onTriggered: row.activate()
        }
        ContextMenuItem {
            visible: rowMenu.endable
            text: "Force quit"
            glyph: "\u{f0a7a}"
            shortcut: "Hold Ctrl+↵"
            variant: "destructive"
            onTriggered: { launcher.current = row.index; launcher.holdForce = true; launcher.focusField(); }
        }
        ContextMenuItem { visible: rowMenu.vault; text: "Copy username"; shortcut: "Alt+↵"; onTriggered: launcher.runVault(row.modelData, false, true) }
        ContextMenuItem { visible: rowMenu.vault; text: "Copy code"; shortcut: "Ctrl+↵"; onTriggered: launcher.runVault(row.modelData, true, false) }
        ContextMenuItem { visible: rowMenu.file; text: "Open enclosing folder"; glyph: "\u{f024b}"; shortcut: "Ctrl+↵"; onTriggered: launcher.fileFolder(row.modelData) }
        ContextMenuItem {
            visible: !!rowMenu.app
            text: rowMenu.pinned ? "Unpin from launcher" : rowMenu.full ? "Unpin an app first" : "Pin to launcher"
            enabled: !rowMenu.full
            glyph: "\u{f0403}"
            onTriggered: launcher.togglePin(rowMenu.app)
        }
        ContextMenuItem { visible: rowMenu.todo; text: "Focus for 25 minutes"; glyph: "\u{f13ab}"; onTriggered: { Timers.start(1500, row.modelData.name); Island.close(); } }
        ContextMenuItem { visible: rowMenu.todo; text: "Remind me…"; glyph: "\u{f009a}"; onTriggered: launcher.enterMode("remind me in 30m to " + row.modelData.name) }
        ContextMenuItem { visible: rowMenu.todo || row.modelData.kind === "todoRetry"; text: "Open inbox"; glyph: "\u{f0219}"; onTriggered: { Notes.open(); Island.close(); } }
        ContextMenuItem { visible: row.modelData.kind === "calc" && row.modelData.name !== "…"; text: "Pin result"; shortcut: "Ctrl+↵"; glyph: "\u{f0403}"; onTriggered: launcher.pinCalc(row.modelData) }
        ContextMenuItem { visible: row.modelData.kind === "web"; text: "Copy link"; glyph: "\u{f018f}"; onTriggered: { Clipboard.copyText(row.modelData.url); launcher.focusField(); } }
        ContextMenuItem { visible: row.modelData.kind === "note"; text: "Open inbox"; glyph: "\u{f0219}"; onTriggered: { Notes.open(); Island.close(); } }
        ContextMenuItem { visible: rowMenu.todo || ["app","window","action","task","setting"].includes(row.modelData.kind); text: rowMenu.todo ? "Copy task" : "Copy name"; glyph: "\u{f018f}"; onTriggered: { Clipboard.copyText(row.modelData.name); launcher.focusField(); } }
        Component.onCompleted: {
            const at = launcher.menuAt === -2 ? launcher.results.findIndex(r => ["header", "tips", "dock"].indexOf(r.kind) < 0) : launcher.menuAt;
            if (at >= 0 && at === row.index && rowMenu.enabled) Qt.callLater(() => { if (typeof rowMenu.popup === "function") rowMenu.popup(row.width * 0.55, row.height / 2); });
        }
        ContextMenuItem { visible: rowMenu.file; text: "Copy path"; glyph: "\u{f018f}"; shortcut: "Alt+↵"; onTriggered: launcher.copyPath(row.modelData) }
        ContextMenuItem { visible: rowMenu.kura && !!row.modelData.onDisk; text: "Show in folder"; glyph: "\u{f024b}"; shortcut: "Ctrl+↵"; onTriggered: launcher.kuraFolder(row.modelData) }
        ContextMenuItem { visible: rowMenu.kura; text: row.modelData.onDisk ? "Copy path" : "Copy text"; glyph: "\u{f018f}"; shortcut: "Alt+↵"; onTriggered: launcher.kuraCopy(row.modelData) }
    }
    Accessible.role: row.header || row.dock ? Accessible.Grouping : Accessible.ListItem
    Accessible.name: row.modelData.kind === "header" ? (row.modelData.name || "") : row.tips ? "Try" : row.dock ? "Apps" : (row.modelData.name || "")
    Accessible.description: row.header || row.dock ? "" : (row.modelData.sub || row.modelData.note || "")
    Accessible.selected: row.on && !row.header && !row.dock
    Accessible.onPressAction: if (!row.header && !row.dock) row.activate()
}
