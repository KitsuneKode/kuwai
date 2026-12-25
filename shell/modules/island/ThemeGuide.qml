import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.services
import qs.components.ui as Ui

Rectangle {
    id: guideSheet
    required property var picker
    property string copied: ""
    Timer { id: copiedFor; interval: 1600; onTriggered: guideSheet.copied = "" }
    function copyCmd(t) { Quickshell.execDetached(["sh", "-c", 'printf %s "$1" | wl-copy', "copy", t]); copied = t; copiedFor.restart(); }
    y: picker.galleryTop
    height: Math.min(parent.height - y - 14, sheetScroll.contentHeight)
    radius: Theme.r3
    color: Theme.sheet(Qt.rgba(0.07, 0.07, 0.08, 0.98))
    border.width: 1; border.color: Theme.edge(1)
    z: 10
    visible: opacity > 0.01
    opacity: picker.guide ? 1 : 0
    transform: Translate { y: picker.guide || Theme.reduceMotion ? 0 : 8; Behavior on y { NumberAnimation { duration: picker.guide ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } } }
    Behavior on opacity { NumberAnimation { duration: picker.guide ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    MouseArea { anchors.fill: parent }

    Flickable {
        id: sheetScroll
        anchors.fill: parent
        contentHeight: gcol.implicitHeight + 2 * Theme.s4
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        Column {
            id: gcol
            x: Theme.s4; y: Theme.s4
            width: sheetScroll.width - 2 * Theme.s4
            spacing: 12
            Label { width: gcol.width; wrapMode: Text.Wrap; text: picker.guideNow.title; size: Theme.tTitle3; weight: Theme.wSemibold }
            Repeater {
                model: picker.guideNow.steps
                Row {
                    required property var modelData
                    required property int index
                    width: gcol.width
                    spacing: 10
                    Rectangle {
                        id: step; width: Theme.sp(20); height: width; radius: height / 2
                        color: Theme.wash(2)
                        Label { anchors.centerIn: parent; text: String(index + 1); size: Theme.tCaption; weight: Theme.wSemibold; color: Theme.textSecondary }
                    }
                    Label { width: gcol.width - step.width - parent.spacing; wrapMode: Text.Wrap; text: modelData; size: Theme.tBody; color: Theme.textPrimary; lineHeight: 1.3 }
                }
            }
            Rectangle {
                width: gcol.width
                height: cmdText.implicitHeight + 20
                radius: Theme.r2
                color: cmdArea.containsMouse ? Theme.tileHover : Theme.tileRest
                Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                Label {
                    id: cmdText
                    x: 12; y: 10
                    width: parent.width - 24
                    wrapMode: Text.WrapAnywhere
                    text: picker.guideNow.cmd
                    size: Theme.tSub
                    font.family: Theme.fontMono
                    color: Theme.textPrimary
                }
                MouseArea { id: cmdArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: guideSheet.copyCmd(picker.guideNow.cmd) }
                activeFocusOnTab: true
                FocusRing {}
                Accessible.role: Accessible.Button
                Accessible.name: guideSheet.copied === picker.guideNow.cmd ? "Copied" : "Copy the command"
                Accessible.description: picker.guideNow.cmd
                Accessible.onPressAction: guideSheet.copyCmd(picker.guideNow.cmd)
            }
            Label {
                text: guideSheet.copied === picker.guideNow.cmd ? "Copied: paste it in a terminal" : "Click or press ↵ on the command to copy it"
                size: Theme.tFootnote
                color: guideSheet.copied === picker.guideNow.cmd ? Theme.green : Theme.textTertiary
            }
            Label { width: gcol.width; wrapMode: Text.Wrap; text: picker.guideNow.worth; size: Theme.tSub; color: Theme.textSecondary }
            Row {
                spacing: 8
                Ui.Button { height: Theme.sp(30); size: Theme.tSub; text: "Open folder"; onClicked: Apps.open(picker.guideNow.folder) }
                Ui.Button { height: Theme.sp(30); size: Theme.tSub; text: "Full guide"; onClicked: Apps.open(Paths.root + "/docs/manual/looks.md") }
            }
        }
    }
    ScrollFade { flickable: sheetScroll }
    ScrollHint { flickable: sheetScroll; inside: true }
}
