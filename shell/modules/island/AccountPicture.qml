import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui
import qs.services

SettingsGroup {
    id: g
    title: "Picture"
    readonly property bool editing: Account.draft !== ""
    readonly property bool counting: Account.countdown > 0 || Account.capturing
    readonly property var shown: Account.pictures.slice(0, 12)

    Component.onCompleted: Account.loadPictures()
    function holdsKeys() {
        const w = g.Window.window, it = w ? w.activeFocusItem : null;
        for (let p = it; p; p = p.parent) if (p === g) return true;
        return false;
    }
    onCountingChanged: if (counting && holdsKeys()) Qt.callLater(() => countCancel.forceActiveFocus(Qt.TabFocusReason))
    onEditingChanged: {
        const keyed = holdsKeys();
        if (editing) Qt.callLater(() => cropView.forceActiveFocus(Qt.TabFocusReason));
        else if (keyed) Qt.callLater(() => { if (chooseBtn.visible) chooseBtn.forceActiveFocus(Qt.TabFocusReason); });
    }

    SettingsRow {
        visible: !g.editing && !g.counting
        label: "Your picture"
        detail: "On the login and lock screens"
        Button { id: chooseBtn; height: Theme.sp(30); size: Theme.tSub; text: Account.choosing ? "Choosing…" : "Choose…"; visible: Account.info.chooser !== false; enabled: !Account.choosing; onClicked: Account.browse() }
        Button { height: Theme.sp(30); size: Theme.tSub; text: "Take Photo"; visible: !!Account.info.camera; onClicked: Account.takePhoto() }
        Button { height: Theme.sp(30); size: Theme.tSub; kind: "quiet"; text: "Remove"; visible: Account.face !== ""; enabled: !Account.savingPicture; onClicked: Account.removePicture() }
    }
    Item {
        visible: !g.editing && !g.counting && g.shown.length > 0
        width: parent.width
        height: thumbs.implicitHeight + Theme.s3 * 2
        Rectangle { x: Theme.s3 + 2; width: parent.width - x; height: 1; color: Theme.wash(1) }
        Flow {
            id: thumbs
            x: Theme.s3 + 2; y: Theme.s3
            width: parent.width - x * 2
            spacing: Theme.s2
            Accessible.role: Accessible.List
            Accessible.name: "Recent pictures"
            Repeater {
                model: g.shown
                Item {
                    id: thumb
                    required property var modelData
                    width: Theme.sp(52); height: width
                    activeFocusOnTab: true
                    scale: area.pressed ? Theme.pressScaleSmall : 1
                    Behavior on scale { NumberAnimation { duration: area.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    ClippingRectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: Theme.wash(2)
                        Image {
                            anchors.fill: parent
                            source: "file://" + thumb.modelData.path
                            sourceSize: Qt.size(Math.ceil(thumb.width * 2), Math.ceil(thumb.height * 2))
                            fillMode: Image.PreserveAspectCrop
                            autoTransform: true
                            asynchronous: true
                        }
                        ImageEdge { radius: width / 2 }
                    }
                    Rectangle {
                        anchors { fill: parent; margins: -3 }
                        radius: width / 2
                        color: "transparent"
                        border.width: 2
                        border.color: Theme.edge(4)
                        opacity: area.containsMouse ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.hoverMs } }
                    }
                    MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Account.pick(thumb.modelData.path) }
                    Keys.onReturnPressed: Account.pick(modelData.path)
                    Keys.onSpacePressed: Account.pick(modelData.path)
                    Accessible.role: Accessible.Button
                    Accessible.name: "Use " + modelData.name
                    Accessible.onPressAction: Account.pick(modelData.path)
                    FocusRing { cornerRadius: width / 2 }
                }
            }
        }
    }
    Item {
        visible: g.counting && !g.editing
        width: parent.width
        height: countCol.implicitHeight + Theme.s5 * 2
        Column {
            id: countCol
            anchors.centerIn: parent
            spacing: Theme.s1
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Account.capturing ? "Hold still…" : String(Account.countdown)
                size: Account.capturing ? Theme.tHeadline : Theme.tTitle1
                weight: Theme.wSemibold
                rounded: true
                tabular: true
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Look at the camera"
                size: Theme.tFootnote
                color: Theme.textTertiary
            }
            Item { width: 1; height: Theme.s1 }
            Button { id: countCancel; anchors.horizontalCenter: parent.horizontalCenter; height: Theme.sp(30); size: Theme.tSub; text: "Cancel"; label: "Cancel the photo"; enabled: !Account.capturing; onClicked: Account.cancelDraft() }
        }
        Accessible.role: Accessible.StaticText
        Accessible.name: Account.capturing ? "Taking the photo" : "Taking a photo in " + Account.countdown
    }
    AccountCrop {
        id: cropView
        visible: g.editing
        source: Account.draft
        busy: Account.savingPicture
        onSave: (x, y, side) => Account.savePicture(x, y, side)
        onCancel: Account.cancelDraft()
    }
    Label {
        visible: Account.pictureNote !== ""
        x: Theme.s3 + 2
        width: parent.width - x * 2
        topPadding: Theme.s1
        bottomPadding: Theme.s3
        wrapMode: Text.Wrap
        text: Account.pictureNote
        size: Theme.tFootnote
        color: Account.pictureBad ? Theme.redText : Theme.textSecondary
    }
}
