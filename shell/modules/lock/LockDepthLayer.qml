import QtQuick
import "greeterLook.mjs" as Look

Item {
    id: layer
    property var still: null
    property string mask: ""
    property real zoom: 1
    property real dim: 0
    property real shade: 0
    property real full: 1
    property real reach: 1
    readonly property bool ready: cut.status === Image.Ready && !!still && still.status === Image.Ready
    function crop(img) {
        const c = Look.coverCrop(img.implicitWidth, img.implicitHeight, width, height), k = 1 / zoom;
        return Qt.vector4d(c.x + c.z * (1 - k) / 2, c.y + c.w * (1 - k) / 2, c.z * k, c.w * k);
    }
    Image { id: cut; visible: false; source: layer.mask ? "file://" + encodeURI(layer.mask) : ""; asynchronous: true; cache: false }
    ShaderEffect {
        anchors.fill: parent
        visible: layer.ready
        property var source: layer.still
        property var mask: cut
        property real dim: layer.dim
        property real shade: layer.shade
        property real full: layer.full
        property real reach: layer.reach
        property vector4d crop: layer.ready ? layer.crop(layer.still) : Qt.vector4d(0, 0, 1, 1)
        property vector4d maskCrop: layer.ready ? layer.crop(cut) : Qt.vector4d(0, 0, 1, 1)
        fragmentShader: Qt.resolvedUrl("../../shaders/lockdepth.frag.qsb")
    }
}
