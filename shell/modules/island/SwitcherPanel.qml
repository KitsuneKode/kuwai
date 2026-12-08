// The switcher, grown out of the island (services/Switcher has the flow and
// keys). One row of live window previews in most-recently-used order: the
// selected one wears the accent ring; its app, title and workspace below.
//   ←→ step · ↵ switch · Esc cancel · Q close it · ` only this workspace, Tab all · M minimized
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services
import "../../services/switcher.mjs" as Logic

FocusScope {
    id: sw
    focus: true
    Accessible.role: Accessible.List
    Accessible.name: Switcher.minimizedOnly ? "Minimized windows" : "Windows"
    Accessible.description: sw.count > 0 && Switcher.list[Switcher.index] ? sw.appName(Switcher.list[Switcher.index]) + ": " + (Switcher.list[Switcher.index].title || "") : "No windows"
    readonly property int cardW: Theme.sp(216)
    readonly property int shotH: Theme.sp(128)
    readonly property int pad: Theme.s4
    readonly property int count: Switcher.list.length
    readonly property var picked: count > 0 ? Switcher.list[Math.max(0, Math.min(Switcher.index, count - 1))] : null
    readonly property int pickedOrigin: Switcher.minimizedOnly && picked ? Switcher.originFor(picked) : 0
    readonly property bool elsewhere: pickedOrigin > 0 && pickedOrigin !== Switcher.currentWorkspace()
    readonly property var hints: Switcher.minimizedOnly
        ? (count > 0 ? [["←→", "Pick"], ["↵", elsewhere ? "Restore here" : "Restore"]].concat(elsewhere ? [["⌃↵", "Back to " + Logic.workspaceLabel(pickedOrigin)]] : []).concat([["⇧↵", "Restore all"], ["Q", "Close"]]) : []).concat([["M", "Open windows"], ["esc", "Cancel"]])
        : (count > 0 ? [[Switcher.scope === "all" ? "Tab" : "`", "Next"], ["↵", "Switch"], ["Q", "Close"]] : []).concat([Switcher.scope === "all" ? ["`", "This workspace"] : ["Tab", Switcher.workspaceOnly ? "All workspaces" : "All windows"]]).concat(Switcher.minimizedCount > 0 ? [["M", Switcher.minimizedCount + " minimized"]] : []).concat([["esc", "Cancel"]])
    implicitWidth: Math.min(Theme.panelXL, Math.max(3, count) * (cardW + Theme.s3) - Theme.s3 + 2 * pad)
    // No window: as tall as its empty state, not a row of missing shots.
    implicitHeight: Math.round((count > 0 ? pad + row.height : Theme.s5 + emptyState.implicitHeight + Theme.s5) + Theme.s3 + footer.height + Theme.s3)

    property point lastPointer: Qt.point(-1, -1)
    function pointerMoved(area, x, y) {
        const p = area.mapToItem(sw, x, y), was = sw.lastPointer;
        sw.lastPointer = p;
        return was.x >= 0 && (Math.abs(p.x - was.x) >= 1 || Math.abs(p.y - was.y) >= 1);
    }
    Keys.onPressed: event => {
        Island.noteKey();
        const k = event.key;
        if (k === Qt.Key_Right) Switcher.step(1);
        else if (k === Qt.Key_Left) Switcher.step(-1);
        else if (k === Qt.Key_Tab) Switcher.press("next");
        else if (k === Qt.Key_Backtab) Switcher.press("prev");
        else if (k === Qt.Key_QuoteLeft && !Switcher.minimizedOnly) Switcher.press((event.modifiers & Qt.ShiftModifier) ? "ws-prev" : "ws");
        else if (k === Qt.Key_AsciiTilde && !Switcher.minimizedOnly) Switcher.press("ws-prev");
        else if ((k === Qt.Key_Home || k === Qt.Key_End) && sw.count > 0) Switcher.index = k === Qt.Key_Home ? 0 : sw.count - 1;
        else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
            if (Switcher.minimizedOnly && (event.modifiers & Qt.ShiftModifier)) Switcher.restoreAllMinimized();
            else if (Switcher.minimizedOnly && (event.modifiers & Qt.ControlModifier)) Switcher.restoreToOrigin();
            else Switcher.commit();
        }
        else if (k === Qt.Key_Q || k === Qt.Key_Delete) Switcher.closeSelected();
        else if (k === Qt.Key_W && !Switcher.minimizedOnly) Switcher.toggleWorkspaceOnly();
        else if (k === Qt.Key_M && !(event.modifiers & (Qt.ControlModifier | Qt.MetaModifier))) Switcher.toggleMinimized();
        else return;
        event.accepted = true;
    }

    function iconFor(t) {
        const cls = Switcher.classOf(t);
        const app = cls ? DesktopEntries.heuristicLookup(cls) : null;
        return app && app.icon ? NotifAdapters.iconSource(app.icon) : "";
    }
    function appName(t) {
        const cls = Switcher.classOf(t);
        const app = cls ? DesktopEntries.heuristicLookup(cls) : null;
        return app ? app.name : cls;
    }

    Column {
        id: captionSizer
        visible: false
        Label { text: "Ag"; size: Theme.tBody; weight: Theme.wMedium }
        Label { text: "Ag"; size: Theme.tFootnote }
    }
    ListView {
        id: row
        x: sw.pad; y: sw.pad
        width: parent.width - 2 * sw.pad
        height: sw.shotH + Theme.s2 + captionSizer.implicitHeight
        orientation: ListView.Horizontal
        spacing: Theme.s3
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: Switcher.list
        currentIndex: Switcher.index
        highlightFollowsCurrentItem: false
        onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)

        delegate: Item {
            id: card
            required property var modelData
            required property int index
            readonly property bool on: index === Switcher.index
            readonly property var ipc: modelData.lastIpcObject || ({})
            readonly property int origin: Switcher.minimizedOnly ? Switcher.originFor(modelData) : 0
            width: sw.cardW
            height: row.height

            Rectangle {
                id: frame
                width: parent.width
                height: sw.shotH
                radius: 14
                color: Theme.wash(1)
                clip: true

                ScreencopyView {
                    anchors.fill: parent
                    anchors.margins: 1
                    captureSource: Switcher.shown ? card.modelData.wayland : null
                    live: Switcher.shown
                }
                Rectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    color: "transparent"
                    border.width: card.on ? 2 : 1
                    border.color: card.on ? Theme.accent : Theme.edge(1)
                }
                // App icon, or its initial when there is none.
                Rectangle {
                    x: Theme.s2; y: parent.height - height - Theme.s2
                    width: Theme.sp(30); height: width; radius: Theme.r1
                    color: Qt.rgba(0, 0, 0, 0.55)
                    IconImage {
                        id: ico
                        anchors.fill: parent; anchors.margins: 3
                        source: sw.iconFor(card.modelData)
                        visible: source !== ""
                        asynchronous: true
                    }
                    Label {
                        visible: !ico.visible
                        anchors.centerIn: parent
                        text: (Switcher.classOf(card.modelData) || "?").charAt(0).toUpperCase()
                        size: Theme.tHeadline; weight: Theme.wSemibold
                    }
                }
                // Workspace number (special ones show their name).
                Rectangle {
                    readonly property var ws: card.modelData.workspace
                    visible: Switcher.minimizedOnly ? card.origin > 0 : !!ws
                    anchors { right: parent.right; top: parent.top; margins: Theme.s2 }
                    height: Math.max(Theme.sp(20), wsLabel.implicitHeight); radius: height / 2
                    width: Math.max(height, wsLabel.implicitWidth + Theme.s3)
                    color: Qt.rgba(0, 0, 0, 0.55)
                    Label {
                        id: wsLabel
                        anchors.centerIn: parent
                        text: Switcher.minimizedOnly ? Logic.workspaceLabel(card.origin) : parent.ws ? (parent.ws.id > 0 ? Logic.workspaceLabel(parent.ws.id) : parent.ws.name.replace("special:", "")) : ""
                        size: Theme.tFootnote; weight: Theme.wMedium; rounded: true
                    }
                }
            }
            Column {
                anchors { top: frame.bottom; topMargin: Theme.s2; left: parent.left; right: parent.right }
                Label {
                    width: parent.width; elide: Text.ElideRight
                    text: sw.appName(card.modelData)
                    size: Theme.tBody; weight: Theme.wMedium
                    color: card.on ? Theme.textPrimary : Theme.textSecondary
                }
                Label {
                    width: parent.width; elide: Text.ElideRight
                    text: card.modelData.title || ""
                    size: Theme.tFootnote; color: Theme.textTertiary
                }
            }
            MouseArea {
                id: cardArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: if (sw.pointerMoved(cardArea, cardArea.mouseX, cardArea.mouseY)) Switcher.index = card.index
                onPositionChanged: mouse => { if (sw.pointerMoved(cardArea, mouse.x, mouse.y) && Switcher.index !== card.index) Switcher.index = card.index; }
                onClicked: { Switcher.index = card.index; Switcher.commit(); }
            }
            Accessible.role: Accessible.ListItem
            Accessible.name: sw.appName(card.modelData) + (card.modelData.title ? ": " + card.modelData.title : "") + (card.origin > 0 ? ", from workspace " + Logic.workspaceLabel(card.origin) : "")
            Accessible.selected: card.on
            Accessible.onPressAction: { Switcher.index = card.index; Switcher.commit(); }
        }
    }
    ScrollFade { flickable: row; horizontal: true }

    // ── Footer ───────────────────────────────────────────────────────────
    Flow {
        id: footer
        anchors { left: parent.left; leftMargin: sw.pad; bottom: parent.bottom; bottomMargin: Theme.s3 }
        width: parent.width - 2 * sw.pad - (countLabel.visible ? countLabel.implicitWidth + Theme.s4 : 0)
        spacing: Theme.s3
        Repeater {
            model: sw.hints
            Row {
                required property var modelData
                spacing: 6
                KeyCap { anchors.verticalCenter: parent.verticalCenter; text: parent.modelData[0] }
                Label { anchors.verticalCenter: parent.verticalCenter; text: parent.modelData[1]; size: Theme.tFootnote; color: Theme.textTertiary }
            }
        }
    }
    // No window to switch to: say so, and where windows come from (it was a
    // black sheet over "0 windows", then one line in a 240 px band).
    Column {
        id: emptyState
        visible: sw.count === 0
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: Theme.s5 }
        spacing: Theme.s1
        Icon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: "app-window"
            style: "duotone"
            size: Theme.sp(Theme.glyphL)
            color: Theme.textTertiary
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Switcher.minimizedOnly ? "No minimized windows" : Switcher.appOnly ? "This app has no other window" : Switcher.workspaceOnly ? "No windows on this workspace" : "No windows open"
            size: Theme.tCallout; weight: Theme.wSemibold
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Switcher.minimizedOnly ? "Minimize a window with Super+O" : Switcher.workspaceOnly ? "Tab shows every workspace's" : "Open an app from the launcher, Super+A"
            size: Theme.tSub; color: Theme.textSecondary
        }
    }
    Label {
        id: countLabel
        visible: sw.count > 0 || Switcher.appOnly || Switcher.workspaceOnly || Switcher.minimizedOnly
        anchors { right: parent.right; rightMargin: sw.pad; bottom: parent.bottom; bottomMargin: Theme.s3 }
        text: Switcher.minimizedOnly ? (sw.count === 1 ? "1 minimized" : sw.count + " minimized") : Switcher.appOnly ? "This app" : Switcher.workspaceOnly ? "This workspace" : (sw.count === 1 ? "1 window" : sw.count + " windows")
        size: Theme.tSub; color: Theme.textTertiary
    }
}
