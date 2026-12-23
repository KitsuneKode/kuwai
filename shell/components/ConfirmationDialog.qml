import QtQuick
import QtQuick.Controls as QC
import qs.config
import qs.components.ui as Ui

QC.Dialog {
    id: dialog
    property string message: ""
    property bool destructive: true
    property string confirmLabel: "Forget"
    signal confirmed()
    signal keyPressed(var event)
    modal: true
    focus: true
    closePolicy: QC.Popup.CloseOnEscape
    width: parent ? Math.min(Theme.sp(340), parent.width - 2 * Theme.s4) : Theme.sp(340)
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 2) : 0
    padding: Theme.s5
    header: null
    footer: null
    function findScrim(start) {
        for (let p = start; p; p = p.parent)
            if (p.surfaceScrim !== undefined) return p.surfaceScrim;
        return null;
    }
    readonly property Item scrim: findScrim(dialog.parent)
    property Item heldScrim: null
    function syncScrim() {
        const want = dialog.visible ? dialog.scrim : null;
        if (want === heldScrim) return;
        if (heldScrim) heldScrim.hold(false);
        heldScrim = want;
        if (want) want.hold(true);
    }
    onVisibleChanged: syncScrim()
    onScrimChanged: syncScrim()
    Component.onDestruction: if (heldScrim) heldScrim.hold(false)
    QC.Overlay.modal: Item {}
    background: GlassCard {
        level: "menu"
        radius: Theme.r4
        edgeColor: Theme.menuEdge
    }
    contentItem: Column {
        id: sheet
        objectName: "confirmation-dialog"
        spacing: Theme.s1
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: e => {
            if (e.isAutoRepeat && (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space)) { e.accepted = true; return; }
            dialog.keyPressed(e);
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
                Accessible.description: dialog.title
                text: "Cancel"
                onClicked: dialog.reject()
            }
            Ui.Button {
                kind: dialog.destructive ? "danger" : "primary"
                text: dialog.confirmLabel
                onClicked: dialog.accept()
            }
        }
    }
    property Item prevFocus: null
    property Item returnFocus: null
    onAboutToShow: { const w = dialog.parent ? dialog.parent.Window.window : null; prevFocus = w ? w.activeFocusItem : null; }
    onOpened: cancelBtn.forceActiveFocus(Qt.TabFocusReason)
    onClosed: {
        const to = returnFocus && returnFocus.visible ? returnFocus : prevFocus && prevFocus.visible ? prevFocus : null;
        if (to) to.forceActiveFocus(Qt.TabFocusReason);
    }
    onAccepted: confirmed()
}
