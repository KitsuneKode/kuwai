import QtQuick
import qs.config
import qs.components

Item {
    id: foot
    property string note: ""
    property string tone: ""
    property string actionId: ""
    property bool canSubmit: false
    property bool busy: false
    property string look: ""
    property real padding: 0
    signal cancelled()
    signal submitted()

    implicitWidth: Theme.sp(420) + 2 * padding
    implicitHeight: body.implicitHeight + 2 * padding

    Column {
        id: body
        x: foot.padding
        y: foot.padding
        width: foot.width - 2 * foot.padding

        Label {
            width: parent.width
            leftPadding: Theme.s4
            wrapMode: Text.Wrap
            size: Theme.tFootnote
            text: foot.note
            color: foot.tone === "error" ? Theme.red : foot.tone === "warn" ? Theme.orange : Theme.textTertiary
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        }

        Label {
            visible: foot.actionId !== ""
            width: parent.width
            leftPadding: Theme.s4
            topPadding: Theme.s1
            wrapMode: Text.WrapAnywhere
            text: foot.actionId
            font.family: Theme.fontMono
            size: Theme.tCaption; color: Theme.textTertiary
        }

        Item { width: 1; height: Theme.s4 + Theme.s1 / 2 }

        Item {
            width: parent.width
            height: Theme.sp(36) + Theme.s1
            Row {
                id: buttons
                anchors.right: parent.right
                spacing: Theme.s2
                RaisedButton {
                    width: Theme.sp(96); height: Theme.sp(36)
                    kind: "secondary"; text: "Cancel"
                    onClicked: foot.cancelled()
                }
                RaisedButton {
                    width: Theme.sp(128); height: Theme.sp(36)
                    enabled: foot.canSubmit
                    text: foot.busy ? "Checking…" : "Authenticate"
                    hot: foot.look === "hover"
                    held: foot.look === "press"
                    ringed: foot.look === "focus"
                    onClicked: foot.submitted()
                }
            }
        }
    }
}
