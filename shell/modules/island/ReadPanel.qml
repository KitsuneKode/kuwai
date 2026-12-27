// Read & Reply, grown out of the island: the whole message and an answer to
// it in one place. Opened by every "read this" (pull the peek down, a row in
// the bell list, Read in the center). Who sent it leads; the message reads as
// paragraphs (Notifs.readable); the composer sits under it, focused, so you
// can just start typing.
//   ⌃↵ send · ↵ a new line · Esc back
// A message whose sender can't take a reply (or is gone, after a restart)
// offers the way to it instead: Open.
// A conversation (a Gmail thread, a GitHub issue and its comments: the
// item's `thread`, from bin/kuwai-feeds) reads like a mail app: earlier
// messages folded to one line each (who, when, the first words), the newest
// open; click one to open or fold it. Your own say "You".
import QtQuick
import Quickshell
import qs.config
import "../../services/readline.mjs" as Readline
import qs.components
import qs.services
import qs.components.ui as Ui
import "../notifications" as Bell

FocusScope {
    id: rp
    Accessible.role: Accessible.Grouping
    Accessible.name: Island.titleOf("read")
    readonly property bool holdOpen: true
    focus: true
    implicitWidth: convo.length ? 540 : 500
    implicitHeight: col.implicitHeight + Theme.s4 + Theme.s5

    readonly property var item: Notifs.reading
    readonly property bool canReply: Notifs.canReply(item)
    readonly property string body: item ? Notifs.fullForDisplay(item) : ""
    property bool sent: false
    property alias draft: composer.text
    // The conversation, oldest first; [] for a single message. Not while the
    // body is hidden (sharing the screen, a private chat).
    readonly property var convo: {
        if (!item || !item.thread || Notifs.bodyHidden(item, true)) return [];
        try { const t = JSON.parse(item.thread); return Array.isArray(t) && t.length > 1 ? t : []; } catch (e) { return []; }
    }
    property var opened: ({})            // index → open; the newest starts open
    onItemChanged: opened = ({})
    function isOpen(i) { return opened[i] !== undefined ? opened[i] : i === convo.length - 1; }
    function toggle(i) { const o = Object.assign({}, opened); o[i] = !isOpen(i); opened = o; }
    function when(t) { return t ? Dates.stamp(t, new Date()) : ""; }

    function ago(t) {
        const m = Math.max(0, Math.round((Date.now() - t) / 60000));
        return m < 1 ? "now" : m < 60 ? m + " min ago" : m < 1440 ? Math.floor(m / 60) + " h ago" : Math.floor(m / 1440) + " d ago";
    }
    readonly property string everyone: Notifs.replyPeople(item)
    function send(all) {
        const t = composer.text.trim();
        if (!t || !canReply || sent) return;
        if (!note.ready(t)) return;
        const feed = !!item.feed;          // the feed says "Reply sent" itself
        Notifs.reply(item, t, all);
        item.draft = "";
        sent = true;
        if (!feed) Moments.show({ kind: "reply", glyph: "\u{f012c}", label: "Reply sent", value: "", ring: -1, tone: Theme.green }, 1600);
        Island.close();
    }

    Column {
        id: col
        x: Theme.s4; y: Theme.s4
        width: rp.width - Theme.s4 * 2
        spacing: 14

        // Nothing to read (the message was cleared while this was open): say
        // so. It used to leave an empty circle and an Open button for nothing.
        Ui.EmptyState {
            visible: !rp.item
            glyph: "\u{f009c}"
            title: "Nothing to read"
            body: "The message this showed was cleared. Recent ones are in the notification center."
            actionLabel: "Notifications"
            onActionTriggered: Notifs.toggleCenter("notifications", "pointer")
        }
        // ── Who: the sender leads, the app and when trail ────────────────
        Item {
            id: senderRow
            visible: !!rp.item
            width: parent.width
            height: Math.max(Theme.sp(40), names.implicitHeight)
            Bell.AppMark {
                id: av
                width: Theme.sp(36)
                anchors.verticalCenter: parent.verticalCenter
                entry: rp.item
            }
            Column {
                id: names
                anchors { left: av.right; leftMargin: 12; right: openBtn.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                spacing: 2
                Label {
                    width: parent.width; elide: Text.ElideRight
                    text: rp.item ? (Notifs.titleForDisplay(rp.item) || rp.item.app || "") : ""
                    size: Theme.tCallout; weight: Theme.wSemibold
                }
                Label {
                    width: parent.width; elide: Text.ElideRight
                    text: rp.item ? (rp.item.app || "") + " · " + rp.ago(rp.item.time) : ""
                    size: Theme.tFootnote; color: Theme.textTertiary
                }
            }
            Ui.Button {
                id: openBtn
                visible: Notifs.jumpable(rp.item)
                width: visible ? implicitWidth : 0
                height: Theme.sp(30); size: Theme.tSub
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: "Open"
                onClicked: { const i = rp.item; Island.close(); Notifs.openItem(i); }
            }
        }

        // A one-time code leads, with Copy.
        OtpChip {
            id: codeChip
            readonly property string otp: Notifs.otpOf(rp.item)
            code: otp
            spacedCode: Notifs.spacedCode(otp)
            stale: !!rp.item && Date.now() - rp.item.time > 10 * 60000
            hidden: Notifs.sharing
            width: parent.width
            onCopyRequested: Notifs.copyCode(rp.item)
        }

        // ── The message: paragraphs, scrolls past ~16 lines ──────────────
        Item {
            width: parent.width
            height: msgFlick.height
            Flickable {
                id: msgFlick
                width: parent.width
                readonly property real natural: rp.convo.length ? convoCol.implicitHeight : msg.implicitHeight
                readonly property real room: Theme.panelMaxH - Theme.s4 - Theme.s5 - senderRow.height - col.spacing
                    - [codeChip, replyBox, note, noReply].reduce((sum, it) => sum + (it.visible ? it.height + col.spacing : 0), 0)
                height: Math.min(natural, Theme.sp(rp.convo.length ? 420 : 340), Math.max(Theme.sp(60), room))
                contentHeight: natural
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height
                // A conversation opens at its newest message.
                onNaturalChanged: if (rp.convo.length && !settled) contentY = Math.max(0, contentHeight - height)
                property bool settled: false
                onMovementStarted: settled = true
                Connections { target: rp; function onItemChanged() { msgFlick.settled = false; } }
                Label {
                    id: msg
                    visible: rp.convo.length === 0
                    width: msgFlick.width - 8
                    text: rp.body
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    size: Theme.tBody; lineHeight: Theme.leadRead
                    color: Theme.textSecondary
                }
                Column {
                    id: convoCol
                    visible: rp.convo.length > 0
                    width: msgFlick.width - 8
                    spacing: 6
                    // More came before than the reading view holds.
                    Label {
                        visible: rp.convo.length > 0 && !!rp.convo[0].skipped
                        text: rp.convo.length && rp.convo[0].skipped ? rp.convo[0].skipped + " earlier" + (openBtn.visible ? " · Open to see them all" : "") : ""
                        size: Theme.tFootnote; color: Theme.textTertiary
                        bottomPadding: 2
                    }
                    Repeater {
                        model: rp.convo
                        delegate: Rectangle {
                            id: mcard
                            required property var modelData
                            required property int index
                            readonly property bool open: rp.isOpen(index)
                            readonly property string who: modelData.me ? "You" : (modelData.who || "Someone")
                            readonly property string text: Notifs.readable(String(modelData.text || ""))
                            width: convoCol.width
                            height: mhead.height + bodyClip.height + 20
                            radius: Theme.r2
                            color: open ? Theme.card : (mArea.containsMouse ? Theme.rowHover : "transparent")
                            border.width: open ? 1 : 0
                            border.color: Theme.cardEdge
                            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                            MouseArea {
                                id: mArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                // The newest stays open: it's the one you came to read.
                                onClicked: if (mcard.index !== rp.convo.length - 1) rp.toggle(mcard.index)
                            }
                            activeFocusOnTab: mcard.index !== rp.convo.length - 1
                            FocusRing { cornerRadius: mcard.radius }
                            Accessible.role: Accessible.ListItem
                            Accessible.name: mcard.who + ": " + mcard.text
                            Accessible.expandable: mcard.index !== rp.convo.length - 1
                            Accessible.expanded: mcard.open
                            Accessible.onPressAction: if (mcard.index !== rp.convo.length - 1) rp.toggle(mcard.index)
                            Item {
                                id: mhead
                                x: 12; y: 10
                                width: parent.width - 24
                                height: Theme.sp(28)
                                Rectangle {
                                    id: initial
                                    width: Theme.sp(26); height: width; radius: width / 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: mcard.modelData.me ? Theme.tint(Theme.accent, 0.25) : Theme.chip
                                    Label {
                                        anchors.centerIn: parent
                                        text: mcard.who.slice(0, 1).toUpperCase()
                                        size: Theme.tFootnote; weight: Theme.wSemibold
                                        color: Theme.contrast ? Theme.textPrimary : mcard.modelData.me ? Theme.accentText : Theme.textSecondary
                                    }
                                }
                                Label {
                                    id: whoL
                                    anchors { left: initial.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
                                    width: Math.min(implicitWidth, whenL.x - x - Theme.s2)
                                    elide: Text.ElideRight
                                    text: mcard.who
                                    size: Theme.tSub; weight: Theme.wSemibold
                                    color: mcard.open ? Theme.textPrimary : Theme.textSecondary
                                }
                                // Folded: the first words, on the same line.
                                Label {
                                    anchors { left: whoL.right; leftMargin: 10; right: whenL.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                    visible: !mcard.open
                                    text: mcard.text.replace(/\s+/g, " ")
                                    elide: Text.ElideRight
                                    size: Theme.tSub; color: Theme.textTertiary
                                }
                                Label {
                                    id: whenL
                                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                    text: rp.when(mcard.modelData.when)
                                    size: Theme.tFootnote; color: Theme.textTertiary
                                    tabular: true
                                }
                            }
                            // Open: the whole message. Height eases (an accordion,
                            // ease-out, enterMs); with reduced motion it just is.
                            Item {
                                id: bodyClip
                                x: mhead.x + initial.width + Theme.s2 + 2; y: mhead.y + mhead.height + 4
                                width: parent.width - x - Theme.s3
                                height: mcard.open ? mbody.implicitHeight + 6 : 0
                                clip: true
                                Behavior on height { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                                Label {
                                    id: mbody
                                    width: parent.width
                                    opacity: mcard.open ? 1 : 0
                                    Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }
                                    text: mcard.text
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap
                                    size: Theme.tBody; lineHeight: Theme.leadRead
                                    color: Theme.textSecondary
                                }
                            }
                        }
                    }
                }
            }
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 32
                visible: msgFlick.contentY < msgFlick.contentHeight - msgFlick.height - 1
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.alpha(Theme.cutout, 0) }
                    GradientStop { position: 1; color: Qt.alpha(Theme.cutout, 0.92) }
                }
            }
            ReadStop {
                anchors { fill: msgFlick; margins: -Theme.s2 }
                z: -1
                focus: !rp.canReply
                scroll: msgFlick
                newestOnly: rp.convo.length > 0
                parts: rp.convo.length ? rp.convo.map(m => (m.me ? "You" : m.who || "Someone") + ": " + Notifs.readable(String(m.text || "")))
                    : rp.body.split(/\n+/).filter(t => t.trim())
            }
            ScrollFade { flickable: msgFlick }
            ScrollHint { flickable: msgFlick; anchors { right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: -10 } }
        }

        // ── The composer ─────────────────────────────────────────────────
        Rectangle {
            id: replyBox
            visible: rp.canReply
            width: parent.width
            height: Math.min(Math.max(composer.implicitHeight, Theme.sp(22)), Theme.sp(140)) + 24 + footer.height + 8
            radius: Theme.r3
            color: Theme.card
            border.width: 1
            border.color: composer.activeFocus ? Qt.alpha(Theme.accent, 0.55) : Theme.cardEdge
            Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }

            Flickable {
                id: composeFlick
                x: 14; y: 12
                width: parent.width - 28
                height: Math.min(Math.max(composer.implicitHeight, Theme.sp(22)), Theme.sp(140))
                contentHeight: composer.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                TextEdit {
                    id: composer
                    text: rp.item?.draft || ""
                    onTextChanged: if (rp.item && !rp.sent) rp.item.draft = text
                    width: composeFlick.width
                    textFormat: TextEdit.PlainText
                    Accessible.multiLine: true
                    focus: rp.canReply
                    activeFocusOnTab: true
                    Accessible.role: Accessible.EditableText
                    Accessible.name: "Reply to " + (rp.item ? (Notifs.titleForDisplay(rp.item) || rp.item.app || "") : "")
                    wrapMode: TextEdit.Wrap
                    font.family: Theme.fontText
                    font.pixelSize: Theme.sp(Theme.tBody)
                    color: Theme.textPrimary
                    selectionColor: Qt.alpha(Theme.accent, 0.45)
                    selectByMouse: true
                    cursorDelegate: SpringCaret {}
                    Keys.onPressed: e => {
                        if (composer.inputMethodComposing || Readline.handleKey(composer, e)) return;
                        if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ControlModifier)) { rp.send(!!(e.modifiers & Qt.ShiftModifier) && rp.everyone !== ""); e.accepted = true; }
                    }
                    onCursorRectangleChanged: {
                        // Keep the caret in view while the reply grows past the box.
                        const r = cursorRectangle;
                        if (r.y < composeFlick.contentY) composeFlick.contentY = r.y;
                        else if (r.y + r.height > composeFlick.contentY + composeFlick.height) composeFlick.contentY = r.y + r.height - composeFlick.height;
                    }
                    Label {
                        visible: composer.text === ""
                        text: "Reply to " + (rp.item ? (Notifs.titleForDisplay(rp.item) || rp.item.app || "") : "") + "…"
                        size: Theme.tBody; color: Theme.textSecondary
                        width: parent.width; elide: Text.ElideRight
                    }
                }
            }
            Item {
                id: footer
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 14; rightMargin: 8; bottomMargin: 8 }
                height: Theme.sp(30)
                Label {
                    anchors { left: parent.left; right: allBtn.visible ? allBtn.left : sendBtn.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    wrapMode: rp.everyone ? Text.Wrap : Text.NoWrap
                    maximumLineCount: rp.everyone ? 2 : 1
                    text: rp.everyone ? "Ctrl+↵ reply · Ctrl+Shift+↵ all" : "Ctrl+↵ send · ↵ new line · Esc back"
                    size: Theme.tCaption; color: Theme.textTertiary
                }
                Ui.Button {
                    id: allBtn
                    visible: rp.everyone !== ""
                    anchors { right: sendBtn.left; rightMargin: Theme.s1; verticalCenter: parent.verticalCenter }
                    height: Theme.sp(30); size: Theme.tSub
                    text: "Reply to all"
                    Accessible.description: rp.everyone
                    enabled: composer.text.trim() !== ""
                    onClicked: rp.send(true)
                }
                Ui.Button {
                    id: sendBtn
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    height: Theme.sp(30); size: Theme.tSub
                    text: rp.everyone ? "Reply" : "Send"
                    kind: composer.text.trim() !== "" ? "primary" : "secondary"
                    enabled: composer.text.trim() !== ""
                    onClicked: rp.send(false)
                }
            }
        }

        Bell.ReplyNote {
            id: note
            width: parent.width
            item: rp.item
            people: rp.everyone
            all: true
            lead: "Reply to all goes to "
            draft: composer.text
        }

        // Can't answer here: say so, and the way to it.
        Label {
            id: noReply
            visible: !rp.canReply && !!rp.item
            readonly property string openHint: openBtn.visible ? " · Open takes you there" : ""
            width: parent.width
            wrapMode: Text.Wrap
            text: rp.item && rp.item.notification ? "Reply in " + (rp.item.app || "the app") + openHint
                : "This one came before a restart, so it can't be answered here" + openHint
            size: Theme.tFootnote; color: Theme.textTertiary
        }
    }
}
