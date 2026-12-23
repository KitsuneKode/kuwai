import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services

Column {
    id: cover
    property var player: null
    property string art: ""
    property color ink: "white"
    property real side: 320
    signal ended()
    function focusAt(i) { keys.focusAt(i); }
    onPlayerChanged: if (!player && keys.keyed) ended()
    spacing: Theme.s4

    ClippingRectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        width: cover.side; height: width
        radius: Theme.r4
        color: Qt.alpha(cover.ink, 0.12)
        Icon { anchors.centerIn: parent; visible: picture.status !== Image.Ready; name: "music-note"; size: Math.round(cover.side / 4); color: Qt.alpha(cover.ink, 0.72) }
        Image {
            id: picture
            anchors.fill: parent
            source: cover.visible ? cover.art : ""
            sourceSize: Qt.size(Math.round(width * Theme.pixelRatio(this)), Math.round(height * Theme.pixelRatio(this)))
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
        }
    }
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Theme.s1
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, cover.side * 1.5)
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: cover.player ? Media.title(cover.player) || "Unknown" : ""
            size: Theme.tTitle1; weight: Theme.wSemibold
            color: cover.ink
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, cover.side * 1.5)
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: Media.byline(cover.player)
            visible: text !== ""
            size: Theme.tLockBody
            color: cover.ink
        }
    }
    LockTransport {
        id: keys
        anchors.horizontalCenter: parent.horizontalCenter
        player: cover.player
        ink: cover.ink
        keySize: 44
        spacing: Theme.s3
    }
}
