import QtQuick
import qs.config
import "../services/media.mjs" as Media

Item {
    id: media
    property string thumb: ""
    property string path: ""
    property bool pending: false
    property bool fallback: true
    property bool showImage: true
    readonly property real decodeScale: Math.min(2, Math.max(1, Theme.pixelRatio(media)))
    property size sourceSize: Qt.size(360, 202)
    property int fillMode: Image.PreserveAspectCrop
    property real sheen: -1
    property real radius: 0
    property bool fullTried: false
    readonly property alias image: img
    readonly property var input: ({ thumb: media.thumb, path: media.path, pending: media.pending, status: img.status, fullTried: media.fullTried })
    readonly property string file: Media.file({ thumb: media.thumb, path: media.path, fullTried: media.fullTried })
    readonly property string phase: Media.phase(input)
    readonly property bool loading: phase === "loading" || phase === "retry"
    readonly property bool ready: phase === "ready"
    readonly property bool failed: phase === "failed"
    onThumbChanged: fullTried = false
    onPathChanged: fullTried = false

    Rectangle {
        anchors.fill: parent
        radius: media.radius
        color: Theme.pill
        visible: media.fallback && media.failed
        Icon { anchors.centerIn: parent; name: "image"; size: Theme.glyphL; color: Theme.textTertiary }
    }
    Skeleton {
        anchors.fill: parent
        radius: media.radius
        phase: media.sheen
        visible: media.loading
    }
    Image {
        id: img
        anchors.fill: parent
        source: media.file !== "" && !media.pending ? "file://" + media.file : ""
        sourceSize: Qt.size(Math.ceil(media.sourceSize.width * media.decodeScale), Math.ceil(media.sourceSize.height * media.decodeScale))
        mipmap: true
        fillMode: media.fillMode
        asynchronous: true
        cache: false
        visible: media.showImage && opacity > 0
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        onStatusChanged: if (status === Image.Error && Media.canFallBack(media.input)) media.fullTried = true
    }
}
