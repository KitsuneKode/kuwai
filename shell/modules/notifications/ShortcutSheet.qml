// Every shortcut, one sheet: press ? (or ⌃/) in the center. It rises from
// the bottom of the panel on the moderate spring and drops back on a quick
// ease-out; Esc, ? or a click outside it closes it.
import QtQuick
import qs.config
import qs.components
import qs.services

FocusScope {
    id: sheet

    property bool open: false
    signal closed()
    property var order: ["notifications", "sound", "controls"]
    readonly property var tabRows: (order.length > 1 ? [{ keys: ["Ctrl", "Tab"], label: "Switch tab" }] : [])
        .concat(order.length > 1 ? order.map((id, i) => ({ keys: ["Alt", String(i + 1)], label: ({ notifications: "Notifications", sound: "Sound", controls: "Controls" })[id] })) : [])
    readonly property real p: rise.value
    visible: p > 0.001
    focus: open
    onOpenChanged: {
        if (open) {
            sheetFlick.contentY = 0;
            Qt.callLater(() => { if (sheet.open) sheet.forceActiveFocus(); });
        } else {
            closed();
        }
    }

    Spring { id: rise; tier: Theme.springModerate; target: sheet.open ? 1 : 0; epsilon: 0.001 }
    function scroll(key, shift) {
        const f = sheetFlick, page = f.height * 0.85, bottom = Math.max(0, f.contentHeight - f.height);
        const by = key === Qt.Key_Down || key === Qt.Key_J ? Theme.sp(Theme.s5) * 2
            : key === Qt.Key_Up || key === Qt.Key_K ? -Theme.sp(Theme.s5) * 2
            : key === Qt.Key_PageDown || (key === Qt.Key_Space && !shift) ? page
            : key === Qt.Key_PageUp || (key === Qt.Key_Space && shift) ? -page
            : key === Qt.Key_Home ? -f.contentHeight : key === Qt.Key_End ? f.contentHeight : 0;
        f.contentY = Math.max(0, Math.min(bottom, f.contentY + by));
    }
    Keys.onPressed: event => {
        if (!sheet.open) return;
        const k = event.key;
        const ctrl = event.modifiers & Qt.ControlModifier;
        const shift = event.modifiers & Qt.ShiftModifier;
        if (k === Qt.Key_Escape || k === Qt.Key_Question || k === Qt.Key_F1 || (ctrl && k === Qt.Key_Slash)) {
            sheet.open = false;
            event.accepted = true;
            return;
        }
        sheet.scroll(k, !!shift);
        event.accepted = true;
    }

    readonly property var groups: [
        { title: "Navigate", rows: [
            { keys: ["↑", "↓"], label: "Select" },
            { keys: ["→", "←"], label: "Expand or fold a group" },
            { keys: ["Home", "End"], label: "First, last" },
            { keys: ["PgUp", "PgDn"], label: "A page up or down" },
            { keys: ["Tab"], label: "To the filters, then ← → to change" },
            { keys: ["↓"], label: "Sound, Controls: into the controls (Esc back)" } ].concat(sheet.tabRows) },
        { title: "Act", rows: [
            { keys: ["↵"], label: "Open (or read it, when it opens nothing)" },
            { keys: ["P"], label: "Read the whole message (also Shift+↵)" },
            { keys: ["1", "2", "3"], label: "Its buttons, in order" },
            { keys: ["C"], label: "Copy the code, or the text" },
            { keys: ["Space"], label: "The selected one's buttons" },
            { keys: ["Menu"], label: "Everything the selected one offers" },
            { keys: ["Ctrl", "T"], label: "Today" },
            { keys: ["S"], label: "Snooze" },
            { keys: ["R"], label: "Reply" },
            { keys: ["⌫"], label: "Dismiss (when search is empty)" },
            { keys: ["Ctrl", "Shift", "⌫"], label: "Clear all · mark all read" },
            { keys: ["Ctrl", "D"], label: "Do Not Disturb" } ] },
        { title: "Search", rows: [
            { keys: ["Type"], label: "Search everything" },
            { keys: ["Esc"], label: "Clear search, then close" } ] },
        { title: "Anywhere", rows: [
            { keys: KeyBinds.capsFor("SUPER+N"), label: "Notifications" },
            { keys: KeyBinds.capsFor("SUPER+CTRL+SPACE"), label: "Controls" },
            { keys: KeyBinds.capsFor("SUPER+CTRL+ALT+W"), label: "Wi‑Fi networks" },
            { keys: KeyBinds.capsFor("SUPER+SHIFT+N"), label: "Agents" },
            { keys: KeyBinds.capsFor("SUPER+ALT+N"), label: "Do Not Disturb" },
            { keys: KeyBinds.capsFor("SUPER+CTRL+N"), label: "Go to what needs you" },
            { keys: KeyBinds.capsFor("SUPER+CTRL+RETURN"), label: "The notch: its card, the toasts, the capsules" },
            { keys: KeyBinds.capsFor("SUPER+SHIFT+BACKSPACE"), label: "Dismiss the newest, keeping your window" } ].filter(r => r.keys.length > 0) }
    ]

    // Dim what's behind, so the sheet is the one thing in focus.
    Rectangle {
        anchors.fill: parent
        color: Theme.scrim(0.35 * sheet.p)
        MouseArea { anchors.fill: parent; enabled: sheet.open; onClicked: sheet.open = false }
        Accessible.role: Accessible.Button
        Accessible.name: "Close shortcuts"
        Accessible.description: "Escape or question mark"
        Accessible.onPressAction: sheet.open = false
    }

    Rectangle {
        id: card
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 8 }
        // Never taller than the panel; scrolls when it has to.
        height: Math.min(body.implicitHeight + 32, sheet.height - 16)
        radius: 18
        color: Theme.sheet(Qt.rgba(0.11, 0.11, 0.13, 0.97))
        border.width: 1
        border.color: Theme.edge(1)
        transform: Translate { y: Theme.reduceMotion ? 0 : (1 - sheet.p) * (card.height * 0.35) }
        opacity: Math.min(1, sheet.p * 1.4)
        MouseArea { anchors.fill: parent }          // clicks on the sheet stay on it

        Flickable {
            id: sheetFlick
            anchors.fill: parent
            anchors.margins: 16
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            clip: true
            contentWidth: width
            contentHeight: body.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height

            Column {
                id: body
                width: sheetFlick.width
                spacing: 14

                Item {
                    width: parent.width
                    height: Math.max(Theme.sp(20), headLbl.implicitHeight)
                    Label { id: headLbl; anchors.verticalCenter: parent.verticalCenter; text: "Keyboard shortcuts"; size: Theme.tHeadline; weight: Theme.wSemibold }
                    Item {
                        id: closeBtn
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: closeRow.implicitWidth
                        height: Math.max(Theme.sp(20), closeRow.implicitHeight)
                        activeFocusOnTab: sheet.open
                        Accessible.role: Accessible.Button
                        Accessible.name: "Close shortcuts"
                        Accessible.onPressAction: sheet.open = false
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                                sheet.open = false;
                                event.accepted = true;
                            }
                        }
                        Row {
                            id: closeRow
                            anchors.centerIn: parent
                            spacing: 4
                            KeyCap { text: "?" }
                            Label { anchors.verticalCenter: parent.verticalCenter; text: " close"; size: Theme.tSub; color: Theme.textTertiary }
                        }
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -Theme.s1
                            cursorShape: Qt.PointingHandCursor
                            onClicked: sheet.open = false
                        }
                        FocusRing {}
                    }
                }

                Repeater {
                    model: sheet.open || sheet.visible ? sheet.groups : []
                    Column {
                        id: group
                        required property var modelData
                        width: body.width
                        spacing: 6
                        Label { text: group.modelData.title; size: Theme.tSub; weight: Theme.wSemibold; color: Theme.textTertiary }
                        Repeater {
                            model: group.modelData.rows
                            Item {
                                id: line
                                required property var modelData
                                width: body.width
                                height: Math.max(Theme.sp(22), rowLbl.implicitHeight)
                                Label {
                                    id: rowLbl
                                    anchors { left: parent.left; right: keyRow.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                                    elide: Text.ElideRight
                                    text: line.modelData.label
                                    size: Theme.tBody
                                    color: Theme.textSecondary
                                }
                                Row {
                                    id: keyRow
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 3
                                    Repeater {
                                        model: line.modelData.keys
                                        KeyCap { required property string modelData; text: modelData }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        ScrollFade { flickable: sheetFlick }
        ScrollHint { flickable: sheetFlick; inside: true }
    }
}
