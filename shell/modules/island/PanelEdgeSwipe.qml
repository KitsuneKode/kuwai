import QtQuick
import qs.config
import qs.components
import qs.services

Item {
    id: edge
    required property var bar
    property bool grabber: false

    DragHandler {
        id: drag
        target: null
        xAxis.enabled: false
        dragThreshold: 4
        grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen
        readonly property Fling fling: Fling {}
        property bool canceled: false
        onCanceled: canceled = true
        onActiveChanged: {
            if (active) {
                canceled = false;
                fling.reset();
                fling.add(0, 0);
                const dy0 = centroid.scenePosition.y - centroid.scenePressPosition.y;
                if (dy0 !== 0) {
                    fling.add(0, dy0);
                    edge.bar.panelPull(-dy0);
                }
                return;
            }
            if (canceled) { edge.bar.panelPull(0); edge.bar.panelTracking = false; return; }
            edge.bar.panelLet(fling.vy());
        }
        onCentroidChanged: {
            if (!active) return;
            const dy = centroid.scenePosition.y - centroid.scenePressPosition.y;
            fling.add(0, dy);
            edge.bar.panelPull(-dy);
        }
    }
    Accessible.ignored: !edge.grabber
    Accessible.role: Accessible.Button
    Accessible.name: "Close panel"
    Accessible.onPressAction: if (edge.grabber) Island.close()
    HoverHandler { id: grabHover; enabled: edge.grabber; cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor }
    Rectangle {
        visible: edge.grabber
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - Theme.s1 - 2
        width: 32; height: 3; radius: height / 2
        color: drag.active || grabHover.hovered ? Theme.edge(4) : Theme.edge(1)
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    }
    Tip { shown: edge.grabber && grabHover.hovered && !drag.active; below: true; text: "Drag up to close" }
}
