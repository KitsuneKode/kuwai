pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "earGuard.mjs" as Guard

Singleton {
    id: root

    property var ignoredSinks: ({})
    property string warnedSink: ""
    property var summary: Guard.emptySummary()
    property var stagedSummary: null
    readonly property var sink: AudioRoute.sink || AudioRoute.output
    readonly property var hwSink: AudioRoute.output || AudioRoute.sink
    readonly property string sinkName: hwSink ? String(hwSink.name || "") : ""
    readonly property bool worn: Outputs.worn(sinkName)
    readonly property bool alreadyWarned: Outputs.wasWarned(sinkName) || warnedSink === sinkName
    readonly property real volume: sink && sink.audio ? Number(sink.audio.volume || 0) : 0
    readonly property bool muted: sink && sink.audio ? !!sink.audio.muted : false
    readonly property bool loud: Guard.shouldWarn({
        sinkName: sinkName,
        worn: worn,
        volume: volume,
        muted: muted,
        playing: Media.playing,
        ignoredSinks: ignoredSinks,
        warnedSinks: alreadyWarned ? { [sinkName]: true } : null,
        threshold: Guard.LOUD_THRESHOLD
    })
    readonly property var summaryInfo: Guard.describeSummary(Outputs.pinned && stagedSummary ? stagedSummary : summary, Outputs.now)

    onLoudChanged: {
        if (loud && !alreadyWarned) hold.restart();
        else if (!loud) hold.stop();
    }

    Timer {
        id: hold
        interval: 2000
        onTriggered: root.notifyLoud()
    }

    function lowerSafe() {
        const s = AudioRoute.sink || root.sink;
        if (s && s.audio) s.audio.volume = 0.60;
    }

    function isSpeaker() {
        const next = Object.assign({}, ignoredSinks);
        next[root.sinkName] = true;
        ignoredSinks = next;
        warnedSink = root.sinkName;
        Outputs.setWorn(root.sinkName, "speaker");
    }

    function notifyLoud() {
        if (!loud || alreadyWarned) return;
        warnedSink = sinkName;
        Outputs.setWarned(sinkName);
        const pct = Math.round(volume * 100);
        const label = AudioRoute.summary && AudioRoute.summary.title ? AudioRoute.summary.title : "your headphones";
        Moments.showCard({
            key: "ear-guard:" + sinkName,
            kind: "output",
            title: "Loud audio (" + pct + "%) on " + label,
            glyph: Outputs.deviceIcon(sinkName),
            act: {
                primary: ["Lower to 60%", () => root.lowerSafe()],
                secondary: ["It's a speaker", () => root.isSpeaker()]
            }
        }, 12000);
    }

    FileView {
        id: summaryFile
        path: Paths.stateHome + "/kuwai/listening-summary.json"
        atomicWrites: true
        printErrors: false
        onLoaded: { if (!Outputs.pinned) root.summary = Guard.parseSummary(text()); }
    }
    Timer { id: summarySave; interval: 1000; onTriggered: if (!Outputs.pinned) summaryFile.setText(JSON.stringify(root.summary, null, 2) + "\n") }

    TickListener {
        every: "minute"
        running: !Outputs.pinned && Settings.soundListeningSummary && root.worn && Media.playing && !root.muted
        onTriggered: {
            const devTitle = AudioRoute.summary && AudioRoute.summary.title ? AudioRoute.summary.title : "";
            root.summary = Guard.recordListening(root.summary, {
                enabled: Settings.soundListeningSummary,
                worn: root.worn,
                playing: Media.playing,
                muted: root.muted,
                volume: root.volume,
                deviceTitle: devTitle,
                now: Date.now(),
                minutes: 1
            });
            summarySave.restart();
        }
    }

    function clearSummary() {
        summary = Guard.emptySummary();
        if (!Outputs.pinned) summarySave.restart();
    }
}
