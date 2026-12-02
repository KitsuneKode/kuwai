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
    WheelHandler {
        enabled: edge.enabled && typeof edge.bar.wheelSwipe === "function"
        acceptedDevices: PointerDevice.TouchPad
        blocking: false
        onWheel: event => {
            const up = (event.inverted ? -1 : 1) * (event.pixelDelta.y || event.angleDelta.y);
            if (up > 0 || edge.bar.panelTracking) {
                event.accepted = true;
                edge.bar.wheelSwipe(up);
            } else {
                event.accepted = false;
            }
        }
    }
    HoverHandler { id: grabHover; enabled: edge.grabber }
    Rectangle {
        visible: edge.grabber
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - Theme.s1 - 2
        width: 32; height: 3; radius: 1.5
        color: Qt.rgba(1, 1, 1, grabHover.hovered ? 0.30 : 0.14)
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    }
}
