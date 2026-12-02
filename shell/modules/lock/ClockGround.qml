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
    readonly property rect zone: {
        if (width <= 0 || height <= 0) return Qt.rect(0.33, 0.10, 0.34, 0.20);
        if (area.width > 0) return Qt.rect(area.x / width, area.y / height, area.width / width, area.height / height);
        if (!face) return Qt.rect(0.33, 0.10, 0.34, 0.20);
        const w = Math.min(width, face.width + 2 * Theme.s5);
        return Qt.rect((width - w) / 2 / width, Theme.lockClockTop - 0.01, w / width, Math.min(1, face.height / height + 0.02));
    }
    onZoneChanged: probe.again()
    // How bright it gets behind the clock (0-1, sRGB; what 95 % of the zone is under), and the shade for it.
    property real bright: 0
    property real shade: {
        const fg = Theme.luminance(Qt.rgba(ink.r, ink.g, ink.b, 1));
        // Find the least total darkening that reaches `want`; the base scrim counts.
        for (let s = base; s <= most + 0.001; s += 0.02) {
            const v = bright * (1 - s), bg = Theme.luminance(Qt.rgba(v, v, v, 1));
            if ((Math.max(fg, bg) + 0.05) / (Math.min(fg, bg) + 0.05) >= want) return Math.max(0, 1 - (1 - s) / (1 - base));
        }
        return 1 - (1 - most) / (1 - base);
    }
    Behavior on shade { NumberAnimation { duration: Theme.colorMs } }

    Rectangle {
        id: band
        width: parent.width
        height: Math.round(parent.height * 0.72)
        y: ground.edge === Qt.BottomEdge ? parent.height - height : 0
        rotation: ground.edge === Qt.BottomEdge ? 180 : 0
        visible: ground.shade > 0.005
        readonly property real full: Math.max(0.44, Math.min(0.9, ((ground.edge === Qt.BottomEdge ? 1 - ground.zone.y : ground.zone.y + ground.zone.height) + 0.03) / 0.72))
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, ground.shade) }
            GradientStop { position: band.full; color: Qt.rgba(0, 0, 0, ground.shade) }
            GradientStop { position: band.full + (1 - band.full) / 2; color: Qt.rgba(0, 0, 0, ground.shade * 0.4) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0) }
        }
    }

    Canvas {
        id: probe
        width: 32; height: 18
        opacity: 0                       // painted (a hidden canvas is not), never seen
        renderStrategy: Canvas.Immediate
        property string held: ""
        property var sampled: null
        function sample() {
            if (!sampled) return;
            const z = ground.zone;
            const x0 = Math.floor(z.x * width), y0 = Math.floor(z.y * height);
            const rw = Math.max(1, Math.ceil(z.width * width)), rh = Math.max(1, Math.ceil(z.height * height));
            const tones = [];
            for (let y = y0; y < Math.min(height, y0 + rh); y++) {
                for (let x = x0; x < Math.min(width, x0 + rw); x++) {
                    const i = (y * width + x) * 4;
                    tones.push(Math.max(sampled[i], sampled[i + 1], sampled[i + 2]) / 255);
                }
            }
            tones.sort((a, b) => a - b);
            ground.bright = tones.length ? tones[Math.min(tones.length - 1, Math.floor(tones.length * 0.95))] : 0;
        }
        function again() { if (sampled) sample(); else if (held && isImageLoaded(held)) requestPaint(); }
        function take() {
            const src = String(ground.source);
            if (held && held !== src) unloadImage(held);
            held = src;
            sampled = null;
            if (!src) { ground.bright = 0; return; }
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
        Component.onDestruction: if (held) unloadImage(held)
    }
    onSourceChanged: probe.take()
    Component.onCompleted: probe.take()
}
