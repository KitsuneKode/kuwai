import QtQuick
import qs.config
import qs.components
import qs.services
import "../../services/mailReply.mjs" as MailReply

Column {
    id: note
    required property var item
    property bool all: false
    property string lead: "To "
    property string draft: ""
    property string warned: ""
    property string people: ""
    readonly property bool missing: warned !== "" && warned === draft.trim()
    function ready(text) {
        const t = String(text || "").trim();
        if (!t) return false;
        if (!item || !item.feed || warned === t || !MailReply.promisesFile(t)) return true;
        warned = t;
        return false;
    }
    onItemChanged: warned = ""
    visible: (all && people !== "") || missing
    spacing: Theme.s1

    Label {
        visible: note.all && note.people !== ""
        width: parent.width
        text: note.lead + note.people
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        size: Theme.tFootnote
        color: Theme.textSecondary
    }
    Label {
        visible: note.missing
        width: parent.width
        text: "Nothing is attached, and a file can’t be added here. Send again if that’s fine."
        wrapMode: Text.Wrap
        size: Theme.tFootnote
        color: Theme.orange
        Accessible.role: Accessible.AlertMessage
        Accessible.name: text
    }
}
