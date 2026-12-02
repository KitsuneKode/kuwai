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
    function findSurface(start) {
        let clipped = null;
        for (let p = start; p && p.parent; p = p.parent) {
            if (p.surfaceRadius !== undefined) return p;
            if (p.clip) clipped = p;
        }
        return clipped || start;
    }
    readonly property Item surfaceHost: findSurface(dialog.parent)
    QC.Overlay.modal: Item {
        id: modalBackdrop
        Rectangle {
            readonly property Item host: dialog.surfaceHost
            readonly property real _track: (host ? host.x + host.y + host.width + host.height : 0) + modalBackdrop.width + modalBackdrop.height + (dialog.visible ? 1 : 0)
            readonly property point pt: host && _track >= -1e9 ? host.mapToItem(modalBackdrop, 0, 0) : Qt.point(0, 0)
            readonly property real r: host && host.surfaceRadius !== undefined ? host.surfaceRadius
                : host && host.radius !== undefined ? host.radius : Theme.r4
            readonly property bool flushTop: !!(host && host.surfaceFlushTop)
            visible: !!host && host.width > 0 && host.height > 0
            x: pt.x
            y: pt.y
            width: host ? host.width : 0
            height: host ? host.height : 0
            topLeftRadius: flushTop ? 0 : r
            topRightRadius: flushTop ? 0 : r
            bottomLeftRadius: r
            bottomRightRadius: r
            color: Theme.cardDrop
        }
    }
    background: Rectangle {
        radius: Theme.r4
        color: Theme.glassSolid
        border.width: 1
        border.color: Theme.menuEdge
    }
    contentItem: Column {
        spacing: Theme.s1
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: e => {
            if (e.isAutoRepeat && (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space)) e.accepted = true;
        }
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
    property Item prevFocus: null
    onOpened: { prevFocus = dialog.Window.window ? dialog.Window.window.activeFocusItem : null; cancelBtn.forceActiveFocus(); }
    onClosed: if (prevFocus && prevFocus.visible) prevFocus.forceActiveFocus()
    onAccepted: confirmed()
}
