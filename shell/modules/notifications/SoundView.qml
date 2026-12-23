// The center's Sound tab: a mixer.
//
//   [Mic] [App] [App] …                           │ [Master] │
//    fader + live stereo meter, dB, mute (M)        framed, pinned right
//    each strip in its own colour, its level as a percentage, and (apps)
//    which output it plays to: click to send it somewhere else
//   Output   every device: pick the default, set its own volume
//   Input    the same for microphones
//
// Faders are the Fluid Functionalism slider standing up: glued to the
// pointer while dragged, sprung on a click, wheel to step. Levels come from
// PipeWire's own peak monitor (PwNodePeakMonitor), only while visible.
// Volume is PipeWire's (cubic) linear value; dB = 60·log10(v), 100% = 0 dB.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Services.Pipewire
import Quickshell.Services.Mpris
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/outputs.mjs" as OutputModel

Item {
    id: view

    required property var center
    property bool hosting: true
    readonly property bool shown: hosting && center.open && center.tab === "sound"

    // The keyboard: ↓ or ⇥ from the search field enters the tab's controls
    // (Tab then walks them, each answers Space/↵, a fader its arrows); Esc
    // or typing goes back to the search (components/KeyPath).
    property Item searchField: null
    KeyPath { id: keys; scope: view; home: view.searchField }
    function key(event, queryEmpty) {
        const k = event.key;
        if (k === Qt.Key_Down || k === Qt.Key_Tab) return keys.enter(true);
        if (k === Qt.Key_Backtab) return keys.enter(false);
        return false;
    }
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Escape && view.back()) { e.accepted = true; return; }
        if (focusedItem?.soundKey) {
            focusedItem.soundKey(e);
            if (e.accepted) return;
        }
        if (keys.route(e)) e.accepted = true;
    }
    readonly property Item focusedItem: Window.activeFocusItem
    onFocusedItemChanged: if (focusedItem && keys.owns(focusedItem)) keys.reveal(focusedItem)
    onShownChanged: if (!shown) routeMenu.close()
    function reset() { strips.contentX = 0; soundFlick.contentY = 0; routeMenu.close(); }
    function selectFirst() {}
    function back() { if (!routeMenu.open) return false; routeMenu.close(); return true; }

    function allStrips() {
        const list = [micStrip];
        for (let i = 0; i < appRepeater.count; i++) {
            const it = appRepeater.itemAt(i);
            if (it && it.visible) list.push(it);
        }
        list.push(masterStrip);
        return list;
    }
    function focusStrip(strip, part, forward) {
        if (!strip) return false;
        const order = part === "route" ? [strip.routeControl, strip.faderControl, strip.muteControl]
                    : part === "mute" ? [strip.muteControl, strip.faderControl]
                    : [strip.faderControl, strip.muteControl, strip.routeControl];
        for (const target of order) {
            if (target && target.visible && target.enabled && target.activeFocusOnTab)
                return keys.focusOn(target, forward);
        }
        return false;
    }
    function moveStrip(fromStrip, part, dir) {
        const list = allStrips();
        const i = list.indexOf(fromStrip);
        if (i < 0) return false;
        for (let j = i + dir; j >= 0 && j < list.length; j += dir) {
            if (focusStrip(list[j], part, dir > 0)) return true;
        }
        return false;
    }
    function moveOutputPill(fromIndex, dir) {
        const next = fromIndex + dir;
        if (next < 0 || next >= outputPillRepeater.count) return false;
        const item = outputPillRepeater.itemAt(next);
        return item ? keys.focusOn(item, dir > 0) : false;
    }
    function focusOutputPill(index, forward) {
        if (index < 0 || index >= outputPillRepeater.count) return false;
        const item = outputPillRepeater.itemAt(index);
        return item ? keys.focusOn(item, forward) : false;
    }

    // The app whose output picker is open (null: none).
    property var routeFor: null
    property Item routeAnchor: null
    property var routeCurrent: null            // where that app plays now
    function route(stream, sink) {
        if (!stream || !stream.properties || !sink) return;
        const serial = stream.properties["object.serial"];
        if (serial && sink.name) runner.createObject(view, { command: ["pactl", "move-sink-input", String(serial), sink.name] }).running = true;
    }
    function pickOutput(n) {
        if (!n || !n.name) return;
        Outputs.play(n.name);
    }
    Component { id: runner; Process { onExited: destroy() } }

    // Colour by what the stream is: music pink, browsers blue, calls indigo,
    // games purple, system sounds teal; anything else a stable pick.
    function tintFor(n, title) {
        const s = ((n && n.properties ? (n.properties["application.process.binary"] || "") + " " + (n.properties["application.name"] || "") + " " + (n.properties["media.role"] || "") : "") + " " + (title || "")).toLowerCase();
        if (/spotify|music|mpv|vlc|rhythmbox|amberol|cider|tidal|youtube music|elisa|lollypop|mpd/.test(s)) return Theme.pink;
        if (/firefox|zen|chrom|brave|vivaldi|edge|librewolf|epiphany|browser/.test(s)) return Theme.blue;
        if (/discord|vesktop|slack|zoom|teams|telegram|signal|whatsapp|webcord|phone|communication/.test(s)) return Theme.indigo;
        if (/steam|game|wine|proton|lutris|heroic|minecraft/.test(s)) return Theme.focus;
        if (/notif|event|speech|canberra|alert|voxtype|dunst|sound/.test(s)) return Theme.cyan;
        const palette = [Theme.cyan, Theme.green, Theme.orange, Theme.yellow, Theme.brown, Theme.mint];
        let h = 0;
        for (let i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) | 0;
        return palette[Math.abs(h) % palette.length];
    }

    readonly property var sink: PwState.defaultSink
    readonly property var source: PwState.defaultSource
    readonly property var all: PwState.nodes.filter(n => n)
    // By node type, which PipeWire tells before a node is bound. (Its
    // properties come only once bound, and only listed nodes get bound: the
    // old media.class filter left most outputs and every app out for good.)
    readonly property var apps: all.filter(n => n.type === PwNodeType.AudioOutStream && center.matchesText(appName(n)))
    // EasyEffects' own sink isn't a place to send sound: it follows the
    // default (a real DAC). Picked as the default it fell back to the last
    // device it remembered (the Audiocular while the Cadenza was in the FiiO).
    readonly property var allSinks: Outputs.pinned ? Outputs.present : all.filter(n => n.type === PwNodeType.AudioSink && !n.isStream && OutputModel.validName(n.name))
    readonly property var activeOutput: {
        if (Outputs.pinned) return allSinks.find(s => s.name === Outputs.playing) || null;
        const out = AudioRoute.output;
        if (out && OutputModel.validName(out.name)) return out;
        const named = allSinks.find(n => n.name === Outputs.inUse || n.name === Outputs.playing);
        return named || (sink && OutputModel.validName(sink.name) ? sink : null);
    }
    readonly property var sinks: allSinks.filter(n => center.matchesText(deviceSearchText(n)))
    readonly property var sources: all.filter(n => n.type === PwNodeType.AudioSource && center.matchesText(deviceSearchText(n)))
    function rankSinks(list) {
        const names = Outputs.rows.map(r => r.name);
        return list.slice().sort((a, b) => {
            const ia = names.indexOf(a.name), ib = names.indexOf(b.name);
            return (ia < 0 ? names.length : ia) - (ib < 0 ? names.length : ib);
        });
    }
    readonly property var orderedAllSinks: rankSinks(allSinks)
    readonly property var orderedSinks: rankSinks(sinks)
    readonly property bool hasQuery: !!(view.center && view.center.query)
    readonly property bool matchesMissing: !!Outputs.missingUsb && (!hasQuery || center.matchesText(Outputs.missingUsb.title + " " + Outputs.missingUsb.detail))
    readonly property bool outputMuted: !!((view.sink && view.sink.audio && view.sink.audio.muted)
        || (view.activeOutput && view.activeOutput.audio && view.activeOutput.audio.muted))
    readonly property bool routeMatchesActive: !!view.activeOutput && !!Outputs.route && Outputs.route.name === view.activeOutput.name
    readonly property string currentOutputTitle: {
        if (view.routeMatchesActive && Outputs.route.title) return Outputs.route.title;
        return view.deviceName(view.activeOutput);
    }
    readonly property string currentOutputDetail: {
        const parts = [];
        if (view.routeMatchesActive && Outputs.route.line) parts.push(Outputs.route.line);
        if (view.outputMuted) parts.push("Muted");
        return parts.join(" · ");
    }
    readonly property string outputCountText: {
        const total = view.orderedAllSinks.length;
        if (total === 0) return "None available";
        if (total === 1) return "Only output";
        return total + " available";
    }

    PwObjectTracker { objects: view.shown ? (Outputs.pinned ? [] : [view.sink, view.activeOutput, view.source, ...view.apps, ...view.allSinks, ...view.sources].filter(n => n)) : [] }

    function dB(v) {
        if (!(v > 0.0005)) return "−∞";
        const d = 60 * Math.log10(v);
        return (d > 0.05 ? "+" : d < -0.05 ? "−" : "") + Math.abs(d).toFixed(1) + " dB";
    }
    function appName(n) {
        const p = n.properties || {};
        const raw = p["application.name"] || p["media.name"] || n.description || n.name || "App";
        // ALSA apps (voxtype…) all arrive as "ALSA plug-in [binary]": use the binary.
        const alsa = /^ALSA plug-in \[(.+)\]$/.exec(raw);
        const bin = alsa ? alsa[1] : "";
        return bin ? bin.charAt(0).toUpperCase() + bin.slice(1) : raw;
    }
    // Only while the Sound tab shows (the center builds all three tabs as it
    // opens), and through NotifAdapters' cache: see iconSource there.
    function appIcon(n) {
        if (!view.shown) return "";
        const p = n.properties || {};
        const own = p["application.icon-name"] ? NotifAdapters.iconSource(String(p["application.icon-name"])) : "";
        return own || NotifAdapters.iconForApp(appName(n)) || "";
    }
    function deviceName(n) {
        if (!n) return "";
        const d = Outputs.dev(n.name);
        if (d && d.title) return d.title;
        return n.nickname || n.description || n.name || "";
    }
    function deviceSearchText(n) {
        if (!n) return "";
        const d = Outputs.dev(n.name);
        return [deviceName(n), d ? d.detail : "", n.nickname, n.description, n.name].filter(x => x).join(" ");
    }
    function effectiveTarget(target) {
        if (target && !/^easyeffects_/.test(target.name || "")) return target;
        return view.activeOutput;
    }
    function outputLabel(n) {
        return deviceName(n) || "No output";
    }

    readonly property real naturalHeight: body.implicitHeight + Theme.s2
    ScrollFade { flickable: soundFlick }
    ScrollHint { flickable: soundFlick; anchors { right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: -Theme.s2 } z: 2 }
    Flickable {
        id: soundFlick
        anchors.fill: parent
        clip: true
        contentHeight: body.implicitHeight + Theme.s2
        boundsBehavior: Flickable.DragAndOvershootBounds

        Column {
            id: body
            width: parent.width
            spacing: Theme.s4

            Rectangle {
                id: outputOverview
                width: parent.width
                height: outputOverviewCol.implicitHeight + Theme.s3 * 2
                radius: Theme.r3
                color: Theme.wash(1)
                border.width: 1
                border.color: Theme.edge(0)
                Accessible.role: Accessible.Grouping
                Accessible.name: view.currentOutputTitle
                    ? "Audio output, currently playing on " + view.currentOutputTitle + ", " + view.outputCountText
                    : "Audio output, no audio outputs available"

                Column {
                    id: outputOverviewCol
                    x: Theme.s3
                    y: Theme.s3
                    width: parent.width - Theme.s3 * 2
                    spacing: Theme.s2

                    Item {
                        id: currentOutputRow
                        width: parent.width
                        height: Math.max(Theme.sp(28), currentOutputText.implicitHeight, currentStatusChip.implicitHeight)

                        Icon {
                            id: currentOutputIcon
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            name: view.outputMuted ? "speaker-simple-x" : "speaker-high"
                            size: Theme.sp(Theme.glyphS)
                            color: !view.activeOutput ? Theme.textTertiary
                                 : view.outputMuted ? Theme.redText
                                 : view.routeMatchesActive && Outputs.route.eqOn ? Theme.green
                                 : Theme.accent
                        }
                        Column {
                            id: currentOutputText
                            anchors {
                                left: currentOutputIcon.right
                                leftMargin: Theme.s2
                                right: currentStatusChip.left
                                rightMargin: Theme.s2
                                verticalCenter: parent.verticalCenter
                            }
                            spacing: 2
                            Label {
                                id: currentTitleLbl
                                width: parent.width
                                wrapMode: Text.Wrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                                text: view.currentOutputTitle || "No audio outputs available"
                                size: Theme.tBody
                                weight: Theme.wSemibold
                                color: view.activeOutput ? Theme.textPrimary : Theme.textSecondary
                                HoverHandler {
                                    onHoveredChanged: view.center.tip(currentTitleLbl, hovered && currentTitleLbl.truncated, currentTitleLbl.text)
                                }
                            }
                            Label {
                                id: currentDetailLbl
                                width: parent.width
                                wrapMode: Text.Wrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                                text: view.activeOutput
                                    ? [view.currentOutputDetail, view.outputCountText].filter(x => x).join(" · ")
                                    : "Connect headphones, speakers or a DAC."
                                size: Theme.tFootnote
                                color: view.activeOutput && view.routeMatchesActive && Outputs.route.eqOn && !view.outputMuted ? Theme.green : Theme.textTertiary
                                HoverHandler {
                                    onHoveredChanged: view.center.tip(currentDetailLbl, hovered && currentDetailLbl.truncated, currentDetailLbl.text)
                                }
                            }
                        }
                        Chip {
                            id: currentStatusChip
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            maxWidth: Math.min(Theme.sp(110), outputOverviewCol.width * 0.4)
                            text: !view.activeOutput ? "None" : view.outputMuted ? "Muted" : "Current"
                            tone: !view.activeOutput ? Theme.orange
                                : view.outputMuted ? Theme.red
                                : view.routeMatchesActive && Outputs.route.eqOn ? Theme.green
                                : Theme.accent
                        }
                    }

                    Flow {
                        id: outputPillsFlow
                        visible: view.orderedSinks.length > 1 || (view.hasQuery && view.orderedSinks.length > 0)
                        width: parent.width
                        spacing: Theme.s1
                        readonly property int cols: width >= Theme.sp(260) ? 2 : 1
                        readonly property real cellWidth: cols > 1 ? Math.floor((width - spacing) / cols) : width

                        Repeater {
                            id: outputPillRepeater
                            model: SettledModel { source: view.orderedSinks; comparisonMode: ObjectComparison.Identity }
                            Rectangle {
                                id: outputPill
                                required property var modelData
                                required property int index
                                readonly property bool current: view.activeOutput === modelData
                                readonly property string label: view.deviceName(modelData)
                                width: outputPillsFlow.cellWidth
                                height: Math.max(Theme.controlMin, Theme.sp(30), pillLabel.implicitHeight + Theme.s2)
                                radius: Theme.r2
                                color: current
                                    ? Theme.tint(Theme.accent, pillArea.containsMouse ? 0.26 : 0.20)
                                    : pillArea.containsMouse ? Theme.pillHover : Theme.pill
                                border.width: 1
                                border.color: current ? Qt.alpha(Theme.accent, 0.55) : Theme.edge(0)
                                scale: !current && pillArea.pressed ? Theme.pressScaleSmall : 1
                                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                                Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }
                                Behavior on scale { NumberAnimation { duration: pillArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

                                Icon {
                                    id: pillIcon
                                    anchors { left: parent.left; leftMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                                    name: outputPill.current ? "check" : "speaker-high"
                                    size: Theme.sp(Theme.tFootnote)
                                    color: outputPill.current ? Theme.accentText : Theme.textSecondary
                                }
                                Label {
                                    id: pillLabel
                                    anchors {
                                        left: pillIcon.right
                                        leftMargin: Theme.s1
                                        right: parent.right
                                        rightMargin: Theme.s2
                                        verticalCenter: parent.verticalCenter
                                    }
                                    elide: Text.ElideRight
                                    text: view.hasQuery ? view.center.highlight(outputPill.label) : outputPill.label
                                    textFormat: view.hasQuery ? Text.StyledText : Text.PlainText
                                    size: Theme.tFootnote
                                    weight: Theme.wMedium
                                    color: outputPill.current ? Theme.textPrimary : Theme.textSecondary
                                }
                                activeFocusOnTab: true
                                function soundKey(e) {
                                    if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                                        if (!e.isAutoRepeat && !outputPill.current) view.pickOutput(outputPill.modelData);
                                        e.accepted = true;
                                    } else if (e.key === Qt.Key_Right) {
                                        if (view.moveOutputPill(outputPill.index, 1)) e.accepted = true;
                                    } else if (e.key === Qt.Key_Left) {
                                        if (view.moveOutputPill(outputPill.index, -1)) e.accepted = true;
                                    } else if (e.key === Qt.Key_Home) {
                                        if (view.focusOutputPill(0, false)) e.accepted = true;
                                    } else if (e.key === Qt.Key_End) {
                                        if (view.focusOutputPill(outputPillRepeater.count - 1, true)) e.accepted = true;
                                    }
                                }
                                FocusRing { cornerRadius: outputPill.radius }
                                Accessible.role: Accessible.RadioButton
                                Accessible.name: outputPill.label + (outputPill.current ? ", current output" : ", available output")
                                Accessible.description: outputPill.current ? "Currently playing" : "Switch output to " + outputPill.label
                                Accessible.checkable: true
                                Accessible.checked: outputPill.current
                                Accessible.onPressAction: if (!outputPill.current) view.pickOutput(outputPill.modelData)
                                MouseArea {
                                    id: pillArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: outputPill.current ? Qt.ArrowCursor : Qt.PointingHandCursor
                                    onContainsMouseChanged: view.center.tip(outputPill, containsMouse, outputPill.current ? "Playing on " + outputPill.label : "Switch output to " + outputPill.label)
                                    onClicked: if (!outputPill.current) view.pickOutput(outputPill.modelData)
                                }
                            }
                        }
                    }

                    Label {
                        visible: view.hasQuery && !view.matchesMissing && view.orderedAllSinks.length > 0 && view.orderedSinks.length === 0
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: "No matching outputs"
                        size: Theme.tFootnote
                        color: Theme.textTertiary
                    }
                }
            }

            Notice {
                readonly property var missing: Outputs.missingUsb
                readonly property string why: Outputs.usbMessage(missing)
                visible: view.matchesMissing && !!missing && !view.allSinks.some(n => OutputModel.usbBase(n.name) === OutputModel.usbBase(missing.name))
                title: missing ? missing.title + " · Not connected" : ""
                detail: why || "First in your output list. Check its USB connection."
                detailLines: 5
                icon: "plug"
                tone: Theme.textSecondary
                action: Outputs.checkingUsb ? "Checking…" : why ? "Check again" : "Check"
                onActed: Outputs.checkUsb()
            }

            // ── Strips ───────────────────────────────────────────────────
            Item {
                id: mixerSection
                width: parent.width
                height: masterStrip.height + Theme.s4

                ScrollFade { flickable: strips; horizontal: true; active: view.shown }
                Flickable {
                    id: strips
                    anchors { left: parent.left; right: masterCard.left; rightMargin: 10; top: parent.top; bottom: parent.bottom }
                    clip: true
                    contentWidth: stripRow.implicitWidth
                    flickableDirection: Flickable.HorizontalFlick
                    boundsBehavior: Flickable.DragAndOvershootBounds

                    Row {
                        id: stripRow
                        y: (strips.height - masterStrip.height) / 2
                        height: masterStrip.height
                        spacing: 6
                        Strip {
                            id: micStrip
                            node: view.source
                            title: "Mic"
                            input: true
                            glyph: "microphone"
                            // Orange means "recording now" (the island's dot too).
                            tint: Activities.micInUse ? Theme.orange : Theme.fillPlain
                            caption: view.deviceName(view.source) || "No input"
                        }
                        Repeater {
                            id: appRepeater
                            model: SettledModel { source: view.apps; comparisonMode: ObjectComparison.Identity }
                            Strip {
                                required property var modelData
                                node: modelData
                                title: view.appName(modelData)
                                icon: view.appIcon(modelData)
                                glyph: "music-notes"
                                tint: view.tintFor(modelData, title)
                                routable: true
                            }
                        }
                    }
                }

                Label {
                    visible: view.apps.length === 0
                    anchors { left: strips.left; leftMargin: stripRow.implicitWidth; right: masterCard.left; verticalCenter: parent.verticalCenter }
                    horizontalAlignment: Text.AlignHCenter
                    text: "Nothing playing"
                    size: Theme.tSub
                    color: Theme.textTertiary
                    wrapMode: Text.Wrap
                }

                // Master: framed and pinned, like a desk's master section.
                Rectangle {
                    id: masterCard
                    anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                    width: masterStrip.width + Theme.s2
                    radius: Theme.r3
                    color: Theme.wash(0)
                    border.width: 1
                    border.color: Theme.edge(1)
                    Strip {
                        id: masterStrip
                        anchors.centerIn: parent
                        node: view.sink
                        title: "Master"
                        glyph: "speaker-high"
                        tint: Theme.fillPlain
                        caption: view.deviceName(view.activeOutput) || "No output"
                    }
                }
            }

            // ── Devices ──────────────────────────────────────────────────
            DeviceList {
                id: outputDeviceList
                view: view
                title: "Output"
                glyph: "speaker-high"
                nodes: view.orderedSinks
                current: view.activeOutput
                onPicked: n => view.pickOutput(n)
            }
            DeviceList {
                id: inputDeviceList
                view: view
                title: "Input"
                glyph: "microphone"
                nodes: view.sources
                current: view.source
                onPicked: n => Pipewire.preferredDefaultAudioSource = n
            }
            Label {
                visible: !view.matchesMissing && view.sinks.length === 0 && view.sources.length === 0 && view.hasQuery
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: "No matching audio devices"
                size: Theme.tSub
                color: Theme.textTertiary
            }
        }
    }

    component Strip: Item {
        id: strip
        property var node: null
        property string title
        property string glyph
        property string icon
        property color tint: Theme.blue
        property string caption              // under the name: the device (Mic, Master)
        property bool routable: false        // app streams: which output, and a picker
        property bool input: false
        readonly property Item routeControl: routeChip
        readonly property Item faderControl: fader
        readonly property Item muteControl: muteBtn
        readonly property var audio: node && node.audio ? node.audio : null
        // Where an app plays: the sink its links lead to.
        PwNodeLinkTracker { id: links; node: view.shown && strip.routable ? strip.node : null }
        readonly property var target: {
            const g = (links.linkGroups || []).find(l => l.target && !l.target.isStream);
            return g ? g.target : null;
        }
        readonly property var effectiveOutput: view.effectiveTarget(strip.target)
        readonly property string outputName: view.outputLabel(strip.effectiveOutput)
        readonly property bool canRoute: strip.routable && view.orderedAllSinks.length > 0
        readonly property real vol: audio ? audio.volume : 0
        readonly property bool muted: audio ? audio.muted : false

        width: Theme.sp(76)
        height: stripCol.implicitHeight + Theme.s4
        Accessible.role: Accessible.Grouping
        Accessible.name: strip.title

        Column {
            id: stripCol
            anchors.horizontalCenter: parent.horizontalCenter
            y: Theme.s2
            spacing: 6

            // Icon tile
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Theme.sp(32); height: width; radius: Theme.r1
                color: Theme.tint(strip.tint, 0.20)
                border.width: 1
                border.color: Theme.tint(strip.tint, 0.28)
                ClippingRectangle {
                    anchors.fill: parent
                    anchors.margins: Theme.s1
                    radius: Theme.innerRadius(Theme.r1, Theme.s1)
                    color: "transparent"
                    visible: strip.icon !== "" && appImg.status === Image.Ready
                    Image { id: appImg; anchors.fill: parent; source: strip.icon; sourceSize: Qt.size(48, 48); asynchronous: true; smooth: true; mipmap: true }
                }
                Icon {
                    anchors.centerIn: parent
                    visible: !(strip.icon !== "" && appImg.status === Image.Ready)
                    color: strip.tint
                    nerd: strip.glyph
                    size: Theme.sp(Theme.tCallout)
                }
            }
            Label {
                id: stripTitle
                anchors.horizontalCenter: parent.horizontalCenter
                width: strip.width - Theme.s2
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                text: strip.title
                size: Theme.tSub
                weight: Theme.wSemibold
                HoverHandler {
                    onHoveredChanged: view.center.tip(stripTitle, hovered && stripTitle.truncated, strip.title)
                }
            }
            // The device it plays to (apps: a picker), or what it is.
            Rectangle {
                id: routeChip
                anchors.horizontalCenter: parent.horizontalCenter
                width: strip.width - 6; height: Math.max(Theme.sp(18), routeLabel.implicitHeight + 2); radius: height / 2
                color: strip.canRoute && routeArea.containsMouse ? Theme.pillHover : strip.canRoute ? Theme.pill : "transparent"
                scale: strip.canRoute && routeArea.pressed ? Theme.pressScaleSmall : 1
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                Behavior on scale { NumberAnimation { duration: routeArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                Label {
                    id: routeLabel
                    anchors.centerIn: parent
                    width: parent.width - 10
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    // No link seen yet (it follows the default output): name that, not "—".
                    text: strip.routable ? strip.outputName + (strip.canRoute ? " \u25BE" : "")
                        : strip.caption === "Built-in Speakers" ? "Speakers" : OutputModel.short(strip.caption)
                    size: Theme.tFootnote
                    color: Theme.textTertiary
                }
                HoverHandler {
                    onHoveredChanged: {
                        const tipText = strip.routable
                            ? (strip.canRoute ? "Playing on " + strip.outputName + " · Choose output" : "No audio outputs available")
                            : strip.caption;
                        view.center.tip(routeChip, hovered && tipText !== "", tipText);
                    }
                }
                function openRoute(keyboard) {
                    if (!strip.canRoute) return;
                    if (routeMenu.open && view.routeFor === strip.node) { routeMenu.close(); return; }
                    view.routeAnchor = routeChip;
                    view.routeCurrent = strip.effectiveOutput;
                    view.routeFor = strip.node;
                    // The shell's one menu (components/ui/ContextMenu): under the chip,
                    // lit on its first row from the keys; at the chip's foot for the pointer.
                    if (keyboard) routeMenu.popup(); else routeMenu.popup(routeChip.width / 2, routeChip.height + Theme.s1);
                }
                activeFocusOnTab: strip.canRoute
                function soundKey(e) {
                    if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Down
                        || e.key === Qt.Key_Menu || (e.key === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier))) {
                        routeChip.openRoute(true);
                        e.accepted = true;
                    } else if (e.key === Qt.Key_Left || e.key === Qt.Key_Right) {
                        if (view.moveStrip(strip, "route", e.key === Qt.Key_Right ? 1 : -1)) e.accepted = true;
                    }
                }
                FocusRing { cornerRadius: routeChip.radius }
                Accessible.role: strip.canRoute ? Accessible.ButtonMenu : Accessible.StaticText
                Accessible.name: strip.routable ? strip.title + " plays on " + strip.outputName : strip.caption
                Accessible.description: strip.canRoute ? "Choose audio output for " + strip.title : ""
                Accessible.onPressAction: if (strip.canRoute) routeChip.openRoute(true)
                MouseArea {
                    id: routeArea
                    anchors.fill: parent
                    enabled: strip.canRoute
                    hoverEnabled: true
                    cursorShape: strip.canRoute ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: routeChip.openRoute(false)
                }
            }

            // Fader + meter
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 6
                LevelMeter {
                    node: strip.node
                    active: view.shown && !strip.muted
                    width: 10
                    height: 150
                }
                Slider {
                    id: fader
                    vertical: true
                    width: 34
                    height: 150
                    value: strip.vol
                    dim: strip.muted || !strip.audio
                    label: strip.title + " volume"
                    valueText: !strip.audio ? "Unavailable" : strip.muted ? "Muted, " + Math.round(strip.vol * 100) + "%" : Math.round(strip.vol * 100) + "%"
                    fillColor: Qt.alpha(strip.tint, Qt.colorEqual(strip.tint, Theme.fillPlain) ? 0.30 : 0.62)
                    onMoved: v => { if (strip.audio) strip.audio.volume = v; }
                    onRightClicked: if (strip.audio) strip.audio.muted = !strip.audio.muted
                    Keys.onPressed: e => {
                        if (e.accepted) return;
                        if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                            if (!e.isAutoRepeat && strip.audio) strip.audio.muted = !strip.audio.muted;
                            e.accepted = true;
                        } else if (e.key === Qt.Key_Left || e.key === Qt.Key_Right) {
                            if (view.moveStrip(strip, "fader", e.key === Qt.Key_Right ? 1 : -1)) e.accepted = true;
                        } else if (strip.canRoute && (e.key === Qt.Key_Menu || (e.key === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier)))) {
                            routeChip.openRoute(true);
                            e.accepted = true;
                        }
                    }
                }
            }

            // Level: the percentage people read, the dB engineers do.
            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 0
                RollingNumber {
                    anchors.horizontalCenter: parent.horizontalCenter
                    value: strip.vol * 100
                    suffix: "%"
                    size: Theme.tBody
                    weight: Theme.wSemibold
                    color: strip.muted || !strip.audio ? Theme.textTertiary : Theme.textPrimary
                }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: strip.audio ? view.dB(strip.vol) : ""
                    size: Theme.tCaption
                    rounded: true
                    tabular: true
                    color: Theme.textTertiary
                }
            }

            // Mute
            Rectangle {
                id: muteBtn
                anchors.horizontalCenter: parent.horizontalCenter
                width: Theme.sp(34); height: Theme.sp(26); radius: height / 2
                opacity: strip.audio ? 1 : 0.45
                color: strip.muted ? Qt.alpha(Theme.red, 0.85) : strip.audio && muteArea.containsMouse ? Theme.pillHover : Theme.pill
                scale: strip.audio && muteArea.pressed ? Theme.pressScaleSmall : 1
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                Behavior on scale { NumberAnimation { duration: muteArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                Icon {
                    anchors.centerIn: parent
                    readonly property bool input: strip.input || (!!strip.node && !strip.node.isSink && !strip.node.isStream)
                    color: strip.muted ? Theme.white : Theme.textSecondary
                    nerd: input ? (strip.muted ? "microphone-slash" : "microphone") : (strip.muted ? "speaker-simple-x" : "speaker-high")
                    size: Theme.sp(Theme.glyphS)
                }
                MouseArea {
                    id: muteArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: strip.audio ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onContainsMouseChanged: view.center.tip(muteBtn, containsMouse && !!strip.audio, strip.muted ? "Unmute " + strip.title : "Mute " + strip.title + "  (or right-click the fader)")
                    onClicked: if (strip.audio) strip.audio.muted = !strip.audio.muted
                }
                activeFocusOnTab: !!strip.audio
                function soundKey(e) {
                    if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                        if (!e.isAutoRepeat && strip.audio) strip.audio.muted = !strip.audio.muted;
                        e.accepted = true;
                    } else if (e.key === Qt.Key_Left || e.key === Qt.Key_Right) {
                        if (view.moveStrip(strip, "mute", e.key === Qt.Key_Right ? 1 : -1)) e.accepted = true;
                    }
                }
                FocusRing { cornerRadius: muteBtn.radius }
                Accessible.role: Accessible.CheckBox
                Accessible.name: "Mute " + strip.title
                Accessible.checkable: true
                Accessible.checked: strip.muted
                Accessible.onPressAction: if (strip.audio) strip.audio.muted = !strip.audio.muted
                Accessible.onToggleAction: if (strip.audio) strip.audio.muted = !strip.audio.muted
            }
        }
    }

    // ── The output picker for one app (opened from its strip's chip) ───────
    // Where it plays now is ticked; choosing moves it there (pactl).
    ContextMenu {
        id: routeMenu
        target: view.routeAnchor || view
        bounds: view
        enabled: view.routeFor !== null
        title: "Play on"
        items: {
            const st = view.routeFor;
            if (!st) return [];
            return [{ kind: "label", text: "Play on" }].concat(view.orderedAllSinks.map(sink => ({
                kind: "checkbox",
                text: view.deviceName(sink) + (sink === view.activeOutput ? " · Current" : ""),
                checked: !!view.routeCurrent && view.routeCurrent === sink,
                toggled: () => view.route(st, sink)
            })));
        }
        onClosed: view.routeFor = null
    }
    // The Sound tab (Esc closes the output picker first).
    Accessible.role: Accessible.Pane
    Accessible.name: "Sound"

}
