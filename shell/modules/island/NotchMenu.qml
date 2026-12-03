import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../components/ui/contextMenu.mjs" as MenuLogic

FocusScope {
    id: root

    required property string screenName
    property real anchorX: width / 2
    property real anchorY: Theme.s5 + Theme.s3
    property bool shown: true
    property bool byKeys: false
    property int current: -1
    property int hiddenCount: 0
    property var hiddenItems: []
    signal showHidden()
    signal showOneHidden(string key)
    signal closed()

    readonly property var entries: {
        const list = [
            { kind: "item", id: "settings", text: "Settings", icon: "gear-six", enabled: true },
            { kind: "item", id: "wifi", text: "Wi-Fi", icon: "wifi-high", enabled: true },
            { kind: "item", id: "bluetooth", text: "Bluetooth", icon: "bluetooth", enabled: true },
            { kind: "item", id: "sound", text: "Sound", icon: "speaker-high", enabled: true },
            { kind: "item", id: "notifications", text: "Notifications", icon: "bell", enabled: true }
        ];
        if (root.hiddenItems.length > 0) {
            list.push({ kind: "separator", id: "sep-hidden" });
            for (const h of root.hiddenItems.slice(0, 4))
                list.push({ kind: "item", id: "show-one:" + h.key, text: "Show " + h.title, icon: h.icon || "eye", enabled: true });
            if (root.hiddenItems.length > 1)
                list.push({ kind: "item", id: "show-hidden", text: "Show all hidden (" + root.hiddenItems.length + ")", icon: "eye", enabled: true });
        } else if (root.hiddenCount > 0) {
            list.push({ kind: "separator", id: "sep-hidden" });
            list.push({ kind: "item", id: "show-hidden", text: "Show hidden (" + root.hiddenCount + ")", icon: "eye", enabled: true });
        }
        list.push({ kind: "separator", id: "sep" });
        list.push({ kind: "checkbox", id: "dnd", text: "Do Not Disturb", icon: "moon-stars", checked: Notifs.dnd, enabled: true });
        return list;
    }

    function trigger(id) {
        root.shown = false;
        if (id === "settings") Island.open("settings", root.screenName, "pointer", "island");
        else if (id === "wifi") Notifs.openControls("wifi", "pointer", root.screenName);
        else if (id === "bluetooth") Island.open("bluetooth", root.screenName, "pointer", "island");
        else if (id === "sound") Notifs.toggleCenter("sound", "pointer", root.screenName);
        else if (id === "notifications") Notifs.toggleCenter("notifications", "pointer", root.screenName);
        else if (id.startsWith("show-one:")) root.showOneHidden(id.slice(9));
        else if (id === "show-hidden") root.showHidden();
        else if (id === "dnd") Notifs.toggleUserDnd();
    }

    function choose(i) {
        const e = entries[i];
        if (!MenuLogic.actionable(e)) return;
        trigger(e.id);
    }

    focus: true
    property real k: 0
    Behavior on k { NumberAnimation { duration: root.shown ? Theme.menuInMs : Theme.menuOutMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    Component.onCompleted: { k = 1; forceActiveFocus(); }
    onShownChanged: { k = shown ? 1 : 0; if (!shown && k === 0) closed(); }
    onKChanged: if (!shown && k === 0) closed()

    Keys.onPressed: e => {
        e.accepted = true;
        const key = e.key;
        if (key === Qt.Key_Escape || key === Qt.Key_Tab || key === Qt.Key_Backtab || key === Qt.Key_Menu) root.shown = false;
        else if (key === Qt.Key_Down) { root.byKeys = true; root.current = MenuLogic.step(root.entries, root.current, 1); }
        else if (key === Qt.Key_Up) { root.byKeys = true; root.current = MenuLogic.step(root.entries, root.current, -1); }
        else if (key === Qt.Key_Home || key === Qt.Key_PageUp) { root.byKeys = true; root.current = MenuLogic.first(root.entries); }
        else if (key === Qt.Key_End || key === Qt.Key_PageDown) { root.byKeys = true; root.current = MenuLogic.last(root.entries); }
        else if (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space) { if (root.current >= 0) root.choose(root.current); }
        else if (e.text && e.text.length === 1 && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            root.byKeys = true;
            root.current = MenuLogic.typeahead(root.entries, root.current, e.text);
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.shown
        acceptedButtons: Qt.AllButtons
        onPressed: m => { m.accepted = true; root.shown = false; }
        onWheel: w => w.accepted = true
        Accessible.ignored: true
    }

    Item {
        id: card
        readonly property bool floats: true
        readonly property real pad: Theme.s1
        readonly property real cardW: Math.min(Theme.sp(232), Math.max(Theme.sp(180), root.width - 2 * Theme.s2))
        readonly property real cardH: Math.min(rows.implicitHeight + 2 * pad, Math.max(Theme.sp(120), root.height - root.anchorY - Theme.s3))
        x: Math.round(Math.max(Theme.s2, Math.min(root.width - cardW - Theme.s2, root.anchorX - cardW / 2)))
        y: Math.round(Math.max(Theme.s2, Math.min(root.height - cardH - Theme.s2, root.anchorY + Theme.s1)))
        width: cardW
        height: cardH
        opacity: root.k
        transform: Scale {
            origin.x: card.width / 2
            origin.y: 0
            xScale: Theme.reduceMotion ? 1 : 0.95 + 0.05 * root.k
            yScale: xScale
        }
        Accessible.role: Accessible.PopupMenu
        Accessible.name: "Island menu"

        MenuSurface { anchors.fill: parent; radius: Theme.r2 }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: m => m.accepted = true }

        Flickable {
            id: flick
            anchors { fill: parent; margins: card.pad }
            contentHeight: rows.implicitHeight
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            FluidHighlight {
                parent: flick.contentItem
                radius: Theme.r1
                ring: root.byKeys
                target: root.current >= 0 && root.current < rep.count ? rep.itemAt(root.current) : null
            }

            Column {
                id: rows
                width: flick.width
                Repeater {
                    id: rep
                    model: root.entries
                    Item {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property bool sep: modelData.kind === "separator"
                        readonly property bool isCheck: modelData.kind === "checkbox"
                        readonly property bool activeOn: isCheck && !!modelData.checked
                        width: rows.width
                        height: sep ? Theme.s2 + 1 : Theme.sp(32)

                        Rectangle {
                            visible: row.sep
                            anchors.verticalCenter: parent.verticalCenter
                            x: Theme.s1
                            width: parent.width - 2 * Theme.s1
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
                                anchors {
                                    left: leadIcon.right
                                    leftMargin: Theme.s2
                                    right: checkMark.visible ? checkMark.left : parent.right
                                    rightMargin: Theme.s2
                                    verticalCenter: parent.verticalCenter
                                }
                                text: row.modelData.text || ""
                                size: Theme.tBody
                                weight: Theme.wRegular
                                color: Theme.textPrimary
                                elide: Text.ElideRight
                            }
                            Icon {
                                id: checkMark
                                visible: row.activeOn
                                anchors { right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                                name: "check"
                                size: Theme.sp(Theme.tSub)
                                color: Theme.accent
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: !row.sep
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onContainsMouseChanged: {
                                if (containsMouse) { root.byKeys = false; root.current = row.index; }
                                else if (root.current === row.index && !root.byKeys) root.current = -1;
                            }
                            onClicked: root.choose(row.index)
                        }

                        Accessible.role: row.sep ? Accessible.Separator : Accessible.MenuItem
                        Accessible.name: row.modelData.text || ""
                        Accessible.checkable: row.isCheck
                        Accessible.checked: row.activeOn
                        Accessible.selected: root.current === row.index
                        Accessible.ignored: row.sep
                        Accessible.onPressAction: if (!row.sep) root.choose(row.index)
                    }
                }
            }
        }
        ScrollFade { flickable: flick }
    }
}
