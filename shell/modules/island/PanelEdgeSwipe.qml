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
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen
        readonly property Fling fling: Fling {}
        property bool canceled: false
        onCanceled: canceled = true
        onActiveChanged: {
            if (active) { canceled = false; fling.reset(); return; }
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
    TapHandler {
        enabled: edge.grabber
        onTapped: Island.close()
    }
    Accessible.role: Accessible.Button
    Accessible.name: "Close panel"
    Accessible.onPressAction: if (edge.grabber) Island.close()
    HoverHandler { id: grabHover; enabled: edge.grabber; cursorShape: Qt.PointingHandCursor }
    Rectangle {
        visible: edge.grabber
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - Theme.s1 - 2
        width: 32; height: 3; radius: height / 2
        color: grabHover.hovered ? Theme.edge(4) : Theme.edge(1)
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    }
    Tip { shown: edge.grabber && grabHover.hovered && !drag.active; below: true; text: "Click or swipe up to close" }
}
