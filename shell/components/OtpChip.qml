// A one-time code, the hero of its notification: big, spaced, tabular
// ("482 913") with Copy beside it. Dimmed with "may have expired" after ten
// minutes. Hidden while sharing the screen (the card shows nothing of it).
//   OtpChip { item: card.item }
import QtQuick
import qs.config
import qs.components.ui as Ui

Rectangle {
    id: chip
    property string code: ""
    property string spacedCode: code
    property bool stale: false
    property bool hidden: false
    property bool copied: false
    signal copyRequested()
    visible: code !== "" && !hidden
    width: parent ? parent.width : Theme.sp(300)
    implicitHeight: Math.max(Theme.sp(52), codeCol.implicitHeight + Theme.s4)
    height: visible ? implicitHeight : 0
    radius: Theme.r3
    color: chip.stale ? Theme.card : Theme.tint(Theme.accent, 0.14)
    border.width: 1
    border.color: chip.stale ? Theme.cardEdge : Qt.alpha(Theme.accent, 0.32)
    clip: true
    Timer {
        id: copiedReset
        interval: 1600
        onTriggered: chip.copied = false
    }
    Column {
        id: codeCol
        anchors {
            left: parent.left; leftMargin: Theme.s4
            right: copyBtn.left; rightMargin: Theme.s3
            verticalCenter: parent.verticalCenter
        }
        spacing: Theme.s1 / 2
        Label {
            width: parent.width
            elide: Text.ElideRight
            text: chip.spacedCode
            size: Theme.tTitle1
            weight: Theme.wSemibold
            rounded: true
            tabular: true
            extraTracking: 2
            color: chip.stale ? Theme.textTertiary : Theme.textPrimary
        }
        Label {
            width: parent.width
            visible: chip.stale
            elide: Text.ElideRight
            text: "May have expired"
            size: Theme.tCaption
            color: Theme.textTertiary
        }
    }
    Ui.Button {
        id: copyBtn
        anchors { right: parent.right; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
        height: Theme.sp(30); size: Theme.tSub
        text: chip.copied ? "Copied" : "Copy"
        kind: chip.stale || chip.copied ? "secondary" : "primary"
        onClicked: {
            chip.copied = true;
            copiedReset.restart();
            chip.copyRequested();
        }
    }
}
