// One notification inside the center: a lighter plate on the panel's glass.
// Click selects (read the snippet, Reply, or Open); Enter or Open runs the
// app's default action. Swipe it sideways, or the hover ×, right-click or
// Delete, and it slides out while the space it took closes (the rows below
// glide up at the same time, not after).
import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/readline.mjs" as Readline

Item {
    id: row

    required property var item
    // The row can outlive its notification for a frame while it collapses:
    // read through `it` so bindings see an empty object, not null.
    readonly property var it: item || ({})
    property var center                         // the NotificationsView
    property bool showTime: true
    readonly property bool selected: !!center && !!item && center.selected === item
    function claimSelection() { if (selected && visible && center) center.selectedRow = row; }
    onSelectedChanged: claimSelection()
    onVisibleChanged: claimSelection()
    Component.onDestruction: if (center && center.hoverRow === row) center.hoverRow = null

    readonly property bool critical: it.severity === "critical"
    readonly property bool warning: it.severity === "warning"
    readonly property color accent: critical ? Theme.red : warning ? Theme.orange : "transparent"
    readonly property bool unread: !Notifs.isRead(it)

    property real reveal: 0
    property bool removing: false
    property bool replying: false
    property bool replyingAll: false
    property string everyone: Notifs.replyPeople(item)
    property bool snoozing: false
    readonly property alias menu: rowMenu
    // Live buttons: the app's actions (while it's still listening) and Reply.
    readonly property var liveActions: it.notification ? (it.actions || []).slice(0, 3) : []
    property bool canReply: Notifs.canReply(item)
    readonly property string otp: Notifs.bodyHidden(row.item, row.selected) ? "" : Notifs.otpOf(row.item)
    readonly property bool canOpen: Notifs.jumpable(row.item)
    readonly property bool reading: row.selected && !!row.it.full && !Notifs.bodyHidden(row.it, true)
    readonly property bool chat: !!row.it.replyable || Notifs.sensitiveApps.test(String(row.it.app || ""))
    readonly property var quickAction: liveActions.find(a => a.id !== "inline-reply") || null
    readonly property var archiveAction: liveActions.find(a => a.id === "archive" || /^archive$/i.test(String(a.text || ""))) || null
    property bool groupDoomed: false
    readonly property bool doomed: closeArea.containsMouse || groupDoomed
    property bool startShown: false

    function beginReply(all) {
        replyingAll = !!all && everyone !== "";
        replying = true;
        replyField.text = item.draft || "";
        Qt.callLater(() => replyField.forceActiveFocus());
    }
    // Its buttons from the keyboard: the first one takes it (Space on a
    // selected row; S opens the snooze times first). ←→ walk them, Esc or
    // typing goes back to the search with the row still selected.
    function chips() { return chipFlow.children.filter(c => c.visible && c.activeFocusOnTab); }
    function enterChips() {
        const c = chips();
        if (!c.length) return false;
        c[0].forceActiveFocus(Qt.TabFocusReason);
        return true;
    }
    function toggleSnooze() {
        snoozing = !snoozing;
        replying = false;
        if (snoozing) Qt.callLater(enterChips);
    }
    function backToSearch(text) {
        const f = center ? center.searchField : null;
        if (!f) return;
        f.forceActiveFocus(Qt.OtherFocusReason);
        if (text) f.insert(f.cursorPosition, text);
    }
    function selectRow() {
        if (!center) return;
        center.setExpanded(center.groupKeyOf(row.it), true);
        center.selected = row.item;
        center.keyboard = false;
    }

    width: parent ? parent.width : 0
    height: (body.implicitHeight + 24) * reveal
    opacity: reveal * swipe.fade * lift
    transform: Translate { x: swipe.offset }
    clip: reveal < 1

    Component.onCompleted: {
        if ((center && center.instant) || startShown) reveal = 1;
        else grow.start();
        if (selected) Qt.callLater(claimSelection);
    }
    // Reused for another notification (the top of a folded stack after its
    // first one was removed): the next one fades in where it stood.
    onItemChanged: if (removing) {
        const faded = lift < 1;
        shrink.stop();
        fadeOut.stop();
        removing = false;
        swipe.reset();
        if (faded) { lift = 0; liftIn.start(); }
        else grow.start();
    }
    property real lift: 1
    NumberAnimation { id: grow; target: row; property: "reveal"; to: 1; duration: Theme.reduceMotion ? 0 : Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    NumberAnimation {
        id: shrink; target: row; property: "reveal"; to: 0; duration: Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut
        onFinished: Notifs.discard(row.item, "center")
    }
    NumberAnimation {
        id: fadeOut; target: row; property: "lift"; to: 0; duration: Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut
        onFinished: Notifs.discard(row.item, "center")
    }
    NumberAnimation { id: liftIn; target: row; property: "lift"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    // Out to the right (the way a swipe goes most), then collapse with it.
    function remove() {
        if (!swipe.gone) swipe.away(1);
        else collapse();
    }
    function collapse() {
        if (removing) return;
        removing = true;
        grow.stop();
        if (folded) fadeOut.start();
        else shrink.start();
    }
    SwipeAway {
        id: swipe
        span: row.width
        enabled: !row.replying
        keepMs: Theme.exitMs + Theme.swipeOutMs + 900
        onLeaving: row.collapse()
        onKept: if (row.removing) { shrink.stop(); fadeOut.stop(); row.removing = false; grow.start(); liftIn.start(); }
    }

    property bool folded: false
    signal unfold()

    HoverHandler {
        id: hover
        onHoveredChanged: if (row.center) row.center.setHover(row, hovered)
        cursorShape: Qt.ArrowCursor
    }
    // Screen readers: one notification; press selects it (↵ opens), its buttons dismiss and snooze.
    Accessible.role: Accessible.ListItem
    Accessible.name: (row.it.app || "Notification") + ": " + Notifs.titleForDisplay(row.it) + (row.unread ? ", new" : "")
    Accessible.description: Notifs.readable(Notifs.bodyForDisplay(row.it, row.selected))
    Accessible.selected: row.selected
    Accessible.onPressAction: row.selectRow()
    // Press feedback, kept tiny: rows are hit often.
    scale: tapH.pressed ? Theme.pressScaleRow : 1
    Behavior on scale { NumberAnimation { duration: tapH.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    TapHandler {
        id: tapH
        acceptedButtons: Qt.LeftButton
        onTapped: {
            if (row.folded) { row.unfold(); return; }
            if (row.canOpen && !row.replying) Notifs.openItem(row.item);
            else row.selectRow();
        }
    }
    ContextMenu {
        id: rowMenu
        target: row
        enabled: !row.replying
        title: Notifs.titleForDisplay(row.it) || row.it.app || ""
        onOpened: row.selectRow()
        items: [
            { visible: row.otp !== "", text: "Copy code", glyph: "copy", triggered: () => Notifs.copyCode(row.item) },
            { visible: row.canOpen, text: "Open", glyph: "arrow-square-out", shortcut: "↵", triggered: () => Notifs.openItem(row.item) },
            { visible: !!row.it.full || String(row.it.body || "").length > 0, text: "Read in the island", glyph: "eye", triggered: () => Notifs.readInIsland(row.item) },
            { visible: row.canReply, text: "Reply", glyph: "arrow-bend-up-left", triggered: () => row.beginReply(false) },
            { visible: row.everyone !== "", text: "Reply to all", glyph: "arrow-bend-double-up-left", triggered: () => row.beginReply(true) }
        ].concat(row.liveActions.map(a => ({ text: a.text, triggered: () => Notifs.invokeAction(row.item, a.id) }))).concat([
            { text: "Snooze…", glyph: "bell-z", shortcut: "Ctrl+S", triggered: () => row.toggleSnooze() },
            { visible: /^https?:\/\//.test(row.it.url || ""), text: "Copy link", glyph: "link", triggered: () => Clipboard.copyText(row.it.url) },
            { visible: !!Notifs.senderOf(row.it), text: (Notifs.isPrivateSender(row.it) ? "Stop hiding messages from " : "Always hide messages from ") + Notifs.senderOf(row.it), glyph: "eye-slash", triggered: () => Notifs.togglePrivate(row.it) },
            { kind: "separator" },
            { text: "Dismiss", glyph: "x", variant: "destructive", triggered: () => row.remove() },
            { text: "Dismiss all from " + (row.it.app || "this app"), triggered: () => Notifs.removeApp(row.it.app, "center") }
        ])
    }

    Rectangle {
        id: plate
        anchors.fill: parent
        radius: Theme.r3
        // Hover and the keyboard ring are the view's one gliding highlight.
        color: Theme.cardTop
        border.width: 1
        border.color: row.doomed ? Qt.alpha(Theme.red, 0.35)
            : row.selected ? (row.critical || row.warning ? Qt.alpha(row.accent, 0.55) : Qt.alpha(Theme.accent, 0.45))
            : row.critical || row.warning ? Qt.alpha(row.accent, 0.35) : Theme.edge(1)
        Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }

        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            visible: row.critical || row.warning
            color: Theme.tint(row.accent, row.critical ? 0.12 : 0.07)
        }
    }

    Column {
        id: body
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12; leftMargin: 14; rightMargin: 14 }
        spacing: 3

        Item {
            width: parent.width
            height: Math.max(titleText.implicitHeight, 18)

            Row {
                id: titleRow
                anchors.left: parent.left
                anchors.right: meta.left
                anchors.rightMargin: 8
                spacing: 6

                Rectangle {
                    visible: row.critical || row.warning
                    anchors.verticalCenter: titleText.verticalCenter
                    height: Theme.sp(18); radius: height / 2
                    width: chip.implicitWidth + 12
                    color: Qt.tint(Theme.badgeGround, Theme.tint(row.accent, 0.24))
                    border.width: 1
                    border.color: Qt.alpha(row.accent, 0.35)
                    Label {
                        id: chip
                        anchors.centerIn: parent
                        text: row.critical ? "Critical" : "Warning"
                        size: Theme.tFootnote
                        weight: Theme.wSemibold
                        color: row.critical ? Theme.redText : Theme.orange
                    }
                }
                Label {
                    id: titleText
                    width: titleRow.width - (row.critical || row.warning ? chip.implicitWidth + 18 : 0)
                    text: row.center ? row.center.highlight(Notifs.titleForDisplay(row.it)) : Notifs.plainStyled(Notifs.titleForDisplay(row.it))
                    textFormat: Text.StyledText
                    // Two lines, like the toasts: the title is what tells them apart.
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    size: Theme.tBody
                    weight: Theme.wSemibold
                }
            }
            Row {
                id: meta
                anchors.right: parent.right
                anchors.verticalCenter: titleRow.verticalCenter
                spacing: 6
                // Unread dot: Apple's blue, gone once the center has been seen.
                Rectangle {
                    visible: row.unread
                    anchors.verticalCenter: parent.verticalCenter
                    width: 7; height: 7; radius: height / 2
                    color: Theme.textPrimary         // unread: white, like the island's dot
                }
                Label {
                    visible: row.showTime && !hover.hovered
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.ageText
                    size: Theme.tFootnote
                    tabular: true
                    color: Theme.textTertiary
                }
                Rectangle {
                    visible: hover.hovered && !!row.quickAction && !row.snoozing
                    anchors.verticalCenter: parent.verticalCenter
                    height: Theme.sp(22); radius: height / 2
                    width: quickLabel.implicitWidth + Theme.s4
                    color: quickArea.containsMouse ? Theme.pillHover : Theme.pill
                    border.width: 1
                    border.color: quickArea.containsMouse ? Theme.edge(2) : Theme.edge(1)
                    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                    Behavior on border.color { ColorAnimation { duration: Theme.hoverMs } }
                    id: quickChip
                    activeFocusOnTab: visible
                    FocusRing { cornerRadius: quickChip.radius }
                    Accessible.role: Accessible.Button
                    Accessible.name: row.quickAction ? row.quickAction.text : ""
                    Accessible.description: row.archiveAction && row.quickAction === row.archiveAction ? "A" : ""
                    Accessible.onPressAction: if (row.quickAction) Notifs.invokeAction(row.item, row.quickAction.id)
                    Label {
                        id: quickLabel
                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, Theme.sp(120))
                        elide: Text.ElideRight
                        text: row.quickAction ? row.quickAction.text : ""
                        size: Theme.tFootnote
                        weight: Theme.wMedium
                    }
                    MouseArea { id: quickArea; anchors.fill: parent; anchors.margins: -Theme.s1; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (row.quickAction) Notifs.invokeAction(row.item, row.quickAction.id) }
                }
                Rectangle {
                    visible: hover.hovered || row.snoozing || (row.selected && row.center && row.center.keyboard)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.sp(22); height: width; radius: height / 2
                    color: snoozeArea.containsMouse || row.snoozing ? Theme.pillHover : Theme.pill
                    border.width: 1
                    border.color: snoozeArea.containsMouse || row.snoozing ? Theme.edge(2) : Theme.edge(1)
                    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                    Behavior on border.color { ColorAnimation { duration: Theme.hoverMs } }
                    Accessible.role: Accessible.Button
                    Accessible.name: "Snooze"
                    Accessible.onPressAction: row.toggleSnooze()
                    Icon { anchors.centerIn: parent; name: "bell-z"; size: Theme.sp(Theme.tCaption); color: Theme.textPrimary }
                    MouseArea { id: snoozeArea; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: row.toggleSnooze() }
                }
                // Close, in place of the time while hovered
                Rectangle {
                    Accessible.role: Accessible.Button
                    Accessible.name: "Dismiss"
                    Accessible.onPressAction: row.remove()
                    visible: hover.hovered
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.sp(22); height: width; radius: height / 2
                    color: closeArea.containsMouse ? Theme.tint(Theme.red, Theme.tintChip) : Theme.pill
                    border.width: 1
                    border.color: closeArea.containsMouse ? Qt.alpha(Theme.red, 0.35) : Theme.edge(1)
                    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                    Behavior on border.color { ColorAnimation { duration: Theme.hoverMs } }
                    Icon {
                        anchors.centerIn: parent
                        color: Theme.textPrimary
                        name: "x"
                        size: Theme.sp(Theme.tCaption)
                    }
                    MouseArea {
                        id: closeArea
                        anchors.fill: parent
                        anchors.margins: -4
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: row.remove()
                    }
                }
            }
        }

        Label {
            width: parent.width
            visible: row.reading || (row.otp === "" && (row.it.body !== "" || Notifs.bodyRedacted(row.it)) && text !== "")
            text: {
                if (row.reading) return Notifs.fullForDisplay(row.it);
                const plain = Notifs.bodyForDisplay(row.it, row.selected).replace(/<[^>]*>/g, "");
                return row.center && row.center.terms.length ? row.center.highlight(plain) : Notifs.plainStyled(plain);
            }
            textFormat: row.reading ? Text.PlainText : Text.StyledText
            wrapMode: Text.Wrap
            maximumLineCount: row.selected ? 8 : row.chat ? 3 : 2
            elide: Text.ElideRight
            size: Theme.tBody
            lineHeight: 1.18
            color: Theme.textSecondary
        }

        LevelBar {
            visible: row.it.part >= 0
            width: parent.width
            height: Theme.s1
            value: row.it.part >= 0 ? row.it.part : 0
            fillColor: Theme.accent
            Accessible.name: String(row.it.title || "")
        }

        OtpChip {
            code: row.otp
            spacedCode: Notifs.spacedCode(row.otp)
            stale: !!row.it.time && Date.now() - row.it.time > 10 * 60000
            hidden: Notifs.sharing
            width: parent.width
            onCopyRequested: Notifs.copyCode(row.item)
        }

        Label {
            visible: row.selected && !row.canReply && !!row.it.url && (row.warning || row.critical || row.it.status !== "")
            width: parent.width
            wrapMode: Text.WordWrap
            text: "Open to reply"
            size: Theme.tFootnote
            color: Theme.textTertiary
            topPadding: 2
        }

        Row {
            visible: !!row.it.status && String(row.it.status).toLowerCase() !== Notifs.titleForDisplay(row.it).toLowerCase()
            spacing: 6
            topPadding: 2
            Icon {
                visible: !!row.it.statusGlyph
                anchors.verticalCenter: parent.verticalCenter
                nerd: row.it.statusGlyph || ""
                size: Theme.sp(13)
                color: row.it.statusTone === "positive" ? Theme.positive
                     : row.it.statusTone === "caution" ? Theme.caution
                     : row.it.statusTone === "critical" ? Theme.critical
                     : Theme.textSecondary
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: row.it.status || ""
                size: Theme.tFootnote
                weight: Theme.wMedium
                color: Theme.textSecondary
            }
        }

        // ── Its buttons: shown once the row is selected (or while snoozing) ─
        Flow {
            id: chipFlow
            Keys.onPressed: e => {
                const c = row.chips(), at = c.indexOf(row.Window.activeFocusItem), up = e.key === Qt.Key_Up;
                const plain = !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier));
                if ((e.key === Qt.Key_Right || e.key === Qt.Key_Left) && at >= 0) {
                    const n = c[at + (e.key === Qt.Key_Right ? 1 : -1)];
                    if (n) n.forceActiveFocus(Qt.TabFocusReason);
                    else if (e.key === Qt.Key_Left) row.backToSearch("");
                } else if (e.key === Qt.Key_Escape || up || e.key === Qt.Key_Down) {
                    if (row.snoozing) row.snoozing = false;
                    row.backToSearch("");
                    if (e.key !== Qt.Key_Escape && row.center) row.center.move(up ? -1 : 1);
                } else if (plain && e.text.length === 1 && e.text > " " && e.text !== "\u007f") {
                    row.backToSearch(e.text);
                } else return;
                e.accepted = true;
            }
            visible: row.snoozing || (row.selected && (row.canOpen || row.liveActions.length > 0 || row.canReply || !!row.it.full || String(row.it.body || "").length > 0))
            width: parent.width
            spacing: 6
            topPadding: 4
            RowChip {
                visible: row.selected && row.canOpen && !row.snoozing
                text: "Open"
                filled: true
                onClicked: Notifs.openItem(row.item)
            }
            // Read it in the island: the whole message in the expanded peek,
            // Reply under it (the center closes).
            RowChip {
                visible: row.selected && !row.snoozing && (!!row.it.full || String(row.it.body || "").length > 0)
                text: "Read"
                glyph: "eye"
                onClicked: Notifs.readInIsland(row.item)
            }
            RowChip {
                visible: row.selected && !row.snoozing && /^https?:\/\//.test(row.it.url || "")
                text: "Copy link"
                glyph: "link"
                onClicked: Clipboard.copyText(row.it.url)
            }
            Repeater {
                model: row.snoozing ? Notifs.snoozeChoices() : row.liveActions
                RowChip {
                    required property var modelData
                    text: row.snoozing ? modelData.label : modelData.text
                    onClicked: row.snoozing ? Notifs.snooze(row.item, modelData.until) : Notifs.invokeAction(row.item, modelData.id)
                }
            }
            RowChip {
                visible: row.canReply && !row.snoozing && !row.replying
                text: "Reply"
                glyph: "arrow-bend-up-left"
                onClicked: row.beginReply(false)
            }
            RowChip {
                visible: row.everyone !== "" && !row.snoozing && !row.replying
                text: "Reply to all"
                glyph: "arrow-bend-double-up-left"
                Accessible.description: row.everyone
                onClicked: row.beginReply(true)
            }
        }
        // Reply in place: Enter sends, Esc puts it away.
        Rectangle {
            visible: row.replying
            width: parent.width; height: Theme.sp(34); radius: Theme.r2
            color: Theme.wash(2)
            border.width: replyField.activeFocus ? Theme.focusRingW : 1; border.color: replyField.activeFocus ? Theme.focusRing : Theme.edge(1)
            Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }
            LineInput {
                id: replyField
                onTextChanged: if (row.replying && row.item) row.item.draft = text
                anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                verticalAlignment: TextInput.AlignVCenter
                color: Theme.textPrimary
                selectionColor: Qt.alpha(Theme.accent, 0.45)
                selectedTextColor: Theme.textPrimary
                cursorDelegate: SpringCaret { color: Theme.accent }
                font.family: Theme.fontText; font.pixelSize: Theme.sp(Theme.tSub)
                Accessible.name: row.replyingAll ? "Reply to " + row.everyone : "Reply to " + (row.it.app || "the app")
                Keys.onPressed: event => {
                    if (replyField.inputMethodComposing) return;
                    // Either way the keyboard goes back to the search (it was dropped).
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { event.accepted = true; if (text.trim() && !rowNote.ready(text)) return; Notifs.reply(row.item, text, row.replyingAll); text = ""; row.replying = false; row.backToSearch(""); event.accepted = true; }
                    else if (event.key === Qt.Key_Escape) { text = ""; row.replying = false; row.backToSearch(""); event.accepted = true; }
                    else Readline.handleKey(replyField, event);
                }
                Label {
                    visible: replyField.text === "" && !replyField.inputMethodComposing
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.replyingAll ? "Reply to all…" : (row.it.notification && row.it.notification.inlineReplyPlaceholder) || "Reply…"
                    size: Theme.tBody; color: Theme.textSecondary
                }
            }
        }
        ReplyNote {
            id: rowNote
            visible: row.replying && (missing || (all && people !== ""))
            width: parent.width
            item: row.item
            people: row.everyone
            all: row.replyingAll
            draft: replyField.text
        }
    }

    property string ageText: ""
    Timer {
        running: row.visible
        repeat: true
        triggeredOnStart: true
        interval: 30000
        onTriggered: {
            const m = Math.floor((Date.now() - row.it.time) / 60000);
            const d = Math.floor(m / 1440);
            row.ageText = m < 1 ? "now" : m < 60 ? m + "m" : m < 1440 ? Math.floor(m / 60) + "h" : d + "d";
        }
    }
}
