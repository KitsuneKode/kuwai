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
import Quickshell.Bluetooth
import Quickshell.Widgets
import Quickshell.Services.Pipewire
import Quickshell.Services.Mpris
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/outputs.mjs" as OutputModel
import "../../services/keynav.mjs" as Nav

Item {
    id: view

    required property var center
    property bool hosting: true
    readonly property bool shown: hosting && center.open && center.tab === "sound"

    // The keyboard: ↓ or ⇥ from the search field enters the tab's controls
    // (arrows go to the nearest, Space/↵ press it, a fader takes ↑↓); Esc or
    // typing goes back to the search (components/KeyPath).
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
        if (keys.route(e)) e.accepted = true;
    }
    readonly property Item focusedItem: Window.activeFocusItem
    onFocusedItemChanged: if (focusedItem && keys.owns(focusedItem)) keys.reveal(focusedItem)
    onShownChanged: if (!shown) routeMenu.close()
    function reset() { strips.contentX = 0; soundFlick.contentY = 0; routeMenu.close(); }
    function selectFirst() {}
    function back() { if (!routeMenu.open) return false; routeMenu.close(); return true; }

    // The app whose output picker is open (null: none).
    property var routeFor: null
    property Item routeAnchor: null
    property var routeCurrent: null            // where that app plays now
    function route(stream, sink) {
        if (!stream || !stream.properties || !sink) return;
        const serial = stream.properties["object.serial"];
        if (serial && sink.name) {
            runner.createObject(view, { command: ["pactl", "move-sink-input", String(serial), sink.name] }).running = true;
            if (Outputs.setAppRoute && typeof OutputModel !== "undefined") {
                const key = OutputModel.normalizeAppKey(stream.properties["application.process.binary"] || stream.properties["application.name"] || stream.name || "");
                if (key) Outputs.setAppRoute(key, sink.name);
            }
        }
    }
    function followDefault(stream) {
        if (!stream || !stream.properties) return;
        if (Outputs.clearAppRoute && typeof OutputModel !== "undefined") {
            const key = OutputModel.normalizeAppKey(stream.properties["application.process.binary"] || stream.properties["application.name"] || stream.name || "");
            if (key) Outputs.clearAppRoute(key);
        }
        const serial = stream.properties["object.serial"];
        const target = view.activeOutput;
        if (serial && target && target.name) runner.createObject(view, { command: ["pactl", "move-sink-input", String(serial), target.name] }).running = true;
    }
    function savedRouteFor(stream) {
        if (!stream || !stream.properties || !Outputs.appRouteFor || typeof OutputModel === "undefined") return "";
        const key = OutputModel.normalizeAppKey(stream.properties["application.process.binary"] || stream.properties["application.name"] || stream.name || "");
        return key ? Outputs.appRouteFor(key) : "";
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
    readonly property var apps: all.filter(n => n.type === PwNodeType.AudioOutStream && !OutputModel.isEffects(n.name) && center.matchesText(appName(n)))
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
    readonly property var btAudioDevices: Bluetooth.devices.values.filter(d => d && (d.paired || d.connected)
        && (String(d.icon || "").indexOf("audio") >= 0 || OutputModel.soundKind(d.name || "") !== ""))
    readonly property var btConnectingAudio: {
        const d = btAudioDevices.find(x => x.state === BluetoothDeviceState.Connecting);
        return d ? { name: d.name || d.deviceName || "Bluetooth audio", address: d.address || "" } : null;
    }
    readonly property var btFailedAudio: {
        const errs = BluetoothState.errors || ({});
        for (const d of btAudioDevices) {
            if (d.address && errs[d.address]) return { name: d.name || d.deviceName || "Bluetooth audio", address: d.address, reason: String(errs[d.address]) };
        }
        return null;
    }
    readonly property var activeIssue: {
        if (Outputs.pinned && Outputs.stagedIssue) return Outputs.stagedIssue;
        const activeDev = view.activeOutput ? (Outputs.dev(view.activeOutput.name) || { name: view.activeOutput.name, title: view.currentOutputTitle }) : null;
        const vol = view.sink && view.sink.audio ? Number(view.sink.audio.volume)
                  : (view.activeOutput && view.activeOutput.audio ? Number(view.activeOutput.audio.volume) : -1);
        return OutputModel.soundIssue({
            pwReady: Outputs.pinned ? true : Pipewire.ready,
            activeOutput: activeDev,
            sinkCount: view.orderedAllSinks.length,
            muted: view.outputMuted,
            volume: vol,
            hasPlayingApp: view.apps.length > 0 || Media.playing,
            callState: Outputs.callState,
            btConnecting: Outputs.pinned ? null : view.btConnectingAudio,
            btFailed: Outputs.pinned ? null : view.btFailedAudio,
            usbProfileOff: Outputs.usbProfileOff,
            eqStopped: !!view.activeOutput && !!Outputs.route && !!Outputs.route.stopped && Outputs.presets.length > 0,
            hasEqUnit: !!(Outputs.report && Outputs.report.unit)
        });
    }
    function fixIssue(issue) {
        if (!issue) return;
        if (issue.id === "service-down") Outputs.restartAudio();
        else if (issue.id === "bt-failed" && issue.target) {
            const dev = Bluetooth.devices.values.find(d => d && d.address === issue.target);
            if (dev) BluetoothState.act(dev);
        } else if (issue.id === "profile-off" && issue.target) Outputs.enableProfile(issue.target);
        else if (issue.id === "no-output") Outputs.checkUsb();
        else if (issue.id === "wrong-profile" && view.activeOutput) Outputs.restoreStereo(view.activeOutput.name, issue.target || "");
        else if (issue.id === "muted") {
            const target = (view.sink && view.sink.audio) ? view.sink.audio : (view.activeOutput && view.activeOutput.audio ? view.activeOutput.audio : null);
            if (target) target.muted = false;
        } else if (issue.id === "zero-volume") {
            const target = (view.sink && view.sink.audio) ? view.sink.audio : (view.activeOutput && view.activeOutput.audio ? view.activeOutput.audio : null);
            if (target) {
                target.muted = false;
                target.volume = Outputs.clampVolume(view.activeOutput ? view.activeOutput.name : "", Outputs.safeLevel);
            }
        } else if (issue.id === "eq-stopped") Outputs.startEq();
    }
    function deviceName(n) {
        if (!n) return "";
        const d = Outputs.dev(n.name);
        if (d && d.title) return d.title;
        const raw = n.nickname || n.description || n.name || "";
        if (typeof OutputModel !== "undefined" && n.type !== undefined) {
            if (n.type === PwNodeType.AudioSource) return OutputModel.cleanMicName(raw);
            return OutputModel.cleanDeviceName(raw, { kind: OutputModel.kindOf(n.properties || {}, n.name), nick: n.nickname || "" });
        }
        return raw;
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

    readonly property int faderMost: 150
    readonly property int faderLeast: 72
    property int faderH: faderMost
    readonly property bool roomy: faderH === faderMost
    readonly property real naturalHeight: body.implicitHeight + Theme.s2 + faderMost - faderH
    function fitFaders() {
        const room = soundFlick.height - mixerSection.y - masterStrip.chrome - Theme.s4 - Theme.s3;
        faderH = room >= faderMost + Theme.sp(Theme.tHeadline) ? faderMost : Math.max(faderLeast, Math.min(faderMost - 1, Math.floor(room)));
    }
    Component.onCompleted: fitFaders()
    ScrollFade { flickable: soundFlick }
    ScrollHint { flickable: soundFlick; anchors { right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: -Theme.s2 } z: 2 }
    Flickable {
        id: soundFlick
        anchors.fill: parent
        onHeightChanged: Qt.callLater(view.fitFaders)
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
                            name: view.outputMuted ? "speaker-simple-x"
                                : view.activeOutput ? Outputs.deviceIcon(view.activeOutput.name) : "speaker-high"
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
                        property KeyGroup keyGroup: KeyGroup { start: outputPillRepeater.count ? outputPillRepeater.itemAt(Math.max(0, view.orderedSinks.indexOf(view.activeOutput))) : null }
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
                                    name: outputPill.current ? "check" : Outputs.deviceIcon(outputPill.modelData.name)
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
                id: soundHealthNotice
                readonly property var issue: view.activeIssue
                visible: !!issue && !(issue.id === "no-output" && view.matchesMissing && !!Outputs.missingUsb)
                title: issue ? issue.title : ""
                detail: issue ? issue.detail : ""
                detailLines: 4
                icon: issue ? issue.icon : "info"
                tone: !issue ? Theme.textSecondary
                    : issue.tone === "critical" ? Theme.red
                    : issue.tone === "warning" ? Theme.orange
                    : issue.tone === "positive" ? Theme.green
                    : Theme.accent
                action: issue ? issue.actionLabel : ""
                onActed: view.fixIssue(issue)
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
                onYChanged: Qt.callLater(view.fitFaders)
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
                        glyph: view.activeOutput ? Outputs.deviceIcon(view.activeOutput.name) : "speaker-high"
                        tint: Theme.fillPlain
                        caption: view.deviceName(view.activeOutput) || "No output"
                        onChromeChanged: Qt.callLater(view.fitFaders)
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
        Keys.onPressed: e => {
            if (e.accepted || !strip.canRoute || !Nav.opensMenu(e.key, e.modifiers)) return;
            routeChip.openRoute(true);
            e.accepted = true;
        }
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
        PwNodeLinkTracker { id: links; node: view.shown && strip.routable && strip.node?.ready !== undefined ? strip.node : null }
        readonly property var target: {
            const g = (links.linkGroups || []).find(l => l.target && !l.target.isStream);
            return g ? g.target : null;
        }
        readonly property var effectiveOutput: view.effectiveTarget(strip.target)
        readonly property string outputName: view.outputLabel(strip.effectiveOutput)
        readonly property bool canRoute: strip.routable && view.orderedAllSinks.length > 0
        readonly property real vol: audio ? audio.volume : 0
        readonly property bool muted: audio ? audio.muted : false

        readonly property real chrome: stripHead.height + stripTitle.height + routeChip.height + stripPercent.height + stripCol.spacing * 4 + Theme.s4
        width: Theme.sp(76)
        height: stripCol.implicitHeight + Theme.s4
        Accessible.role: Accessible.Grouping
        Accessible.name: strip.title

        Column {
            id: stripCol
            anchors.horizontalCenter: parent.horizontalCenter
            y: Theme.s2
            spacing: 6

            Row {
                id: stripHead
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.s1
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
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
                Rectangle {
                    id: muteBtn
                    anchors.verticalCenter: parent.verticalCenter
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
                    FocusRing { cornerRadius: muteBtn.radius }
                    Accessible.role: Accessible.CheckBox
                    Accessible.name: "Mute " + strip.title
                    Accessible.checkable: true
                    Accessible.checked: strip.muted
                    Accessible.onPressAction: if (strip.audio) strip.audio.muted = !strip.audio.muted
                    Accessible.onToggleAction: if (strip.audio) strip.audio.muted = !strip.audio.muted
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
                width: strip.width - 6; height: Math.max(Theme.sp(24), routeLabel.implicitHeight + 2); radius: height / 2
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
                    readonly property string device: strip.routable ? strip.outputName : strip.caption
                    text: (device === "Built-in Speakers" ? "Speakers" : OutputModel.short(device)) + (strip.canRoute ? " \u25BE" : "")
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

            // Level: the percentage people read, the dB engineers do.
            Column {
                id: stripLevel
                anchors.horizontalCenter: parent.horizontalCenter
                opacity: strip.audio ? 1 : 0
                spacing: 0
                HoverHandler { onHoveredChanged: view.center.tip(stripLevel, hovered && !!strip.audio && !view.roomy, view.dB(strip.vol)) }
                RollingNumber {
                    id: stripPercent
                    anchors.horizontalCenter: parent.horizontalCenter
                    value: strip.vol * 100
                    suffix: "%"
                    size: Theme.tBody
                    weight: Theme.wSemibold
                    color: strip.muted || !strip.audio ? Theme.textTertiary : Theme.textPrimary
                }
                Label {
                    visible: view.roomy
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: strip.audio ? view.dB(strip.vol) : ""
                    size: Theme.tCaption
                    rounded: true
                    tabular: true
                    color: Theme.textTertiary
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
                    height: view.faderH
                }
                Slider {
                    id: fader
                    vertical: true
                    enabled: !!strip.audio
                    width: 34
                    height: view.faderH
                    value: strip.vol
                    dim: strip.muted || !strip.audio
                    label: strip.title + " volume"
                    valueText: !strip.audio ? "Unavailable" : strip.muted ? "Muted, " + Math.round(strip.vol * 100) + "%" : Math.round(strip.vol * 100) + "%"
                    fillColor: Qt.alpha(strip.tint, Qt.colorEqual(strip.tint, Theme.fillPlain) ? 0.30 : 0.62)
                    onMoved: v => {
                        if (!strip.audio) return;
                        strip.audio.volume = strip.node === view.sink && view.activeOutput
                            ? Outputs.clampVolume(view.activeOutput.name, v)
                            : v;
                    }
                    onRightClicked: if (strip.audio) strip.audio.muted = !strip.audio.muted
                }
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
            const saved = view.savedRouteFor(st);
            const followItem = {
                kind: "checkbox",
                text: "Follow default",
                checked: saved === "",
                toggled: () => view.followDefault(st)
            };
            return [{ kind: "label", text: "Play on" }, followItem, { kind: "separator" }].concat(view.orderedAllSinks.map(sink => ({
                kind: "checkbox",
                text: view.deviceName(sink) + (sink === view.activeOutput ? " · Current" : ""),
                checked: saved ? saved === sink.name : (!!view.routeCurrent && view.routeCurrent === sink),
                toggled: () => view.route(st, sink)
            })));
        }
        onClosed: view.routeFor = null
    }
    // The Sound tab (Esc closes the output picker first).
    Accessible.role: Accessible.Pane
    Accessible.name: "Sound"

}
