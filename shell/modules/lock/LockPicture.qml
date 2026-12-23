import QtQuick
import QtQuick.Effects
import qs.config
import qs.services
import "greeterLook.mjs" as Look

Item {
    id: picture
    property string source: ""
    property string cover: ""
    property string manner: "blurred"
    property bool shown: true
    property bool covered: false
    property real u: 0
    property bool unveil: false
    property real detail: 1
    signal failed(var img)
    readonly property bool plain: manner === "none"
    readonly property bool sharp: manner === "sharp"
    readonly property alias still: full
    readonly property bool stillReady: sharp && full.status === Image.Ready
    readonly property bool coverReady: covered && art.status === Image.Ready
    readonly property url probe: plain ? "" : coverReady ? art.source : sharp ? full.source : wall.source
    function crop(img) {
        const c = Look.coverCrop(img.implicitWidth, img.implicitHeight, width, height);
        return Qt.vector4d(c.x, c.y, c.z, c.w);
    }

    Rectangle { anchors.fill: parent; visible: picture.plain; color: "black"; opacity: 1 - picture.u }
    Image {
        id: wall
        width: Math.ceil(parent.width / 2)
        height: Math.ceil(parent.height / 2)
        source: picture.plain || picture.sharp ? "" : picture.source
        sourceSize: Qt.size(640, 360)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        visible: false
        onStatusChanged: picture.failed(wall)
    }
    Image {
        id: full
        anchors.fill: parent
        source: picture.sharp && picture.shown ? picture.source : ""
        sourceSize: Qt.size(Math.round(width * Theme.pixelRatio(this) * picture.detail), Math.round(height * Theme.pixelRatio(this) * picture.detail))
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        visible: picture.sharp
        opacity: picture.unveil ? 1 : 1 - picture.u
        onStatusChanged: picture.failed(full)
    }
    Loader {
        id: wallBlur
        anchors.fill: parent
        active: picture.shown && wall.status === Image.Ready
        sourceComponent: Item {
            anchors.fill: parent
            opacity: picture.unveil ? 1 : 1 - picture.u
            Item {
                width: Math.ceil(parent.width / 2)
                height: Math.ceil(parent.height / 2)
                scale: 2
                transformOrigin: Item.TopLeft
                layer.enabled: true
                layer.smooth: true
                MultiEffect { anchors.fill: parent; source: wall; blurEnabled: true; blur: picture.manner === "soft" ? 0.4 : 1; blurMax: 24; saturation: picture.manner === "soft" ? 0.2 : 0.55 }
            }
        }
    }
    Image {
        id: art
        width: Math.ceil(parent.width / 2)
        height: Math.ceil(parent.height / 2)
        source: picture.shown && picture.covered ? picture.cover : ""
        sourceSize: Qt.size(256, 256)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        visible: false
    }
    Item {
        id: artWrap
        anchors.fill: parent
        property real artFade: picture.coverReady ? 1 : 0
        Behavior on artFade { enabled: picture.shown; NumberAnimation { duration: Theme.artMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }
        opacity: artFade * (1 - picture.u)
        visible: picture.shown && opacity > 0.01
        Loader {
            anchors.fill: parent
            active: artWrap.visible && art.status === Image.Ready
            sourceComponent: Item {
                width: Math.ceil(parent.width / 2)
                height: Math.ceil(parent.height / 2)
                scale: 2
                transformOrigin: Item.TopLeft
                layer.enabled: true
                layer.smooth: true
                MultiEffect { anchors.fill: parent; source: art; blurEnabled: true; blur: 1; blurMax: 32; saturation: 0.55; brightness: -0.18 }
            }
        }
    }
}
