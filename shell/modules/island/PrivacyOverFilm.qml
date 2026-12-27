import QtQuick
import qs.config
import qs.services

Rectangle {
    id: root
    required property var marks
    implicitWidth: dots.implicitWidth + Theme.s3
    implicitHeight: Theme.sp(Theme.s5)
    radius: height / 2
    color: Theme.glassIsland
    Row {
        id: dots
        anchors.centerIn: parent
        spacing: Theme.s1
        Rectangle {
            visible: !!root.marks.cam
            width: Theme.sp(Theme.s2); height: width; radius: width / 2
            color: Theme.green
            Accessible.role: Accessible.Indicator
            Accessible.name: "Camera in use" + (Activities.camUsers.length ? " · " + Activities.camUsers.join(", ") : "")
        }
        Rectangle {
            visible: !!root.marks.mic
            width: Theme.sp(Theme.s2); height: width; radius: width / 2
            color: Theme.orange
            Accessible.role: Accessible.Indicator
            Accessible.name: Meeting.active ? (Meeting.paused ? "Microphone held by a paused meeting" : "Microphone in use by a meeting recording")
                : "Microphone in use" + (Activities.micUseSummary ? " · " + Activities.micUseSummary : "")
        }
        Rectangle {
            visible: !!root.marks.share
            width: Theme.sp(Theme.s2); height: width; radius: width / 2
            color: Theme.purple
            Accessible.role: Accessible.Indicator
            Accessible.name: "Screen sharing active"
        }
        Rectangle {
            visible: !!root.marks.rec
            width: Theme.sp(Theme.s2); height: width; radius: width / 2
            color: Theme.red
            Accessible.role: Accessible.Indicator
            Accessible.name: "Screen recording active"
        }
    }
}
