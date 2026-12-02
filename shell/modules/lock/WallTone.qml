import QtQuick
import "../../services/lockPlate.mjs" as Plate

Canvas {
    id: probe
    property url source
    property var zones: []
    property var tones: []
    width: 32; height: 18
    opacity: 0
    renderStrategy: Canvas.Immediate
    property string held: ""
    property var sampled: null
    function sample() {
        if (!sampled) return;
        tones = zones.map(z => {
            const r = Plate.cells(z, width, height);
            const sub = [];
            for (let y = r.y; y < Math.min(height, r.y + r.height); y++) {
                for (let x = r.x; x < Math.min(width, r.x + r.width); x++) {
                    const i = (y * width + x) * 4;
                    sub.push(sampled[i], sampled[i + 1], sampled[i + 2], sampled[i + 3]);
                }
            }
            return Plate.brightest(sub);
        });
    }
    function take() {
        const src = String(source);
        if (held && held !== src) unloadImage(held);
        held = src;
        sampled = null;
        if (!src) { tones = zones.map(() => 0); return; }
        if (isImageLoaded(src)) requestPaint(); else loadImage(src);
    }
    onImageLoaded: requestPaint()
    onPaint: {
        if (!held || !isImageLoaded(held)) return;
        const ctx = getContext("2d");
        ctx.drawImage(held, 0, 0, width, height);
        sampled = ctx.getImageData(0, 0, width, height).data;
        unloadImage(held);
        sample();
    }
    onSourceChanged: take()
    onZonesChanged: if (sampled) sample(); else if (held && isImageLoaded(held)) requestPaint()
    Component.onCompleted: take()
    Component.onDestruction: if (held) unloadImage(held)
}
