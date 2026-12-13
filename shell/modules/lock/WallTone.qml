import QtQuick
import "../../services/lockPlate.mjs" as Plate

Item {
    id: probe
    property url source
    property var zones: []
    property var tones: []
    property var pixels: null
    property bool externalPixels: false
    property bool active: true
    width: 32; height: 18
    opacity: 0
    property var sampled: null
    property string sampledSource: ""
    property string pendingSource: ""
    function sample() {
        const data = pixels || sampled;
        if (!data) return;
        tones = zones.map(z => {
            const r = Plate.cells(z, width, height);
            const sub = [];
            for (let y = r.y; y < Math.min(height, r.y + r.height); y++) {
                for (let x = r.x; x < Math.min(width, r.x + r.width); x++) {
                    const i = (y * width + x) * 4;
                    sub.push(data[i], data[i + 1], data[i + 2], data[i + 3]);
                }
            }
            return Plate.brightest(sub);
        });
    }
    function take() {
        const src = String(source);
        if (externalPixels) {
            pendingSource = "";
            if (!src) tones = zones.map(() => 0);
            else if (pixels) sample();
            return;
        }
        if (pixels) {
            pendingSource = "";
            sample();
            return;
        }
        if (!src) {
            pendingSource = "";
            sampledSource = "";
            sampled = null;
            tones = zones.map(() => 0);
            return;
        }
        if (sampledSource === src && sampled) {
            pendingSource = "";
            sample();
            return;
        }
        if (!active) {
            pendingSource = "";
            return;
        }
        sampled = null;
        sampledSource = "";
        pendingSource = src;
    }
    Loader {
        anchors.fill: parent
        active: probe.active && !probe.externalPixels && !probe.pixels && probe.pendingSource !== ""
        sourceComponent: Canvas {
            id: canvas
            width: 32; height: 18
            opacity: 0
            renderStrategy: Canvas.Immediate
            property string held: ""
            function begin() {
                const src = probe.pendingSource;
                if (held && held !== src) unloadImage(held);
                held = src;
                if (!src) return;
                if (isImageLoaded(src)) requestPaint(); else loadImage(src);
            }
            Connections { target: probe; function onPendingSourceChanged() { canvas.begin(); } }
            onImageLoaded: requestPaint()
            onPaint: {
                if (!held || !isImageLoaded(held)) return;
                const ctx = getContext("2d");
                ctx.drawImage(held, 0, 0, width, height);
                const data = ctx.getImageData(0, 0, width, height).data;
                const done = held;
                unloadImage(held);
                held = "";
                probe.sampled = data;
                probe.sampledSource = done;
                if (probe.pendingSource === done) probe.pendingSource = "";
                probe.sample();
            }
            Component.onCompleted: begin()
            Component.onDestruction: if (held) unloadImage(held)
        }
    }
    onPixelsChanged: take()
    onActiveChanged: take()
    onSourceChanged: take()
    onZonesChanged: sample()
    Component.onCompleted: take()
}
