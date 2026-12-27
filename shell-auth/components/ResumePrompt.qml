import QtQuick
import qs.config

Rectangle {
    id: root
    signal resume()
    signal cancel()
    implicitWidth: choices.implicitWidth + Theme.s5 * 2
    implicitHeight: choices.implicitHeight + Theme.s2
    radius: Theme.r3
    color: Theme.glassIsland
    Row {
        id: choices
        anchors.centerIn: parent
        spacing: Theme.s3
        Label { anchors.verticalCenter: parent.verticalCenter; text: "Password cleared"; size: Theme.tSub }
        PromptControl { label: "Resume"; icon: "lock-key"; caption: true; onClicked: root.resume() }
        PromptControl { label: "Cancel"; icon: "caret-up"; caption: true; onClicked: root.cancel() }
    }
}
