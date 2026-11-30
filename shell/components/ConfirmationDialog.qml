import QtQuick
import QtQuick.Controls as QC
import qs.config
import qs.components.ui as Ui

QC.Dialog {
    id: dialog
    property string message: ""
    property string confirmLabel: "Forget"
    signal confirmed()
    modal: true
    focus: true
    closePolicy: QC.Popup.CloseOnEscape
    width: Theme.sp(340)
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 2) : 0
    padding: Theme.s5
    header: null
    footer: null
    QC.Overlay.modal: Rectangle { color: Theme.cardDrop }
    background: Rectangle {
        radius: Theme.r4
        color: Theme.glassSolid
        border.width: 1
        border.color: Theme.menuEdge
    }
    contentItem: Column {
        spacing: Theme.s1
        Label {
            width: parent.width
            text: dialog.title
            size: Theme.tHeadline
            weight: Theme.wSemibold
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
        Label {
            visible: text !== ""
            width: parent.width
            text: dialog.message
            size: Theme.tSub
            color: Theme.textSecondary
            wrapMode: Text.Wrap
        }
        Item { width: 1; height: Theme.s3 }
        Row {
            anchors.right: parent.right
            spacing: Theme.s2
            Ui.Button {
                id: cancelBtn
                text: "Cancel"
                onClicked: dialog.reject()
            }
            Ui.Button {
                kind: "danger"
                text: dialog.confirmLabel
                onClicked: dialog.accept()
            }
        }
    }
    onOpened: cancelBtn.forceActiveFocus()
    onAccepted: confirmed()
    Keys.onPressed: e => {
        if (e.isAutoRepeat && (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space)) e.accepted = true;
    }
}
