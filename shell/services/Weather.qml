pragma Singleton

// Current weather for the island: wttr.in's JSON (no key), every 30 minutes,
// for Settings.weatherLocation. Unset (the default): wttr.in finds the place
// from the connection itself (no town was ever anyone's but the author's), and
// `place` names what it found, so the surfaces can say where and how to set it.
// Offline or failing: `ok` stays false and nothing is shown. One curl per
// half hour, bounded to 8 s.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "netExtras.mjs" as Net

Singleton {
    id: root
    property bool ok: false
    property bool stale: false
    property real fetchedAt: 0
    readonly property string aged: ok && stale ? Net.agedLine(Moments.reach, Dates.time(fetchedAt)) : ""
    Connections {
        target: Moments
        function onReachChanged() { if (Moments.reach === "full" && (!root.ok || root.stale)) relocate.restart(); }
    }
    property int temp: 0
    property int feels: 0
    property int humidity: 0
    property int wind: 0
    property string desc: ""
    property string glyph: "\u{f0599}"
    readonly property string location: Settings.weatherLocation || ""
    readonly property bool automatic: location === ""
    onLocationChanged: { fetchedAt = 0; relocate.restart(); }
    Timer { id: relocate; interval: 1500; onTriggered: if (!root.away && !fetch.running) fetch.running = true }
    property string place: ""                 // the place wttr.in answered for (nearest_area)

    // wttr/WWO weather codes → Material Design glyphs (Symbols Nerd Font).
    function glyphFor(code, night) {
        const c = Number(code);
        if (c === 113) return night ? "\u{f0594}" : "\u{f0599}";            // clear
        if (c === 116) return night ? "\u{f0f31}" : "\u{f0595}";            // partly cloudy
        if (c === 119 || c === 122) return "\u{f0590}";                       // cloudy
        if ([143, 248, 260].includes(c)) return "\u{f0591}";                  // fog
        if ([200, 386, 389, 392, 395].includes(c)) return "\u{f0593}";        // thunder
        if ([179, 182, 185, 227, 230, 311, 314, 317, 320, 323, 326, 329, 332, 335, 338, 350, 362, 365, 368, 371, 374, 377].includes(c)) return "\u{f0598}"; // snow / sleet
        return "\u{f0597}";                                                   // rain
    }

    Process {
        id: fetch
        command: ["curl", "-sf", "--max-time", "8", "--max-filesize", "512K", "--proto", "=https", "https://wttr.in/" + encodeURIComponent(root.location) + "?format=j1"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    const c = d.current_condition[0];
                    const h = new Date().getHours();
                    root.temp = Number(c.temp_C);
                    root.feels = Number(c.FeelsLikeC);
                    root.humidity = Number(c.humidity);
                    root.wind = Number(c.windspeedKmph);
                    root.desc = (c.weatherDesc && c.weatherDesc[0] ? c.weatherDesc[0].value : "").trim();
                    root.glyph = root.glyphFor(c.weatherCode, h < 6 || h >= 18);
                    const a = d.nearest_area && d.nearest_area[0];
                    root.place = a && a.areaName && a.areaName[0] ? String(a.areaName[0].value || "").slice(0, 64) : "";   // from outside: plain text (Label), bounded
                    root.ok = true;
                    root.stale = false;
                    root.fetchedAt = Date.now();
                    retry.stop();
                } catch (e) {
                    if (root.ok) root.stale = true;
                    retry.start();
                }
            }
        }
        onExited: code => {
            if (code !== 0) {
                if (root.ok) root.stale = true;
                retry.start();
            }
        }
    }
    readonly property bool away: Saver.sessionAway
    Timer { id: retry; interval: 2 * 60 * 1000; onTriggered: if (!root.away && !fetch.running) fetch.running = true }
    Timer {
        interval: 30 * 60 * 1000; running: !root.away; repeat: true; triggeredOnStart: true
        onTriggered: {
            if (root.ok && root.fetchedAt > 0 && Date.now() - root.fetchedAt > 90 * 60 * 1000) root.stale = true;
            if (!fetch.running && (!root.ok || root.stale || Date.now() - root.fetchedAt >= interval - 10000)) fetch.running = true;
        }
    }
}
