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
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import qs.config
import qs.components
import qs.services
import "../../services/mediaFrame.mjs" as Frame
import "../../services/shazam.mjs" as ShazamLogic
import "lyrics.mjs" as L

FocusScope {
    id: np
    focus: true
    Accessible.role: Accessible.Grouping
    Accessible.name: Island.titleOf("media")
    Accessible.description: np.p ? (Media.title(np.p) || "Unknown") + ". Space plays or pauses, Left and Right seek, N and P skip" : "Nothing playing"
    implicitWidth: Theme.textScale > 1.4 ? Theme.panelM : Theme.panelS
    implicitHeight: np.lyricsOpen || np.shazamOpen ? Math.min(Theme.panelMaxH - Theme.s5 * 2, Theme.sp(396)) : (212 + titleSpill + Theme.sp(48) - 48 + (Island.via === "key" && np.p ? Theme.sp(30) : 0))
    readonly property real titleSpill: Math.max(0, titles.height - art.height)

    property bool shazamOpen: Activities.shazamPanel
    property string shazamQuery: ""
    readonly property var shazamItems: shazamOpen ? ShazamLogic.filterHistory(Activities.shazamHistory || [], shazamQuery) : []
    onShazamQueryChanged: shzList.positionViewAtBeginning()
    onShazamOpenChanged: if (Activities.shazamPanel !== shazamOpen) Activities.shazamPanel = shazamOpen
    Connections {
        target: Activities
        function onShazamPanelChanged() { np.shazamOpen = Activities.shazamPanel; }
    }
    Component.onDestruction: { Media.unwatch(); Activities.shazamPanel = false; Island.popLayer("media-lyrics"); }

    property bool lyricsOpen: false
    property var lyricsStage: null
    property var lyrics: ({ status: "idle", lines: [], synced: false, source: "" })
    property string lyricsFor: ""
    readonly property var track: ({
        title: np.p ? (np.p.trackTitle || "") : "",
        artist: np.p ? (np.p.trackArtist || "") : "",
        album: np.p && np.p.metadata ? String(np.p.metadata["xesam:album"] || "") : "",
        length: Media.length
    })
    readonly property string lyricsKey: np.lyricsOpen && np.p ? L.trackKey(np.track) : ""
    readonly property int lyricLine: np.lyricsOpen && np.lyrics.synced ? L.activeIndex(np.lyrics.lines, Media.position) : -1
    onLyricsOpenChanged: {
        if (lyricsOpen) Island.pushLayer("media-lyrics", "", () => { np.lyricsOpen = false; }, false);
        else { Island.popLayer("media-lyrics"); lyricsSoon.stop(); lyricsProc.running = false; }
        askLyrics();
    }
    onLyricsKeyChanged: askLyrics()
    onLyricsStageChanged: askLyrics()
    function askLyrics() {
        if (!lyricsOpen) return;
        if (lyricsStage) { lyrics = L.fromHelper(lyricsStage); lyricsFor = lyricsKey; return; }
        if (lyricsKey === lyricsFor && lyrics.status !== "error") return;
        lyricsProc.running = false;
        if (lyricsKey === "") { lyrics = { status: np.p ? "none" : "idle", lines: [], synced: false, source: "" }; lyricsFor = ""; return; }
        lyrics = { status: "loading", lines: [], synced: false, source: "" };
        lyricsSoon.restart();
    }
    Timer {
        id: lyricsSoon
        interval: Theme.hoverLeaveMs
        onTriggered: {
            if (!np.lyricsOpen || np.lyricsStage || np.lyricsKey === "") return;
            lyricsProc.want = np.lyricsKey;
            lyricsProc.command = [Paths.bin + "/kuwai-lyrics"].concat(L.helperArgs(np.track));
            lyricsProc.running = true;
        }
    }
    Process {
        id: lyricsProc
        property string want: ""
        stdout: StdioCollector {
            onStreamFinished: {
                if (lyricsProc.want !== np.lyricsKey || !np.lyricsOpen) return;
                np.lyrics = L.parseHelperLine(text);
                np.lyricsFor = lyricsProc.want;
            }
        }
        onExited: code => { if (code !== 0 && lyricsProc.want === np.lyricsKey && np.lyrics.status === "loading") np.lyrics = { status: "error", lines: [], synced: false, source: "" }; }
    }
    function seekLine(i) {
        const line = lyrics.lines[i];
        const f = L.seekFraction(line, !!p && p.canSeek, Media.length);
        if (f >= 0) Media.seekTo(f);
    }
    function retryLyrics() { lyricsFor = ""; askLyrics(); }

    readonly property var p: Media.active
    readonly property color tint: Media.artColor
    Component.onCompleted: { Media.watch(); readLove(); }

    readonly property string videoKind: Frame.videoKind(p, cover.ready && cover.wide)
    readonly property string videoKey: visible && !shazamOpen && !lyricsOpen && videoKind && !Media.staged && MediaFrame.open ? MediaFrame.key : ""
    readonly property var videoWindow: videoKey && p ? Frame.sourceWindow(p, Hyprland.toplevels.values) : null
    readonly property string videoAddress: Frame.windowAddress(videoWindow)
    readonly property bool video: !!videoKind && (Media.staged || (!!videoAddress && Hyprland.usingLua))
    readonly property bool captions: video && (videoKind === "mpv" || videoKind === "vlc")
    onVideoKeyChanged: {
        chromeHint.stop();
        if (videoKey && !videoAddress && !MediaFrame.needsWindow) Hyprland.refreshToplevels();
    }
    function chromePipVisible() {
        return Hyprland.toplevels.values.some(w => /^picture[- ]in[- ]picture\b/i.test(w.title || ""));
    }
    Timer {
        id: chromeHint
        interval: Theme.panelFirstPollMs
        onTriggered: if (np.video && np.videoKind === "chrome" && !np.chromePipVisible()) np.say("Check Chrome's Alt+P PiP extension")
    }
    function videoAction(cc) {
        if (Media.staged || !video || !videoKey || !videoAddress || (cc && !captions)) return;
        const source = Frame.sourceWindow(p, Hyprland.toplevels.values);
        if (!MediaFrame.open || Frame.windowAddress(source) !== videoAddress) return;
        if (videoKind === "chrome" && !chromePipVisible()) chromeHint.restart();
        Hyprland.dispatch(`kuwai.actions.video("0x${videoAddress}", "${cc ? "captions" : "pip"}")`);
    }

    function button(id, p, playing, shuffle, loop) {
        const none = !p;
        switch (id) {
        case "pip": return { g: "picture-in-picture", tip: np.videoKind === "chrome" ? "Picture-in-picture (Alt+P extension)" : "Picture-in-picture", show: np.video, ok: np.video, size: Theme.glyphL, act: () => np.videoAction(false) };
        case "captions": return { g: "closed-captioning", tip: "Toggle subtitles", show: np.captions, ok: np.captions, size: Theme.glyphL, act: () => np.videoAction(true) };
        case "shuffle": return { g: "shuffle", tip: "Shuffle", show: !none && p.shuffleSupported, on: !none && shuffle, ok: !none && p.canControl, size: Theme.glyphM, act: () => p.shuffle = !p.shuffle };
        case "previous": return { g: "skip-back", tip: "Previous", show: true, ok: !none && p.canGoPrevious, size: Theme.tTitle1, act: () => p.previous() };
        case "play": return { g: playing ? "pause" : "play", tip: playing ? "Pause" : "Play", show: true, ok: !none && p.canTogglePlaying, size: Theme.glyphPlay, big: true, act: () => p.togglePlaying() };
        case "next": return { g: "skip-forward", tip: "Next", show: true, ok: !none && p.canGoNext, size: Theme.tTitle1, act: () => p.next() };
        case "loop": return { g: loop === MprisLoopState.Track ? "repeat-once" : "repeat", tip: loop === MprisLoopState.Track ? "Repeat one" : "Repeat", show: !none && p.loopSupported,
                              on: !none && loop !== MprisLoopState.None, ok: !none && p.canControl, size: Theme.glyphM, act: () => np.cycleLoop() };
        case "shazam": return { g: "waveform", mark: "shazam", tip: Activities.shazamListening ? "Listening with Shazam" : "Shazam · identify song & history (Z)", show: true, on: Activities.shazamListening || np.shazamOpen, ok: true, size: Theme.glyphM,
                          act: () => { np.shazamOpen = !np.shazamOpen; } };
        default: return { g: "headphones", tip: "Plays on " + (PwState.defaultSink ? (PwState.defaultSink.nickname || PwState.defaultSink.description) : "…"), show: true, ok: true, size: Theme.glyphM,
                          act: how => { Island.close(); Notifs.toggleCenter("sound", how || "pointer", Island.screen); } };
        }
    }
    function nudge(s) { if (p && p.canSeek && Media.length > 0) Media.seekTo((Media.position + s) / Media.length); }
    Keys.onPressed: event => {
        Island.noteKey();
        const k = event.key, shift = event.modifiers & Qt.ShiftModifier;
        if (k === Qt.Key_Z && !shazamInput.activeFocus) { np.shazamOpen = !np.shazamOpen; event.accepted = true; return; }
        if (k === Qt.Key_Y && !np.shazamOpen) { np.lyricsOpen = !np.lyricsOpen; event.accepted = true; return; }
        if (np.shazamOpen) {
            if (k === Qt.Key_Escape) {
                if (shazamInput.text) shazamInput.clear();
                else np.shazamOpen = false;
                event.accepted = true;
            }
            return;
        }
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
        visible: !np.p && !np.shazamOpen && !np.lyricsOpen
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
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            implicitWidth: emptyShzRow.implicitWidth + Theme.s4 * 2
            height: Theme.sp(30); radius: height / 2
            color: emptyShzArea.containsMouse ? Theme.pillHover : Theme.wash(2)
            border.width: 1; border.color: Activities.shazamListening ? Theme.accent : Theme.edge(1)
            activeFocusOnTab: visible
            Keys.onSpacePressed: np.shazamOpen = true
            Keys.onReturnPressed: np.shazamOpen = true
            Keys.onEnterPressed: np.shazamOpen = true
            FocusRing {}
            Accessible.role: Accessible.Button
            Accessible.name: Activities.shazamListening ? "Listening with Shazam" : "Open Shazam"
            Accessible.onPressAction: np.shazamOpen = true
            Row {
                id: emptyShzRow
                anchors.centerIn: parent
                spacing: Theme.s2
                ShazamMark { anchors.verticalCenter: parent.verticalCenter; size: Theme.sp(Theme.glyphS) }
                Label { anchors.verticalCenter: parent.verticalCenter; text: Activities.shazamListening ? "Listening…" : "Shazam"; size: Theme.tSub; weight: Theme.wMedium }
            }
            MouseArea { id: emptyShzArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: np.shazamOpen = true }
        }
    }

    Item {
        visible: !!np.p && !np.shazamOpen && !np.lyricsOpen
        anchors { fill: parent; margins: 22 }

        // ── Art, title, live waveform ────────────────────────────────────
        ClippingRectangle {
            id: art
            readonly property bool video: cover.wide || cover.framed
            width: video ? 96 : 64; height: video ? 54 : 64; radius: video ? Theme.r2 : 14
            color: Theme.wash(2)
            // The shared cover: art, else the video's one still (MediaFrame), else the note.
            ArtImage { id: cover; anchors.fill: parent; source: Media.cover; px: 128; player: np.p; frame: MediaFrame }
            ImageEdge { radius: art.radius }
            scale: artArea.pressed ? Theme.pressScaleSmall : 1
            Behavior on scale { NumberAnimation { duration: artArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        }
        Column {
            id: titles
            anchors { left: art.right; leftMargin: 14; right: lyricsBtn.left; rightMargin: 12 }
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
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: { Media.goTo(); Island.close(); }
            Accessible.role: Accessible.Button
            Accessible.name: "Go to " + (np.p ? np.p.identity : "the player") + ": " + (np.p ? (Media.title(np.p) || "Unknown") : "")
            Accessible.onPressAction: { Media.goTo(); Island.close(); }
        }
        Tip { anchors.horizontalCenter: undefined; x: 0; text: "Go to " + (np.p ? np.p.identity : "the player"); shown: artArea.containsMouse; below: true }

        Item {
            id: lyricsBtn
            anchors { right: ctx.visible ? ctx.left : wave.left; rightMargin: Theme.s1; verticalCenter: art.verticalCenter }
            width: Theme.sp(34); height: width
            activeFocusOnTab: true
            Keys.onSpacePressed: np.lyricsOpen = true
            Keys.onReturnPressed: np.lyricsOpen = true
            Keys.onEnterPressed: np.lyricsOpen = true
            FocusRing {}
            Rectangle {
                anchors.fill: parent; radius: width / 2
                color: lyricsArea.containsMouse ? Theme.ghostHover : "transparent"
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            }
            Icon {
                anchors.centerIn: parent
                name: "quotes"
                size: Theme.sp(Theme.glyphS)
                color: Theme.textPrimary
                scale: lyricsArea.pressed ? Theme.pressScaleSmall : 1
                Behavior on scale { NumberAnimation { duration: lyricsArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            }
            MouseArea { id: lyricsArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: np.lyricsOpen = true }
            Accessible.role: Accessible.Button
            Accessible.name: "Lyrics"
            Accessible.description: "Y"
            Accessible.onPressAction: np.lyricsOpen = true
            Tip { text: "Lyrics (Y)"; shown: lyricsArea.containsMouse || lyricsBtn.activeFocus; below: true }
        }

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
            PwObjectTracker { objects: peak.enabled && PwState.defaultSink ? [PwState.defaultSink] : [] }
            PwNodePeakMonitor { id: peak; node: PwState.defaultSink; enabled: wave.visible && Media.playing && !Theme.reduceMotion && !Saver.showing && !Saver.locked && !Saver.screensOff }
            readonly property real level: peak.enabled ? (peak.peaks && peak.peaks.length ? Math.max(...peak.peaks) : (peak.peak || 0)) : 0
            // One 20 Hz tick sets the bars straight, as the notch does
            // (IslandRest): a 90 ms Behavior restarted by every peak, plus a
            // timer per bar, redrew the panel on every frame while it played.
            property real shown: 0
            property var jitter: Array(6).fill(1)
            property int tick: 0
            Timer {
                running: peak.enabled; interval: Theme.meterFrameMs; repeat: true
                onTriggered: {
                    wave.tick++;
                    const next = wave.level;
                    const moved = Math.abs(next - wave.shown) > 0.005;
                    if (!Theme.reduceMotion && wave.tick % 3 === 0 && (next > 0.005 || moved))
                        wave.jitter = wave.jitter.map(() => 0.7 + Math.random() * 0.5);
                    if (moved) wave.shown = next;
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
                        height: peak.enabled ? liveH : pauseH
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
            readonly property bool extras: np.video && !!np.p && (np.p.shuffleSupported || np.p.loopSupported)
            readonly property int slotsNeeded: extras ? 8 : 6
            readonly property real room: width - Theme.sp(48) - Theme.s2 * 2
            readonly property real slot: Math.max(0, Math.min(Theme.sp(np.video ? 40 : 36), room / slotsNeeded))
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: keyHints.visible ? keyHints.height + Theme.s2 : 0 }
            height: Theme.sp(48)
            CtlButton { id: shazamBtn; kind: "shazam"; anchors.left: parent.left }
            Row {
                id: mid
                x: Math.max(shazamBtn.width + Theme.s1, Math.min((transport.width - width) / 2, transport.width - outBtn.width - Theme.s2 - width))
                spacing: Math.max(0, Math.min(Theme.s4, (transport.room - transport.slotsNeeded * transport.slot) / (transport.slotsNeeded - 2)))
                Repeater {
                    model: !np.video ? ["shuffle", "previous", "play", "next", "loop"]
                        : transport.extras ? ["shuffle", "captions", "previous", "play", "next", "pip", "loop"]
                        : ["captions", "previous", "play", "next", "pip"]
                    CtlButton { required property string modelData; kind: modelData }
                }
            }
            CtlButton { id: outBtn; kind: "output"; anchors.right: parent.right }
        }
        KeyHints {
            id: keyHints
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
            visible: Island.via === "key"
            hints: [["space", "Play"], ["←→", "Seek"], ["N P", "Next, back"], ["Z", "Shazam"], ["↵", "Go to it"], ["esc", "Back"]]
        }
    }

    Item {
        id: lyricsView
        visible: np.lyricsOpen && !np.shazamOpen
        anchors { fill: parent; margins: Theme.s4 }
        Accessible.role: Accessible.Pane
        Accessible.name: "Lyrics"

        Item {
            id: lyrHead
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: Theme.sp(44)
            Rectangle {
                id: lyrBack
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                width: Theme.sp(30); height: Theme.sp(30); radius: width / 2
                color: lyrBackArea.containsMouse ? Theme.pillHover : Theme.wash(2)
                activeFocusOnTab: true
                Keys.onSpacePressed: np.lyricsOpen = false
                Keys.onReturnPressed: np.lyricsOpen = false
                Keys.onEnterPressed: np.lyricsOpen = false
                FocusRing {}
                Accessible.role: Accessible.Button
                Accessible.name: "Back to Now Playing"
                Accessible.onPressAction: np.lyricsOpen = false
                Icon { anchors.centerIn: parent; name: "arrow-left"; size: Theme.glyphS; color: Theme.textPrimary }
                MouseArea { id: lyrBackArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: np.lyricsOpen = false }
            }
            Column {
                anchors { left: lyrBack.right; leftMargin: Theme.s3; right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: Theme.s1
                Label { width: parent.width; elide: Text.ElideRight; text: np.p ? (Media.title(np.p) || "Unknown") : "Lyrics"; size: Theme.tHeadline; weight: Theme.wSemibold }
                Label {
                    width: parent.width; elide: Text.ElideRight
                    text: np.p ? (np.p.trackArtist || Media.byline(np.p)) : ""
                    size: Theme.tCaption; color: Theme.textTertiary
                }
            }
        }

        ListView {
            id: lyrList
            anchors { left: parent.left; right: parent.right; top: lyrHead.bottom; topMargin: Theme.s2; bottom: lyrFoot.top; bottomMargin: Theme.s1 }
            visible: np.lyrics.lines.length > 0
            clip: true
            spacing: Theme.s2
            boundsBehavior: Flickable.StopAtBounds
            model: np.lyrics.lines
            currentIndex: np.lyricLine
            highlightFollowsCurrentItem: false
            highlightRangeMode: np.lyrics.synced && np.lyricLine >= 0 ? ListView.ApplyRange : ListView.NoHighlightRange
            preferredHighlightBegin: height * 0.36
            preferredHighlightEnd: height * 0.5
            highlightMoveDuration: Theme.reduceMotion ? 0 : Theme.durSlow
            delegate: Item {
                id: lyrRow
                required property var modelData
                required property int index
                readonly property bool now: index === np.lyricLine
                readonly property bool past: np.lyrics.synced && np.lyricLine >= 0 && index < np.lyricLine
                width: lyrList.width
                height: Math.max(lyrText.implicitHeight, Theme.sp(Theme.hitMin))
                Label {
                    id: lyrText
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: lyrRow.modelData.text === "" ? "♪" : lyrRow.modelData.text
                    size: np.lyrics.synced ? Theme.tTitle3 : Theme.tBody
                    weight: lyrRow.now ? Theme.wSemibold : Theme.wMedium
                    color: !np.lyrics.synced ? Theme.textSecondary : lyrRow.now ? Theme.textPrimary : lyrRow.past ? Theme.textTertiary : Theme.textSecondary
                    Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.colorMs } }
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: np.lyrics.synced && !!np.p && np.p.canSeek
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: np.seekLine(lyrRow.index)
                }
                Accessible.role: Accessible.ListItem
                Accessible.name: lyrRow.modelData.text
                Accessible.selected: lyrRow.now
                Accessible.onPressAction: np.seekLine(lyrRow.index)
            }
        }
        ScrollFade { flickable: lyrList }

        Column {
            visible: np.lyrics.lines.length === 0
            anchors.centerIn: lyrList
            width: Math.min(lyrList.width, Theme.sp(320))
            spacing: Theme.s2
            Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: np.lyrics.status === "error" ? "warning" : np.lyrics.status === "instrumental" ? "music-notes" : "quotes"
                size: Theme.tTitle2
                color: Theme.textTertiary
            }
            Label {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: !np.p ? "Nothing playing"
                    : np.lyrics.status === "loading" ? "Finding lyrics…"
                    : np.lyrics.status === "instrumental" ? "Instrumental"
                    : np.lyrics.status === "error" ? "Couldn’t reach LRCLIB"
                    : "No lyrics found"
                size: Theme.tSub
                color: Theme.textSecondary
            }
            Label {
                visible: text !== ""
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: !np.p || np.lyrics.status === "loading" || np.lyrics.status === "instrumental" ? ""
                    : np.lyrics.status === "error" ? "Check the connection and try again."
                    : "LRCLIB has nothing for this track yet."
                size: Theme.tFootnote
                color: Theme.textTertiary
            }
            Rectangle {
                visible: np.lyrics.status === "error" && !!np.p
                anchors.horizontalCenter: parent.horizontalCenter
                implicitWidth: lyrRetry.implicitWidth + Theme.s4 * 2
                height: Theme.sp(30); radius: height / 2
                color: lyrRetryArea.containsMouse ? Theme.pillHover : Theme.wash(2)
                border.width: 1; border.color: Theme.edge(1)
                activeFocusOnTab: visible
                Keys.onSpacePressed: np.retryLyrics()
                Keys.onReturnPressed: np.retryLyrics()
                Keys.onEnterPressed: np.retryLyrics()
                FocusRing {}
                Accessible.role: Accessible.Button
                Accessible.name: "Try again"
                Accessible.onPressAction: np.retryLyrics()
                Label { id: lyrRetry; anchors.centerIn: parent; text: "Try again"; size: Theme.tSub; weight: Theme.wMedium }
                MouseArea { id: lyrRetryArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: np.retryLyrics() }
            }
        }

        Label {
            id: lyrFoot
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            elide: Text.ElideRight
            text: np.lyrics.lines.length === 0 ? "" : np.lyrics.synced ? (np.p && np.p.canSeek ? "Synced · click a line to jump · LRCLIB" : "Synced · LRCLIB") : "Not synced · LRCLIB"
            size: Theme.tCaption
            color: Theme.textTertiary
        }
    }

    Item {
        id: shazamView
        visible: np.shazamOpen
        anchors { fill: parent; margins: Theme.s4 }

        Item {
            id: shzHead
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: Theme.sp(44)
            Rectangle {
                id: shzBack
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                width: Theme.sp(30); height: Theme.sp(30); radius: width / 2
                color: shzBackArea.containsMouse ? Theme.pillHover : Theme.wash(2)
                activeFocusOnTab: true
                Keys.onSpacePressed: np.shazamOpen = false
                Keys.onReturnPressed: np.shazamOpen = false
                Keys.onEnterPressed: np.shazamOpen = false
                FocusRing {}
                Accessible.role: Accessible.Button
                Accessible.name: "Back to Now Playing"
                Accessible.onPressAction: np.shazamOpen = false
                Icon { anchors.centerIn: parent; name: "arrow-left"; size: Theme.glyphS; color: Theme.textPrimary }
                MouseArea { id: shzBackArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: np.shazamOpen = false }
            }
            Column {
                anchors { left: shzBack.right; leftMargin: Theme.s3; right: songMeter.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                spacing: Theme.s1
                Label { width: parent.width; elide: Text.ElideRight; text: Activities.shazamListening ? "Listening for music…" : "Shazam"; size: Theme.tHeadline; weight: Theme.wSemibold }
                Label {
                    text: Activities.shazamHistory.length + " saved"
                    size: Theme.tCaption; color: Theme.textTertiary
                }
            }
            Loader {
                id: songMeter
                active: shazamView.visible && Activities.shazamListening
                anchors { right: shzListenOrb.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                sourceComponent: SongBars {}
            }
            Item {
                id: shzListenOrb
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                width: Theme.sp(40); height: Theme.sp(40)
                activeFocusOnTab: true
                Keys.onSpacePressed: Activities.shazamToggle()
                Keys.onReturnPressed: Activities.shazamToggle()
                Keys.onEnterPressed: Activities.shazamToggle()
                FocusRing {}
                Accessible.role: Accessible.Button
                Accessible.name: Activities.shazamListening ? "Stop Shazam listening" : "Listen with Shazam"
                Accessible.onPressAction: Activities.shazamToggle()
                Rectangle {
                    anchors.centerIn: parent
                    width: Theme.sp(36); height: Theme.sp(36); radius: width / 2
                    color: shzOrbArea.pressed ? Theme.accentSoft : Activities.shazamListening ? Theme.accent : (shzOrbArea.containsMouse ? Theme.pillHover : Theme.wash(3))
                    border.width: 1; border.color: Activities.shazamListening ? Theme.accent : Theme.edge(2)
                    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                    ShazamMark {
                        visible: !Activities.shazamListening
                        anchors.centerIn: parent
                        size: Theme.sp(Theme.glyphL)
                        badge: false
                        color: Activities.shazamListening ? Theme.contrastInk(Theme.accent) : Theme.textPrimary
                    }
                }
                Icon { visible: Activities.shazamListening; anchors.centerIn: parent; name: "stop"; size: Theme.glyphM; color: Theme.onAccent }
                MouseArea {
                    id: shzOrbArea
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | (Activities.shazamListening ? Qt.RightButton : Qt.NoButton)
                    onClicked: mouse => mouse.button === Qt.RightButton ? Activities.shazamStop() : Activities.shazamToggle()
                }
                Tip { text: Activities.shazamListening ? "Stop listening" : "Listen now"; shown: shzOrbArea.containsMouse; below: true }
            }
        }

        Rectangle {
            id: shzSearchBox
            anchors { left: parent.left; right: parent.right; top: shzHead.bottom; topMargin: Theme.s2 }
            height: Theme.sp(32); radius: Theme.r2
            color: Theme.wash(2)
            border.width: 1; border.color: shazamInput.activeFocus ? Theme.accent : Theme.edge(1)
            Icon { id: shzSearchIco; anchors { left: parent.left; leftMargin: Theme.s3; verticalCenter: parent.verticalCenter } name: "magnifying-glass"; size: Theme.glyphS; color: Theme.textTertiary }
            TextInput {
                id: shazamInput
                activeFocusOnTab: true
                Accessible.name: "Filter saved songs"
                anchors { left: shzSearchIco.right; leftMargin: Theme.s2; right: shzClearBtn.visible ? shzClearBtn.left : parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                text: np.shazamQuery
                onTextChanged: np.shazamQuery = text
                color: Theme.textPrimary
                selectionColor: Theme.accent
                font.family: Theme.fontText
                font.pixelSize: Theme.sp(Theme.tSub)
                clip: true
                Label { visible: shazamInput.text === ""; width: parent.width; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; text: "Filter songs, artists or albums"; size: Theme.tSub; color: Theme.textTertiary }
            }
            Rectangle {
                id: shzClearBtn
                visible: np.shazamQuery !== ""
                anchors { right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                width: Theme.sp(20); height: Theme.sp(20); radius: width / 2
                color: shzClearArea.containsMouse ? Theme.pillHover : "transparent"
                activeFocusOnTab: visible
                Keys.onSpacePressed: { np.shazamQuery = ""; shazamInput.text = ""; }
                Keys.onReturnPressed: { np.shazamQuery = ""; shazamInput.text = ""; }
                Keys.onEnterPressed: { np.shazamQuery = ""; shazamInput.text = ""; }
                FocusRing {}
                Accessible.role: Accessible.Button
                Accessible.name: "Clear Shazam search"
                Accessible.onPressAction: { np.shazamQuery = ""; shazamInput.text = ""; }
                Icon { anchors.centerIn: parent; name: "x"; size: Theme.sp(Theme.tCaption); color: Theme.textSecondary }
                MouseArea { id: shzClearArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { np.shazamQuery = ""; shazamInput.text = ""; } }
            }
        }

        ListView {
            id: shzList
            anchors { left: parent.left; right: parent.right; top: shzSearchBox.bottom; topMargin: Theme.s2; bottom: parent.bottom }
            clip: true
            spacing: Theme.s2
            model: np.shazamItems
            delegate: Rectangle {
                id: shzRow
                required property var modelData
                width: shzList.width
                height: Math.max(Theme.sp(56), shzMeta.implicitHeight + Theme.s2 * 2)
                radius: Theme.r2
                color: shzRowHover.hovered ? Theme.wash(3) : Theme.wash(1)
                border.width: 1
                border.color: Activities.shazamFound && Activities.shazamFound.key === modelData.key ? Theme.accent : Theme.edge(1)
                HoverHandler { id: shzRowHover }

                ClippingRectangle {
                    id: shzArt
                    anchors { left: parent.left; leftMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                    width: Theme.sp(40); height: Theme.sp(40); radius: Theme.r1
                    color: Theme.wash(2)
                    ArtImage { anchors.fill: parent; source: shzRow.modelData.coverArt || ""; px: 80 }
                }
                Column {
                    id: shzMeta
                    anchors { left: shzArt.right; leftMargin: Theme.s3; right: shzBtns.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                    spacing: Theme.s1
                    Label { width: parent.width; elide: Text.ElideRight; text: shzRow.modelData.title; size: Theme.tSub; weight: Theme.wSemibold }
                    Label {
                        width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                        text: [shzRow.modelData.artist, shzRow.modelData.album, shzRow.modelData.count > 1 ? shzRow.modelData.count + "×" : ""].filter(x => x).join(" · ")
                        size: Theme.tCaption; color: Theme.textSecondary
                    }
                }
                Row {
                    id: shzBtns
                    anchors { right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                    spacing: Theme.s1
                    Rectangle {
                        visible: !!shzRow.modelData.appleId || !!shzRow.modelData.id
                        width: Theme.sp(30); height: width; radius: width / 2
                        color: ciderArea.containsMouse ? Theme.accent : Theme.wash(3)
                        activeFocusOnTab: visible
                        Keys.onSpacePressed: Activities.shazamOpenCider(shzRow.modelData)
                        Keys.onReturnPressed: Activities.shazamOpenCider(shzRow.modelData)
                        Keys.onEnterPressed: Activities.shazamOpenCider(shzRow.modelData)
                        FocusRing {}
                        Accessible.role: Accessible.Button
                        Accessible.name: "Play " + shzRow.modelData.title + " in Cider"
                        Accessible.onPressAction: Activities.shazamOpenCider(shzRow.modelData)
                        IconImage { anchors.centerIn: parent; width: Theme.sp(18); height: width; source: Quickshell.iconPath("cider", "audio-x-generic") }
                        Tip { text: "Open in Cider"; shown: ciderArea.containsMouse }
                        MouseArea { id: ciderArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Activities.shazamOpenCider(shzRow.modelData) }
                    }
                    Rectangle {
                        width: Theme.sp(30); height: width; radius: width / 2
                        color: ytArea.containsMouse ? Theme.pillHover : Theme.wash(2)
                        border.width: 1; border.color: Theme.edge(1)
                        activeFocusOnTab: true
                        Keys.onSpacePressed: Activities.shazamOpenYtMusic(shzRow.modelData)
                        Keys.onReturnPressed: Activities.shazamOpenYtMusic(shzRow.modelData)
                        Keys.onEnterPressed: Activities.shazamOpenYtMusic(shzRow.modelData)
                        FocusRing {}
                        Accessible.role: Accessible.Button
                        Accessible.name: "Play " + shzRow.modelData.title + " on YouTube Music"
                        Accessible.onPressAction: Activities.shazamOpenYtMusic(shzRow.modelData)
                        Image { anchors.centerIn: parent; width: Theme.sp(18); height: width; sourceSize: Qt.size(width * 2, height * 2); source: "../../assets/brands/youtubemusic.svg" }
                        Tip { text: "YouTube Music"; shown: ytArea.containsMouse }
                        MouseArea { id: ytArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Activities.shazamOpenYtMusic(shzRow.modelData) }
                    }
                    Rectangle {
                        enabled: !!shzRow.modelData.id
                        opacity: enabled ? (activeFocus || shzRowHover.hovered ? 1 : 0.7) : 0
                        width: Theme.sp(30); height: width; radius: width / 2
                        anchors.verticalCenter: parent.verticalCenter
                        color: delArea.containsMouse ? Theme.pillHover : "transparent"
                        activeFocusOnTab: enabled
                        Keys.onSpacePressed: Activities.shazamDelete(shzRow.modelData)
                        Keys.onReturnPressed: Activities.shazamDelete(shzRow.modelData)
                        Keys.onEnterPressed: Activities.shazamDelete(shzRow.modelData)
                        FocusRing {}
                        Accessible.role: Accessible.Button
                        Accessible.name: "Remove " + shzRow.modelData.title + " from Shazam history"
                        Accessible.onPressAction: Activities.shazamDelete(shzRow.modelData)
                        Icon { anchors.centerIn: parent; name: "x"; size: Theme.sp(Theme.tCaption); color: Theme.textTertiary }
                        MouseArea { id: delArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Activities.shazamDelete(shzRow.modelData) }
                    }
                }
            }
            Column {
                visible: shzList.count === 0
                anchors.centerIn: parent
                spacing: Theme.s2
                ShazamMark { anchors.horizontalCenter: parent.horizontalCenter; size: Theme.sp(Theme.tTitle2); badge: false; color: Theme.textTertiary }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(implicitWidth, shzList.width - Theme.s4)
                    wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                    text: np.shazamQuery !== "" ? "No matching songs" : Activities.shazamListening ? "Play a song on this device" : "Tap the Shazam orb to identify what’s playing"
                    size: Theme.tSub; color: Theme.textSecondary
                }
            }
        }
    }

    ScrollFade { flickable: shzList }
    ScrollHint { flickable: shzList; inside: true }

    component CtlButton: Item {
        id: btn
        property string kind
        readonly property var b: np.button(kind, np.p, np.p ? np.p.isPlaying : false, np.p ? np.p.shuffle : false, np.p ? np.p.loopState : 0)
        visible: b.show || kind === "shuffle" || kind === "loop" || kind === "captions"
        enabled: b.show
        Accessible.ignored: true
        width: b.big ? Theme.sp(48) : transport.slot; height: Theme.sp(48)
        opacity: !b.show ? 0 : b.ok ? 1 : 0.3
        Rectangle {
            id: face
            anchors.centerIn: parent
            width: Math.min(btn.width, Theme.sp(btn.b.big ? 48 : 34)); height: width; radius: width / 2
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
        ShazamMark {
            visible: btn.b.mark === "shazam"
            anchors.centerIn: parent
            size: Theme.sp(Theme.glyphL)
            scale: btnArea.pressed ? Theme.pressScale : 1
            Behavior on scale { NumberAnimation { duration: btnArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        }
        Icon {
            visible: !btn.b.mark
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
