pragma Singleton

import QtQuick
import Quickshell
import qs.config
import "earGuard.mjs" as Guard

Singleton {
    id: root

    property var ignoredSinks: ({})
    property string warnedSink: ""
    readonly property var sink: AudioRoute.sink || AudioRoute.output
    readonly property var hwSink: AudioRoute.output || AudioRoute.sink
    readonly property string sinkName: hwSink ? String(hwSink.name || "") : ""
    readonly property bool worn: Outputs.worn(sinkName)
    readonly property real volume: sink && sink.audio ? Number(sink.audio.volume || 0) : 0
    readonly property bool muted: sink && sink.audio ? !!sink.audio.muted : false
    readonly property bool loud: Guard.shouldWarn({
        sinkName: sinkName,
        worn: worn,
        volume: volume,
        muted: muted,
        playing: Media.playing,
        ignoredSinks: ignoredSinks,
        threshold: 0.75
    })

    onSinkNameChanged: {
        if (sinkName !== warnedSink) warnedSink = "";
    }

    onLoudChanged: {
        if (loud && warnedSink !== sinkName) hold.restart();
        else if (!loud) hold.stop();
    }

    Timer {
        id: hold
        interval: 1500
        onTriggered: root.notifyLoud()
    }

    function lowerSafe() {
        const s = AudioRoute.sink || root.sink;
        if (s && s.audio) s.audio.volume = 0.60;
        warnedSink = "";
    }

    function isSpeaker() {
        const next = Object.assign({}, ignoredSinks);
        next[root.sinkName] = true;
        ignoredSinks = next;
        warnedSink = root.sinkName;
        Outputs.setWorn(root.sinkName, "speaker");
    }

    function notifyLoud() {
        if (!loud || warnedSink === sinkName) return;
        warnedSink = sinkName;
        const pct = Math.round(volume * 100);
        const label = AudioRoute.summary && AudioRoute.summary.title ? AudioRoute.summary.title : "your headphones";
        Moments.showCard({
            key: "ear-guard:" + sinkName,
            kind: "output",
            title: "Loud audio (" + pct + "%) on " + label,
            glyph: "\u{f02cb}",
            act: {
                primary: ["Lower to 60%", () => root.lowerSafe()],
                secondary: ["It's a speaker", () => root.isSpeaker()]
            }
        }, 12000);
    }
}
