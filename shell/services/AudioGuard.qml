pragma Singleton

import QtQuick
import Quickshell
import qs.config
import "earGuard.mjs" as Guard

Singleton {
    id: root

    property string ignoredSink: ""
    property string warnedSink: ""
    readonly property var sink: AudioRoute.output
    readonly property string sinkName: sink ? String(sink.name || "") : ""
    readonly property string sinkDesc: sink ? String(sink.nickname || sink.description || "") : ""
    readonly property real volume: sink && sink.audio ? Number(sink.audio.volume || 0) : 0
    readonly property bool muted: sink && sink.audio ? !!sink.audio.muted : false
    readonly property bool loud: Guard.shouldWarn({
        sinkName: sinkName,
        sinkDesc: sinkDesc,
        volume: volume,
        muted: muted,
        playing: Media.playing,
        ignoredSink: ignoredSink,
        threshold: 0.75
    })

    onSinkNameChanged: {
        if (sinkName !== warnedSink) warnedSink = "";
        if (sinkName && ignoredSink && sinkName !== ignoredSink) ignoredSink = "";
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

    function ignoreSession() {
        ignoredSink = root.sinkName;
        warnedSink = root.sinkName;
    }

    function notifyLoud() {
        if (!loud || warnedSink === sinkName) return;
        warnedSink = sinkName;
        const pct = Math.round(volume * 100);
        const label = AudioRoute.summary && AudioRoute.summary.title ? AudioRoute.summary.title : (sinkDesc || "headphones");
        Moments.showCard({
            key: "ear-guard:" + sinkName,
            kind: "output",
            title: "Loud audio (" + pct + "%) on " + label,
            glyph: "\u{f02cb}",
            act: {
                primary: ["Lower to 60%", () => root.lowerSafe()],
                secondary: ["Ignore for session", () => root.ignoreSession()]
            }
        }, 12000);
    }
}
