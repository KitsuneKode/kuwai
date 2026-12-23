// The ground under the lock screen's date and clock: as dark as that
// wallpaper needs, there and nowhere else.
//
// The clock is white and has no ground of its own; over a light wallpaper it
// was white on white (1.1:1 on a snow scene; 120 of 400 installed wallpapers
// put it under 3:1, measured by bin/kuwai-rehearse --wall). The comment said
// "lifted towards white so it reads on any wallpaper".
//
// This reads how bright the wallpaper is behind the clock (once per
// wallpaper, from a 32 x 18 copy) and lays a soft shade over the top of the
// screen, only as strong as it takes for the text to reach 3.2:1 there, and
// none at all over a dark picture. It falls away slowly below the clock and is
// gone by 72 % of the height, so the rest of the wallpaper keeps its own light. lib/rehearse/wall.py models the
// same rule; tests/ui/clock-ground.qml measures the real picture.
//
//   ClockGround { anchors.fill: parent; source: wall.source; ink: view.tint; base: 0.22; face: clockFace }
import QtQuick
import qs.config
import "clockPalette.mjs" as ClockPalette

Item {
    id: ground
    property url source
    property color ink: "white"
    property real base: 0.22            // the scrim already over the whole wallpaper
    property real want: 3.5             // large text needs 3:1; over it, for the blur's unevenness
    readonly property real most: 0.62   // never darker than this: past it the wallpaper is gone
    property Item face: null
    property int edge: Qt.TopEdge
    property rect area: Qt.rect(0, 0, 0, 0)
    readonly property real below: ground.edge === Qt.BottomEdge ? 1 - zone.y : zone.y + zone.height
    readonly property real reach: Math.max(0.72, Math.min(1, below + 0.15))
    readonly property alias full: band.full
    readonly property rect zone: {
        if (width <= 0 || height <= 0) return Qt.rect(0.33, 0.10, 0.34, 0.20);
        if (area.width > 0) return Qt.rect(area.x / width, area.y / height, area.width / width, area.height / height);
        if (!face) return Qt.rect(0.33, 0.10, 0.34, 0.20);
        const w = Math.min(width, face.width + 2 * Theme.s5);
        return Qt.rect((width - w) / 2 / width, Theme.lockClockTop - 0.01, w / width, Math.min(1, face.height / height + 0.02));
    }
    onZoneChanged: sample()
    // How bright it gets behind the clock (0-1, sRGB; what 95 % of the zone is under), and the shade for it.
    property bool active: true
    property real bright: 0
    property real dim: 0
    property color mood: "black"
    property var sampledData: null
    property string sampledSource: ""
    property string pendingSource: ""
    readonly property var sampledPixels: sampledData
    readonly property size probeSize: Qt.size(64, 36)
    property real shade: ClockPalette.shadeFor(Theme.luminance(Qt.rgba(ink.r, ink.g, ink.b, 1)), bright, base, most, want)
    Behavior on shade { enabled: ground.active; NumberAnimation { duration: Theme.colorMs } }

    function sample() {
        if (!sampledData) return;
        const z = ground.zone;
        const w = 32, h = 18;
        const x0 = Math.floor(z.x * w), y0 = Math.floor(z.y * h);
        const rw = Math.max(1, Math.ceil(z.width * w)), rh = Math.max(1, Math.ceil(z.height * h));
        const px = [];
        for (let y = y0; y < Math.min(h, y0 + rh); y++) {
            for (let x = x0; x < Math.min(w, x0 + rw); x++) {
                const i = (y * w + x) * 4;
                px.push(sampledData[i], sampledData[i + 1], sampledData[i + 2], sampledData[i + 3]);
            }
        }
        const stats = ClockPalette.zoneStats(px);
        ground.bright = stats.bright;
        ground.dim = stats.dim;
        ground.mood = Qt.rgba(stats.mood.r, stats.mood.g, stats.mood.b, 1);
    }
    function take() {
        const src = String(ground.source);
        if (!src) {
            pendingSource = "";
            sampledSource = "";
            sampledData = null;
            ground.bright = 0;
            ground.dim = 0;
            ground.mood = "black";
            return;
        }
        if (sampledSource === src && sampledData) {
            pendingSource = "";
            sample();
            return;
        }
        if (!ground.active) {
            pendingSource = "";
            return;
        }
        sampledData = null;
        sampledSource = "";
        pendingSource = src;
    }

    Rectangle {
        id: band
        width: parent.width
        height: Math.round(parent.height * ground.reach)
        y: ground.edge === Qt.BottomEdge ? parent.height - height : 0
        rotation: ground.edge === Qt.BottomEdge ? 180 : 0
        visible: ground.shade > 0.005
        readonly property real full: Math.max(0.44, Math.min(0.95, (ground.below + 0.03) / ground.reach))
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, ground.shade) }
            GradientStop { position: band.full; color: Qt.rgba(0, 0, 0, ground.shade) }
            GradientStop { position: band.full + (1 - band.full) / 2; color: Qt.rgba(0, 0, 0, ground.shade * 0.4) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0) }
        }
    }

    Loader {
        id: probeLoader
        width: 32; height: 18
        active: ground.active && ground.pendingSource !== ""
        sourceComponent: Canvas {
            id: probe
            width: 32; height: 18
            opacity: 0
            renderStrategy: Canvas.Immediate
            property string held: ""
            function begin() {
                const src = ground.pendingSource;
                if (held && held !== src) unloadImage(held);
                held = src;
                if (!src) return;
                if (isImageLoaded(src)) requestPaint(); else loadImage(src, ground.probeSize);
            }
            Connections { target: ground; function onPendingSourceChanged() { probe.begin(); } }
            onImageLoaded: requestPaint()
            onPaint: {
                if (!held || !isImageLoaded(held)) return;
                const ctx = getContext("2d");
                ctx.drawImage(held, 0, 0, width, height);
                const data = ctx.getImageData(0, 0, width, height).data;
                const done = held;
                unloadImage(held);
                held = "";
                ground.sampledData = data;
                ground.sampledSource = done;
                if (ground.pendingSource === done) ground.pendingSource = "";
                ground.sample();
            }
            Component.onCompleted: begin()
            Component.onDestruction: if (held) unloadImage(held)
        }
    }
    onActiveChanged: take()
    onSourceChanged: take()
    Component.onCompleted: take()
}
