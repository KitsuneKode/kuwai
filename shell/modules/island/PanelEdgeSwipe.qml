import QtQuick
import qs.config
import qs.components

Item {
    id: edge
    required property var bar
    property bool grabber: false

    DragHandler {
        target: null
        xAxis.enabled: false
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen
        readonly property Fling fling: Fling {}
        onActiveChanged: {
            if (active) { fling.reset(); return; }
            edge.bar.panelLet(fling.vy());
        }
        onCentroidChanged: {
            if (!active) return;
            const dy = centroid.scenePosition.y - centroid.scenePressPosition.y;
            fling.add(0, dy);
            edge.bar.panelPull(-dy);
        }
    }
    HoverHandler { id: grabHover; enabled: edge.grabber }
    Rectangle {
        visible: edge.grabber
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - Theme.s1 - 2
        width: 32; height: 3; radius: height / 2
        color: grabHover.hovered ? Theme.edge(4) : Theme.edge(1)
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    }
}
