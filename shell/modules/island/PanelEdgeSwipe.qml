import QtQuick
import qs.components

Item {
    id: edge
    required property var bar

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
}
