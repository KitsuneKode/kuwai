import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/updatesPreflight.mjs" as Preflight

Rectangle {
    id: pf
    property bool open: false
    property var notes: Updates.preflightNotes
    signal acted(var note)
    readonly property bool shown: notes.length > 0 && !Updates.running
    readonly property bool needsYou: Preflight.tone(notes) === "orange"
    readonly property color tone: needsYou ? Theme.orange : Theme.accent
    readonly property real textX: Theme.sp(42)
    visible: shown
    width: parent ? parent.width : 0
    implicitHeight: head.height + (open ? list.implicitHeight + Theme.s3 : 0)
    height: implicitHeight
    radius: Theme.r3 - 2
    color: needsYou ? Theme.tint(Theme.orange, Theme.tintNotice) : Theme.wash(1)
    border.width: 1
    border.color: needsYou ? Theme.tint(Theme.orange, Theme.tintChip) : Theme.edge(1)
    clip: true
    Behavior on implicitHeight { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }

    Accessible.role: Accessible.Button
    Accessible.name: "Before you update: " + Preflight.summary(pf.notes)
    Accessible.description: pf.open ? "Expanded" : "Collapsed"
    activeFocusOnTab: true
    Keys.onSpacePressed: pf.open = !pf.open
    Keys.onReturnPressed: pf.open = !pf.open
    Keys.onEnterPressed: pf.open = !pf.open
    FocusRing { cornerRadius: pf.radius }

    MouseArea {
        id: area
        width: parent.width
        height: head.height
        hoverEnabled: true
        Accessible.ignored: true
        cursorShape: Qt.PointingHandCursor
        onClicked: pf.open = !pf.open
    }

    Item {
        id: head
        width: parent.width
        height: Math.max(Theme.sp(Theme.rowMin), words.implicitHeight + Theme.s3)
        Icon {
            x: Theme.s3 + 2
            anchors.verticalCenter: parent.verticalCenter
            name: pf.needsYou ? "warning" : "list-checks"
            size: Theme.sp(Theme.glyphM)
            color: pf.tone
        }
        Column {
            id: words
            x: pf.textX
            width: caret.x - x - Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Label { width: parent.width; elide: Text.ElideRight; text: "Before you update"; size: Theme.tBody; weight: Theme.wMedium }
            Label {
                id: summaryLine
                width: parent.width
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                text: Preflight.summary(pf.notes)
                size: Theme.tFootnote
                color: Theme.textSecondary
                visible: text !== "" && !pf.open
            }
        }
        Tip { text: summaryLine.text; shown: area.containsMouse && summaryLine.truncated && !pf.open }
        Icon {
            id: caret
            x: pf.width - width - Theme.s3
            anchors.verticalCenter: parent.verticalCenter
            name: "caret-down"
            size: Theme.sp(Theme.glyphS)
            color: Theme.textTertiary
            rotation: pf.open ? 180 : 0
            Behavior on rotation { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        }
    }

    Column {
        id: list
        x: Theme.s3 + 2
        y: head.height
        width: pf.width - x - Theme.s3
        spacing: Theme.s3
        opacity: pf.open ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: pf.open ? Theme.enterMs : Theme.exitMs } }
        Repeater {
            model: pf.notes
            Item {
                id: noteRow
                required property var modelData
                readonly property color noteTone: modelData.tone === "orange" ? Theme.orange : Theme.accent
                width: list.width
                height: Math.max(noteWords.implicitHeight, act.visible ? act.height : 0)
                Icon {
                    y: Theme.s1 / 2
                    name: noteRow.modelData.icon
                    size: Theme.sp(Theme.glyphS)
                    color: noteRow.noteTone
                }
                Column {
                    id: noteWords
                    x: pf.textX - list.x
                    width: parent.width - x - (act.visible ? act.width + Theme.s3 : 0)
                    spacing: 2
                    Label { width: parent.width; wrapMode: Text.Wrap; text: noteRow.modelData.title; size: Theme.tSub; weight: Theme.wSemibold }
                    Label { width: parent.width; wrapMode: Text.Wrap; text: noteRow.modelData.detail; size: Theme.tFootnote; color: Theme.textSecondary; visible: text !== "" }
                }
                Button {
                    id: act
                    anchors.right: parent.right
                    visible: noteRow.modelData.action !== ""
                    enabled: pf.open
                    text: noteRow.modelData.action
                    height: Theme.sp(28)
                    onClicked: pf.acted(noteRow.modelData)
                }
            }
        }
    }
}
