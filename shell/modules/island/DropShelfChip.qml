import QtQuick
import qs.config
import qs.components
import qs.services
import "../../services/dropShelf.mjs" as DropShelfLogic

Rectangle {
    id: chip
    property string path: ""
    property string icon: "file"
    property real maxWidth: Theme.sp(240)
    width: Math.min(maxWidth, row.implicitWidth + Theme.s3 * 2)
    height: Theme.sp(26)
    radius: height / 2
    color: hover.hovered || dragger.active ? Theme.wash(4) : Theme.wash(2)
    border.width: 1
    border.color: Theme.edge(1)
    scale: tap.pressed ? Theme.pressScaleSmall : 1
    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    Behavior on scale { NumberAnimation { duration: tap.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    Drag.dragType: Drag.Automatic
    Drag.supportedActions: Qt.CopyAction
    Drag.mimeData: ({ "text/uri-list": DropShelfLogic.uriList([chip.path]) })
    Drag.active: dragger.active
    DragHandler { id: dragger; target: null }
    TapHandler { id: tap; onTapped: Apps.open(chip.path) }
    activeFocusOnTab: true
    Keys.onPressed: e => {
        if (e.key !== Qt.Key_Space && e.key !== Qt.Key_Return && e.key !== Qt.Key_Enter) return;
        Apps.open(chip.path);
        e.accepted = true;
    }
    FocusRing { cornerRadius: chip.radius }
    HoverHandler { id: hover; cursorShape: Qt.OpenHandCursor }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.s1
        Icon { anchors.verticalCenter: parent.verticalCenter; name: chip.icon; size: Theme.sp(Theme.glyphS); color: Theme.textSecondary }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, chip.maxWidth - Theme.sp(Theme.glyphS) - Theme.s1 - Theme.s3 * 2)
            elide: Text.ElideMiddle
            text: DropShelfLogic.nameOf(chip.path)
            size: Theme.tFootnote
            color: Theme.textPrimary
        }
    }
    Tip { text: chip.path; shown: hover.hovered && !dragger.active }
    Accessible.role: Accessible.Button
    Accessible.name: DropShelfLogic.nameOf(chip.path) + ". Click to open, drag to drop it somewhere."
    Accessible.onPressAction: Apps.open(chip.path)
}
