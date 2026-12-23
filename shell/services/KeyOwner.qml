pragma Singleton

import QtQuick
import Quickshell
import qs.config
import Quickshell.Io
import "sessionContract.mjs" as SessionContract
import "paletteContract.mjs" as PaletteContract

Singleton {
    id: root
    readonly property bool panel: (Island.panel !== "" && !Island.keyless) || Notifs.centerOpen || Assistant.open || Clipboard.open
    readonly property string openPanel: Island.panel || (Notifs.centerOpen ? Notifs.centerTab : "") || (Assistant.open ? "assistant" : "") || (Clipboard.open ? "clipboard" : "")
    function publish() { Qt.callLater(root.publishSession); }
    function publishKeys() {
        file.setText(panel ? "panel\n" : "\n");
        publish();
    }
    function publishSession() {
        sessionFile.setText(JSON.stringify(SessionContract.buildSessionV1({
            locked: Saver.locked,
            keyboardPanel: panel,
            openPanel: openPanel,
            theme: String(Theme.themeName || ""),
            palettePath: String(Theme.kuwaiLookPath || ""),
            updatedAtMs: Date.now()
        })) + "\n");
    }
    function publishPalette() {
        if (Theme.covered || Theme.day % 1 !== 0) return;
        paletteFile.setText(JSON.stringify(PaletteContract.buildPaletteV1({
            theme: String(Theme.themeName || ""),
            mode: Theme.light || Theme.colorMode === 3 ? "light" : "dark",
            highContrast: Theme.contrast,
            reduceMotion: Theme.reduceMotion,
            textScale: Theme.textScale,
            colors: {
                accent: String(Theme.accent),
                accentText: String(Theme.accentText),
                onAccent: String(Theme.accentInk),
                bg: String(Theme.themeBg),
                fg: String(Theme.themeFg),
                surface: String(Theme.glassBlack),
                surfaceSolid: String(Theme.glassSolid),
                red: String(Theme.red),
                orange: String(Theme.orange),
                green: String(Theme.green),
                blue: String(Theme.blue),
                pink: String(Theme.pink)
            },
            radii: { r1: Theme.r1, r2: Theme.r2, r3: Theme.r3, r4: Theme.r4 },
            spacing: { s1: Theme.s1, s2: Theme.s2, s3: Theme.s3, s4: Theme.s4, s5: Theme.s5 },
            fonts: { sans: Theme.fontText, mono: Theme.fontMono },
            updatedAtMs: Date.now()
        })) + "\n");
    }
    onPanelChanged: publishKeys()
    onOpenPanelChanged: publish()
    Connections {
        target: Saver
        function onLockedChanged() { root.publishSession(); }
    }
    Connections {
        target: Theme
        function onThemeNameChanged() { root.publish(); root.publishPalette(); }
        function onAccentChanged() { root.publishPalette(); }
        function onColorModeChanged() { root.publishPalette(); }
        function onDayChanged() { root.publishPalette(); }
        function onContrastChanged() { root.publishPalette(); }
        function onTextScaleChanged() { root.publishPalette(); }
        function onReduceMotionChanged() { root.publishPalette(); }
        function onThemeBgChanged() { root.publishPalette(); }
        function onThemeFgChanged() { root.publishPalette(); }
    }
    Component.onCompleted: { publishKeys(); publishPalette(); }
    FileView {
        id: file
        path: Paths.runtime + "/kuwai/keys"
        printErrors: false
        blockWrites: true
    }
    FileView {
        id: sessionFile
        path: Paths.runtime + "/kuwai/session.json"
        printErrors: false
        blockWrites: true
    }
    FileView {
        id: paletteFile
        path: Paths.runtime + "/kuwai/palette.v1.json"
        printErrors: false
        blockWrites: true
    }
}
