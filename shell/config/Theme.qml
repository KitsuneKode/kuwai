pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "dictationPalette.mjs" as DictationPalette
import "agentRegistry.mjs" as AgentRegistry
import "appearance.mjs" as Appearance
import "feel.mjs" as Feel
import "pull.mjs" as Pull

Singleton {
    id: root
    readonly property bool contrast: Settings.highContrast
    readonly property bool solid: contrast || Settings.reduceTransparency
    readonly property real textScale: Math.max(1, Math.min(2, Settings.textScale || 1))
    function pixelRatio(item) {
        const window = item.Window.window;
        return window ? window.devicePixelRatio || item.Screen.devicePixelRatio || 1 : 1;
    }
    function sp(n) { return Math.round(n * textScale); }
    readonly property bool wantsLight: !inGreeter && Appearance.wantsLight(Settings.appearance, daylight)
    readonly property bool light: wantsLight && !covered
    readonly property string lookAppearance: lookFile.text().trim() === "light" ? "light" : "dark"
    readonly property FileView lookFile: FileView { path: root.inGreeter ? "" : Paths.stateHome + "/kuwai/look/appearance"; blockLoading: true; printErrors: false }
    property bool daylight: lookAppearance === "light"
    property bool covered: false
    property bool awake: false
    property real day: 0
    readonly property real inkDay: Appearance.inkTurn(day)
    property NumberAnimation dayTurn: NumberAnimation { target: root; property: "day"; duration: root.dayTurnMs; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeSine }
    onWantsLightChanged: turnDay(awake)
    onCoveredChanged: turnDay(false)
    Component.onCompleted: { turnDay(false); Qt.callLater(() => { root.turnDay(false); root.awake = true; }); }
    function turnDay(calm) {
        dayTurn.stop();
        const to = wantsLight && !covered ? 1 : 0;
        if (!calm || reduceMotion) { day = to; return; }
        dayTurn.to = to;
        dayTurn.start();
    }
    function blend(night, noon, t) {
        if (t <= 0) return night;
        if (t >= 1) return noon;
        const a = Qt.color(night), b = Qt.color(noon);
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t);
    }
    function both(night, noon) { return blend(night, noon, day); }
    function inked(night, noon) { return blend(night, noon, inkDay); }
    function night(c) { return contrast ? Appearance.nightInk(c) : c; }
    function legible(c) { return !light && day <= 0 ? night(c) : both(night(c), Appearance.dayInk(c, contrast)); }
    function lively(c) {
        if (Qt.color(c).a < 1) return c;
        const own = contrast ? Appearance.nightInk(c, 3) : c;
        return !light && day <= 0 ? own : both(own, Appearance.dayFill(c, contrast));
    }
    function shadow(a) { return Qt.rgba(0, 0, 0, a * (1 - day * 0.62)); }
    function well(a) { return Qt.rgba(0, 0, 0, a * (1 - day * 0.86)); }
    function scrim(a) { return Qt.rgba(0, 0, 0, a * (1 - day * 0.6)); }
    function ink(a) { return inked(Qt.rgba(1, 1, 1, a), Qt.rgba(0, 0, 0, a <= 0.32 ? a * 0.7 : a * 0.92)); }
    function sheet(night, grey) {
        const c = Qt.color(night), a = solid && c.a > 0.8 ? 1 : c.a;
        return both(Qt.rgba(c.r, c.g, c.b, a), Qt.rgba(grey || 0.98, grey || 0.98, grey || 0.98, a));
    }
    function plate(a) { return Qt.alpha(glassBlack, solid && a > 0 ? 1 : a); }
    function pictureShade(a) { return Qt.rgba(0, 0, 0, a); }
    readonly property color white: "#ffffff"
    readonly property color pictureInk: Qt.rgba(1, 1, 1, 0.96)
    readonly property color pictureInkSoft: Qt.rgba(1, 1, 1, contrast ? 0.94 : 0.72)
    readonly property color pictureChip: Qt.rgba(0.11, 0.11, 0.12, 1)
    readonly property color pictureEdge: Qt.rgba(1, 1, 1, 0.1)
    readonly property color pictureWell: inked(Qt.rgba(0.11, 0.11, 0.12, 0), pictureChip)
    readonly property color pictureTag: Qt.rgba(0.08, 0.08, 0.1, 0.9)
    readonly property color cutoutSoft: both(Qt.rgba(0, 0, 0, 0.5), Qt.rgba(1, 1, 1, 0.8))
    readonly property color fillPlain: inked("#ffffff", "#000000")
    readonly property color kuuInk: "#111114"
    readonly property color fillInk: inked(inkOnLight, white)
    readonly property color cardTop: inked(Qt.rgba(1, 1, 1, 0.06), Qt.rgba(1, 1, 1, 0.62))
    readonly property color cardFoot: inked(Qt.rgba(1, 1, 1, 0.03), Qt.rgba(1, 1, 1, 0.62))
    readonly property color raised: inked(Qt.rgba(1, 1, 1, 0.1), "#ffffff")
    readonly property color raisedLit: inked(Qt.rgba(1, 1, 1, 0.2), "#f1f1f1")
    readonly property color raisedSide: both(Qt.rgba(0, 0, 0, 0.42), "#d2d2d2")
    readonly property color raisedDrop: both(Qt.rgba(0, 0, 0, 0.5), "#d2d2d2")
    readonly property color thumb: inked(Qt.rgba(1, 1, 1, 0.14), "#ffffff")
    readonly property color trough: inked(Qt.rgba(1, 1, 1, 0.06), Qt.rgba(0, 0, 0, 0.065))
    readonly property color switchRest: contrast ? track : inked(Qt.rgba(1, 1, 1, 0.1), Qt.rgba(0, 0, 0, 0.16))
    readonly property color switchOn: contrast ? both("#0b9c3f", "#07782f") : lively(green)
    readonly property color switchOff: contrast ? track : wash(3)
    readonly property color chosenEdge: contrast ? focusRing : both(Qt.rgba(1, 1, 1, 0), Qt.rgba(0, 0, 0, 0))
    readonly property color switchKnob: both(Qt.rgba(1, 1, 1, 0.96), "#ffffff")
    readonly property real pillFoot: 0.78 + day * 0.19
    readonly property real pillRing: 0.36 - day * 0.24
    function tint(c, a) { return Qt.alpha(lively(c), a * (1 - day * 0.36)); }
    function gloss(step) { return Qt.rgba(1, 1, 1, [0.03, 0.06, 0.10, 0.14, 0.20, 0.28][step]); }
    function glossLine(step) { return Qt.rgba(1, 1, 1, [0.06, 0.10, 0.15, 0.22, 0.32, 0.45][step]); }
    function mark(url) { return light ? Appearance.dayMark(String(url || "")) : url || ""; }
    function markup(html) {
        const h = light ? Appearance.dayMarkup(html) : html;
        return h.indexOf("<a ") < 0 ? h : "<style>a{color:" + Qt.color(accentText) + "}</style>" + h;
    }
    readonly property color notchFill: both(Qt.rgba(0, 0, 0, solid ? 1 : 0.94), Qt.rgba(0.97, 0.97, 0.97, solid ? 1 : 0.95))
    readonly property color floatFill: both(Qt.rgba(0, 0, 0, solid ? 1 : 0.9), Qt.rgba(0.97, 0.97, 0.97, solid ? 1 : 0.92))
    readonly property color rimLight: inked("#ffffff", Qt.rgba(0, 0, 0, 0.42))
    readonly property color sheenLine: inked(Qt.rgba(1, 1, 1, contrast ? 0.16 : 0.07), Qt.rgba(1, 1, 1, 0.9))
    readonly property color glassTint: both(Qt.rgba(0.067, 0.067, 0.078, solid ? 1 : 0.74), Qt.rgba(0.965, 0.965, 0.965, solid ? 1 : 0.92))
    readonly property color glassTintThick: both(Qt.rgba(0.067, 0.067, 0.078, solid ? 1 : 0.78), Qt.rgba(0.965, 0.965, 0.965, solid ? 1 : 0.93))
    readonly property color glassTintElevated: both(Qt.rgba(0.067, 0.067, 0.078, solid ? 1 : 0.82), Qt.rgba(0.97, 0.97, 0.97, solid ? 1 : 0.93))
    readonly property color glassIsland: both(Qt.rgba(0.02, 0.02, 0.027, solid ? 1 : 0.86), Qt.rgba(0.97, 0.97, 0.97, solid ? 1 : 0.92))
    readonly property color satelliteFill: both(Qt.rgba(0, 0, 0, solid ? 1 : 0.94), Qt.rgba(0.97, 0.97, 0.97, solid ? 1 : 0.95))
    readonly property color notchGlassMid: both(Qt.rgba(0.024, 0.024, 0.031, solid ? 1 : 0.80), Qt.rgba(0.965, 0.965, 0.965, solid ? 1 : 0.93))
    readonly property color notchGlassBottom: both(Qt.rgba(0.035, 0.035, 0.045, solid ? 1 : 0.79), Qt.rgba(0.955, 0.955, 0.955, solid ? 1 : 0.93))
    readonly property color platter: inked(Qt.rgba(1, 1, 1, 0.15), Qt.rgba(0, 0, 0, 0.08))
    readonly property color platterDim: inked(Qt.rgba(1, 1, 1, 0.08), Qt.rgba(0, 0, 0, 0.05))
    readonly property color track: inked(Qt.rgba(1, 1, 1, contrast ? 0.46 : 0.18), Qt.rgba(0, 0, 0, contrast ? 0.5 : 0.13))
    readonly property color fill: inked(Qt.rgba(1, 1, 1, 0.96), Qt.rgba(0, 0, 0, 0.84))
    readonly property color fillDim: inked(Qt.rgba(1, 1, 1, 0.32), Qt.rgba(0, 0, 0, 0.3))
    readonly property color pill: inked(Qt.rgba(1, 1, 1, 0.12), Qt.rgba(0, 0, 0, 0.07))
    readonly property color pillHover: inked(Qt.rgba(1, 1, 1, 0.22), Qt.rgba(0, 0, 0, 0.13))
    readonly property color rowHover: inked(Qt.rgba(1, 1, 1, 0.06), Qt.rgba(0, 0, 0, 0.05))
    readonly property color ghostHover: inked(Qt.rgba(1, 1, 1, 0.1), Qt.rgba(0, 0, 0, 0.07))
    readonly property color tileRest: inked(Qt.rgba(1, 1, 1, 0.065), Qt.rgba(0, 0, 0, 0.05))
    readonly property color tileHover: inked(Qt.rgba(1, 1, 1, 0.1), Qt.rgba(0, 0, 0, 0.085))
    readonly property color card: inked(Qt.rgba(1, 1, 1, 0.05), Qt.rgba(1, 1, 1, 0.62))
    readonly property color cardEdge: inked(Qt.rgba(1, 1, 1, contrast ? 0.5 : 0.05), Qt.rgba(0, 0, 0, contrast ? 0.54 : 0.07))
    readonly property color cardDrop: both(Qt.rgba(0, 0, 0, 0.5), Qt.rgba(0, 0, 0, 0.05))
    readonly property color glassBlack: both("#111114", "#f4f4f4")
    readonly property color glassSolid: both(contrast ? "#111114" : "#1c1c1f", "#fafafa")
    readonly property color badgeGround: both("#111114", "#ffffff")
    readonly property color menuEdge: inked(Qt.rgba(1, 1, 1, contrast ? 0.56 : 0.12), Qt.rgba(0, 0, 0, contrast ? 0.6 : 0.12))
    readonly property color cutout: both("#000000", "#f6f6f6")
    readonly property color desktop: "#0b0b0f"
    readonly property color knob: both("#3a3a3c", "#dcdcdc")
    readonly property color knobHover: both("#4a4a4e", "#d0d0d0")
    readonly property color chip: both(Qt.rgba(0.11, 0.11, 0.12, 1), contrast ? "#f2f2f2" : "#e8e8e8")
    readonly property int statRingSize: 40
    readonly property int markRingSize: statRingSize / 2
    readonly property int cardRingSize: 44
    readonly property var brandColor: AgentRegistry.tints()
    readonly property var brandTint: {
        if (!light && day <= 0 && !contrast) return brandColor;
        const out = {};
        for (const k in brandColor) out[k] = legible(brandColor[k]);
        return out;
    }
    readonly property color loginAccent: "#fc2e64"
    readonly property real tintChip: 0.16
    readonly property real tintNotice: 0.12
    readonly property real tintAsk: 0.05
    readonly property real tintBrand: 0.05
    readonly property real edgeAsk: 0.32
    readonly property real chartTop: 0.95
    readonly property real chartBottom: 0.6
    readonly property real chartVeil: 0.1
    readonly property real chartStroke: 2
    readonly property color clockInk: inked(Qt.rgba(1, 0.98, 0.95, 0.95), Qt.rgba(0, 0, 0, 0.88))
    readonly property var seriesInk: [accent, textSecondary, textTertiary, wash(4)]
    function brandWash(c) {
        const k = Qt.color(c);
        if (contrast || k.hslHue < 0) return inked(Qt.rgba(1, 1, 1, contrast ? 0 : tintBrand * 0.6), Qt.rgba(0, 0, 0, 0));
        return Qt.hsla(k.hslHue, k.hslSaturation * 0.6, k.hslLightness, tintBrand);
    }

    readonly property int tCaption: 11
    readonly property int tFootnote: 12
    readonly property int tSub: 13
    readonly property int tBody: 14
    readonly property int tCallout: 15
    readonly property int tHeadline: 16
    readonly property int tTitle3: 19
    readonly property int tTitle2: 22
    readonly property int tTitle1: 26
    readonly property int tClock: 26
    readonly property int tTimer: 44
    readonly property int timerRing: 92
    readonly property int tLockClock: 150
    readonly property int tLockDate: 26
    readonly property int tLockHeadline: 34
    readonly property int tFarewellTitle: tLockHeadline
    readonly property int tLockBody: 17
    readonly property int tLockLine: tTitle3
    readonly property int lockClockGap: s1
    readonly property real lockChipGap: 0.4
    readonly property real lockSmallWant: contrast ? 7 : 4.5
    readonly property real lockHintAlpha: contrast ? 1 : 0.85
    readonly property int lockPillW: 320
    readonly property real lockEntryFoot: 0.08
    readonly property real lockDateRoom: sp(tLockDate * 1.9) + s2
    readonly property int tagMaxW: 200
    function lockTint(accent) { return Qt.tint(Qt.rgba(1, 1, 1, 0.9), Qt.alpha(accent, 0.35)); }
    readonly property int glyphS: 16
    readonly property int glyphM: 18
    readonly property int glyphL: 22
    readonly property int glyphXL: 28
    readonly property int emptyArt: 88
    readonly property int glyphPlay: 32
    readonly property int batteryH: 14
    readonly property int batteryMomentH: 16
    readonly property int batteryCardH: 16
    readonly property real batteryAspect: 2.15
    readonly property real batteryRound: 0.3
    readonly property real batteryNubW: 0.15
    readonly property real batteryNubH: 0.36
    readonly property real batteryNubGap: 0.08
    readonly property real batteryTrack: 0.3
    readonly property real batteryTrackOverPicture: 0.68
    readonly property real batteryNub: 0.45
    readonly property real batteryNumeral: 0.8
    readonly property real batteryBolt: 0.86
    readonly property real batteryBoltIn: 0.72
    readonly property real batteryBoltGap: 0.2
    readonly property real batteryPlug: 0.82
    readonly property int recordDot: 10
    readonly property real recordDim: 0.5
    readonly property int rowInset: 10
    readonly property int rowMark: 30
    readonly property int dockMark: 36
    readonly property int assignMark: 56
    readonly property int rowGap: 12
    readonly property real tileCorner: 0.36
    readonly property real tileGlyph: 0.7
    readonly property real tileLine: 0.62
    readonly property real tileLetter: 0.54
    readonly property int rowMin: 46
    readonly property int r1: 8
    readonly property int r2: 12
    readonly property int r3: 16
    readonly property int r4: 22
    readonly property int rNotch: 14
    readonly property int rIsland: 30
    readonly property color focusRing: inked(Qt.rgba(1, 1, 1, contrast ? 0.92 : 0.6), Qt.rgba(0, 0, 0, contrast ? 0.92 : 0.5))
    readonly property int focusRingW: contrast ? 3 : 2
    readonly property int focusRingGap: 3
    readonly property int panelS: 460
    readonly property int panelM: 640
    readonly property int panelL: 800
    readonly property int cardW: panelS
    readonly property int cardWNarrow: panelS - 40
    readonly property int panelXL: 980
    readonly property int panelMaxH: 600
    readonly property int s1: 4
    readonly property int s2: 8
    readonly property int s3: 12
    readonly property int s4: 16
    readonly property int s5: 24
    readonly property int hitMin: 24

    readonly property color textPrimary: inked(Qt.rgba(1, 1, 1, 0.96), Qt.rgba(0, 0, 0, contrast ? 1 : 0.88))
    readonly property color textSecondary: inked(Qt.rgba(1, 1, 1, contrast ? 0.94 : 0.72), Qt.rgba(0, 0, 0, contrast ? 0.92 : 0.70))
    readonly property color textTertiary: inked(Qt.rgba(1, 1, 1, contrast ? 0.88 : 0.60), Qt.rgba(0, 0, 0, contrast ? 0.84 : 0.60))
    readonly property color textDim: inked(Qt.rgba(1, 1, 1, contrast ? 0.88 : 0.60), Qt.rgba(0, 0, 0, contrast ? 0.84 : 0.60))
    readonly property color textDisabled: inked(Qt.rgba(1, 1, 1, contrast ? 0.62 : 0.38), Qt.rgba(0, 0, 0, contrast ? 0.62 : 0.38))
    readonly property real leadRead: 1.5

    readonly property color red: both(night("#ff453a"), contrast ? "#a00006" : "#c2000a")
    readonly property color orange: both(night("#ff9f0a"), contrast ? "#7f3500" : "#a04500")
    readonly property color yellow: both(night("#ffd60a"), contrast ? "#684600" : "#885d00")
    readonly property color green: both(night("#30d158"), contrast ? "#00591c" : "#007026")
    readonly property color blue: both(night(nightBlue), contrast ? "#004a96" : "#0064c5")
    readonly property color nightBlue: "#0a84ff"
    readonly property color blueFill: contrast ? "#0055ab" : "#0071e3"
    readonly property color redFill: contrast ? "#a8100c" : "#d72621"
    readonly property color positive: green
    readonly property color caution: orange
    readonly property color critical: red
    readonly property color focus: both(night("#bf5af2"), contrast ? "#7a1ba6" : "#9930ca")
    readonly property color purple: focus
    readonly property color indigo: both(night("#5e5ce6"), contrast ? "#3f38b4" : "#5652dc")
    readonly property color gray: both(night("#8e8e93"), contrast ? "#4d4c51" : "#66656a")
    readonly property color cyan: both(night("#64d2ff"), contrast ? "#00536e" : "#006e90")
    readonly property color pink: both(night("#ff375f"), contrast ? "#9d0030" : "#cb0040")
    readonly property color brown: both(night("#ac8e68"), contrast ? "#5f472b" : "#7d603c")
    readonly property color mint: both(night("#66d4cf"), contrast ? "#005653" : "#00726e")
    readonly property color activityWorking: both(DictationPalette.oklchHex(contrast ? 0.9 : 0.812, 0.127, 232), Appearance.dayInk(DictationPalette.oklchHex(0.6, 0.127, 232), contrast))
    readonly property color activityDone: both(DictationPalette.oklchHex(contrast ? 0.9 : 0.81, 0.161, 151), Appearance.dayInk(DictationPalette.oklchHex(0.6, 0.161, 151), contrast))
    readonly property color activityWarning: both(DictationPalette.oklchHex(contrast ? 0.92 : 0.825, 0.158, 79), Appearance.dayInk(DictationPalette.oklchHex(0.6, 0.17, 52), contrast))
    readonly property color activityCritical: both(DictationPalette.oklchHex(contrast ? 0.87 : 0.746, 0.172, 25), Appearance.dayInk(DictationPalette.oklchHex(0.6, 0.2, 25), contrast))
    readonly property color redText: both(night("#ff6961"), contrast ? "#980f16" : "#c02b2c")
    readonly property color tileInk: "#ffffff"
    readonly property var tileTones: contrast ? tileTonesHigh : tileTonesNormal
    readonly property var tileTonesNormal: ({ blue: "#1b84fc", cyan: "#0c92b3", teal: "#07978b", green: "#0b9c3f", amber: "#b67b0b", orange: "#db6204",
        red: "#f1373b", pink: "#ef3e8e", purple: "#bc57f1", indigo: "#7875fe", graphite: "#84858d", ink: "#2c2d35" })
    readonly property var tileTonesHigh: ({ blue: "#0365cb", cyan: "#04718b", teal: "#04746b", green: "#07782f", amber: "#8d5e02", orange: "#aa4b04",
        red: "#cf0522", pink: "#c9046f", purple: "#9b31cd", indigo: "#5c51e0", graphite: "#66676f", ink: "#1b1c21" })
    function tileTone(name) { return tileTones[name] || tileTones.graphite; }
    readonly property var dictationGlow: Object.assign(DictationPalette.dictationPalette(accentSeed, { done: "#30d158", warn: "#ffd60a", bad: "#ff453a" }), { bar: 3, barGap: 2 })
    readonly property var dictation: {
        if (!light && day <= 0 && !contrast) return dictationGlow;
        const out = { bar: dictationGlow.bar, barGap: dictationGlow.barGap };
        for (const k of ["listening", "writing", "private", "done", "warn", "bad"]) out[k] = String(legible(dictationGlow[k]));
        return out;
    }
    readonly property color inkOnLight: "#111114"

    property color accentSeed: nightBlue
    readonly property color accentDay: Appearance.dayInk(accentSeed, contrast)
    readonly property color accent: Qt.colorEqual(accentSeed, nightBlue) ? blue : both(night(accentSeed), accentDay)
    property color accentGlide: accentSeed
    Behavior on accentGlide { ColorAnimation { duration: root.artMs; easing.type: Easing.OutCubic } }
    readonly property color accentLive: legible(accentGlide)
    property color accentSoft: Qt.rgba(0.04, 0.52, 1, 0.5)
    function luminance(c) {
        function linear(v) { return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b);
    }
    function contrastRatio(a, b) {
        const la = luminance(Qt.color(a)), lb = luminance(Qt.color(b));
        return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
    }
    function inkOnFill(tone) {
        const c = Qt.color(tone);
        if (light || contrast) return contrastRatio(c, inkOnLight) > contrastRatio(c, tileInk) ? inkOnLight : tileInk;
        if (Qt.colorEqual(c, yellow) || Qt.colorEqual(c, green) || Qt.colorEqual(c, orange)) return inkOnLight;
        if (Qt.colorEqual(c, blue) || Qt.colorEqual(c, red)
            || Qt.colorEqual(c, purple) || Qt.colorEqual(c, indigo) || Qt.colorEqual(c, pink)) return textPrimary;
        return contrastRatio(c, inkOnLight) > contrastRatio(c, textPrimary) ? inkOnLight : textPrimary;
    }
    function inkFor(surfaces, target) {
        const list = Array.isArray(surfaces) && surfaces.length ? surfaces : [themeBg];
        const minW = Math.min.apply(null, list.map(s => contrastRatio("#ffffff", s)));
        const minB = Math.min.apply(null, list.map(s => contrastRatio("#000000", s)));
        return minB >= minW ? "#000000" : "#ffffff";
    }
    function wash(step) {
        const table = [0.03, 0.06, 0.10, 0.14, 0.20, 0.28];
        const i = Math.max(0, Math.min(table.length - 1, Math.round(step)));
        return inked(Qt.rgba(1, 1, 1, table[i]), Qt.rgba(0, 0, 0, dayWash[i]));
    }
    readonly property var dayWash: [0.025, 0.045, 0.07, 0.10, 0.14, 0.20]
    readonly property var dayEdge: contrast ? [0.5, 0.54, 0.58, 0.64, 0.74, 0.84] : [0.06, 0.09, 0.13, 0.19, 0.28, 0.42]
    function edge(step) {
        const table = contrast ? [0.46, 0.5, 0.54, 0.6, 0.7, 0.8] : [0.06, 0.10, 0.15, 0.22, 0.32, 0.45];
        const i = Math.max(0, Math.min(table.length - 1, Math.round(step)));
        return inked(Qt.rgba(1, 1, 1, table[i]), Qt.rgba(0, 0, 0, dayEdge[i]));
    }
    function materialSpec(level) {
        const spec = (tint, rim, sheen, darkRing) => ({ tint: tint, rim: rim, sheen: contrast ? 0 : sheen * (1 - day * 0.5), darkRing: Appearance.between(darkRing, contrast ? 0.4 : 0.08, day), shade: 0.12 * (1 - day) });
        if (level === "thin") return spec(both(Qt.rgba(0.067, 0.067, 0.078, solid ? 1 : 0.44), Qt.rgba(0.965, 0.965, 0.965, solid ? 1 : 0.92)), edge(0), 0.14, 0.45);
        if (level === "thick") return spec(glassTintThick, edge(1), 0.18, 0.58);
        if (level === "elevated") return spec(glassTintElevated, edge(1), 0.20, 0.62);
        if (level === "island") return spec(glassIsland, edge(1), 0.10, 0.70);
        if (level === "menu") return spec(glassIsland, edge(1), 0.12, 0.62);
        if (level === "solid") return spec(glassSolid, edge(1), 0.0, 0.65);
        return spec(glassTint, edge(0), 0.20, 0.55);
    }
    function plated(plate, frost) {
        if (solid) return glassSolid;
        const a = frost + plate * (1 - frost);
        if (a <= 0) return Qt.rgba(0, 0, 0, 0);
        const mix = ch => (frost + plate * (1 - frost) * ch) / a;
        return Qt.rgba(mix(glassBlack.r), mix(glassBlack.g), mix(glassBlack.b), a);
    }
    function contrastInk(c) {
        const y = luminance(c);
        if (1.05 / (y + 0.05) >= textWant) return "#ffffff";
        return (y + 0.05) / 0.05 >= 1.05 / (y + 0.05) ? "#000000" : "#ffffff";
    }
    function inkOver(c) { return Qt.alpha(contrastInk(Qt.color(c)), contrast ? 1 : 0.72); }
    readonly property real textWant: contrast ? 7 : 4.5
    function fillFor(c) {
        c = Qt.color(c);
        if (contrastRatio("#ffffff", c) >= textWant) return c;
        let lo = 0.08, hi = c.hslLightness;
        const h = c.hslHue < 0 ? 0 : c.hslHue;
        for (let i = 0; i < 8; i++) {
            const mid = (lo + hi) * 0.5;
            if (contrastRatio("#ffffff", Qt.hsla(h, c.hslSaturation, mid, 1)) >= textWant) lo = mid;
            else hi = mid;
        }
        return Qt.hsla(h, c.hslSaturation, lo, 1);
    }
    readonly property color accentFill: fillFor(accentSeed)
    readonly property color raisedGround: both(contrast ? "#1c1c1e" : "#2c2c2e", contrast ? "#f2f2f2" : "#ececec")
    readonly property color popGround: both("#2c2c2e", "#ffffff")
    function textFor(c) {
        c = Qt.color(c);
        if (contrastRatio(c, raisedGround) >= textWant) return c;
        if (light) return Appearance.dayInk(c, contrast);
        let lo = c.hslLightness, hi = 0.96;
        const h = c.hslHue < 0 ? 0 : c.hslHue;
        for (let i = 0; i < 8; i++) {
            const mid = (lo + hi) * 0.5;
            if (contrastRatio(Qt.hsla(h, c.hslSaturation, mid, 1), raisedGround) >= textWant) hi = mid;
            else lo = mid;
        }
        return Qt.hsla(h, c.hslSaturation, hi, 1);
    }
    readonly property color accentText: textFor(accent)
    readonly property color accentInk: inked("#000000", contrastInk(accentDay))
    readonly property color onDanger: contrastInk(red)
    property color themeBg: "#16161d"
    property color themeFg: "#ffffff"
    property var palette: []
    property int colorMode: 0
    property string themeName: ""
    readonly property string hydeThemes: Quickshell.env("HOME") + "/.config/hyde/themes/"
    readonly property string kuwaiLookPath: Paths.stateHome + "/kuwai/look/current/palette.json"
    property real wallTopLuma: 0.1
    property color wallInk: "#ffffff"

    function vivid(c) {
        c = Qt.color(c);
        const h = c.hslHue, s = c.hslSaturation, l = c.hslLightness;
        if (h < 0 || s < 0.12) return Qt.hsla(0, 0, Math.max(0.62, Math.min(0.8, l)), 1);
        return Qt.hsla(h, Math.max(0.62, s), Math.max(0.62, Math.min(0.74, l)), 1);
    }
    function parseDcol(text) {
        const v = {};
        for (const l of text.split("\n")) {
            const m = l.match(/^dcol_([a-z0-9]+)="([0-9A-Fa-f]{6})"$/);
            if (m) v[m[1]] = "#" + m[2];
        }
        return v;
    }
    function fromDcol(v) {
        if (!v.pry1 && !v["1xa7"]) return null;
        const c = { palette: ["pry1", "pry2", "1xa7", "2xa7", "3xa7", "4xa7"].filter(k => v[k]).map(k => v[k]) };
        if (v["1xa7"]) c.accent = vivid(v["1xa7"]);
        if (v["1xa5"]) c.accentSoft = Qt.color(v["1xa5"]);
        if (v.pry1) c.themeBg = Qt.color(v.pry1);
        if (v.txt1) c.themeFg = Qt.color(v.txt1);
        return c;
    }
    function fromKitty(text) {
        const v = {};
        for (const l of text.split("\n")) {
            const p = l.trim().split(/\s+/);
            if (p.length >= 2 && /^#[0-9A-Fa-f]{6}$/.test(p[1])) v[p[0]] = p[1];
        }
        const tab = v.active_tab_background;
        const pick = (tab && tab.toLowerCase() !== (v.background || "").toLowerCase() && tab.toLowerCase() !== (v.foreground || "").toLowerCase()) ? tab : v.color4;
        if (!pick) return null;
        const c4 = Qt.color(pick);
        const c = { accent: vivid(pick), accentSoft: Qt.rgba(c4.r, c4.g, c4.b, 0.5),
                    palette: ["background", "color1", "color3", "color2", "color6", "color4", "color5"].filter(k => v[k]).map(k => v[k]) };
        if (v.background) c.themeBg = Qt.color(v.background);
        if (v.foreground) c.themeFg = Qt.color(v.foreground);
        return c;
    }
    function fromKuwaiLook(text) {
        try {
            const d = JSON.parse(text);
            if (!d || d.schema !== 1 || !d.role || !d.role.accent) return null;
            const m = d.mode || "dark";
            const c = { accent: m === "light" ? vivid(d.role.accent) : Qt.color(d.role.accent),
                        colorMode: m === "theme" ? 0 : m === "auto" ? 1 : m === "light" ? 3 : 2,
                        kind: d.source && d.source.kind ? String(d.source.kind) : "" };
            if (d.role.accentSoft) c.accentSoft = Qt.color(d.role.accentSoft);
            if (d.role.bg) c.themeBg = Qt.color(d.role.bg);
            if (d.role.fg) c.themeFg = Qt.color(d.role.fg);
            if (Array.isArray(d.swatches) && d.swatches.length > 0) c.palette = d.swatches;
            if (d.source && d.source.name) c.themeName = String(d.source.name);
            if (d.wall && typeof d.wall.topLuma === "number") c.wallTopLuma = d.wall.topLuma;
            if (d.wall && d.wall.ink) c.wallInk = Qt.color(d.wall.ink);
            return c;
        } catch (e) {
            return null;
        }
    }
    function reloadLook() {
        kuwaiPalette.reload();
    }
    function colours() {
        const look = kuwaiPalette.loaded ? fromKuwaiLook(kuwaiPalette.text()) : null;
        if (look && !(colorMode === 0 && themeName && look.kind === "wallpaper")) return look;
        if (colorMode === 0 && themeName) {
            const dcol = themeDcol.loaded ? fromDcol(parseDcol(themeDcol.text())) : null;
            if (dcol) return dcol;
            const kitty = themeKitty.loaded ? fromKitty(themeKitty.text()) : null;
            if (kitty) return kitty;
        }
        return wallDcol.loaded ? fromDcol(parseDcol(wallDcol.text())) : null;
    }
    function commit(c) {
        if (!c) return 0;
        let n = 0;
        for (const k of ["accent", "accentSoft", "themeBg", "themeFg", "wallInk"]) {
            const role = k === "accent" ? "accentSeed" : k;
            if (c[k] !== undefined && !Qt.colorEqual(root[role], c[k])) { root[role] = c[k]; n++; }
        }
        for (const k of ["themeName", "colorMode", "wallTopLuma"])
            if (c[k] !== undefined && root[k] !== c[k]) { root[k] = c[k]; n++; }
        if (c.palette && JSON.stringify(c.palette) !== JSON.stringify(root.palette)) { root.palette = c.palette; n++; }
        return n;
    }
    property bool coloured: false
    property bool recolorHeld: false
    property bool recolorDirty: false
    function recolor() {
        if (!root.coloured) root.commit(root.colours());
        if (root.recolorHeld) { root.recolorDirty = true; return; }
        root.recolorSettle.restart();
    }
    function holdRecolor(on) {
        root.recolorHeld = !!on;
        if (root.recolorHeld) {
            if (root.recolorSettle.running) { root.recolorSettle.stop(); root.recolorDirty = true; }
            return;
        }
        if (root.recolorDirty) {
            root.recolorDirty = false;
            root.coloured = true;
            root.commit(root.colours());
        }
    }
    function flushRecolor() {
        root.recolorHeld = false;
        if (!root.recolorDirty && !root.recolorSettle.running) return 0;
        root.recolorDirty = false;
        root.recolorSettle.stop();
        root.coloured = true;
        return root.commit(root.colours());
    }
    property Timer recolorSettle: Timer { interval: root.recolorMs; onTriggered: { root.coloured = true; root.commit(root.colours()); } }
    FileView {
        id: kuwaiPalette
        property bool loaded: false
        path: root.kuwaiLookPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { loaded = true; root.recolor(); }
        onLoadFailed: { loaded = false; root.recolor(); }
    }
    FileView {
        path: Quickshell.env("HOME") + "/.local/state/hyde/staterc"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const t = text();
            const m = t.match(/^enableWallDcol="?(\d)"?/m);
            const n = t.match(/^HYDE_THEME="?([^"\n]+)"?/m);
            root.colorMode = m ? parseInt(m[1]) : 0;
            root.themeName = n ? n[1] : "";
            root.recolor();
        }
    }
    FileView {
        id: themeDcol
        property bool loaded: false
        path: root.themeName ? root.hydeThemes + root.themeName + "/theme.dcol" : ""
        printErrors: false
        onPathChanged: loaded = false
        onLoaded: { loaded = true; root.recolor(); }
        onLoadFailed: { loaded = false; root.recolor(); }
    }
    FileView {
        id: themeKitty
        property bool loaded: false
        path: root.themeName ? root.hydeThemes + root.themeName + "/kitty.theme" : ""
        printErrors: false
        onPathChanged: loaded = false
        onLoaded: { loaded = true; root.recolor(); }
        onLoadFailed: { loaded = false; root.recolor(); }
    }
    FileView {
        id: wallDcol
        property bool loaded: false
        path: Quickshell.env("HOME") + "/.cache/hyde/wall.dcol"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { loaded = true; root.recolor(); }
    }

    readonly property var installedFonts: Fonts.installedFonts
    readonly property int minScreen: 320
    function screenSize(screen, axis, fallback) {
        const v = screen ? screen[axis] : NaN;
        return Number.isFinite(v) && v >= minScreen ? v : fallback;
    }
    function hasFont(name) { return Fonts.hasFont(name); }
    readonly property bool hasSf: Fonts.hasSf
    readonly property string interFamily: Fonts.interFamily
    readonly property string fontKind: Fonts.profile
    readonly property string systemFamily: Fonts.systemFamily
    readonly property int wRegular: 400
    readonly property int wMedium: 510
    readonly property int wSemibold: 590
    readonly property int wBold: 700

    readonly property string fontText: Fonts.textFamily()
    readonly property string fontDisplay: Fonts.displayFamily()
    readonly property string fontCompact: Fonts.compactFamily()
    function textFamily(weight) { return Fonts.textFamily(weight); }
    function displayFamily(weight) { return Fonts.displayFamily(weight); }
    function roundedFamily(weight) { return Fonts.roundedFamily(weight); }
    function compactFamily(weight) { return Fonts.compactFamily(weight); }
    function compactRoundedFamily(weight) { return Fonts.compactRoundedFamily(weight); }
    readonly property bool roundedFace: fontKind === "sf-rounded" && Fonts.hasSfRounded
    readonly property string fontRounded: Fonts.roundedFamily(wSemibold)
    readonly property string fontUi: fontText
    readonly property string fontGlyph: "Symbols Nerd Font"
    readonly property string fontMono: Fonts.mono
    readonly property bool fontOpszAxis: fontKind === "inter" && fontDisplay === fontText

    readonly property var trakSizes: Fonts.sfTrackSizes
    readonly property var trakPro: Fonts.sfTrackPro
    readonly property var trakRounded: Fonts.sfTrackRounded
    function tracking(px, rounded, compact) { return Fonts.tracking(px, rounded, compact); }
    function opszFor(px) {
        if (fontKind === "inter") return px < 20 ? 14 : px < 25 ? 22 : 32;
        return px < 20 ? 17 : px < 25 ? 22 : 28;
    }
    readonly property var noAxes: ({})
    function axesFor(px) { return fontOpszAxis ? { "opsz": opszFor(px) } : noAxes; }
    function axesWeight(px, w) { return fontOpszAxis ? { "opsz": opszFor(px), "wght": w } : noAxes; }
    readonly property var featTabular: ({ "tnum": 1 })
    readonly property var featOpen: ({ "ss01": 1 })
    readonly property var featOpenTabular: ({ "ss01": 1, "tnum": 1 })
    readonly property var noFeatures: ({})
    readonly property var featCode: ({ "liga": 0, "calt": 0, "dlig": 0 })
    function numeralFeatures(rounded, tabular) {
        if (rounded && fontKind === "inter") return tabular ? featOpenTabular : featOpen;
        return tabular ? featTabular : noFeatures;
    }

    readonly property var easeOut: [0.23, 1, 0.32, 1, 1, 1]
    readonly property var easeInOut: [0.77, 0, 0.175, 1, 1, 1]
    readonly property var easeDrawer: [0.32, 0.72, 0, 1, 1, 1]
    readonly property var easeSine: [0.37, 0, 0.63, 1, 1, 1]
    readonly property var easeLinear: [0, 0, 1, 1, 1, 1]
    readonly property var easeIn: [0.55, 0.085, 0.68, 0.53, 1, 1]
    function innerRadius(outer, inset) { return Math.max(4, Math.round(outer - inset)); }
    readonly property int durInstant: 80
    readonly property int durExit: 100
    readonly property int durFast: 140
    readonly property int durBase: 200
    readonly property int durSettle: 260
    readonly property int durSlow: 400
    readonly property int durGentle: 700
    readonly property real pressScale: reduceMotion ? 1 : 0.97
    readonly property real pressScaleRow: reduceMotion ? 1 : 0.985
    readonly property real pressScaleSmall: reduceMotion ? 1 : 0.96
    readonly property real pressScaleHold: reduceMotion ? 1 : 0.92
    readonly property int pressMs: durFast
    readonly property int pressReleaseMs: durBase
    readonly property int enterMs: durBase
    readonly property int exitMs: durFast
    readonly property int glideMs: durFast
    readonly property int reflowMs: durBase
    readonly property int colorMs: durFast
    readonly property int hoverMs: durInstant
    readonly property int recolorMs: durSettle
    readonly property int artMs: durSlow
    readonly property int dayTurnMs: durSlow
    readonly property int spinMs: 750
    readonly property int appearanceReassertMs: 4000
    readonly property int stepMs: 600
    readonly property int stepEvery: 3000
    property int step: 0
    property int stepUsers: 0
    property Timer stepClock: Timer { interval: root.stepEvery; repeat: true; running: root.stepUsers > 0 && !root.reduceMotion; onTriggered: root.step++ }
    readonly property int quickMs: durFast
    readonly property int microMs: durFast
    readonly property int pulseMs: 520
    readonly property int breatheMs: durGentle
    readonly property int hoverLeaveMs: 300
    readonly property int tipMs: 450
    readonly property int trayAnswerMs: 600
    readonly property int shimmerMs: 1300
    readonly property int hudInMs: durBase
    readonly property int hudOutMs: durFast
    readonly property int cardRiseMs: 260
    readonly property int ringDrawMs: 480
    readonly property int swingMs: durGentle
    readonly property int breathOutMs: 1100
    readonly property int wallRevealMs: 1100
    readonly property int wallCutMs: 1400
    readonly property int wallSweepMs: 1000
    readonly property int wallFlutedMs: 1200
    readonly property int wallFadeMs: 120
    readonly property int handoffMs: 30
    readonly property var staggerSteps: [40, 30, 20]
    function staggerAt(i) {
        let t = 0;
        for (let k = 0; k < Math.min(i, staggerSteps.length); k++) t += staggerSteps[k];
        return t;
    }
    readonly property int settleMs: durSettle
    readonly property int kickMs: durInstant
    readonly property int bumpBackMs: 300
    readonly property int flashFadeMs: 900
    readonly property int morphMs: 560
    readonly property int morphSmallMs: 320
    readonly property int holdMs: Settings.holdDuration || 800
    readonly property int controlMin: Settings.largerTargets ? s5 + s4 : 0
    readonly property int holdShortMs: 350
    readonly property int caretBlinkMs: 530
    readonly property int meterFrameMs: 66
    readonly property int peakFollowMs: 60
    readonly property int peakFallMs: 1600
    readonly property int waveSettleMs: 380
    readonly property int menuInMs: durFast
    readonly property int menuOutMs: durExit
    readonly property int ambientFadeMs: 600
    readonly property int saverStillAfterMs: 10 * 60 * 1000
    readonly property int cardPingMs: 450
    readonly property int cardSettleMs: 320
    readonly property int cardLevelMs: 600
    readonly property int cardGoWaitMs: 260
    readonly property int cardUnlinkMs: 420
    readonly property int unlockLeadMs: 40
    readonly property int unlockMs: reduceMotion ? durInstant : 440
    readonly property int lockEnterMs: 460
    readonly property int markNewsMs: 4000
    readonly property int lockPeekMs: 7000
    readonly property int unlockReleaseMs: (reduceMotion ? 0 : unlockLeadMs) + unlockMs + 20
    readonly property int shackleWaitMs: 380
    readonly property int shackleShutMs: 260
    readonly property int shackleOpenWaitMs: 0
    readonly property int shackleOpenMs: 220
    readonly property int idleDimMs: 14000
    readonly property int lockClaimMs: 6000
    readonly property int greetStepMs: 420
    readonly property int greetWallMs: 1400
    readonly property int greetClockMs: 560
    readonly property int greetOutMs: 380
    readonly property int loginRevealMs: 720
    readonly property int greetRippleMs: 900
    readonly property int greetCausticIdleMs: 60000
    readonly property int farewellMarkMs: 900
    readonly property int farewellHoldMs: 250
    readonly property int farewellOutMs: 420
    readonly property int chargeFillMs: 900
    readonly property int chargeHoldMs: 500
    readonly property int chargeRingDelayMs: 120
    readonly property int chargeRingGapMs: 220
    readonly property int saverZoomMs: 40000
    readonly property int saverMoveMs: 6000
    readonly property int saverFrameMs: 66
    readonly property int saverLongFadeMs: 5000
    readonly property int saverVeilInMs: 900
    readonly property int saverVeilOutMs: 220
    readonly property int saverPhotoFadeMs: 4000
    readonly property int saverPulseMs: 3200
    readonly property real saverLongDim: 0.5
    readonly property int duskMeteorWaitMs: 14000
    readonly property int duskMeteorInMs: 180
    readonly property int duskMeteorMs: 900
    readonly property int duskMeteorRestMs: 9000
    readonly property int duskLightWaitMs: 2000
    readonly property int duskLightOnMs: 600
    readonly property int duskLightStayMs: 12000
    readonly property int duskLightOffMs: 900
    readonly property int duskStarSize: 5
    readonly property var duskPalette: ({
        sky: ["#0b1030", "#202862", "#4a3a7a", "#a35a82", "#f0937a", "#ffc98c"],
        star: "#fff6e8", halo: "#fff0d8", moonTop: "#fffaf0", moonBottom: "#f6dcc0",
        clouds: ["#e9b8c8", "#d9a0b8", "#c8b8e8"], meteor: "#fffbe8",
        farHills: "#6a4a7e", midHills: "#3d2c5a", town: "#2a1f42", ground: "#160f26", window: "#ffd38a"
    })
    readonly property int borealisSwayMs: 26000
    readonly property int borealisPulseMs: 15000
    readonly property int borealisRays: 110
    readonly property int borealisStarSize: 4
    readonly property real borealisFallbackHue: 0.45
    readonly property real borealisMinSat: 0.62
    readonly property var borealisPalette: ({
        sky: ["#02050a", "#05101a", "#0a1f2a"], star: "#e8f4ff",
        farRidge: "#07141c", ridge: "#030a0f", rim: "#10303c"
    })
    readonly property int undoMs: 6000
    readonly property int askGuardMs: 700
    readonly property int voiceRiseMs: 90
    readonly property int voiceFallMs: 340
    readonly property int copiedMs: 1600
    readonly property int answerMs: 3000
    readonly property int panelPollMs: 5000
    readonly property int panelFirstPollMs: 1000
    readonly property int panelForgetMs: 60000

    readonly property bool inGreeter: (Quickshell.env("KUWAI_GREETER_USER") || "") !== ""
    readonly property bool reduceMotion: prefs.reduceMotion || envReduce || (hyprStill && !inGreeter)
    readonly property bool userReduce: prefs.reduceMotion
    readonly property bool envReduce: Quickshell.env("KUWAI_REDUCE_MOTION") === "1"
    property bool hyprStill: false
    property int hyprRounding: 25
    readonly property string cornersWanted: Settings.windowCorners
    onCornersWantedChanged: if (!stillProbe.running) stillProbe.running = true
    property int hyprBorder: 3
    function setReduceMotion(on) { prefs.reduceMotion = on; }
    Process {
        id: stillProbe
        running: true
        command: ["sh", "-c", 'hyprctl getoption animations:enabled -j; printf "\\036"; hyprctl getoption decoration:rounding -j; printf "\\036"; hyprctl getoption general:border_size -j']
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.split("\x1e");
                try { root.hyprStill = JSON.parse(parts[0]).int === 0; } catch (e) {}
                try { const r = JSON.parse(parts[1]).int; if (r >= 0) root.hyprRounding = r; } catch (e) {}
                try { const b = JSON.parse(parts[2]).int; if (b >= 0) root.hyprBorder = b; } catch (e) {}
            }
        }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) { if (event.name === "configreloaded" && !stillProbe.running) stillProbe.running = true; }
    }
    FileView {
        path: Paths.stateHome + "/kuwai/prefs.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onAdapterUpdated: writeAdapter()
        onLoadFailed: error => { if (error === FileViewError.FileNotFound) writeAdapter(); }
        JsonAdapter {
            id: prefs
            property bool reduceMotion: false
        }
    }

    readonly property var springFast: ({ stiffness: 13300, damping: 231, exitMs: 60 })
    readonly property var springModerate: Feel.tuned({ stiffness: 3329, damping: 115, exitMs: 120 }, Settings.motionFeel)
    readonly property var springSlow: Feel.tuned({ stiffness: 1069, damping: 57.5, exitMs: 160 }, Settings.motionFeel)
    readonly property var springFill: ({ stiffness: 70, damping: 15 })
    readonly property var springLand: Feel.tuned({ stiffness: 300, damping: 22.5 }, Settings.motionFeel)
    readonly property var surfaceIn: Feel.tuned({ stiffness: 300, damping: 27.7 }, Settings.motionFeel)
    readonly property var surfaceOut: Feel.tuned({ stiffness: 560, damping: 47.3 }, Settings.motionFeel, true)
    readonly property var surfaceKeyIn: Feel.tuned({ stiffness: 900, damping: 60 }, Settings.motionFeel)
    readonly property var surfaceKeyOut: Feel.tuned({ stiffness: 1000, damping: 63.2 }, Settings.motionFeel, true)
    readonly property int springWatchMs: 90
    readonly property int springStallMs: 85
    readonly property int springGiveUpMs: 2000
    readonly property int launcherCapsMs: 10 * 60 * 1000

    readonly property int toastWidth: 368
    readonly property int stackGap: 14
    readonly property int stackVisible: 3
    readonly property real stackScaleStep: 0.05
    readonly property var easeOutCss: [0, 0, 0.58, 1, 1, 1]
    readonly property int toastGuardMs: 600
    readonly property int toastLingerMs: copiedMs
    readonly property int swipeThreshold: 45
    readonly property real swipeShort: swipeThreshold * 0.65
    readonly property real swipeVelocity: 0.11
    readonly property real swipeFlick: 0.5
    readonly property int swipeOutMs: durBase
    function swipeDamp(d) { return Pull.resist(d); }

    readonly property int barGap: 6
    readonly property int kuuPillW: 66
    readonly property int kuuPillH: 34
    readonly property int stopGraceMs: 1500
    readonly property real kuuTiltThink: -8
    readonly property real kuuTiltWave: 4
    readonly property real kuuTiltSpan: 8
    readonly property real kuuScaleRest: 0.94
    readonly property real kuuScaleSpan: 0.06
    readonly property real kuuLeanFlight: -12
    readonly property real kuuLeanDrift: 13
    readonly property real kuuScaleFlight: 0.09
}
