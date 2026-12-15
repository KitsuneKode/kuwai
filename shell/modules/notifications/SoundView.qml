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
        if (keys.route(e)) e.accepted = true;
    }
    readonly property Item focusedItem: Window.activeFocusItem
    onFocusedItemChanged: if (focusedItem && keys.owns(focusedItem)) keys.reveal(focusedItem)
    function reset() { strips.contentX = 0; soundFlick.contentY = 0; routeMenu.close(); }
    function selectFirst() {}
    function back() { if (!routeMenu.open) return false; routeMenu.close(); return true; }

    // The app whose output picker is open (null: none).
    property var routeFor: null
    property Item routeAnchor: null
    property var routeCurrent: null            // where that app plays now
    function route(stream, sink) {
        const serial = stream.properties["object.serial"];
        if (serial && sink) runner.createObject(view, { command: ["pactl", "move-sink-input", String(serial), sink.name] }).running = true;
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
    readonly property var allSinks: all.filter(n => n.type === PwNodeType.AudioSink && !/^easyeffects_/.test(n.name || ""))
    readonly property var sinks: allSinks.filter(n => center.matchesText(deviceName(n)))
    readonly property var sources: all.filter(n => n.type === PwNodeType.AudioSource && center.matchesText(deviceName(n)))

    PwObjectTracker { objects: view.shown ? [view.sink, view.source, ...view.apps, ...view.allSinks, ...view.sources].filter(n => n) : [] }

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
        return n ? (n.nickname || n.description || n.name) : "";
    }

    readonly property real naturalHeight: body.implicitHeight + 8
    ScrollFade { flickable: soundFlick }
    ScrollHint { flickable: soundFlick; anchors { right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: -8 } z: 2 }
    Flickable {
        id: soundFlick
        anchors.fill: parent
        clip: true
        contentHeight: body.implicitHeight + 8
        boundsBehavior: Flickable.DragAndOvershootBounds

        Column {
            id: body
            width: parent.width
            spacing: 22

            // ── Strips ───────────────────────────────────────────────────
            Item {
                width: parent.width
                height: masterStrip.height + 16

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
                            node: view.source
                            title: "Mic"
                            input: true
                            glyph: "microphone"
                            // Orange means "recording now" (the island's dot too).
                            tint: Activities.micInUse ? Theme.orange : "white"
                            caption: view.deviceName(view.source)
                        }
                        Repeater {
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
                    width: masterStrip.width + 8
                    radius: 18
                    color: Theme.wash(0)
                    border.width: 1
                    border.color: Theme.edge(1)
                    Strip {
                        id: masterStrip
                        anchors.centerIn: parent
                        node: view.sink
                        title: "Master"
                        glyph: "speaker-high"
                        tint: "white"
                        caption: view.deviceName(view.sink)
                    }
                }
            }

            // ── Devices ──────────────────────────────────────────────────
            Label {
                x: 4
                width: parent.width - 8
                visible: !!AudioRoute.output && AudioRoute.summary.title !== ""
                wrapMode: Text.Wrap
                text: "Playing on " + AudioRoute.summary.title + " · " + AudioRoute.summary.line
                size: Theme.tFootnote
                color: AudioRoute.summary.eqOn ? Theme.green : Theme.textTertiary
            }
            DeviceList {
                view: view
                title: "Output"
                glyph: "speaker-high"
                nodes: { const names = Outputs.rows.map(r => r.name); return view.sinks.slice().sort((a, b) => names.indexOf(a.name) - names.indexOf(b.name)); }
                current: view.sink
                onPicked: n => Outputs.play(n.name)
            }
            DeviceList {
                view: view
                title: "Input"
                glyph: "microphone"
                nodes: view.sources
                current: view.source
                onPicked: n => Pipewire.preferredDefaultAudioSource = n
            }
            Label {
                visible: view.sinks.length === 0 && view.sources.length === 0 && !!(view.center && view.center.query)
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
        readonly property var audio: node && node.audio ? node.audio : null
        // Where an app plays: the sink its links lead to.
        PwNodeLinkTracker { id: links; node: view.shown && strip.routable ? strip.node : null }
        readonly property var target: {
            const g = (links.linkGroups || []).find(l => l.target && !l.target.isStream);
            return g ? g.target : null;
        }
        readonly property real vol: audio ? audio.volume : 0
        readonly property bool muted: audio ? audio.muted : false

        width: Theme.sp(76)
        height: stripCol.implicitHeight + 16

        Column {
            id: stripCol
            anchors.horizontalCenter: parent.horizontalCenter
            y: 8
            spacing: 6

            // Icon tile
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Theme.sp(32); height: width; radius: 10
                color: Qt.alpha(strip.tint, 0.20)
                border.width: 1
                border.color: Qt.alpha(strip.tint, 0.28)
                ClippingRectangle {
                    anchors.fill: parent
                    anchors.margins: 4
                    radius: 6
                    color: "transparent"
                    visible: strip.icon !== "" && appImg.status === Image.Ready
                    Image { id: appImg; anchors.fill: parent; source: strip.icon; sourceSize: Qt.size(48, 48); asynchronous: true; smooth: true; mipmap: true }
                }
                Icon {
                    anchors.centerIn: parent
                    visible: !(strip.icon !== "" && appImg.status === Image.Ready)
                    color: strip.tint
                    nerd: strip.glyph
                    size: Theme.sp(15)
                }
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                width: strip.width - 8
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                text: strip.title
                size: Theme.tSub
                weight: Theme.wSemibold
            }
            // The device it plays to (apps: a picker), or what it is.
            Rectangle {
                id: routeChip
                anchors.horizontalCenter: parent.horizontalCenter
                width: strip.width - 6; height: Theme.sp(18); radius: height / 2
                color: strip.routable && routeArea.containsMouse ? Theme.pillHover : strip.routable ? Theme.pill : "transparent"
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                Label {
                    anchors.centerIn: parent
                    width: parent.width - 10
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    // No link seen yet (it follows the default output): name that, not "—".
                    text: strip.routable ? view.deviceName(strip.target || view.sink) + " \u25BE" : strip.caption
                    size: Theme.tFootnote
                    color: Theme.textTertiary
                }
                function openRoute(keyboard) {
                    if (routeMenu.open && view.routeFor === strip.node) { routeMenu.close(); return; }
                    view.routeAnchor = routeChip;
                    view.routeCurrent = strip.target;
                    view.routeFor = strip.node;
                    // The shell's one menu (components/ui/ContextMenu): under the chip,
                    // lit on its first row from the keys; at the chip's foot for the pointer.
                    if (keyboard) routeMenu.popup(); else routeMenu.popup(routeChip.width / 2, routeChip.height + Theme.s1);
                }
                activeFocusOnTab: strip.routable
                Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Down) { routeChip.openRoute(true); e.accepted = true; } }
                FocusRing {}
                Accessible.role: strip.routable ? Accessible.ButtonMenu : Accessible.StaticText
                Accessible.name: strip.routable ? strip.title + " plays on " + view.deviceName(strip.target || view.sink) : strip.caption
                Accessible.onPressAction: if (strip.routable) routeChip.openRoute(true)
                MouseArea {
                    id: routeArea
                    anchors.fill: parent
                    enabled: strip.routable
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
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
                    vertical: true
                    width: 34
                    height: 150
                    value: strip.vol
                    dim: strip.muted
                    fillColor: Qt.alpha(strip.tint, strip.tint === Qt.color("white") ? 0.30 : 0.62)
                    onMoved: v => { if (strip.audio) strip.audio.volume = v; }
                    onRightClicked: if (strip.audio) strip.audio.muted = !strip.audio.muted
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
                    color: strip.muted ? Theme.textTertiary : Theme.textPrimary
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
                anchors.horizontalCenter: parent.horizontalCenter
                width: Theme.sp(34); height: Theme.sp(26); radius: height / 2
                color: strip.muted ? Qt.alpha(Theme.red, 0.85) : muteArea.containsMouse ? Theme.pillHover : Theme.pill
                scale: muteArea.pressed ? Theme.pressScaleSmall : 1
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                Behavior on scale { NumberAnimation { duration: muteArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                Icon {
                    anchors.centerIn: parent
                    readonly property bool input: strip.input || (!!strip.node && !strip.node.isSink && !strip.node.isStream)
                    color: strip.muted ? "white" : Theme.textSecondary
                    nerd: input ? (strip.muted ? "microphone-slash" : "microphone") : (strip.muted ? "speaker-simple-x" : "speaker-high")
                    size: Theme.sp(Theme.glyphS)
                }
                MouseArea {
                    id: muteArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onContainsMouseChanged: view.center.tip(parent, containsMouse, strip.muted ? "Unmute " + strip.title : "Mute " + strip.title + "  (or right-click the fader)")
                    onClicked: if (strip.audio) strip.audio.muted = !strip.audio.muted
                }
                activeFocusOnTab: !!strip.audio
                Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { if (strip.audio) strip.audio.muted = !strip.audio.muted; e.accepted = true; } }
                FocusRing {}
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
        title: "Play on"
        items: {
            const st = view.routeFor;
            return [{ kind: "label", text: "Play on" }].concat(view.allSinks.map(sink => ({
                kind: "checkbox", text: view.deviceName(sink), checked: view.routeCurrent === sink,
                toggled: () => view.route(st, sink)
            })));
        }
        onClosed: view.routeFor = null
    }
    // The Sound tab (Esc closes the output picker first).
    Accessible.role: Accessible.Pane
    Accessible.name: "Sound"

}
