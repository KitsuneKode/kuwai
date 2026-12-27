pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool sharing: true
    property string appearance: "dark"
    readonly property bool light: appearance === "light" || (appearance === "auto" && daylight.text().trim() === "light")
    FileView {
        id: daylight
        path: (Quickshell.env("XDG_STATE_HOME") || root.home + "/.local/state") + "/kuwai/look/appearance"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }
    readonly property color redText: light ? (contrast ? "#980f16" : "#c02b2c") : (contrast ? red : "#ff6961")
    readonly property bool contrast: prefsContrast
    readonly property color glassTint: Qt.rgba(light ? 0.97 : 0.067, light ? 0.97 : 0.067, light ? 0.97 : 0.078, contrast ? 1 : light ? 0.96 : 0.74)
    readonly property color glassIsland: Qt.rgba(light ? 0.97 : 0.02, light ? 0.97 : 0.02, light ? 0.97 : 0.027, contrast ? 1 : light ? 0.96 : 0.86)
    readonly property color notchFill: Qt.rgba(light ? 0.97 : 0, light ? 0.97 : 0, light ? 0.97 : 0, contrast ? 1 : light ? 0.96 : 0.94)
    readonly property color pill: Qt.rgba(light ? 0 : 1, light ? 0 : 1, light ? 0 : 1, 0.12)
    readonly property color pillHover: Qt.rgba(light ? 0 : 1, light ? 0 : 1, light ? 0 : 1, 0.22)
    readonly property color textPrimary: Qt.rgba(light ? 0 : 1, light ? 0 : 1, light ? 0 : 1, 0.96)
    readonly property color textSecondary: Qt.rgba(light ? 0 : 1, light ? 0 : 1, light ? 0 : 1, contrast ? 0.94 : 0.72)
    readonly property color textTertiary: Qt.rgba(light ? 0 : 1, light ? 0 : 1, light ? 0 : 1, contrast ? 0.88 : 0.56)
    readonly property color red: contrast ? "#ff9e91" : "#ff453a"
    readonly property color orange: light ? "#804000" : contrast ? "#ffa42a" : "#ff9f0a"
    readonly property color green: light ? "#006b32" : contrast ? "#32d359" : "#30d158"
    readonly property color blue: "#0a84ff"
    readonly property color blueFill: contrast ? "#0055ab" : "#0071e3"
    readonly property color redFill: contrast ? "#a8100c" : "#d72621"
    readonly property color surfaceDark: "#0b0b0d"
    readonly property color glassRim0: Qt.rgba(1, 1, 1, 0.20)
    readonly property color glassRim1: Qt.rgba(1, 1, 1, 0.10)
    readonly property color glassRim2: Qt.rgba(1, 1, 1, 0.03)
    readonly property color glassRim3: Qt.rgba(1, 1, 1, 0.0)
    readonly property color glassBorder: Qt.rgba(1, 1, 1, 0.07)
    readonly property color notchGlassMid: Qt.rgba(light ? 0.97 : 0.024, light ? 0.97 : 0.024, light ? 0.97 : 0.031, contrast ? 1 : light ? 0.96 : 0.80)
    readonly property color notchGlassBottom: Qt.rgba(light ? 0.97 : 0.035, light ? 0.97 : 0.035, light ? 0.97 : 0.045, contrast ? 1 : light ? 0.96 : 0.79)

    readonly property int panelMaxH: 600
    readonly property int s1: 4
    readonly property int s2: 8
    readonly property int s3: 12
    readonly property int s4: 16
    readonly property int s5: 20
    readonly property int s6: 24
    readonly property int r1: 8
    readonly property int r2: 12
    readonly property int r3: 18
    readonly property int r4: 26
    readonly property int rNotch: 14
    readonly property color focusRing: Qt.rgba(light ? 0 : 1, light ? 0 : 1, light ? 0 : 1, contrast ? 0.92 : 0.6)
    readonly property int focusRingW: contrast ? 3 : 2
    readonly property int focusRingGap: 3

    readonly property int tCaption: 11
    readonly property int tFootnote: 12
    readonly property int tSub: 13
    readonly property int tBody: 14
    readonly property int tCallout: 15
    readonly property int tHeadline: 16
    readonly property int tTitle3: 19

    function wash(step) {
        const table = [0.03, 0.06, 0.10, 0.14, 0.20, 0.28];
        const i = Math.max(0, Math.min(table.length - 1, Math.round(step)));
        return Qt.rgba(light ? 0 : 1, light ? 0 : 1, light ? 0 : 1, table[i]);
    }
    function edge(step) {
        const table = contrast ? [0.46, 0.5, 0.54, 0.6, 0.7, 0.8] : [0.06, 0.10, 0.15, 0.22, 0.32, 0.45];
        const i = Math.max(0, Math.min(table.length - 1, Math.round(step)));
        return Qt.rgba(light ? 0 : 1, light ? 0 : 1, light ? 0 : 1, table[i]);
    }

    property color accent: blue
    function luminance(c) {
        function linear(v) { return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b);
    }
    function contrastRatio(a, b) {
        const la = luminance(Qt.color(a)), lb = luminance(Qt.color(b));
        return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
    }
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
    function contrastInk(c) {
        const y = luminance(c);
        return (y + 0.05) / 0.05 >= 1.05 / (y + 0.05) ? "#000000" : "#ffffff";
    }
    readonly property color accentFill: fillFor(accent)
    readonly property color accentInk: contrastInk(accent)
    readonly property color onDanger: contrastInk(red)
    property int colorMode: 0
    property string themeName: ""
    readonly property string home: Quickshell.env("HOME")

    function vivid(c) {
        c = Qt.color(c);
        const h = c.hslHue, s = c.hslSaturation, l = c.hslLightness;
        if (h < 0 || s < 0.12) return Qt.hsla(0, 0, Math.max(0.62, Math.min(0.8, l)), 1);
        return Qt.hsla(h, Math.max(0.62, s), Math.max(0.62, Math.min(0.74, l)), 1);
    }
    function dcolAccent(text) {
        const m = text.match(/^dcol_1xa7="([0-9A-Fa-f]{6})"$/m);
        return m ? "#" + m[1] : "";
    }
    function kittyAccent(text) {
        const v = {};
        for (const l of text.split("\n")) {
            const p = l.trim().split(/\s+/);
            if (p.length >= 2 && /^#[0-9A-Fa-f]{6}$/.test(p[1])) v[p[0]] = p[1];
        }
        const tab = v.active_tab_background;
        const pick = (tab && tab.toLowerCase() !== (v.background || "").toLowerCase() && tab.toLowerCase() !== (v.foreground || "").toLowerCase()) ? tab : v.color4;
        return pick || "";
    }
    function lookInfo(text) {
        try {
            const d = JSON.parse(text);
            if (!d || d.schema !== 1 || !d.role || typeof d.role.accent !== "string" || !/^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$/.test(d.role.accent)) return null;
            return {
                accent: d.mode === "light" ? vivid(d.role.accent) : Qt.color(d.role.accent),
                kind: d.source && d.source.kind ? String(d.source.kind) : ""
            };
        } catch (e) {
            return null;
        }
    }
    function recolor() {
        const look = kuwaiLook.ok ? lookInfo(kuwaiLook.text()) : null;
        if (look && !(colorMode === 0 && themeName && look.kind === "wallpaper")) { accent = look.accent; return; }
        let a = "";
        if (colorMode === 0 && themeName) {
            if (themeDcol.ok) a = dcolAccent(themeDcol.text());
            if (!a && themeKitty.ok) a = kittyAccent(themeKitty.text());
        }
        if (!a && wallDcol.ok) a = dcolAccent(wallDcol.text());
        if (a) accent = vivid(a);
    }
    function reloadColors() {
        kuwaiLookState.reload();
        kuwaiLook.reload();
        statercFile.reload();
        if (themeDcol.path !== "") themeDcol.reload();
        if (themeKitty.path !== "") themeKitty.reload();
        wallDcol.reload();
        prefsFile.reload();
        stateFile.reload();
    }
    FileView {
        id: statercFile
        path: root.home + "/.local/state/hyde/staterc"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const t = text();
            const m = t.match(/^enableWallDcol="?(\d)"?/m);
            const n = t.match(/^HYDE_THEME="?([^"\n]+)"?/m);
            const rawTheme = n ? n[1].trim() : "";
            root.colorMode = m ? parseInt(m[1]) : 0;
            const nextTheme = rawTheme && /^[A-Za-z0-9 ._+-]+$/.test(rawTheme) && rawTheme.indexOf("..") < 0 ? rawTheme : "";
            const sameTheme = nextTheme === root.themeName;
            root.themeName = nextTheme;
            if (sameTheme && nextTheme !== "") {
                themeDcol.reload();
                themeKitty.reload();
            }
            root.recolor();
        }
    }
    FileView {
        id: kuwaiLookState
        path: (Quickshell.env("XDG_STATE_HOME") || root.home + "/.local/state") + "/kuwai/look/state.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: kuwaiLook.reload()
    }
    FileView {
        id: kuwaiLook
        property bool ok: false
        path: (Quickshell.env("XDG_STATE_HOME") || root.home + "/.local/state") + "/kuwai/look/current/palette.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { ok = true; root.recolor(); }
        onLoadFailed: { ok = false; root.recolor(); }
    }
    FileView {
        id: themeDcol
        property bool ok: false
        path: root.themeName ? root.home + "/.config/hyde/themes/" + root.themeName + "/theme.dcol" : ""
        printErrors: false
        onPathChanged: ok = false
        onLoaded: { ok = true; root.recolor(); }
        onLoadFailed: { ok = false; root.recolor(); }
    }
    FileView {
        id: themeKitty
        property bool ok: false
        path: root.themeName ? root.home + "/.config/hyde/themes/" + root.themeName + "/kitty.theme" : ""
        printErrors: false
        onPathChanged: ok = false
        onLoaded: { ok = true; root.recolor(); }
        onLoadFailed: { ok = false; root.recolor(); }
    }
    FileView {
        id: wallDcol
        property bool ok: false
        path: root.home + "/.cache/hyde/wall.dcol"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { ok = true; root.recolor(); }
    }

    readonly property bool pinnedRoot: String(Qt.resolvedUrl(".")).indexOf("/usr/local/share/kuwai/shell-auth") >= 0
    readonly property string fontBase: pinnedRoot ? "../assets/fonts/" : "../../shell/assets/fonts/"
    FontLoader { id: geist400; source: Qt.resolvedUrl(root.fontBase + "Geist-Regular.ttf") }
    FontLoader { id: geist500; source: Qt.resolvedUrl(root.fontBase + "Geist-Medium.ttf") }
    FontLoader { id: geist600; source: Qt.resolvedUrl(root.fontBase + "Geist-SemiBold.ttf") }
    FontLoader { id: geist700; source: Qt.resolvedUrl(root.fontBase + "Geist-Bold.ttf") }
    readonly property bool geistReady: geist400.status === FontLoader.Ready
    readonly property var installedFonts: Qt.fontFamilies()
    function hasFont(name) { return installedFonts.indexOf(name) >= 0; }
    readonly property bool hasSf: hasFont("SF Pro Text") && hasFont("SF Pro Display")
    readonly property string interFamily: hasFont("Inter") && hasFont("Inter Display") ? "Inter"
                                        : hasFont("Inter Variable") ? "Inter Variable"
                                        : hasFont("Inter") ? "Inter"
                                        : hasFont("Inter 28pt") ? "Inter 28pt" : ""
    property string prefsFontProfile: ""
    readonly property string fontKind: {
        const env = (Quickshell.env("KUWAI_FONT") || "").toLowerCase();
        const want = ["sf-rounded", "sf", "geist", "inter", "system"].indexOf(env) >= 0 ? env : prefsFontProfile;
        if (want === "system") return "system";
        if (want === "geist" && geistReady) return "geist";
        if (want === "inter" && interFamily) return "inter";
        if ((want === "sf" || want === "sf-rounded") && hasSf) return "sf";
        return hasSf ? "sf" : geistReady ? "geist" : interFamily ? "inter" : "system";
    }
    readonly property string systemFamily: Qt.application.font.family || "sans-serif"
    readonly property string fontText: fontKind === "sf" ? "SF Pro Text" : fontKind === "geist" ? "Kuwai Geist 400" : fontKind === "inter" ? interFamily : systemFamily
    readonly property string fontDisplay: fontKind === "sf" ? "SF Pro Display"
                                        : fontKind === "geist" ? "Kuwai Geist 600"
                                        : fontKind === "inter" && interFamily === "Inter" && hasFont("Inter Display") ? "Inter Display"
                                        : fontKind === "inter" && interFamily === "Inter" && hasFont("Inter 28pt") ? "Inter 28pt"
                                        : fontText
    readonly property bool roundedFace: fontKind === "sf" && hasFont("SF Pro Rounded")
    readonly property string fontRounded: roundedFace ? "SF Pro Rounded" : fontText
    readonly property string fontGlyph: "Symbols Nerd Font"
    readonly property string fontMono: hasFont("SF Mono") ? "SF Mono" : hasFont("Geist Mono") ? "Geist Mono" : hasFont("JetBrains Mono") ? "JetBrains Mono" : "monospace"
    readonly property bool fontOpszAxis: fontKind === "inter" && interFamily === "Inter Variable"
    readonly property int wRegular: 400
    readonly property int wMedium: 510
    readonly property int wSemibold: 590
    readonly property int wBold: 700
    readonly property var trakSizes:   [6, 9, 10, 11, 12, 13, 14, 15, 16, 17, 20, 22, 24, 28, 32, 36, 50, 64, 80]
    readonly property var trakPro:     [82, 38, 24, 12, 0, -12, -22, -32, -40, -52, -46, -24, 6, 28, 26, 21, 14, 7, 0]
    readonly property var trakRounded: [174, 130, 116, 104, 92, 80, 70, 60, 52, 45, 37, 32, 29, 26, 24, 22, 14, 6, 0]
    function tracking(px, rounded) {
        if (fontKind !== "sf") return 0;
        const xs = trakSizes, ys = rounded && roundedFace ? trakRounded : trakPro;
        let v = ys[ys.length - 1];
        if (px <= xs[0]) v = ys[0];
        else for (let k = 1; k < xs.length; k++) {
            if (px <= xs[k]) {
                const t = (px - xs[k - 1]) / (xs[k] - xs[k - 1]);
                v = ys[k - 1] + (ys[k] - ys[k - 1]) * t;
                break;
            }
        }
        return v / 2048 * px;
    }
    function opszFor(px) {
        if (fontKind === "inter") return px < 20 ? 14 : px < 25 ? 22 : 32;
        return px < 20 ? 17 : px < 25 ? 22 : 28;
    }
    readonly property var noAxes: ({})
    function axesFor(px) { return fontOpszAxis ? { "opsz": opszFor(px) } : noAxes; }

    readonly property real textScale: Math.max(1, Math.min(2, prefsTextScale || 1))
    property real prefsTextScale: 1
    function sp(n) { return Math.round(n * textScale); }

    readonly property var easeOut: [0.23, 1, 0.32, 1, 1, 1]
    readonly property var easeInOut: [0.77, 0, 0.175, 1, 1, 1]
    readonly property int pressMs: 140
    readonly property int pressReleaseMs: 200
    readonly property int colorMs: 140
    readonly property int uiMs: 160
    readonly property int hoverMs: 80
    readonly property int settleMs: 260
    readonly property int swipeThreshold: 48
    readonly property int pulseFastMs: 90
    readonly property int pulseFadeMs: 220
    readonly property int shakeStepMs: 65
    readonly property int sweepMs: 620
    readonly property int dotWaveMs: 28
    readonly property int artMs: 400
    readonly property real pressScale: reduceMotion ? 1 : 0.97
    readonly property real pressScaleSmall: reduceMotion ? 1 : 0.96
    readonly property var springFast: ({ stiffness: 13300, damping: 231, exitMs: 60 })
    readonly property var springModerate: ({ stiffness: 3329, damping: 115, exitMs: 120 })
    readonly property var springSlow: ({ stiffness: 1069, damping: 57.5, exitMs: 160 })

    readonly property bool reduceMotion: prefsReduce || Quickshell.env("KUWAI_REDUCE_MOTION") === "1"
    property bool prefsReduce: false
    property bool prefsContrast: false
    property bool trackpadNatural: true
    property bool mouseNatural: false
    FileView {
        id: prefsFile
        path: (Quickshell.env("XDG_STATE_HOME") || root.home + "/.local/state") + "/kuwai/prefs.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text());
                root.appearance = d.appearance || "dark";
                root.prefsReduce = !!d.reduceMotion;
                root.prefsContrast = !!d.highContrast;
                root.prefsFontProfile = typeof d.fontProfile === "string" ? d.fontProfile.toLowerCase() : "";
                const s = Number(d.textScale);
                root.prefsTextScale = Number.isFinite(s) ? s : 1;
            } catch (e) {}
        }
    }
    FileView {
        id: stateFile
        path: (Quickshell.env("XDG_STATE_HOME") || root.home + "/.local/state") + "/kuwai/state"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoadFailed: root.sharing = true
        onLoaded: {
            root.sharing = !/^sharing=0$/m.test(text());
            let nat = "on", mnat = "off";
            for (const line of text().split("\n")) {
                if (line.startsWith("ptr.trackpad-natural=")) nat = line.slice("ptr.trackpad-natural=".length).trim();
                else if (line.startsWith("ptr.mouse-natural=")) mnat = line.slice("ptr.mouse-natural=".length).trim();
            }
            root.trackpadNatural = nat === "on";
            root.mouseNatural = mnat === "on";
        }
    }
}
