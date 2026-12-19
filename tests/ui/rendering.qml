import QtQuick
import Quickshell
import qs.config
import qs.components

ShellRoot {
    Window {
        id: scene
        visible: true
        width: 612; height: 420
        color: "#989898"
        property int step: -1
        readonly property var modes: ["standard", "adaptive", "smooth"]
        readonly property real ratio: Theme.pixelRatio(board)
        function fail(message) {
            console.log("UI_SMOKE_FAILED", message);
            Qt.quit();
        }
        Rectangle {
            id: board
            anchors.fill: parent
            color: "#b4b5b9"
            Image {
                id: sample
                anchors.fill: parent
                source: "sample.jpg"
                fillMode: Image.PreserveAspectCrop
                mipmap: true
            }
            Repeater {
                id: halves
                model: 2
                Item {
                    id: half
                    required property int index
                    readonly property color ink: index ? Theme.inkOnLight : Theme.textPrimary
                    x: 18 + index * 294; y: 18
                    width: 282; height: 384
                    property alias caption: small
                    property alias languages: languages
                    property alias transformedLabel: transformedSample
                    Elevation { target: plate; radius: plate.radius }
                    GlassCard {
                        id: plate
                        anchors.fill: parent
                        radius: Theme.r4
                        tint: half.index ? "#f6f6f8" : Theme.glassIsland
                    }
                    Column {
                        x: 18; y: 282; spacing: 4
                        Label { id: languages; text: "हिन्दी   العربية   日本語   📷"; color: half.ink; size: Theme.tHeadline }
                        Label { text: "Dateiübertragung abgeschlossen"; color: half.ink; size: Theme.tFootnote }
                    }
                    Row {
                        x: 18; y: 342; spacing: 8
                        Rectangle { width: 48; height: 18; color: Theme.green }
                        Rectangle { width: 48; height: 18; color: Theme.contrastInk(Theme.green) }
                        Rectangle { width: 48; height: 18; color: Theme.orange }
                        Rectangle { width: 48; height: 18; color: Theme.contrastInk(Theme.orange) }
                    }
                    Repeater {
                        model: 3
                        Rectangle {
                            required property int index
                            x: 230; width: 30
                            y: Math.round((half.y + 341 + index * 7) * scene.ratio) / scene.ratio - half.y
                            height: 1 / scene.ratio
                            color: half.ink
                        }
                    }
                    Column {
                        x: 18; y: 18; spacing: 7
                        Label { text: "Display settings"; size: Theme.tTitle2; weight: Theme.wSemibold; color: half.ink }
                        Label { text: "Aa Bb Qq   0O 1Il   10:47"; size: Theme.tHeadline; tabular: true; color: half.ink }
                        Label { text: "Straight edges and curves"; color: half.ink }
                        Label { id: small; text: "11 px   Finder   Airmail   100%"; size: Theme.tCaption; color: half.ink }
                        Label { text: "12 px   Files, photos and videos"; size: Theme.tFootnote; color: Qt.alpha(half.ink, 0.76) }
                        Row {
                            spacing: 16
                            Repeater {
                                model: ["gear", "circle", "camera", "sun", "bell", "wifi-high"]
                                Icon { required property string modelData; required property int index
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: modelData; size: 14 + index * 3; color: half.ink }
                            }
                        }
                        Row {
                            spacing: 24
                            Label { text: "10:47"; size: 28; tabular: true; color: half.ink }
                            Label { id: transformedSample; text: "10:47"; size: 28; tabular: true; transformed: true; color: half.ink }
                        }
                    }
                    Rectangle {
                        x: 18; y: 222; width: 246; height: 1 / scene.ratio
                        color: half.ink
                    }
                    Rectangle {
                        x: 18; y: 240; width: 246; height: 30
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: "black" }
                            GradientStop { position: 1; color: "white" }
                        }
                    }
                }
            }
        }
        Timer {
            id: settle
            interval: 250; running: true
            onTriggered: {
                if (!Settings.loaded || Settings.pending || sample.status === Image.Loading) { restart(); return; }
                const text = halves.itemAt(0).caption;
                if (scene.step < 0) {
                    if (text.renderingMode !== "adaptive" || !text.Screen.name)
                        return scene.fail("Unexpected initial rendering mode or output");
                    Settings.setScreenText(text.Screen.name, "standard");
                    scene.step++;
                    restart();
                    return;
                }
                const mode = scene.modes[scene.step];
                if (Settings.error || text.renderingMode !== mode || sample.status !== Image.Ready)
                    return scene.fail("Expected " + mode + ", got " + text.renderingMode + " on " + text.Screen.name + ", image " + sample.status + ", settings " + Settings.error);
                if (text.renderType !== Text.NativeRendering || halves.itemAt(0).transformedLabel.renderType !== Text.CurveRendering)
                    return scene.fail("Unexpected text renderer");
                const heavy = mode === "adaptive" && text.effectivePx * scene.ratio <= Theme.tFootnote;
                if (text.opticalWeight !== (heavy ? Theme.wMedium : Theme.wRegular)
                    || text.font.hintingPreference !== (mode === "smooth" ? Font.PreferNoHinting : Font.PreferVerticalHinting))
                    return scene.fail("Unexpected caption metrics");
                const langs = halves.itemAt(0).languages;
                if (!langs.paintedWidth || langs.paintedWidth > 246 || langs.lineCount !== 1)
                    return scene.fail("Multilingual text does not fit");
                console.log("RENDER_SAMPLE", JSON.stringify({mode, ratio: scene.ratio, family: text.fontInfo.family,
                    languagesWidth: langs.paintedWidth, weight: text.opticalWeight, captionWidth: text.implicitWidth, logical: [board.width, board.height]}));
                if (!board.grabToImage(result => {
                    if (!result.saveToFile("/out/" + mode + ".png")) return scene.fail("Capture failed");
                    if (++scene.step === scene.modes.length) {
                        console.log("UI_SMOKE_CAPTURED");
                        Qt.quit();
                    } else {
                        if (scene.step === 1) Settings.setScreenText(text.Screen.name, "follow");
                        else Settings.set("textRendering", scene.modes[scene.step]);
                        settle.restart();
                    }
                })) scene.fail("No frame");
            }
        }
    }
}
