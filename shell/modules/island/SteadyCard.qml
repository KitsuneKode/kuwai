import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services

Card {
    visible: !!Updates.data && !Updates.handedOff
    Item {
        width: parent.width; height: Math.max(Theme.sp(34), steadyWords.implicitHeight)
        Icon { id: steadyMark; anchors.verticalCenter: parent.verticalCenter; name: "clock-counter-clockwise"; size: Theme.sp(Theme.glyphM); color: Theme.accent }
        Column {
            id: steadyWords
            x: Math.max(32, steadyMark.width + Theme.s3); anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x - steadyToggle.width - Theme.s3
            spacing: 1
            Label { text: "Steady updates"; size: Theme.tCallout; weight: Theme.wSemibold }
            Label {
                width: parent.width; wrapMode: Text.Wrap
                readonly property string pin: Updates.channelInfo.pin || ""
                text: Updates.steady && pin
                    ? "Arch packages as of " + Qt.formatDate(new Date(pin.replace(/\//g, "-") + "T12:00:00"), "d MMM") + " · security fixes at once"
                    : "Arch packages " + Updates.channelInfo.days + " days behind, security fixes at once"
                size: Theme.tFootnote; color: Theme.textTertiary
            }
        }
        Toggle {
            id: steadyToggle
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            label: "Steady updates"
            on: Updates.steady
            enabled: !Updates.running
            onToggled: Updates.setSteady(!Updates.steady)
        }
    }
}
