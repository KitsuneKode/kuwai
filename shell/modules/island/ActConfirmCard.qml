import QtQuick
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/announce.mjs" as Said

FocusScope {
    id: card
    required property var prompt
    property bool keyboard: false
    property real furthest: 0
    readonly property bool seen: furthest >= review.contentHeight - 1
    property int revision: 0
    signal answer(string id, bool allow, int press)
    implicitWidth: Theme.cardW
    implicitHeight: content.implicitHeight + Theme.s4 * 2
    focus: true
    Accessible.role: Accessible.Dialog
    Accessible.name: heading.text

    onPromptChanged: {
        review.contentY = 0;
        furthest = review.height;
        ready.restart();
        tell();
    }
    function tell() {
        if (!prompt) return;
        const asks = prompt.targets.map(t => Said.sentence([t.target, t.summary, t.confirmText || "Allow this control to change?"]));
        [Said.sentence([heading.text, "From " + prompt.principal]), ...asks.slice(0, 5), asks.length > 5 ? "And " + (asks.length - 5) + " more" : "", hint.text]
            .forEach((s, i) => Announce.say(s, { key: "approval-" + i, wait: Theme.settleMs + i }));
    }
    onKeyboardChanged: if (keyboard) Qt.callLater(() => Announce.say(hint.text, { key: "approval-keys" }))
    Component.onCompleted: tell()
    Timer { id: ready; interval: Theme.settleMs; running: true }
    onSeenChanged: if (seen) ready.restart()
    function scroll(by) { review.contentY = Math.max(0, Math.min(review.contentHeight - review.height, review.contentY + by)); }
    function respond(allow, press = revision) {
        if (press !== revision) return;
        if (allow && !seen) { scroll(review.height - Theme.sp(Theme.s5)); return; }
        if (prompt && (!allow || !ready.running)) { Announce.say(allow ? "Allowed" : "Denied", { key: "approval-keys" }); card.answer(prompt.id, allow, press); }
    }
    Shortcut { sequences: ["Y", "Return", "Enter"]; enabled: card.keyboard; autoRepeat: false; onActivated: card.respond(true) }
    Shortcut { sequences: ["N", "Esc"]; enabled: card.keyboard; autoRepeat: false; onActivated: card.respond(false) }
    Shortcut { sequence: "Down"; enabled: card.keyboard; onActivated: card.scroll(Theme.sp(Theme.s5)) }
    Shortcut { sequence: "Up"; enabled: card.keyboard; onActivated: card.scroll(-Theme.sp(Theme.s5)) }

    GlassCard { anchors.fill: parent; level: "menu"; radius: Theme.r4 }
    Column {
        id: content
        x: Theme.s4; y: Theme.s4
        width: parent.width - Theme.s4 * 2
        spacing: Theme.s3
        Label {
            id: heading
            width: parent.width
            text: "Allow " + (card.prompt ? card.prompt.targets.length : 0) + (card.prompt && card.prompt.targets.length === 1 ? " change?" : " changes?")
            size: Theme.tHeadline; weight: Theme.wSemibold
        }
        Flickable {
            id: review
            width: parent.width
            height: Math.min(details.implicitHeight, Theme.panelMaxH / 2)
            contentHeight: details.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            onContentYChanged: card.furthest = Math.max(card.furthest, contentY + height)
            onHeightChanged: card.furthest = Math.max(card.furthest, contentY + height)
            Column {
                id: details
                width: review.width - Theme.s3
                spacing: Theme.s2
                Label {
                    width: parent.width
                    text: "Untrusted request · " + (card.prompt ? card.prompt.principal : "")
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: Theme.orange
                    size: Theme.tSub
                }
                Repeater {
                    model: card.prompt ? card.prompt.targets : []
                    delegate: Column {
                        required property var modelData
                        width: details.width
                        spacing: Theme.s1
                        Label {
                            width: parent.width; wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            text: modelData.target + " · " + modelData.summary
                            weight: Theme.wSemibold
                        }
                        Label {
                            width: parent.width; wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            text: modelData.ref
                            size: Theme.tSub; color: Theme.textSecondary
                        }
                        Label {
                            width: parent.width; wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            text: modelData.confirmText || "Allow this control to change?"
                        }
                    }
                }
            }
        }
        ScrollFade { flickable: review }
        ScrollHint { flickable: review; inside: true }
        Label {
            id: hint
            width: parent.width
            wrapMode: Text.Wrap
            size: Theme.tCaption
            color: Theme.textSecondary
            text: card.keyboard ? (card.seen ? "Enter to allow · Esc to deny" : "Enter to see the rest · Esc to deny") : KeyBinds.chordFor("SUPER+CTRL+RETURN") + " to use the keyboard"
        }
        Row {
            width: parent.width
            spacing: Theme.s2
            Ui.Button {
                width: (parent.width - Theme.s2) / 2
                text: "Deny · N"
                Accessible.name: "Deny request"
                agentHidden: true
                onClicked: card.respond(false)
            }
            Repeater {
                model: [card.revision]
                delegate: Ui.Button {
                    required property int modelData
                    width: (parent.width - Theme.s2) / 2
                    text: card.seen ? "Allow · Y" : "See the rest · Y"
                    Accessible.name: card.seen ? "Allow request" : "See the rest of the request"
                    agentHidden: true
                    kind: card.seen ? "primary" : "secondary"
                    onClicked: card.respond(true, modelData)
                }
            }
        }
    }
}
