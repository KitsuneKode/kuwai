pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import "outputs.mjs" as O

Singleton {
    id: root

    readonly property var sink: PwState.defaultSink
    readonly property bool eeDefault: !!sink && sink.name === "easyeffects_sink"
    readonly property var eeSink: PwState.nodes.find(n => n && n.name === "easyeffects_sink") || null
    readonly property var behind: {
        if (!eeSink) return null;
        for (const g of PwState.linkGroups) {
            const s = g.source, t = g.target;
            if (!s || !t || !/^ee_soe_/.test(s.name || "")) continue;
            if (t.type === PwNodeType.AudioSink && !O.isEffects(t.name)) return t;
        }
        return null;
    }
    property string configured: ""
    property string lastPreset: ""
    property bool bypass: false
    FileView {
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/easyeffects/db/easyeffectsrc"
        watchChanges: true; printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const t = text();
            const dev = /^\[StreamOutputs\][^[]*?^outputDevice=(.+)$/m.exec(t);
            const pre = /^\[Presets\][^[]*?^lastLoadedOutputPreset=(.*)$/m.exec(t);
            const by = /^\[EffectsPipelines\][^[]*?^bypass=(.+)$/m.exec(t);
            root.configured = dev ? dev[1].trim() : "";
            root.lastPreset = pre ? pre[1].trim() : "";
            root.bypass = !!by && by[1].trim() === "true";
        }
        onLoadFailed: { root.configured = ""; root.lastPreset = ""; root.bypass = false; }
    }
    readonly property var idleBehind: eeSink && !behind && configured
        ? PwState.nodes.find(n => n && n.name === configured && n.type === PwNodeType.AudioSink) || null : null
    readonly property var target: behind || idleBehind
    readonly property var output: eeDefault ? (target || sink) : sink
    readonly property bool running: !!eeSink
    readonly property bool effects: running && !!output && !!target && target.name === output.name
    readonly property string preset: {
        if (!output) return "";
        const auto = O.autoloadEq(Outputs.report, output.name);
        return auto !== null ? (auto || O.FLAT) : lastPreset;
    }
    readonly property string codec: output ? String((output.properties || {})["api.bluez5.codec"] || "") : ""
    readonly property var device: output ? Outputs.dev(output.name) : null
    readonly property var sinkRep: output && Outputs.report && Outputs.report.sinks ? Outputs.report.sinks[output.name] || null : null
    readonly property var summary: O.route({ name: output ? output.name || "" : "", title: device ? device.title : output ? O.cleanDeviceName(output.nickname || output.description || "") : "",
                                            detail: device ? device.detail : "", running: running, effects: effects, bypass: bypass, preset: preset, codec: codec,
                                            sampleRate: device && device.sampleRate ? device.sampleRate : (sinkRep ? Number(sinkRep.sampleRate || 0) : 0),
                                            sampleFormat: device && device.sampleFormat ? device.sampleFormat : (sinkRep ? String(sinkRep.sampleFormat || "") : "") })
    PwObjectTracker { objects: [root.sink, root.output, root.eeSink].filter(n => n) }
}
