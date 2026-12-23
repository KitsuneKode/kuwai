// A notification that matters, grown out of the island (Notifs.peek): icon,
// headline, a line of body, and explicit Open. Tap the text to dwell (taller
// island, more lines, Reply); Open runs the app's action; Reply hands off to
// the notification center. Swipe up (or the ×) to dismiss. Critical ones carry their colour.
import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/notchKeys.mjs" as NK
import "../../services/tileMarks.mjs" as Marks

Item {
    id: peek
    required property var item
    required property var bar
    width: Theme.cardW
    height: parent ? parent.height : 76
    readonly property bool expanded: Notifs.peekExpanded
    // Expanded, its own height (IslandBar.peekH): padding, the header, the
    // body (scrolling past maxBody), a gap, the buttons, padding. A fixed 340
    // let a long message run under Open and Reply.
    readonly property int pad: 16
    readonly property real maxBody: peek.item && peek.item.full ? 260 : 96
    readonly property real wantH: pad + copyCol.implicitHeight + 12 + 28 + pad
    readonly property int lines: Theme.textScale > 1 ? 2 : 1
    readonly property bool hasBody: !!item && (!!item.body || redacted)
    function extra(fit, fm) { return lines > 1 && fit.advanceWidth > titleLine.width ? Math.ceil(fm.height) : 0; }
    readonly property real restGrow: expanded ? 0 : extra(titleFit, titleFm) + (hasBody && otp === "" ? extra(bodyFit, bodyFm) : 0)
    TextMetrics { id: titleFit; font: titleLine.font; text: titleLine.text }
    TextMetrics { id: bodyFit; font: bodyLine.font; text: bodyLine.text }
    FontMetrics { id: titleFm; font: titleLine.font }
    FontMetrics { id: bodyFm; font: bodyLine.font }
    readonly property bool redacted: !!item && Notifs.bodyRedacted(item)
    // Opened on purpose: the body shows (a chat's too), unless sharing the screen.
    readonly property bool hiddenOpen: !!item && Notifs.bodyHidden(item, true)
    readonly property bool loud: !!item && (item.severity === "critical" || item.severity === "warning")
    readonly property bool canReply: Notifs.canReply(item)
    readonly property string otp: Notifs.bodyHidden(item, false) ? "" : Notifs.otpOf(item)
    readonly property color tone: item && item.severity === "critical" ? Theme.red : Theme.orange
    readonly property color statusColor: !item ? Theme.textSecondary
        : item.statusTone === "positive" ? Theme.green : item.statusTone === "caution" ? Theme.orange
        : item.statusTone === "critical" ? Theme.red : Theme.textSecondary

    property real pop: 1

    onItemChanged: if (item && !Theme.reduceMotion) popIn.restart()
    // Arrives tens of times a day: quick and settled, no bounce (a 460 ms
    // overshoot from 0.6 read as slow and toy-like; the notch's own spring
    // already carries the arrival). Ease-out, from 0.94.
    NumberAnimation { id: popIn; target: peek; property: "pop"; from: 0.94; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }

    HoverHandler { onHoveredChanged: Notifs.peekHeld = hovered }

    // For `qs ipc call islandbar-SCREEN dump`: where its parts sit.
    function geom() { return { h: height, want: wantH, swipeY: 0, markY: mark.y, copyY: copy.y, copyH: copy.height, expanded: expanded }; }

    function openItem(via) {
        const i = peek.item;
        Island.cardKeys = false;
        Notifs.dropPeek();
        if (i) Notifs.openOrRead(i, via || "pointer");
    }
    readonly property var acts: item && item.actions ? item.actions.slice(0, 2) : []
    function runAction(id) {
        const i = peek.item;
        Island.cardKeys = false;
        Notifs.dropPeek();
        if (i) Notifs.invokeAction(i, id);
    }
    readonly property var primaryStep: Notifs.primaryOf(item)
    readonly property string primaryText: Notifs.primaryLabel(item)
    function primary(via) {
        const i = peek.item;
        if (!i) return;
        if (primaryStep.kind === "action") runAction(primaryStep.id);
        else if (primaryStep.kind === "otp") { Island.cardKeys = false; Notifs.copyCode(i); }
        else openItem(via);
    }
    function leaveWith(fn) {
        const i = peek.item;
        Island.cardKeys = false;
        if (!i) return;
        fn(i);
        if (Notifs.peek === i && (i.discard || i.leaving)) Notifs.dropPeek();
    }
    function keyCommand(c) {
        const b = buttons(), at = b.indexOf(peek.Window.activeFocusItem);
        if (c.cmd === "release") Island.cardKeys = false;
        else if (c.cmd === "button") { const n = b[at < 0 ? (c.delta < 0 ? b.length - 1 : 0) : NK.walk(at, b.length, c.delta)]; if (n) n.forceActiveFocus(Qt.TabFocusReason); }
        else if (c.cmd === "expand") Notifs.expandPeek();
        else if (c.cmd === "primary") primary("key");
        else if (c.cmd === "preview" || c.cmd === "reply") leaveWith(i => Notifs.readInIsland(i, "key"));
        else if (c.cmd === "action") runAction(peek.acts[c.index].id);
        else if (c.cmd === "copy") leaveWith(i => Notifs.copyItem(i));
        else if (c.cmd === "snooze") leaveWith(i => Notifs.snoozeHour(i));
        else if (c.cmd === "dismiss") { Island.cardKeys = false; Notifs.dismissPeekItem(peek.item); }
        else return false;
        return true;
    }
    // The keyboard (Super+Ctrl+↵, Island.cardKeys): Open takes it; Tab or ←→
    // walk the buttons, ↓ shows more (as a pull does), ⌦ dismisses, Esc
    // gives it back.
    function focusFirst() {
        if (!Island.cardKeys || !visible) return;
        (peek.expanded ? (peek.acts.length ? actRow.itemAt(0) : openBtn) : go).forceActiveFocus(Qt.TabFocusReason);
    }
    Connections { target: Island; function onCardKeysChanged() { if (Island.cardKeys) Qt.callLater(peek.focusFirst); } }
    onExpandedChanged: if (Island.cardKeys) Qt.callLater(peek.focusFirst)
    Component.onCompleted: if (Island.cardKeys) Qt.callLater(peek.focusFirst)
    function buttons() { return [dismissBtn, go].concat(Array.from({ length: actRow.count }, (_, i) => actRow.itemAt(i))).concat([openBtn, copyBtn, replyBtn]).filter(b => b && b.visible); }
    Keys.onPressed: e => {
        if (!Island.cardKeys) return;
        const c = NK.cardKey(e.key, e.modifiers, { surface: "peek", actions: peek.acts.length, canReply: peek.canReply, expanded: peek.expanded });
        if (c.cmd !== "" && peek.keyCommand(c)) e.accepted = true;
    }

    Item {
        id: mark
        x: peek.pad
        // Plain y, no anchor switched on and off: `y: … : undefined` under an
        // anchor that comes and goes kept a stale y (Qt can't assign
        // undefined), so the expanded mark sat ~17 px high, cut by the top.
        y: peek.expanded ? peek.pad : Math.round((peek.height - height) / 2)
        width: 42; height: 42
        scale: peek.pop
        ClippingRectangle {
            anchors.fill: parent
            radius: 11
            color: "transparent"
            visible: senderArt.status === Image.Ready
            Image { id: senderArt; anchors.fill: parent; source: NotifAdapters.resolveIcon(peek.item); sourceSize: Qt.size(84, 84); fillMode: Image.PreserveAspectCrop; asynchronous: true; mipmap: true }
        }
        MarkTile {
            readonly property var sender: Marks.senderMark(peek.item && peek.item.app)
            anchors.fill: parent
            visible: !!peek.item && senderArt.status !== Image.Ready && !peek.loud
            size: Math.round(width)
            icon: sender.icon; letter: sender.letter; tone: sender.tone
        }
        Rectangle {
            anchors.fill: parent
            visible: senderArt.status !== Image.Ready && peek.loud
            radius: 21
            color: peek.loud ? Qt.alpha(peek.tone, 0.22) : Theme.platter
            Icon {
                anchors.centerIn: parent
                color: peek.loud ? peek.tone : Theme.textPrimary
                name: !peek.item ? "" : peek.item.severity === "critical" ? "warning" : peek.item.severity === "warning" ? "warning-octagon" : "bell"
                size: 20
            }
        }
    }

    Item {
        id: copy
        anchors {
            left: mark.right; leftMargin: 12
            right: peek.expanded ? parent.right : go.left
            rightMargin: peek.expanded ? peek.pad : 36
        }
        y: peek.expanded ? mark.y : Math.round((peek.height - height) / 2)
        height: copyCol.implicitHeight   // centred on the mark, not hanging from its middle
        TapHandler {
            onTapped: {
                if (peek.expanded) return;
                Notifs.expandPeek();
            }
        }
        // The body as the shell shows it (redacted while sharing, the code spaced).
        Accessible.role: Accessible.Button
        Accessible.name: !peek.item ? "" : (peek.item.app || "Notification") + ": " + (Notifs.titleForDisplay(peek.item) || peek.item.app || "")
        Accessible.description: !peek.item ? "" : peek.otp !== "" ? "Code " + Notifs.spacedCode(peek.otp) : Notifs.bodyForDisplay(peek.item, false)
        Accessible.expandable: true
        Accessible.expanded: peek.expanded
        Accessible.onPressAction: if (!peek.expanded) Notifs.expandPeek()
        Column {
            id: copyCol
            width: parent.width
            spacing: peek.expanded ? 4 : 1
            Label {
                width: parent.width; elide: Text.ElideRight
                text: !peek.item ? "" : (peek.item.app || "Notification") + (peek.item.status ? "  ·  " + peek.item.status : "")
                size: Theme.tFootnote; weight: Theme.wMedium
                color: peek.item && peek.item.status ? peek.statusColor : Theme.textTertiary
            }
            Label {
                id: titleLine
                width: parent.width; elide: Text.ElideRight
                wrapMode: Text.Wrap; maximumLineCount: peek.lines
                text: peek.item ? Notifs.titleForDisplay(peek.item) || peek.item.app : ""
                size: Theme.tCallout; weight: Theme.wSemibold
            }
            Label {
                id: bodyLine
                visible: peek.hasBody && !peek.expanded
                width: parent.width
                elide: Text.ElideRight
                wrapMode: peek.otp !== "" ? Text.NoWrap : Text.Wrap
                maximumLineCount: peek.otp !== "" ? 1 : peek.lines
                // A one-time code takes the line: big, spaced, tabular.
                text: peek.otp !== "" ? Notifs.spacedCode(peek.otp) : Notifs.bodyForDisplay(peek.item, false)
                textFormat: Text.PlainText
                size: peek.otp !== "" ? Theme.tTitle3 : 12
                weight: peek.otp !== "" ? Theme.wSemibold : Theme.wRegular
                font.letterSpacing: peek.otp !== "" ? 1.5 : 0
                tabular: true
                color: peek.otp !== "" ? Theme.textPrimary : peek.redacted ? Theme.textTertiary : Theme.textSecondary
                font.italic: peek.redacted && peek.otp === ""
            }
            Item {
                visible: !!peek.item && (!!peek.item.body || peek.redacted) && peek.expanded && !peek.hiddenOpen
                width: parent.width
                // The whole message scrolls here past maxBody; a fade at the
                // bottom says there's more (and goes once you've reached the end).
                height: Math.min(bodyScroll.contentHeight, peek.maxBody)
                clip: true
                Flickable {
                    id: bodyScroll
                    width: parent.width
                    height: parent.height
                    contentHeight: bodyLong.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    Label {
                        id: bodyLong
                        width: bodyScroll.width
                        wrapMode: Text.Wrap
                        text: Notifs.fullForDisplay(peek.item)
                        textFormat: Text.PlainText
                        size: Theme.tBody; color: Theme.textSecondary
                        lineHeight: 1.12
                    }
                }
                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 28
                    visible: bodyScroll.contentY + bodyScroll.height < bodyScroll.contentHeight - 2
                    gradient: Gradient {
                        GradientStop { position: 0; color: "transparent" }
                        GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.94) }
                    }
                }
            }
            Label {
                visible: peek.expanded && peek.hiddenOpen
                width: parent.width
                wrapMode: Text.WordWrap
                text: "Hidden while sharing your screen"
                size: Theme.tSub; color: Theme.textTertiary
            }
            Label {
                id: hint
                readonly property string full: Island.cardKeys ? "↵ " + peek.primaryText + " · ↓ Read · ⌫ Dismiss · Esc" : peek.hiddenOpen ? "Push up to dismiss" : "Pull down to read · push up to dismiss"
                visible: !peek.expanded && !!peek.item
                width: parent.width
                elide: Text.ElideRight
                text: hintFit.advanceWidth <= width ? full : Island.cardKeys ? "↵ " + peek.primaryText + " · Esc" : peek.hiddenOpen ? "Push up to dismiss" : "Pull down to read"
                TextMetrics { id: hintFit; font: hint.font; text: hint.full }
                size: Theme.tFootnote
                weight: Theme.wMedium
                color: Theme.textTertiary
            }
        }
    }

    Rectangle {
        id: dismissBtn
        visible: !peek.expanded
        anchors { right: go.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
        width: 22; height: 22; radius: 11
        color: dismissArea.containsMouse ? Theme.pillHover : Theme.wash(1)
        Icon { anchors.centerIn: parent; color: Theme.textSecondary; nerd: "x"; size: Theme.sp(12) }
        MouseArea {
            id: dismissArea
            anchors { fill: parent; margins: -Theme.s1 }
            hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: Notifs.dismissPeekItem(peek.item)
        }
        activeFocusOnTab: visible && Island.cardKeys
        Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { Island.cardKeys = false; Notifs.dismissPeekItem(peek.item); e.accepted = true; } }
        FocusRing {}
        Accessible.role: Accessible.Button
        Accessible.name: "Dismiss"
        Accessible.onPressAction: Notifs.dismissPeekItem(peek.item)
    }

    Rectangle {
        id: go
        visible: !peek.expanded
        anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
        height: 28; radius: 14
        width: goLabel.implicitWidth + 22
        readonly property color c: peek.otp !== "" ? Theme.accent : peek.loud ? peek.tone : Theme.textPrimary
        color: goArea.containsMouse ? Qt.alpha(c, peek.otp !== "" ? 0.36 : 0.3) : Qt.alpha(c, peek.otp !== "" ? 0.24 : 0.16)
        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        Label { id: goLabel; anchors.centerIn: parent; text: peek.otp !== "" ? "Copy" : peek.primaryText; size: Theme.tSub; weight: Theme.wMedium; color: peek.otp !== "" ? Theme.textPrimary : go.c }
        MouseArea {
            id: goArea
            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: peek.primary()
        }
        activeFocusOnTab: visible && Island.cardKeys
        Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { peek.primary("key"); e.accepted = true; } }
        FocusRing {}
        Accessible.role: Accessible.Button
        Accessible.name: goLabel.text
        Accessible.onPressAction: peek.primary()
    }

    Row {
        visible: peek.expanded
        anchors { left: copy.left; right: parent.right; rightMargin: peek.pad; bottom: parent.bottom; bottomMargin: peek.pad }
        spacing: 6
        Repeater {
            id: actRow
            model: peek.acts
            delegate: Rectangle {
                required property var modelData
                required property int index
                height: 28; radius: 14
                width: actLbl.implicitWidth + 22
                activeFocusOnTab: visible && Island.cardKeys
                Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { peek.runAction(modelData.id); e.accepted = true; } }
                FocusRing {}
                color: index === 0 ? (actArea.containsMouse ? Qt.rgba(1, 1, 1, 0.92) : Qt.rgba(1, 1, 1, 0.88))
                                   : (actArea.containsMouse ? Theme.pillHover : Theme.pill)
                Label { id: actLbl; anchors.centerIn: parent; text: Island.cardKeys ? (index + 1) + "  " + modelData.text : modelData.text; size: Theme.tSub; weight: Theme.wMedium; color: index === 0 ? Theme.inkOnLight : Theme.textPrimary }
                MouseArea {
                    id: actArea
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: peek.runAction(modelData.id)
                }
                Accessible.role: Accessible.Button
                Accessible.name: modelData.text
                Accessible.onPressAction: peek.runAction(modelData.id)
            }
        }
        Rectangle {
            id: openBtn
            visible: !peek.acts.length
            height: 28; radius: 14
            width: openLbl.implicitWidth + 22
            activeFocusOnTab: visible && Island.cardKeys
            Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { peek.openItem("key"); e.accepted = true; } }
            FocusRing {}
            color: openArea.containsMouse ? Qt.rgba(1, 1, 1, 0.92) : Qt.rgba(1, 1, 1, 0.88)
            Label { id: openLbl; anchors.centerIn: parent; text: Notifs.jumpable(peek.item) ? "Open" : "Read"; size: Theme.tSub; weight: Theme.wMedium; color: Theme.inkOnLight }
            MouseArea {
                id: openArea
                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: peek.openItem()
            }
            Accessible.role: Accessible.Button
            Accessible.name: openLbl.text
            Accessible.onPressAction: peek.openItem()
        }
        Rectangle {
            id: copyBtn
            visible: peek.otp !== ""
            activeFocusOnTab: visible && Island.cardKeys
            Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { Notifs.copyCode(peek.item); e.accepted = true; } }
            FocusRing {}
            height: 28; radius: 14
            width: copyLbl.implicitWidth + 22
            color: copyArea.containsMouse ? Qt.alpha(Theme.accent, 0.4) : Qt.alpha(Theme.accent, 0.25)
            Label { id: copyLbl; anchors.centerIn: parent; text: "Copy code"; size: Theme.tSub; weight: Theme.wMedium }
            MouseArea {
                id: copyArea
                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: Notifs.copyCode(peek.item)
            }
            Accessible.role: Accessible.Button
            Accessible.name: "Copy code"
            Accessible.onPressAction: Notifs.copyCode(peek.item)
        }
        Rectangle {
            id: replyBtn
            visible: peek.canReply
            activeFocusOnTab: visible && Island.cardKeys
            Keys.onPressed: e => { if ((e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && peek.item) { Island.cardKeys = false; Notifs.readInIsland(peek.item); e.accepted = true; } }
            FocusRing {}
            height: 28; radius: 14
            width: replyLbl.implicitWidth + 22
            color: replyArea.containsMouse ? Theme.pillHover : Theme.pill
            Label { id: replyLbl; anchors.centerIn: parent; text: "Reply"; size: Theme.tSub; weight: Theme.wMedium }
            MouseArea {
                id: replyArea
                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: {
                    const i = peek.item;
                    if (!i) return;
                    Notifs.readInIsland(i);     // read it and answer, in the island
                }
            }
            Accessible.role: Accessible.Button
            Accessible.name: "Reply"
            Accessible.onPressAction: if (peek.item) Notifs.readInIsland(peek.item)
        }
    }
}
