// Now Playing, grown out of the island (Apple's expanded music activity):
//
//   [art]  Title                         ▂▅▃▆▄   ← live, in the art's colour
//          Artist · App
//   1:24  ━━━━━━━━━━━●────────────  −1:34       ← drag or click to seek
//   ⤨      ⏮      ⏯      ⏭      ↻      🎧
//
// Shuffle and repeat show only when the player supports them; the last
// button is where it plays (the Sound tab: outputs, per-app). The art and
// title take you to the player. Keys: Space play/pause, ← → ±10 s (⇧ ±30 s),
// N / P next / previous, S shuffle, R repeat, L the player's own action
// (♥ in Cider, copy link in a web player: bin/kuwai-player), ↵/G the player, O the output, Esc closes.
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import qs.config
import qs.components
import qs.services

FocusScope {
    id: np
    focus: true
    Accessible.role: Accessible.Grouping
    Accessible.name: Island.titleOf("media")
    Accessible.description: np.p ? (Media.title(np.p) || "Unknown") + ". Space plays or pauses, Left and Right seek, N and P skip" : "Nothing playing"
    implicitWidth: Theme.textScale > 1.4 ? Theme.panelM : Theme.panelS
    implicitHeight: 212 + titleSpill + Theme.sp(48) - 48 + (Island.via === "key" && np.p ? Theme.sp(30) : 0)
    readonly property real titleSpill: Math.max(0, titles.height - art.height)

    readonly property var p: Media.active
    readonly property color tint: Media.artColor
    Component.onCompleted: { Media.watch(); readLove(); }
    Component.onDestruction: Media.unwatch()

    function button(id, p, playing, shuffle, loop) {
        const none = !p;
        switch (id) {
        case "shuffle": return { g: "shuffle", tip: "Shuffle", show: !none && p.shuffleSupported, on: !none && shuffle, ok: !none && p.canControl, size: Theme.glyphM, act: () => p.shuffle = !p.shuffle };
        case "previous": return { g: "skip-back", tip: "Previous", show: true, ok: !none && p.canGoPrevious, size: Theme.tTitle1, act: () => p.previous() };
        case "play": return { g: playing ? "pause" : "play", tip: playing ? "Pause" : "Play", show: true, ok: !none && p.canTogglePlaying, size: Theme.glyphPlay, big: true, act: () => p.togglePlaying() };
        case "next": return { g: "skip-forward", tip: "Next", show: true, ok: !none && p.canGoNext, size: Theme.tTitle1, act: () => p.next() };
        case "loop": return { g: loop === MprisLoopState.Track ? "repeat-once" : "repeat", tip: loop === MprisLoopState.Track ? "Repeat one" : "Repeat", show: !none && p.loopSupported,
                              on: !none && loop !== MprisLoopState.None, ok: !none && p.canControl, size: Theme.glyphM, act: () => np.cycleLoop() };
        default: return { g: "headphones", tip: "Plays on " + (PwState.defaultSink ? (PwState.defaultSink.nickname || PwState.defaultSink.description) : "…"), show: true, ok: true, size: Theme.glyphM,
                          act: how => { Island.close(); Notifs.toggleCenter("sound", how || "pointer", Island.screen); } };
        }
    }
    function nudge(s) { if (p && p.canSeek && Media.length > 0) Media.seekTo((Media.position + s) / Media.length); }
    Keys.onPressed: event => {
        Island.noteKey();
        const k = event.key, shift = event.modifiers & Qt.ShiftModifier;
        if (!p) return;
        if (k === Qt.Key_Space) p.togglePlaying();
        else if (k === Qt.Key_Right) nudge(shift ? 30 : 10);
        else if (k === Qt.Key_Left) nudge(shift ? -30 : -10);
        else if (k === Qt.Key_N && p.canGoNext) p.next();
        else if (k === Qt.Key_P && p.canGoPrevious) p.previous();
        else if (k === Qt.Key_S && p.shuffleSupported) p.shuffle = !p.shuffle;
        else if (k === Qt.Key_R && p.loopSupported) np.cycleLoop();
        else if (k === Qt.Key_L && np.kind !== "") np.contextAct();
        else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_G) { Media.goTo(); Island.close(); }
        else if (k === Qt.Key_O) { Island.close(); Notifs.toggleCenter("sound", "key", Island.screen); }
        else return;
        event.accepted = true;
    }
    // ── What this player can do beyond MPRIS (bin/kuwai-player) ──────────
    // Cider: Love (Apple Music rating). A web player that tells us its page
    // (Chromium-family browsers do; Firefox/Zen don't): copy the link, at
    // this second for YouTube. Anything else: no extra button.
    readonly property string pageUrl: {
        const m = p && p.metadata ? p.metadata : null;
        const u = m ? String(m["xesam:url"] || "") : "";
        return /^https?:\/\//.test(u) ? u : "";
    }
    readonly property string kind: !p ? "" : /cider/i.test(p.identity || "") ? "cider" : pageUrl ? "link" : ""
    readonly property bool youtube: /youtube\.com\/watch|youtu\.be\//.test(pageUrl)
    property var loved: ({})                       // track → loved, read from Cider and kept after a click
    readonly property string trackKey: p ? (p.trackTitle || "") + "|" + (p.trackArtist || "") : ""
    readonly property bool isLoved: !!loved[trackKey]
    property string note: ""                       // a short answer in the subtitle line
    Timer { id: noteFor; interval: 2600; onTriggered: np.note = "" }
    function say(t) { note = t; noteFor.restart(); }
    Process {
        id: act
        property var onOk: null
        stderr: StdioCollector { id: actErr }
        onExited: code => {
            if (code === 0) { if (act.onOk) act.onOk(); }
            else np.say((actErr.text || "Didn't work").trim().split("\n").pop());
        }
    }
    Process {
        id: loveRead
        stdout: StdioCollector { id: loveOut }
        onExited: code => {
            if (code !== 0 || !np.p) return;
            let s = null;
            try { s = JSON.parse(loveOut.text); } catch (e) { return; }
            if (!s || s.title !== (np.p.trackTitle || "")) return;
            const l = Object.assign({}, np.loved); l[np.trackKey] = !!s.loved; np.loved = l;
        }
    }
    Timer { id: loveSettle; interval: 700; onTriggered: np.readLove() }
    function readLove() {
        if (kind !== "cider" || loveRead.running) return;
        loveRead.command = [Paths.bin + "/kuwai-player", "cider", "state"];
        loveRead.running = true;
    }
    onTrackKeyChanged: loveSettle.restart()
    onKindChanged: loveSettle.restart()
    function run(args, ok) { if (act.running) return; act.onOk = ok; act.command = [Paths.bin + "/kuwai-player", ...args]; act.running = true; }
    function contextAct() {
        if (kind === "cider") {
            const key = trackKey, was = isLoved;
            run(["cider", was ? "unlove" : "love"], () => {
                const l = Object.assign({}, np.loved); l[key] = !was; np.loved = l;
                np.say(was ? "Removed love" : "Loved");
                loveSettle.restart();
            });
        } else if (kind === "link") {
            const at = youtube ? Math.floor(Media.position) : 0;
            run(["link", pageUrl, String(at)], () => np.say(at > 0 ? "Link copied at " + Media.clock(at) : "Link copied"));
        }
    }
    function cycleLoop() {
        p.loopState = p.loopState === MprisLoopState.None ? MprisLoopState.Playlist
                    : p.loopState === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None;
    }

    // Nothing to play.
    Column {
        visible: !np.p
        anchors.centerIn: parent
        spacing: 6
        Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "music-notes"; size: Theme.tTitle2; color: Theme.textTertiary }
        Label { anchors.horizontalCenter: parent.horizontalCenter; text: "Nothing playing"; size: Theme.tSub; color: Theme.textSecondary }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, np.width - 2 * Theme.s5)      // wraps rather than run off both sides (200 %)
            wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
            text: "Start something in any player and it shows here."; size: Theme.tFootnote; color: Theme.textTertiary
        }
    }

    Item {
        visible: !!np.p
        anchors { fill: parent; margins: 22 }

        // ── Art, title, live waveform ────────────────────────────────────
        ClippingRectangle {
            id: art
            readonly property bool video: cover.wide || cover.framed
            width: video ? 96 : 64; height: video ? 54 : 64; radius: video ? Theme.r2 : 14
            color: Theme.wash(2)
            // The shared cover: art, else a frame of the playing window (a film), else the note.
            ArtImage { id: cover; anchors.fill: parent; source: Media.art; px: 128; windowSource: np.p && !Media.art ? Media.windowShowing(np.p) : null }
            ImageEdge { radius: art.radius }
            scale: artArea.pressed ? Theme.pressScaleSmall : 1
            Behavior on scale { NumberAnimation { duration: artArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        }
        Column {
            id: titles
            anchors { left: art.right; leftMargin: 14; right: ctx.visible ? ctx.left : wave.left; rightMargin: 12 }
            y: art.y + Math.max(0, (art.height - height) / 2)
            spacing: 3
            Label { width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight; text: np.p ? (Media.title(np.p) || "Unknown") : ""; size: Theme.tHeadline; weight: Theme.wSemibold }
            Label {
                width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                text: np.note !== "" ? np.note : np.p ? [np.p.trackArtist || Media.byline(np.p), np.p.trackArtist ? np.p.identity : ""].filter(x => x).join(" · ") : ""
                size: Theme.tBody; color: np.note !== "" ? np.tint : Theme.textSecondary
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            }
        }
        MouseArea {
            id: artArea
            anchors { left: art.left; right: titles.right; top: art.top; bottom: art.bottom }
            cursorShape: Qt.PointingHandCursor
            onClicked: { Media.goTo(); Island.close(); }
            Accessible.role: Accessible.Button
            Accessible.name: "Go to " + (np.p ? np.p.identity : "the player") + ": " + (np.p ? (Media.title(np.p) || "Unknown") : "")
            Accessible.onPressAction: { Media.goTo(); Island.close(); }
        }
        Tip { anchors.horizontalCenter: undefined; x: 0; text: "Go to " + (np.p ? np.p.identity : "the player"); shown: artArea.containsMouse; below: true }

        // The player's own action: ♥ for Cider, a link for web players.
        Item {
            id: ctx
            visible: np.kind !== ""
            anchors { right: wave.left; rightMargin: 8; verticalCenter: art.verticalCenter }
            width: 34; height: 34
            Rectangle {
                anchors.fill: parent; radius: width / 2
                color: ctxArea.containsMouse ? Theme.ghostHover : np.isLoved && np.kind === "cider" ? Qt.alpha(np.tint, 0.18) : "transparent"
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            }
            Icon {
                anchors.centerIn: parent
                color: np.kind === "cider" && np.isLoved ? np.tint : Theme.textPrimary
                opacity: act.running ? 0.5 : 1
                scale: ctxArea.pressed ? Theme.pressScaleSmall : 1
                Behavior on scale { NumberAnimation { duration: ctxArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                nerd: np.kind === "cider" ? (np.isLoved ? "heart" : "heart-straight") : "link"
                size: Theme.glyphS
            }
            MouseArea { id: ctxArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: np.contextAct() }
            Accessible.role: np.kind === "cider" ? Accessible.CheckBox : Accessible.Button
            Accessible.name: np.kind === "cider" ? "Love this song" : np.youtube ? "Copy link at " + Media.clock(Media.position) : "Copy link"
            Accessible.checkable: np.kind === "cider"
            Accessible.checked: np.kind === "cider" && np.isLoved
            Accessible.onPressAction: np.contextAct()
            Accessible.onToggleAction: np.contextAct()
            Tip {
                text: np.kind === "cider" ? (np.isLoved ? "Loved · click to undo" : "Love this song (Apple Music)")
                    : np.youtube ? "Copy link at " + Media.clock(Media.position) : "Copy link"
                shown: ctxArea.containsMouse; below: true
            }
        }

        // Live level of what's playing, in the art's colour; flat while paused.
        Item {
            id: wave
            anchors { right: parent.right; verticalCenter: art.verticalCenter }
            width: 40; height: 24
            PwObjectTracker { objects: PwState.defaultSink ? [PwState.defaultSink] : [] }
            PwNodePeakMonitor { id: peak; node: PwState.defaultSink; enabled: Media.playing }
            readonly property real level: peak.enabled ? (peak.peaks && peak.peaks.length ? Math.max(...peak.peaks) : (peak.peak || 0)) : 0
            // One 20 Hz tick sets the bars straight, as the notch does
            // (IslandRest): a 90 ms Behavior restarted by every peak, plus a
            // timer per bar, redrew the panel on every frame while it played.
            property real shown: 0
            property var jitter: Array(6).fill(1)
            property int tick: 0
            Timer {
                running: peak.enabled; interval: 50; repeat: true
                onTriggered: {
                    wave.tick++;
                    if (!Theme.reduceMotion && wave.tick % 3 === 0)
                        wave.jitter = wave.jitter.map(() => 0.7 + Math.random() * 0.5);
                    wave.shown = wave.level;
                }
            }
            Row {
                anchors.centerIn: parent
                spacing: 3
                Repeater {
                    model: 6
                    Rectangle {
                        required property int index
                        readonly property real shape: [0.45, 0.8, 1, 0.7, 0.9, 0.5][index]
                        readonly property real jitter: wave.jitter[index]
                        anchors.verticalCenter: parent.verticalCenter
                        width: 3; radius: 1.5
                        readonly property real liveH: Math.max(3, 22 * Math.min(1, wave.shown * shape * jitter * 1.8))
                        readonly property real pauseH: Math.max(4, 20 * shape * 0.45)
                        height: Media.playing ? liveH : pauseH
                        color: np.tint
                        opacity: Media.playing ? 1 : 0.55
                        // Settling to the pause silhouette still eases; live bars don't.
                        Behavior on height { enabled: !Media.playing; NumberAnimation { duration: Theme.waveSettleMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }
                        Behavior on color { ColorAnimation { duration: Theme.artMs } }
                    }
                }
            }
        }

        // ── Time and scrubber ────────────────────────────────────────────
        Item {
            id: scrub
            anchors { left: parent.left; right: parent.right; top: art.bottom; topMargin: 18 + np.titleSpill }
            height: 18
            readonly property bool can: !!np.p && np.p.canSeek && Media.length > 0
            // While dragging, the knob follows you; the player seeks on release.
            property real dragF: -1
            readonly property real f: dragF >= 0 ? dragF : Media.fraction
            Label {
                id: elapsed
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                width: Theme.sp(44)        // holds a time: grows with the text
                text: Media.clock(scrub.f * Media.length)
                size: Theme.tFootnote; color: Theme.textTertiary
                tabular: true
            }
            Label {
                id: remain
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                width: Theme.sp(44); horizontalAlignment: Text.AlignRight
                text: Media.length > 0 ? "−" + Media.clock(Media.length - scrub.f * Media.length) : ""
                size: Theme.tFootnote; color: Theme.textTertiary
                tabular: true
            }
            Item {
                id: track
                anchors { left: elapsed.right; right: remain.left; leftMargin: 6; rightMargin: 6; verticalCenter: parent.verticalCenter }
                height: 18
                // Screen readers: a slider (value 0–1, the item's own from/to/value), a twentieth a step.
                readonly property real value: scrub.f
                readonly property real from: 0
                readonly property real to: 1
                Accessible.role: Accessible.Slider
                Accessible.name: "Position, " + Media.clock(scrub.f * Media.length) + " of " + Media.clock(Media.length)
                Accessible.onIncreaseAction: if (scrub.can) Media.seekTo(Math.min(1, Media.fraction + 0.05))
                Accessible.onDecreaseAction: if (scrub.can) Media.seekTo(Math.max(0, Media.fraction - 0.05))
                readonly property bool active: trackArea.containsMouse || trackArea.pressed
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: track.active ? 8 : 5; radius: height / 2
                    color: Theme.wash(3)
                    Behavior on height { NumberAnimation { duration: Theme.quickMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    Rectangle {
                        width: parent.width * scrub.f
                        height: parent.height; radius: parent.radius
                        color: track.active ? np.tint : Qt.rgba(1, 1, 1, 0.85)
                        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                    }
                }
                MouseArea {
                    id: trackArea
                    anchors { fill: parent; topMargin: -6; bottomMargin: -6 }
                    enabled: scrub.can
                    hoverEnabled: true
                    cursorShape: scrub.can ? Qt.PointingHandCursor : Qt.ArrowCursor
                    preventStealing: true
                    function at(x) { return Math.max(0, Math.min(1, x / width)); }
                    onPressed: mouse => scrub.dragF = at(mouse.x)
                    onPositionChanged: mouse => { if (pressed) scrub.dragF = at(mouse.x); }
                    onReleased: mouse => { Media.seekTo(at(mouse.x)); release.restart(); }
                    onCanceled: scrub.dragF = -1
                }
                // Hold the dropped spot until the player reports its new position.
                Timer { id: release; interval: 350; onTriggered: scrub.dragF = -1 }
            }
        }

        // ── Controls ─────────────────────────────────────────────────────
        Item {
            id: transport
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: keyHints.visible ? keyHints.height + Theme.s2 : 0 }
            height: Theme.sp(48)
            Row {
                id: mid
                x: Math.min((transport.width - width) / 2, transport.width - outBtn.width - Theme.s2 - width)
                spacing: 18
                Repeater {
                    model: ["shuffle", "previous", "play", "next", "loop"]
                    CtlButton { required property string modelData; kind: modelData }
                }
            }
            CtlButton { id: outBtn; kind: "output"; anchors.right: parent.right }
        }
        KeyHints {
            id: keyHints
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
            visible: Island.via === "key"
            hints: [["space", "Play"], ["←→", "Seek"], ["N P", "Next, back"], ["↵", "Go to it"], ["esc", "Back"]]
        }
    }

    component CtlButton: Item {
        id: btn
        property string kind
        readonly property var b: np.button(kind, np.p, np.p ? np.p.isPlaying : false, np.p ? np.p.shuffle : false, np.p ? np.p.loopState : 0)
        visible: b.show || kind === "shuffle" || kind === "loop"
        enabled: b.show
        Accessible.ignored: true
        width: Theme.sp(b.big ? 48 : 36); height: Theme.sp(48)
        opacity: !b.show ? 0 : b.ok ? 1 : 0.3
        Rectangle {
            id: face
            anchors.centerIn: parent
            width: Theme.sp(btn.b.big ? 48 : 34); height: width; radius: width / 2
            color: btnArea.containsMouse ? Theme.ghostHover : btn.b.on ? Qt.alpha(np.tint, 0.18) : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            activeFocusOnTab: btn.b.ok
            Keys.onSpacePressed: btn.b.act("key")
            Keys.onReturnPressed: btn.b.act("key")
            Keys.onEnterPressed: btn.b.act("key")
            FocusRing {}
            Accessible.ignored: !btn.b.show
            Accessible.role: Accessible.Button
            Accessible.name: btn.b.tip
            Accessible.description: btn.b.on ? "On" : ""
            Accessible.onPressAction: if (btn.b.ok) btn.b.act("key")
        }
        Icon {
            anchors.centerIn: parent
            color: btn.b.on ? np.tint : Theme.textPrimary
            scale: btnArea.pressed ? Theme.pressScale : 1
            Behavior on scale { NumberAnimation { duration: btnArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            name: btn.b.g
            style: ["play", "pause", "skip-back", "skip-forward"].indexOf(btn.b.g) >= 0 ? "fill" : "auto"
            size: Theme.sp(btn.b.size)
        }
        Rectangle {
            visible: !!btn.b.on
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 4 }
            width: 4; height: 4; radius: 2
            color: np.tint
        }
        MouseArea { id: btnArea; anchors.fill: parent; enabled: btn.b.ok; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: btn.b.act("pointer") }
        Tip { text: btn.b.tip; shown: btnArea.containsMouse || face.activeFocus; below: true }
    }
}
