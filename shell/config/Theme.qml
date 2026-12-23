pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "dictationPalette.mjs" as DictationPalette

Singleton {
    id: root
    readonly property bool contrast: Settings.highContrast
    readonly property real textScale: Math.max(1, Math.min(2, Settings.textScale || 1))
    function pixelRatio(item) {
        return item.Window.window?.devicePixelRatio || item.Screen.devicePixelRatio || 1;
    }
    function sp(n) { return Math.round(n * textScale); }
    readonly property color glassTint: Qt.rgba(0.067, 0.067, 0.078, Settings.reduceTransparency ? 1 : contrast ? 0.94 : 0.74)
    readonly property color glassTintThick: Qt.rgba(0.067, 0.067, 0.078, Settings.reduceTransparency ? 1 : contrast ? 0.96 : 0.78)
    readonly property color glassTintElevated: Qt.rgba(0.067, 0.067, 0.078, Settings.reduceTransparency ? 1 : contrast ? 0.97 : 0.82)
    readonly property color glassIsland: Qt.rgba(0.02, 0.02, 0.027, Settings.reduceTransparency ? 1 : contrast ? 0.98 : 0.86)
    readonly property color satelliteFill: Qt.rgba(0, 0, 0, Settings.reduceTransparency ? 1 : 0.94)
    readonly property color notchGlassMid: Qt.rgba(0.024, 0.024, 0.031, Settings.reduceTransparency ? 1 : contrast ? 0.97 : 0.80)
    readonly property color notchGlassBottom: Qt.rgba(0.035, 0.035, 0.045, Settings.reduceTransparency ? 1 : contrast ? 0.96 : 0.79)
    readonly property color platter: Qt.rgba(1, 1, 1, 0.15)
    readonly property color platterDim: Qt.rgba(1, 1, 1, 0.08)
    readonly property color track: Qt.rgba(1, 1, 1, 0.18)
    readonly property color fill: Qt.rgba(1, 1, 1, 0.96)
    readonly property color fillDim: Qt.rgba(1, 1, 1, 0.32)
    readonly property color pill: Qt.rgba(1, 1, 1, 0.12)
    readonly property color pillHover: Qt.rgba(1, 1, 1, 0.22)
    readonly property color rowHover: Qt.rgba(1, 1, 1, 0.06)
    readonly property color ghostHover: Qt.rgba(1, 1, 1, 0.1)
    readonly property color tileRest: Qt.rgba(1, 1, 1, 0.065)
    readonly property color tileHover: Qt.rgba(1, 1, 1, 0.1)
    readonly property color card: Qt.rgba(1, 1, 1, 0.05)
    readonly property color cardEdge: Qt.rgba(1, 1, 1, contrast ? 0.22 : 0.05)
    readonly property color cardDrop: Qt.rgba(0, 0, 0, 0.5)
    readonly property color glassBlack: "#111114"
    readonly property color glassSolid: "#1c1c1f"
    readonly property color menuEdge: Qt.rgba(1, 1, 1, contrast ? 0.3 : 0.12)
    readonly property color cutout: "#000000"
    readonly property color desktop: "#0b0b0f"
    readonly property color knob: "#3a3a3c"
    readonly property color knobHover: "#4a4a4e"
    readonly property color chip: Qt.rgba(0.11, 0.11, 0.12, 1)
    readonly property int statRingSize: 40
    readonly property int cardRingSize: 44
    readonly property var brandTint: ({ claude: "#d97757", antigravity: "#8c7bd1", opencode: "#5b9bbd",
                                        cursor: "#8b8b8b", openai: "#e8e8ea", grok: "#b8b8bc", googlegemini: "#7aa2f7",
                                        kimi: "#6d8cff", qwen: "#7f6cf0", devin: "#38bdf8", kiro: "#9046ff" })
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
    readonly property color clockInk: Qt.rgba(1, 0.98, 0.95, 0.95)
    readonly property var seriesInk: [accent, textSecondary, textTertiary, wash(4)]
    function brandWash(c) {
        const k = Qt.color(c);
        if (contrast || k.hslHue < 0) return Qt.rgba(1, 1, 1, contrast ? 0 : tintBrand * 0.6);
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
    readonly property int tLockInitial: 36
    readonly property int tLockName: 21
    readonly property int tLockBody: 17
    readonly property int tLockLine: tTitle3
    readonly property real lockClockTop: 0.11
    readonly property int lockClockGap: s1
    readonly property int lockLineTop: s5
    readonly property real lockChipGap: 0.4
    readonly property real clockLead: 0.05
    readonly property real lockSmallWant: 4.5
    readonly property real saverClockScale: 1.3
    readonly property real lockHintAlpha: 0.85
    readonly property int lockPillW: 320
    readonly property int tagMaxW: 200
    function lockTint(accent) { return Qt.tint(Qt.rgba(1, 1, 1, 0.9), Qt.alpha(accent, 0.35)); }
    function lockClockSize(screenH) { return Math.min(tLockClock, Math.floor(screenH * 0.2 / textScale)); }
    readonly property int glyphS: 16
    readonly property int glyphM: 18
    readonly property int glyphL: 22
    readonly property int glyphXL: 28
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
    readonly property color focusRing: Qt.rgba(1, 1, 1, contrast ? 0.92 : 0.6)
    readonly property int focusRingW: 2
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

    readonly property color textPrimary: Qt.rgba(1, 1, 1, 0.96)
    readonly property color textSecondary: Qt.rgba(1, 1, 1, contrast ? 0.88 : 0.72)
    readonly property color textTertiary: Qt.rgba(1, 1, 1, contrast ? 0.74 : 0.60)
    readonly property color textDim: Qt.rgba(1, 1, 1, contrast ? 0.76 : 0.60)
    readonly property color textDisabled: Qt.rgba(1, 1, 1, contrast ? 0.56 : 0.38)
    readonly property real leadRead: 1.5

    readonly property color red: "#ff453a"
    readonly property color orange: "#ff9f0a"
    readonly property color yellow: "#ffd60a"
    readonly property color green: "#30d158"
    readonly property color blue: "#0a84ff"
    readonly property color blueFill: "#0071e3"
    readonly property color redFill: "#d72621"
    readonly property color positive: green
    readonly property color caution: orange
    readonly property color critical: red
    readonly property color focus: "#bf5af2"
    readonly property color purple: focus
    readonly property color indigo: "#5e5ce6"
    readonly property color gray: "#8e8e93"
    readonly property color cyan: "#64d2ff"
    readonly property color pink: "#ff375f"
    readonly property color brown: "#ac8e68"
    readonly property color mint: "#66d4cf"
    readonly property color activityWorking: DictationPalette.oklchHex(contrast ? 0.9 : 0.812, 0.127, 232)
    readonly property color activityDone: DictationPalette.oklchHex(contrast ? 0.9 : 0.81, 0.161, 151)
    readonly property color activityWarning: DictationPalette.oklchHex(contrast ? 0.92 : 0.825, 0.158, 79)
    readonly property color activityCritical: DictationPalette.oklchHex(contrast ? 0.87 : 0.746, 0.172, 25)
    readonly property color redText: "#ff6961"
    readonly property color tileInk: "#ffffff"
    readonly property var tileTones: contrast ? tileTonesHigh : tileTonesNormal
    readonly property var tileTonesNormal: ({ blue: "#1b84fc", cyan: "#0c92b3", teal: "#07978b", green: "#0b9c3f", amber: "#b67b0b", orange: "#db6204",
        red: "#f1373b", pink: "#ef3e8e", purple: "#bc57f1", indigo: "#7875fe", graphite: "#84858d", ink: "#2c2d35" })
    readonly property var tileTonesHigh: ({ blue: "#0365cb", cyan: "#04718b", teal: "#04746b", green: "#07782f", amber: "#8d5e02", orange: "#aa4b04",
        red: "#cf0522", pink: "#c9046f", purple: "#9b31cd", indigo: "#5c51e0", graphite: "#66676f", ink: "#1b1c21" })
    function tileTone(name) { return tileTones[name] || tileTones.graphite; }
    readonly property var dictation: Object.assign(DictationPalette.dictationPalette(accent, { done: green, warn: yellow, bad: red }), { bar: 3, barGap: 2 })
    readonly property color inkOnLight: glassBlack

    property color accent: blue
    property color accentLive: accent
    Behavior on accentLive { ColorAnimation { duration: root.artMs; easing.type: Easing.OutCubic } }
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
        return Qt.rgba(1, 1, 1, table[i]);
    }
    function edge(step) {
        const table = [0.06, 0.10, 0.15, 0.22, 0.32, 0.45];
        const i = Math.max(0, Math.min(table.length - 1, Math.round(step)));
        return Qt.rgba(1, 1, 1, table[i]);
    }
    function materialSpec(level) {
        if (level === "thin") return { tint: Qt.rgba(0.067, 0.067, 0.078, contrast ? 0.88 : 0.44), rim: edge(0), sheen: 0.14, darkRing: 0.45 };
        if (level === "thick") return { tint: glassTintThick, rim: edge(1), sheen: 0.18, darkRing: 0.58 };
        if (level === "elevated") return { tint: glassTintElevated, rim: edge(1), sheen: 0.20, darkRing: 0.62 };
        if (level === "island") return { tint: glassIsland, rim: edge(1), sheen: 0.10, darkRing: 0.70 };
        if (level === "menu") return { tint: glassIsland, rim: edge(1), sheen: 0.12, darkRing: 0.62 };
        if (level === "solid") return { tint: glassSolid, rim: edge(1), sheen: 0.0, darkRing: 0.65 };
        return { tint: glassTint, rim: edge(0), sheen: 0.20, darkRing: 0.55 };
    }
    function plated(plate, frost) {
        const a = frost + plate * (1 - frost);
        if (a <= 0) return Qt.rgba(0, 0, 0, 0);
        const mix = ch => (frost + plate * (1 - frost) * ch) / a;
        return Qt.rgba(mix(glassBlack.r), mix(glassBlack.g), mix(glassBlack.b), a);
    }
    function contrastInk(c) {
        const y = luminance(c);
        return (y + 0.05) / 0.05 >= 1.05 / (y + 0.05) ? "#000000" : "#ffffff";
    }
    function fillFor(c) {
        c = Qt.color(c);
        if (contrastRatio("#ffffff", c) >= 4.5) return c;
        let lo = 0.08, hi = c.hslLightness;
        const h = c.hslHue < 0 ? 0 : c.hslHue;
        for (let i = 0; i < 8; i++) {
            const mid = (lo + hi) * 0.5;
            if (contrastRatio("#ffffff", Qt.hsla(h, c.hslSaturation, mid, 1)) >= 4.5) lo = mid;
            else hi = mid;
        }
        return Qt.hsla(h, c.hslSaturation, lo, 1);
    }
    readonly property color accentFill: fillFor(accent)
    readonly property color raisedGround: "#2c2c2e"
    function textFor(c) {
        c = Qt.color(c);
        if (contrastRatio(c, raisedGround) >= 4.5) return c;
        let lo = c.hslLightness, hi = 0.96;
        const h = c.hslHue < 0 ? 0 : c.hslHue;
        for (let i = 0; i < 8; i++) {
            const mid = (lo + hi) * 0.5;
            if (contrastRatio(Qt.hsla(h, c.hslSaturation, mid, 1), raisedGround) >= 4.5) hi = mid;
            else lo = mid;
        }
        return Qt.hsla(h, c.hslSaturation, hi, 1);
    }
    readonly property color accentText: textFor(accent)
    readonly property color onAccent: contrastInk(accent)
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
        for (const k of ["accent", "accentSoft", "themeBg", "themeFg", "wallInk"])
            if (c[k] !== undefined && !Qt.colorEqual(root[k], c[k])) { root[k] = c[k]; n++; }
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
    readonly property int spinMs: 750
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
    readonly property int cardInMs: 300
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
    readonly property int copiedMs: 1600
    readonly property int panelPollMs: 5000
    readonly property int panelFirstPollMs: 1000
    readonly property int panelForgetMs: 60000

    readonly property bool inGreeter: (Quickshell.env("KUWAI_GREETER_USER") || "") !== ""
    readonly property bool reduceMotion: prefs.reduceMotion || envReduce || (hyprStill && !inGreeter)
    readonly property bool userReduce: prefs.reduceMotion
    readonly property bool envReduce: Quickshell.env("KUWAI_REDUCE_MOTION") === "1"
    property bool hyprStill: false
    property int hyprRounding: 25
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
    readonly property var springModerate: ({ stiffness: 3329, damping: 115, exitMs: 120 })
    readonly property var springSlow: ({ stiffness: 1069, damping: 57.5, exitMs: 160 })
    readonly property var springFill: ({ stiffness: 70, damping: 15 })
    readonly property var springLand: ({ stiffness: 300, damping: 22.5 })
    readonly property var surfaceIn: ({ stiffness: 300, damping: 27.7 })
    readonly property var surfaceOut: ({ stiffness: 560, damping: 47.3 })
    readonly property var surfaceKeyIn: ({ stiffness: 560, damping: 47.3 })
    readonly property var surfaceKeyOut: ({ stiffness: 900, damping: 60 })
    readonly property int springWatchMs: 90
    readonly property int springStallMs: 85
    readonly property int springGiveUpMs: 2000
    readonly property int launcherCapsMs: 10 * 60 * 1000

    readonly property int toastWidth: 368
    readonly property int stackGap: 14
    readonly property int stackVisible: 3
    readonly property real stackScaleStep: 0.05
    readonly property int sinkMs: 500
    readonly property int stackMs: durSlow
    readonly property var easeCss: [0.25, 0.1, 0.25, 1, 1, 1]
    readonly property var easeOutCss: [0, 0, 0.58, 1, 1, 1]
    readonly property int swipeThreshold: 45
    readonly property real swipeVelocity: 0.11
    readonly property real swipeFlick: 0.5
    readonly property int swipeOutMs: durBase
    readonly property int unmountMs: durBase
    function swipeDamp(d) {
        const damped = d / (1.5 + Math.abs(d) / 20);
        return Math.abs(damped) < Math.abs(d) ? damped : d;
    }

    readonly property int barGap: 6
    readonly property real kuuTiltThink: -8
    readonly property real kuuTiltWave: 4
    readonly property real kuuTiltSpan: 8
    readonly property real kuuScaleRest: 0.94
    readonly property real kuuScaleSpan: 0.06
    readonly property real kuuLeanFlight: -12
    readonly property real kuuLeanDrift: 13
    readonly property real kuuScaleFlight: 0.09
}
