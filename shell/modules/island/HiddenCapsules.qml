import QtQuick
import qs.components
import qs.config

Pressable {
    id: chip
    required property var bar
    property bool compact: false
    readonly property alias popup: menu
    readonly property bool hot: pointer.containsMouse || menu.open
    property bool byKeys: false
    visible: bar.splitHasHidden
    implicitWidth: words.implicitWidth + Theme.s4
    height: Math.max(Theme.controlMin, Theme.sp(24))
    cornerRadius: height / 2
    handlePointer: false
    label: "Show hidden activity"
    Accessible.role: Accessible.ButtonMenu
    Accessible.description: (bar.splitHiddenItems || []).map(h => h.name || h.title).filter(Boolean).join(", ")
    Accessible.expanded: menu.open
    Accessible.expandable: true
    onActivated: { byKeys = true; menu.togglePinned(true); }
    Timer {
        interval: Math.max(80, Settings.hoverDelay)
        running: chip.visible && pointer.containsMouse && !pointer.pressed && !menu.open && !chip.waitForLeave
        onTriggered: menu.showPreview()
    }
    property bool waitForLeave: false
    onKeyPressed: e => {
        if (e.key === Qt.Key_Escape && menu.open) { menu.close(); e.accepted = true; }
        else if (e.key === Qt.Key_Down) { e.accepted = true; if (!e.isAutoRepeat) chip.activate(); }
    }
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: chip.hot ? Theme.wash(4) : Theme.wash(2)
        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
    }
    Row {
        id: words
        anchors.centerIn: parent
        spacing: Theme.s1
        Icon {
            anchors.verticalCenter: parent.verticalCenter
            name: "eye"
            size: Theme.sp(Theme.tSub)
            color: chip.hot ? Theme.textPrimary : Theme.textSecondary
        }
        Label {
            text: chip.bar.splitHiddenCount + (chip.compact ? "" : " hidden")
            size: Theme.tSub
            weight: Theme.wMedium
            tabular: true
            color: chip.hot ? Theme.textPrimary : Theme.textSecondary
        }
    }
    MouseArea {
        id: pointer
        Accessible.ignored: true
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onExited: chip.waitForLeave = false
        onClicked: menu.togglePinned(false)
    }
    TrayMenu {
        id: menu
        sticky: true
        anchorItem: chip
        anchorHovered: pointer.containsMouse
        window: chip.bar
        items: chip.hiddenMenuItems(chip.bar.splitHiddenItems, k => chip.bar.restoreOneSplit(k), () => chip.bar.restoreSplit())
        onClosed: {
            chip.waitForLeave = pointer.containsMouse;
            if (chip.byKeys) {
                chip.byKeys = false;
                if (chip.visible) chip.forceActiveFocus(Qt.TabFocusReason);
                else if (chip.bar.peekKeysHere && chip.bar.hoverLoader?.item) Qt.callLater(chip.bar.hoverLoader.item.focusFirst);
            }
        }
    }
    onVisibleChanged: if (!visible) menu.open = false
    function hiddenMenuItems(items, onRestoreOne, onRestoreAll) {
        const list = Array.isArray(items) ? items : [];
        if (!list.length) return [];
        const out = [{ text: "Hidden capsules", enabled: false }];
        for (const h of list) {
            const label = h.name || h.title || h.key || "Capsule";
            const state = h.state && h.state !== "Hidden" ? " · " + h.state : "";
            out.push({
                text: label + state,
                symbol: h.icon || "eye",
                keepOpen: list.length > 1,
                triggered: () => onRestoreOne(h.key)
            });
        }
        if (list.length > 1) {
            out.push({ isSeparator: true });
            out.push({ text: "Show all hidden", symbol: "eye", triggered: () => onRestoreAll() });
        }
        return out;
    }
}
