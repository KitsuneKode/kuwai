import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import Quickshell.Services.Mpris
import qs.components
import qs.config
import qs.services
import qs.modules.island
import "services/keynav.mjs" as Nav
import "services/keyProbe.mjs" as KeyProbe

ShellRoot {
    Window {
        id: scene
        visible: true
        width: 700; height: 560
        color: Theme.glassSolid
        property var did: ({ play: 0, next: 0, previous: 0 })
        property int backs: 0
        property string failed: ""
        FocusScope {
            id: host
            focus: true
            width: 640; height: 520
            property PanelKeys keys: PanelKeys { scope: host; surface: loader.item; onSheetAsked: sheet.ask() }
            Keys.onEscapePressed: { scene.backs++; Island.back(); }
            Keys.onPressed: e => { if (sheet.key(e) || keys.handle(e, scene)) e.accepted = true; }
            Loader { id: loader; anchors.fill: parent; focus: true; active: false; sourceComponent: MediaPanel {} }
            PanelSheet { id: sheet; keys: host.keys; title: "Now playing keys" }
        }
        TestCase { id: t; name: "PanelArrows"; when: false }
        function name() { const it = scene.activeFocusItem; return it ? String(it.Accessible.name || "") : ""; }
        function check(ok, what) { if (!ok && !failed) { failed = what + " (on \"" + name() + "\")"; console.log("UI_SMOKE_FAILED: " + failed); } return ok; }
        function counts() { return [did.play, did.next, did.previous].join(","); }
        function player() {
            return { identity: "Cider", desktopEntry: "Cider", dbusName: "org.mpris.MediaPlayer2.x", trackTitle: "Slow Tide", trackArtist: "The Paper Lanterns",
                trackAlbum: "", trackArtUrl: "", metadata: {}, playbackState: 1, isPlaying: true, lengthSupported: true, length: 240, positionSupported: true, position: 80,
                canSeek: true, canGoNext: true, canGoPrevious: true, canTogglePlaying: true, canControl: true, canRaise: true, loopSupported: true, loopState: MprisLoopState.None,
                shuffleSupported: true, shuffle: false, togglePlaying: () => scene.did.play++, next: () => scene.did.next++, previous: () => scene.did.previous++ };
        }
        Timer {
            interval: 400; running: true
            onTriggered: { scene.walk(); console.log("UI_SMOKE_CAPTURED"); Qt.quit(); }
        }
        function walk() {
            Media.stagePlayer(scene.player());
            Island.open("media", "", "key");
            loader.active = true;
            host.forceActiveFocus();
            t.wait(300);
            const np = loader.item;
            check(scene.activeFocusItem === np, "opening should leave nothing chosen");
            t.keyClick(Qt.Key_Space);
            check(counts() === "1,0,0", "Space with nothing chosen plays or pauses, once: " + counts());
            for (const k of [Qt.Key_S, Qt.Key_R, Qt.Key_L, Qt.Key_Y, Qt.Key_Z, Qt.Key_O, Qt.Key_G]) t.keyClick(k);
            check(Island.panel === "media" && !np.shazamOpen && !np.lyricsOpen && !Media.active.shuffle && counts() === "1,0,0", "a letter nobody announced did something");
            t.keyClick(Qt.Key_N); t.keyClick(Qt.Key_P);
            check(counts() === "1,1,1", "N and P are next and previous: " + counts());
            t.keyClick(Qt.Key_Right);
            check(name() === "Pause", "the first arrow shows where you are, on play");
            check(KeyProbe.ringShown(scene.activeFocusItem), "the place you are has a ring");
            check(Media.position === 80, "an arrow on the buttons must not seek");
            t.keyClick(Qt.Key_Right);
            check(name() === "Next", "→ goes to the next button");
            t.keyClick(Qt.Key_Return);
            check(counts() === "1,2,1" && Island.panel === "media", "Enter presses the button you are on, and only that: " + counts());
            t.keyClick(Qt.Key_Space);
            check(counts() === "1,3,1", "Space does the same as Enter: " + counts());
            t.keyClick(Qt.Key_Up);
            check(/^Position/.test(name()), "↑ goes to the scrubber");
            t.keyClick(Qt.Key_Space);
            check(counts() === "2,3,1", "the scrubber has no press of its own, so Space plays: " + counts());
            t.keyClick(Qt.Key_Down);
            check(name() === "Next", "↓ comes back to the button you left");
            const all = host.keys.path.stops(), got = Nav.reachable(all.map(host.keys.path.place), 0);
            check(all.length >= 9 && got.size === all.length, "the arrows reach all " + all.length + " controls, not " + got.size);
            const tabs = [];
            for (let i = 0; i < 12; i++) { t.keyClick(Qt.Key_Tab); if (tabs.length && name() === tabs[0]) break; tabs.push(name()); }
            check(tabs.filter(n => ["Shuffle", "Previous", "Pause", "Next", "Repeat"].indexOf(n) >= 0).length === 1, "Tab counts the transport once: " + tabs.join(" | "));
            check(tabs.indexOf("Next") >= 0, "a group keeps its place: " + tabs.join(" | "));
            for (let i = 0; i < 12 && name() !== "Lyrics"; i++) t.keyClick(Qt.Key_Tab);
            t.keyClick(Qt.Key_Return);
            t.wait(120);
            check(np.lyricsOpen && name() === "Back to Now Playing", "Enter on Lyrics opens it and goes in");
            t.keyClick(Qt.Key_Escape);
            t.wait(120);
            check(!np.lyricsOpen && Island.panel === "media" && name() === "Lyrics", "Esc closes the lyrics and gives Lyrics back");
            for (let i = 0; i < 12 && name() !== "Next"; i++) t.keyClick(Qt.Key_Tab);
            for (let i = 0; i < 5; i++) t.keyClick(Qt.Key_Left);
            check(/^Shazam/.test(name()), "← walks to the start of the row");
            t.keyClick(Qt.Key_Space);
            t.wait(120);
            check(np.shazamOpen && name() === "Listen with Shazam", "Space on Shazam opens it on its main button");
            t.keyClick(Qt.Key_S);
            check(np.shazamQuery === "s", "typing in Shazam filters: " + np.shazamQuery);
            t.keyClick(Qt.Key_Escape);
            check(np.shazamOpen && np.shazamQuery === "", "Esc clears the filter first");
            t.keyClick(Qt.Key_Escape);
            t.wait(120);
            check(!np.shazamOpen && Island.panel === "media" && /^Shazam/.test(name()), "then it leaves Shazam, back on its button");
            t.keyClick(Qt.Key_Question);
            t.wait(60);
            check(sheet.open && sheet.activeFocus, "? shows the keys");
            t.keyClick(Qt.Key_N);
            check(!sheet.open && scene.counts() === "2,3,1" && /^Shazam/.test(name()), "any key closes the sheet and does nothing else");
            t.keyClick(Qt.Key_Escape);
            check(Island.panel === "", "one more Esc closes the panel");
            console.log("PANEL_ARROWS media " + all.length + " controls, " + tabs.length + " Tab stops: " + tabs.join(" | "));
        }
    }
}
