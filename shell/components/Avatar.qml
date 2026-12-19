import QtQuick
import Quickshell.Widgets
import qs.config
import "../services/account.mjs" as A

Item {
    id: avatar
    property string path: ""
    property int stamp: 0
    property string name: ""
    property string user: ""
    property color tint: Theme.accent
    property int textSize: Theme.tBody
    readonly property bool shown: pic.status === Image.Ready
    readonly property color fill: Theme.fillFor(tint)
    implicitWidth: Theme.sp(36)
    implicitHeight: implicitWidth

    ClippingRectangle {
        anchors.fill: parent
        radius: width / 2
        color: avatar.fill
        Label {
            anchors.centerIn: parent
            visible: !avatar.shown
            text: A.initials(avatar.name, avatar.user)
            size: avatar.textSize
            weight: Theme.wSemibold
            color: Theme.contrastInk(avatar.fill)
        }
        Image {
            id: pic
            anchors.fill: parent
            source: avatar.path ? "file://" + avatar.path + (avatar.stamp ? "?v=" + avatar.stamp : "") : ""
            mipmap: true
            sourceSize: Qt.size(Math.ceil(avatar.width * 2), Math.ceil(avatar.height * 2))
            fillMode: Image.PreserveAspectCrop
            autoTransform: true
            asynchronous: true
            cache: false
            smooth: true
        }
        ImageEdge { radius: width / 2; visible: avatar.shown }
    }
    Accessible.role: Accessible.Graphic
    Accessible.name: avatar.shown ? "Picture of " + (avatar.name || avatar.user) : (avatar.name || avatar.user)
}
