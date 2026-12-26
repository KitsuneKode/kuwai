import QtQuick
import qs.config
import qs.components
import qs.services
import "../../../services/ai/turn.mjs" as Turn
import "../../../services/announce.mjs" as Said

Item {
    id: reader
    required property Flickable scroll
    required property Repeater rows
    readonly property int count: OllamaService.messages.length
    property int at: -1
    readonly property Item row: at >= 0 && at < rows.count ? rows.itemAt(at) : null
    readonly property bool busy: OllamaService.busyHere
    readonly property string error: OllamaService.errorText
    function wordsOf(m) {
        const text = Said.readable(Turn.textOf(m));
        return (m.role === "user" ? "You: " : "Answer: ") + (text || (m.status === "interrupted" ? "Stopped" : "No text"));
    }
    function step(i) {
        at = i;
        if (!row) return;
        const y = row.mapToItem(scroll.contentItem, 0, 0).y;
        scroll.userScrolledUp = i < count - 1;
        scroll.contentY = Math.max(0, Math.min(Math.max(0, scroll.contentHeight - scroll.height), y - Theme.s3));
    }
    function readOut(text) {
        Announce.forget("answer-");
        Said.split(text).forEach((p, i) => Announce.say(p, { key: "answer-" + i }));
    }
    property bool awaited: false
    function newest() {
        const last = OllamaService.messages[count - 1];
        if (busy || !last || last.role !== "assistant" || !(awaited || Date.now() - (last.timestamp || 0) < Theme.stepMs)) return;
        awaited = false;
        readOut(wordsOf(last));
    }
    onCountChanged: {
        if (at >= count) at = count - 1;
        Qt.callLater(newest);
    }
    onBusyChanged: {
        awaited = !busy && !error;
        if (busy) Announce.say("Answering", { key: "answer-0", wait: Theme.stepMs });
        else Qt.callLater(newest);
    }

    visible: scroll.visible && count > 0
    activeFocusOnTab: visible
    onActiveFocusChanged: if (activeFocus) step(count - 1); else at = -1
    Accessible.role: Accessible.List
    Accessible.name: "Conversation"
    Accessible.description: count + (count === 1 ? " message" : " messages") + ". Up and Down to read"
    onAtChanged: if (activeFocus && at >= 0 && at < count) readOut((at + 1) + " of " + count + ". " + wordsOf(OllamaService.messages[at]))
    property ListKeys keys: ListKeys { count: reader.count; current: reader.at; activate: false; onMoved: i => reader.step(i) }
    Keys.forwardTo: [pressed]
    PressKeys { id: pressed; command: e => reader.keys.handle(e) }
    FocusRing {
        parent: reader.row || reader
        focusOf: reader
        cornerRadius: Theme.r2
    }
}
