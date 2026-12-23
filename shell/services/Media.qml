pragma Singleton

// What's playing, for every surface (the island at rest, its hover card, the
// Now Playing panel): one player, chosen so it doesn't jump around.
//
// The old pick ("the playing one, else the first") switched players the
// moment you paused — a browser tab took over and the card no longer
// controlled what you'd just paused. Now the player you used stays until
// another one starts playing, or it goes away.
//
// Also: the position, ticking while someone watches (MPRIS only says it on
// a seek), and the album art's colour for the waveform and the scrubber.
// (No braces before the pragma: Quickshell's scanner stops at the first.)

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.config
import "mediaText.js" as MediaText

Singleton {
    id: root

    // Players with something to show: a title, or playing. (Chromium apps
    // like T3 Code register an empty player that read "Unknown".)
    readonly property var players: Mpris.players.values.filter(p => p.playbackState === MprisPlaybackState.Playing || (p.trackTitle || "").trim() !== "")
    property var active: null
    // What a track is called and where it plays, for people (mediaText.js):
    // browsers hand over page titles ("Watch … - JioHotstar") and their own
    // name ("Mozilla zen"); the site is the useful second line.
    function pageUrl(p) { const m = p && p.metadata ? p.metadata : null; const u = m ? String(m["xesam:url"] || "") : ""; return /^https?:\/\//.test(u) ? u : ""; }
    function title(p) { return p ? MediaText.cleanTitle(p.trackTitle, pageUrl(p)) : ""; }
    function byline(p) { return p ? MediaText.subtitle(p.trackArtist, pageUrl(p), p.identity) : ""; }
    readonly property bool playing: !!active && active.playbackState === MprisPlaybackState.Playing
    readonly property string dismissKey: active ? ((active.trackTitle || active.identity || "") + ":" + (playing ? "1" : "0")) : ""
    property string dismissedKey: ""
    readonly property bool dismissed: dismissedKey !== "" && dismissedKey === dismissKey
    function dismiss() { if (active) dismissedKey = dismissKey; }
    onPlayingChanged: if (playing) dismissedKey = ""
    onActiveChanged: if (!active || dismissKey !== dismissedKey) dismissedKey = ""

    // A browser's player (a tab: YouTube, a course video) often keeps saying
    // Playing in the background; a music app playing at the same time is the
    // one you hear, so it wins (Cider lost to a Zen tab).
    function isBrowser(p) {
        const id = String((p && (p.desktopEntry || p.dbusName || p.identity)) || "").toLowerCase();
        return /firefox|zen|chrom|brave|vivaldi|opera|edge|librewolf|floorp|epiphany|qutebrowser/.test(id);
    }
    function pick() {
        if (staged) return;
        const ps = players;
        const alive = active && ps.indexOf(active) >= 0;
        const playing = ps.filter(p => p.playbackState === MprisPlaybackState.Playing);
        const now = playing.find(p => !isBrowser(p)) || playing[0];
        if (!alive) active = now || ps[0] || null;
        // Another one started while yours is paused or stopped: follow it.
        else if (now && now !== active && active.playbackState !== MprisPlaybackState.Playing) active = now;
        // Both playing: the music app over a browser tab.
        else if (now && now !== active && isBrowser(active) && !isBrowser(now)) active = now;
    }
    onPlayersChanged: pick()
    // The rehearsal's player (tests/ui/scenes.json): a plain object with a
    // player's fields, given its methods as no-ops. Held until the stage ends;
    // the real players are not looked at meanwhile.
    property bool staged: false
    function stagePlayer(p) {
        staged = true;
        active = Object.assign({ positionChanged() {}, togglePlaying() {}, next() {}, previous() {}, raise() {} }, p);
    }
    onStagedChanged: if (!staged) pick()

    // ── Position ─────────────────────────────────────────────────────────
    // Surfaces that show the time say so (watch/unwatch); then it ticks.
    property int watchers: 0
    function watch() { watchers++; }
    function unwatch() { watchers = Math.max(0, watchers - 1); }
    Timer {
        interval: 500; repeat: true
        running: root.watchers > 0 && root.playing && !!root.active && root.active.positionSupported && !Saver.sessionAway
        onTriggered: if (root.active && root.active.positionSupported && (root.staged || root.players.indexOf(root.active) >= 0)) root.active.positionChanged()
    }
    readonly property real length: active && active.lengthSupported && (staged || players.indexOf(active) >= 0) ? active.length : 0
    readonly property real position: active && active.positionSupported && (staged || players.indexOf(active) >= 0) ? active.position : 0
    readonly property real fraction: length > 0 ? Math.max(0, Math.min(1, position / length)) : 0
    function seekTo(f) {
        if (!active || !active.canSeek || !(length > 0)) return;
        active.position = Math.max(0, Math.min(length - 0.5, f * length));
    }
    function clock(s) {
        s = Math.max(0, Math.floor(s || 0));
        const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), ss = String(s % 60).padStart(2, "0");
        return h ? h + ":" + String(m).padStart(2, "0") + ":" + ss : m + ":" + ss;
    }

    // ── The art's colour ─────────────────────────────────────────────────
    function isCider(player) {
        return !!player && (/^cider(?: |$)/i.test(player.identity || "") || /^org\.mpris\.MediaPlayer2\.cider(?:\.|$)/i.test(player.dbusName || ""));
    }
    function currentKey(player) {
        return player ? JSON.stringify([player.dbusName || "", player.trackTitle || "", player.trackArtist || "",
            player.trackAlbum || "", String(player.metadata?.["mpris:trackid"] || "")]) : "";
    }
    function sameSong(player, song) {
        const norm = t => String(t || "").replace(/\s+/g, " ").trim().toLowerCase();
        return !!player && !!song && !!norm(song.title) && norm(song.title) === norm(player.trackTitle)
            && (!player.trackArtist || norm(song.artist) === norm(player.trackArtist));
    }
    readonly property string ciderKey: isCider(active) ? currentKey(active) : ""
    property var ciderInfo: null
    property bool ciderDenied: false
    property string ciderError: ""
    property int ciderAttempt: 0
    readonly property bool checkingCider: ciderRead.running || ciderDelay.running
    onCiderKeyChanged: {
        ciderInfo = null;
        ciderError = "";
        ciderAttempt = 0;
        ciderDelay.stop();
        if (ciderKey && !staged && !Saver.sessionAway && !ciderDenied) ciderDelay.restart();
    }
    function refreshCider() {
        if (!ciderKey || staged || Saver.sessionAway) return;
        ciderDenied = false;
        ciderAttempt = 0;
        ciderDelay.restart();
    }
    Timer {
        id: ciderDelay
        interval: root.ciderAttempt ? 1600 : 350
        onTriggered: {
            if (!root.ciderKey || root.staged || Saver.sessionAway || root.ciderDenied || ciderRead.running) return;
            ciderRead.key = root.ciderKey;
            ciderRead.running = true;
        }
    }
    Connections {
        target: Saver
        function onSessionAwayChanged() {
            if (Saver.sessionAway) return;
            root.retryArt();
            if (root.ciderKey && !root.ciderInfo && !root.ciderDenied) root.refreshCider();
        }
    }
    Process {
        id: ciderRead
        property string key: ""
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-player", "cider", "state"]
        stdout: StdioCollector { id: ciderOut }
        onExited: code => {
            if (!root.ciderKey || root.staged || Saver.sessionAway) return;
            if (key !== root.ciderKey) { ciderDelay.restart(); return; }
            let reply = null;
            try { reply = JSON.parse(ciderOut.text); } catch (e) {}
            if (code === 0 && root.sameSong(root.active, reply)) {
                root.ciderInfo = reply;
                root.ciderError = "";
                root.ciderAttempt = 0;
                return;
            }
            root.ciderInfo = null;
            root.ciderDenied = code === 3;
            if (!root.ciderDenied && code !== 4 && root.ciderAttempt++ === 0) { ciderDelay.restart(); return; }
            root.ciderError = root.ciderDenied ? "Reconnect Cider" : "Check Cider";
        }
    }
    readonly property string playerArt: String(active?.trackArtUrl || active?.metadata?.["mpris:artUrl"] || "")
    property string failedArt: ""
    readonly property string art: ciderKey && ciderInfo?.art && (!playerArt || failedArt === playerArt || !/^(file|https):/i.test(playerArt))
        ? ciderInfo.art : playerArt
    readonly property bool artRemote: /^https:\/\//.test(art)
    readonly property string safeArt: /^file:\/\//i.test(art) ? art : artRemote ? artLocal : ""
    readonly property string cover: artRemote ? artLocal : art
    property string artLocal: ""
    property int artTries: 0
    readonly property string artSong: active ? (active.trackTitle || "") + "\n" + (active.trackArtist || "") : ""
    onPlayerArtChanged: failedArt = ""
    onArtChanged: { artTries = 0; fetchArt(); }
    onArtSongChanged: retryArt()
    function retryArt() {
        if (artLocal !== "" || !/^https:/i.test(playerArt)) return;
        artTries = 0;
        failedArt = "";
        fetchArt();
    }
    Timer {
        id: artAgain
        interval: root.artTries < 3 ? 5000 : 30000
        onTriggered: if (!Saver.sessionAway && root.artLocal === "") root.fetchArt()
    }
    Component.onCompleted: fetchArt()
    function fetchArt() {
        artLocal = "";
        artAgain.stop();
        if (!artRemote || artFetch.running || staged) return;
        artFetch.want = art;
        artFetch.running = true;
    }
    Process {
        id: artFetch
        property string want: ""
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-cover", want]
        stdout: StdioCollector { id: artOut }
        onExited: code => {
            if (want !== root.art) Qt.callLater(root.fetchArt);
            else if (code === 0 && artOut.text.trim().startsWith("file:///")) root.artLocal = artOut.text.trim();
            else if (code !== 4 && root.artTries++ < 8) artAgain.restart();
            else if (want === root.playerArt) root.failedArt = want;
        }
    }
    ColorQuantizer {
        id: quant
        source: root.safeArt
        depth: 3
        rescaleSize: 64
    }
    // The most vivid of the art's colours, lifted until it reads on black.
    readonly property color artColor: Theme.legible(artSeed)
    readonly property color artSeed: {
        const cs = quant.colors || [];
        let best = null, score = -1;
        for (const c of cs) {
            const max = Math.max(c.r, c.g, c.b), min = Math.min(c.r, c.g, c.b);
            const sat = max > 0 ? (max - min) / max : 0;
            const s = sat * 0.7 + max * 0.3;
            if (s > score) { score = s; best = c; }
        }
        // Grey art: white, not the accent (that means "where you are").
        if (!best || score < 0.25) return Theme.textPrimary;
        let c = best;
        for (let i = 0; i < 4 && Math.max(c.r, c.g, c.b) < 0.75; i++) c = Qt.lighter(c, 1.25);
        return c;
    }

    // The waveform's other end: the art's most vivid colour of a clearly
    // different hue (a gradient across the bars, from artColor to this),
    // lifted the same way. Art with one colour: artColor, a little lighter,
    // so the bars still read as one colour, not two. Set once per track.
    readonly property color artColor2: Theme.legible(artSeed2)
    readonly property color artSeed2: {
        const a = artSeed;
        const cs = quant.colors || [];
        let best = null, score = -1;
        for (const c of cs) {
            const max = Math.max(c.r, c.g, c.b), min = Math.min(c.r, c.g, c.b);
            const sat = max > 0 ? (max - min) / max : 0;
            if (sat < 0.25) continue;
            let dh = Math.abs(c.hsvHue - a.hsvHue); dh = Math.min(dh, 1 - dh);
            if (dh < 0.08) continue;
            const s = sat * 0.7 + max * 0.3;
            if (s > score) { score = s; best = c; }
        }
        if (!best) return Qt.lighter(a, 1.18);
        let c = best;
        for (let i = 0; i < 4 && Math.max(c.r, c.g, c.b) < 0.75; i++) c = Qt.lighter(c, 1.25);
        return c;
    }
    // A colour between the two (t: 0 → artColor, 1 → artColor2).
    function artAt(t) {
        const a = artColor, b = artColor2;
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1);
    }

    // Take you to what's playing: the window showing this track (a browser
    // tab: "ADDICTED - YouTube"), else the player app's window, else ask the
    // player to raise itself (MPRIS Raise).
    function goTo(p) {
        p = p || active;
        if (!p) return;
        const t = windowOf(p);
        const addr = t ? String(t.address || "").replace(/^0x/i, "") : "";
        if (addr && /^[0-9a-fA-F]+$/.test(addr)) Hyprland.dispatch(`hl.dsp.focus({window = 'address:0x${addr}'})`);
        else if (p.canRaise) p.raise();
    }
    // The window showing this player's track (a browser tab: "ADDICTED - YouTube"),
    // else the player app's window, else null.
    function windowOf(p) {
        if (!p) return null;
        const norm = x => String(x || "").toLowerCase();
        const keys = [norm(p.desktopEntry), norm(p.identity).split(" ").pop(), norm(p.dbusName).replace(/^org\.mpris\.mediaplayer2\./, "").split(".")[0]].filter(k => k.length > 1);
        const wins = Hyprland.toplevels.values.filter(t => t.lastIpcObject);
        const cls = t => norm(t.lastIpcObject.class) + " " + norm(t.lastIpcObject.initialClass);
        const ofApp = wins.filter(t => keys.some(k => cls(t).includes(k)));
        const title = norm(p.trackTitle);
        const byTitle = title.length > 2 ? (ofApp.length ? ofApp : wins).find(t => norm(t.title).includes(title)) : null;
        return byTitle || ofApp[0] || null;
    }
    // Only the window whose title is this track (the film's tab is the one
    // showing). Captures use the stricter MediaFrame source match instead.
    function windowShowing(p) {
        const t = windowOf(p);
        const want = String(p && p.trackTitle || "").toLowerCase();
        return t && want.length > 2 && String(t.title || "").toLowerCase().includes(want) ? t : null;
    }
}
