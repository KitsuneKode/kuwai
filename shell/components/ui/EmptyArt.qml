import QtQuick
import qs.config

Image {
    id: art
    property string name: ""
    readonly property int size: Theme.sp(Theme.emptyArt)
    visible: name !== ""
    width: size
    height: size
    source: name !== "" ? Qt.resolvedUrl("../../assets/empty/" + name + ".png") : ""
    sourceSize: Qt.size(Math.round(size * Theme.pixelRatio(art)), Math.round(size * Theme.pixelRatio(art)))
    asynchronous: true
    mipmap: true
    Accessible.ignored: true
}
