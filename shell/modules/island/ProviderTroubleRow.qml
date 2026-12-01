import QtQuick
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services

Item {
    id: row
    required property var provider
    readonly property string name: Providers.name(provider.id)
    readonly property string word: Providers.why(provider)
    readonly property string detail: Providers.detail(provider)
    signal acted()

    implicitHeight: Math.max(Theme.sp(44), info.implicitHeight + Theme.s2)

    AgentMark {
        id: mark
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.sp(Theme.s5); height: width
        agent: Providers.agentOf(row.provider.id)
        name: row.name
    }
    Column {
        id: info
        anchors { left: mark.right; leftMargin: Theme.s3; right: act.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
        spacing: 1
        Label {
            width: parent.width
            elide: Text.ElideRight
            text: row.name
            size: Theme.tSub; weight: Theme.wSemibold
        }
        Row {
            spacing: Theme.s1
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 6; height: 6; radius: 3
                color: Theme.orange
            }
            Label {
                text: row.word
                size: Theme.tFootnote; color: Theme.textSecondary
            }
        }
        HoverHandler { id: infoHover }
        Tip { text: row.detail; shown: infoHover.hovered; below: true }
    }
    Ui.Button {
        id: act
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        height: Theme.sp(30); size: Theme.tFootnote
        kind: "secondary"
        text: Providers.action(row.provider)
        onClicked: { Providers.fix(row.provider); row.acted(); }
        Accessible.name: text + ": " + row.name + ", " + row.word.toLowerCase()
    }
}
