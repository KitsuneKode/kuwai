import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/kuraClient.mjs" as K
import "../../services/tileMarks.mjs" as Marks
import "../../services/keychord.mjs" as KC
import "launcherModes.mjs" as Modes
import "launcher/launcherKeys.mjs" as LK
import "launcher"

Item {
    id: row
    readonly property ListView list: ListView.view
    readonly property Item launcher: list.parent
    required property var modelData
    required property int index
    readonly property bool on: index === launcher.current
    readonly property bool header: modelData.kind === "header" || modelData.kind === "tips"
    readonly property bool card: !!modelData.card
    readonly property bool tips: modelData.kind === "tips"
    readonly property bool dock: modelData.kind === "dock"
    width: list.width
    height: tips ? Theme.sp(84) : header ? Theme.sp(30) : card ? Theme.sp(78) : dock ? (strip.item?.implicitHeight || 0) + Theme.s2 : launcher.rowH

    readonly property bool big: Theme.textScale >= 1.5
    readonly property real grown: Math.min(Theme.textScale, 1.5)
    readonly property int markSize: launcher.procMode ? Theme.rowMark : Math.round(Theme.rowMark * grown)
    readonly property string target: LK.targetOf(modelData)
    readonly property string alias: target ? launcher.hands.aliases.find(a => a.target === target)?.alias || "" : ""
    readonly property var chord: {
        const own = target ? KeyBinds.ownFor(target) : null;
        if (own) return KC.caps(own.keys);
        if (modelData.kind === "bind") return KC.caps(modelData.keys);
        const aid = modelData.kind === "action" ? Marks.actionAid(modelData.action) : "";
        return aid && KeyBinds.byAid[aid] ? KeyBinds.capsFor(aid) : [];
    }
    readonly property int number: launcher.hands.numbers ? launcher.hands.numbered.indexOf(index) + 1 : 0
    readonly property bool lit: on && !header && !dock
    onLitChanged: if (lit) list.selRow = row
    Component.onCompleted: {
        if (lit) list.selRow = row;
        if (launcher.menuAt !== -1) Qt.callLater(row.offer);
    }
    function offer() {
        const at = launcher.menuAt === -2 ? launcher.results.findIndex(r => ["header", "tips", "dock"].indexOf(r.kind) < 0) : launcher.menuAt;
        if (at === row.index) launcher.hands.menu.openFor(row, row.width * 0.55, row.height / 2);
    }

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

    Loader {
        active: row.card
        anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
        sourceComponent: Item {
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
    }
    Loader {
        active: row.tips
        anchors { left: parent.left; leftMargin: 14; right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
        sourceComponent: Column {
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
    }

    Loader {
        active: !row.header && !row.card && !row.dock
        z: 1
        width: parent.width
        sourceComponent: ListRow {
            minHeight: launcher.rowH
            markSize: row.markSize
            lead: Item {
                id: iconBox
                anchors.fill: parent
                LauncherMark { size: row.markSize; entry: row.header || row.card || row.dock || rowPreview.path !== "" ? null : row.modelData }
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
                            sourceSize: Qt.size(row.markSize, row.markSize)
                            fallback: false
                        }
                        ImageEdge { radius: Theme.r1 }
                    }
                }
            }
            titleFormat: row.modelData.pos && row.modelData.pos.length ? Text.StyledText : Text.PlainText
            title: row.modelData.pos && row.modelData.pos.length ? launcher.marked(row.modelData.name, row.modelData.pos) : (row.modelData.name || "")
            titleColor: row.modelData.checked ? Theme.textTertiary : Theme.textPrimary
            titleSize: row.modelData.kind === "calc" ? 17 : Theme.tCallout
            titleWeight: Theme.wMedium
            titleRounded: row.modelData.kind === "calc"
            sub: row.modelData.sub || ""
            subSize: Theme.tSub
            forceStacked: false
            trailOpacity: row.on || row.number > 0 || row.chord.length || row.alias || !!row.modelData.checked || (row.modelData.kind === "kura" && !!row.modelData.pill) ? 1 : 0
            trail: Item {
                readonly property bool showPill: row.modelData.kind === "kura" && !!row.modelData.pill && !row.on && !row.number
                implicitWidth: row.modelData.kind === "kura" ? Math.max(kuraPill.implicitWidth, hint.implicitWidth) : hint.implicitWidth
                implicitHeight: Math.max(showPill ? kuraPill.implicitHeight : 0, hint.implicitHeight)
                Loader {
                    id: kuraPill
                    active: row.modelData.kind === "kura" && !!row.modelData.pill
                    visible: parent.showPill
                    anchors.centerIn: parent
                    sourceComponent: KindPill { text: row.modelData.pill || "" }
                }
                Row {
                    id: hint
                    visible: !parent.showPill
                    anchors.centerIn: parent
                    spacing: 8
                readonly property bool proc: row.modelData.kind === "proc"
                readonly property bool keysOnly: row.big && (row.modelData.kind === "bind" || row.number > 0)
                readonly property bool quits: row.modelData.kind === "bind" && Modes.commitOf(row.modelData) === "hold"
                readonly property bool opens: Modes.removable(row.modelData)
                readonly property bool removes: quits || ((row.modelData.kind === "pkg" || row.modelData.kind === "catalog") && Modes.commitOf(row.modelData) === "hold") || (opens && row.on && launcher.holdForce)
                readonly property bool held: removes || (proc && (row.modelData.end === "hold" || (row.on && launcher.holdForce)))
                Icon {
                    visible: !!row.modelData.checked
                    anchors.verticalCenter: parent.verticalCenter
                    name: "check-circle"
                    style: "fill"
                    size: Theme.sp(Theme.glyphS)
                    color: Theme.green
                }
                Icon {
                    visible: hint.proc && row.modelData.end === "none"
                    anchors.verticalCenter: parent.verticalCenter
                    name: "lock-simple"
                    size: Theme.sp(Theme.glyphS)
                    color: Theme.textTertiary
                }
                Loader {
                    active: row.on && !hint.held && !hint.keysOnly && !row.modelData.checked && !(hint.proc && row.modelData.end === "none")
                    visible: active
                    anchors.verticalCenter: parent.verticalCenter
                    sourceComponent: Row {
                        spacing: Theme.s2
                        Label {
                            visible: !row.big
                            anchors.verticalCenter: parent.verticalCenter
                            text: Modes.verbOf(row.modelData)
                            size: Theme.tSub
                            color: Theme.textSecondary
                        }
                        KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "↵" }
                    }
                }
                Loader {
                    active: hint.removes || hint.proc || hint.opens
                    visible: row.on && (hint.removes || (hint.opens && !!item?.holding) || (hint.proc && row.modelData.end !== "none" && (hint.held || !!item?.holding)))
                    anchors.verticalCenter: parent.verticalCenter
                    sourceComponent: HoldPill {
                        id: endPill
                        activeFocusOnTab: false
                        implicitHeight: Theme.sp(28)
                        size: Theme.tSub
                        text: launcher.holdForce && row.on && hint.proc ? "Hold to force quit" : row.big ? "Hold" : hint.quits ? "Hold to quit" : hint.removes || hint.opens ? "Hold to remove" : "Hold to end"
                        settledText: hint.quits ? "Quitting" : hint.removes ? "Removing" : ""
                        enabled: hint.removes || hint.opens || (hint.proc && row.modelData.end !== "none")
                        readonly property bool mine: row.lit
                        onMineChanged: if (mine) launcher.holdPill = endPill; else if (launcher.holdPill === endPill) { end(); launcher.holdPill = null; }
                        Component.onCompleted: if (mine) launcher.holdPill = endPill
                        Component.onDestruction: if (launcher.holdPill === endPill) launcher.holdPill = null
                        onHoldingChanged: if (!holding && !fired) launcher.holdForce = false
                        onActiveFocusChanged: if (activeFocus) launcher.focusField()
                        onConfirmed: {
                            if (hint.quits) { launcher.hands.runBind(row.modelData, true); return; }
                            if (row.modelData.kind === "catalog") { launcher.holdForce = false; launcher.runCatalog(row.modelData, true); return; }
                            if (hint.removes || hint.opens) { launcher.holdForce = false; launcher.runPkg(row.modelData, true); return; }
                            launcher.endProc(row.modelData, launcher.holdForce, true);
                            launcher.holdForce = false;
                        }
                    }
                }
                Loader { active: row.alias !== ""; visible: active; anchors.verticalCenter: parent.verticalCenter; sourceComponent: KindPill { text: row.alias } }
                Row {
                    visible: row.chord.length > 0 && !row.number && (!row.big || row.modelData.kind === "bind")
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.s1
                    Repeater {
                        model: row.chord
                        KeyCap { required property string modelData; text: modelData }
                    }
                }
                Loader { active: row.number > 0; visible: active; anchors.verticalCenter: parent.verticalCenter; sourceComponent: KeyCap { text: row.number; size: Theme.tFootnote } }
                }
            }
        }
    }
    Loader {
        active: row.dock
        id: strip
        anchors { left: parent.left; leftMargin: 6; verticalCenter: parent.verticalCenter }
        sourceComponent: Grid {
            id: tiles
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
                        color: tile.chosen ? Theme.tint(Theme.accent, 0.18) : Theme.wash(2)
                        border.width: 1
                        border.color: tile.chosen ? Qt.alpha(Theme.accent, 0.38) : Theme.edge(1)
                        opacity: tile.chosen ? 1 : tileArea.containsMouse ? 0.85 : 0
                    }
                    LauncherMark {
                        id: tileIcon
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 10
                        size: Math.round(Theme.dockMark * row.grown)
                        entry: tile.modelData
                    }
                    Icon {
                        visible: (Settings.launcherPins || []).includes(tile.modelData.entry.id)
                        anchors { right: parent.right; top: parent.top; margins: Theme.s1 }
                        name: "push-pin"
                        size: Theme.glyphS
                        color: Theme.accentText
                    }
                    KeyCap {
                        visible: launcher.hands.numbers && launcher.query === ""
                        anchors { left: parent.left; top: parent.top; margins: Theme.s1 }
                        text: tile.index + 1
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
                                launcher.hands.menu.openFor(row);
                            } else launcher.run(tile.modelData);
                        }
                    }
                    Accessible.selected: tile.chosen
                    Accessible.onPressAction: launcher.run(tile.modelData)
                }
            }
        }
    }
    MouseArea {
        id: rowArea
        anchors.fill: parent
        enabled: !row.header && !row.dock
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        property string pressedOn: ""
        onPressed: mouse => { pressedOn = launcher.identity(row.modelData); if (mouse.button === Qt.RightButton) launcher.hands.menu.openFor(row, mouse.x, mouse.y); }
        onClicked: mouse => { if (mouse.button === Qt.LeftButton && pressedOn === launcher.identity(row.modelData)) row.activate(); }
    }
    function activate() {
        if (Modes.commitOf(modelData) === "hold") launcher.current = index;
        else launcher.run(modelData);
    }
    Accessible.role: row.header || row.dock ? Accessible.Grouping : Accessible.ListItem
    Accessible.name: row.modelData.kind === "header" ? (row.modelData.name || "") : row.tips ? "Try" : row.dock ? "Apps" : (row.modelData.name || "")
    Accessible.description: row.header || row.dock ? "" : (row.modelData.sub || row.modelData.note || "")
    Accessible.selected: row.on && !row.header && !row.dock
    Accessible.onPressAction: if (!row.header && !row.dock) row.activate()
}
