import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui
import "../../services/account.mjs" as A

FocusScope {
    id: crop
    property string source: ""
    property bool busy: false
    readonly property real view: Theme.sp(168)
    readonly property real step: Theme.s2
    property real zoom: 1
    property real ox: 0
    property real oy: 0
    readonly property real nw: img.implicitWidth
    readonly property real nh: img.implicitHeight
    readonly property bool ready: img.status === Image.Ready && nw > 0 && nh > 0
    readonly property real base: A.cover(nw, nh, view)
    readonly property real dw: nw * base * zoom
    readonly property real dh: nh * base * zoom
    signal save(real x, real y, real side)
    signal cancel()

    implicitHeight: col.implicitHeight
    width: parent ? parent.width : 0

    function recenter() {
        zoom = 1;
        ox = (view - dw) / 2;
        oy = (view - dh) / 2;
    }
    function pan(dx, dy) {
        const c = A.clampPan(ox + dx, oy + dy, dw, dh, view);
        ox = c.x; oy = c.y;
    }
    function zoomTo(z) {
        if (!ready) return;
        const cx = (view / 2 - ox) / dw, cy = (view / 2 - oy) / dh;
        zoom = Math.max(1, Math.min(4, z));
        const c = A.clampPan(view / 2 - cx * dw, view / 2 - cy * dh, dw, dh, view);
        ox = c.x; oy = c.y;
    }
    function done() {
        if (!ready || busy) return;
        const r = A.cropRect(ox, oy, dw, dh, view);
        save(r.x, r.y, r.side);
    }
    onReadyChanged: if (ready) recenter()
    onSourceChanged: zoom = 1

    Keys.onPressed: e => {
        if (e.key === Qt.Key_Left) pan(step, 0);
        else if (e.key === Qt.Key_Right) pan(-step, 0);
        else if (e.key === Qt.Key_Up) pan(0, step);
        else if (e.key === Qt.Key_Down) pan(0, -step);
        else if (e.key === Qt.Key_Plus || e.key === Qt.Key_Equal) zoomTo(zoom + 0.25);
        else if (e.key === Qt.Key_Minus) zoomTo(zoom - 0.25);
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) done();
        else if (e.key === Qt.Key_Escape) cancel();
        else return;
        e.accepted = true;
    }

    Column {
        id: col
        width: parent.width
        spacing: Theme.s3
        topPadding: Theme.s3
        bottomPadding: Theme.s3

        Item {
            id: stage
            anchors.horizontalCenter: parent.horizontalCenter
            width: crop.view + Theme.s5 * 2
            height: crop.view
            activeFocusOnTab: true
            focus: true
            Accessible.role: Accessible.Graphic
            Accessible.name: "Picture crop. Arrow keys move it, plus and minus zoom"
            ClippingRectangle {
                anchors.fill: parent
                radius: Theme.r2
                color: Theme.wash(1)
                Image {
                    x: crop.ox + Theme.s5
                    y: crop.oy
                    width: crop.dw
                    height: crop.dh
                    source: img.source
                    sourceSize: img.sourceSize
                    autoTransform: true
                    asynchronous: true
                    opacity: 0.3
                    visible: crop.ready
                }
            }
            ClippingRectangle {
                x: (parent.width - crop.view) / 2
                width: crop.view; height: crop.view
                radius: width / 2
                color: Theme.wash(2)
                Image {
                    id: img
                    x: crop.ox; y: crop.oy
                    width: crop.ready ? crop.dw : 0
                    height: crop.ready ? crop.dh : 0
                    source: crop.source ? "file://" + crop.source : ""
                    sourceSize: Qt.size(1600, 1600)
                    autoTransform: true
                    asynchronous: true
                    cache: false
                    smooth: true
                }
                ImageEdge { radius: width / 2 }
                Skeleton { anchors.fill: parent; visible: img.status === Image.Loading }
            }
            MouseArea {
                anchors.fill: parent
                enabled: crop.ready
                Accessible.ignored: true
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                property point last
                onPressed: m => { last = Qt.point(m.x, m.y); stage.forceActiveFocus(); }
                onPositionChanged: m => { crop.pan(m.x - last.x, m.y - last.y); last = Qt.point(m.x, m.y); }
                onWheel: w => crop.zoomTo(crop.zoom + (w.angleDelta.y > 0 ? 0.15 : -0.15))
            }
            FocusRing { cornerRadius: Theme.r2 }
        }
        Label {
            visible: img.status === Image.Error
            anchors.horizontalCenter: parent.horizontalCenter
            text: "That file isn't a picture kuwai can read"
            size: Theme.tFootnote
            color: Theme.redText
        }
        Slider {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(parent.width - Theme.s5 * 2, Theme.sp(280))
            from: 1; to: 4; stepSize: 0.01
            value: crop.zoom
            label: "Zoom"
            valueText: Math.round(crop.zoom * 100) + "%"
            onMoved: v => crop.zoomTo(v)
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.s2
            Button { height: Theme.sp(30); size: Theme.tSub; text: "Cancel"; onClicked: crop.cancel() }
            Button { height: Theme.sp(30); size: Theme.tSub; kind: "primary"; text: crop.busy ? "Saving…" : "Use This Picture"; enabled: crop.ready && !crop.busy; onClicked: crop.done() }
        }
    }
}
