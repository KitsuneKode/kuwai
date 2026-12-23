import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.services

Row {
    id: row

    required property var host
    property var agents: null
    height: ring
    spacing: Theme.s2
    readonly property int ring: Theme.sp(28)
    readonly property int room: Math.max(1, Math.floor((row.host.width - 56 - 4 * (ring + 8) - 17 + 8) / (ring + 8)))
    function providerRings(entries, providers) {
        const order = providers.map(p => p.driver || p.label);
        const by = new Map();
        for (const e of entries) {
            const prev = by.get(e.pid);
            if (!prev || e.worst < prev.worst || (e.worst === prev.worst && e.id < prev.id)) by.set(e.pid, e);
        }
        return Array.from(by.values()).sort((a, b) => order.indexOf(a.pid) - order.indexOf(b.pid) || a.pid.localeCompare(b.pid));
    }
    readonly property var tight: providerRings(Limits.usable, Limits.providers)
    property int machineLit: 0
    Repeater {
        model: [
            { k: "CPU", g: "cpu", on: 0.70, off: 0.55, v: () => SystemStats.cpu, line: () => "CPU " + Math.round(SystemStats.cpu * 100) + "% · " + SystemStats.cores.length + " threads" },
            { k: "Memory", g: "memory", on: 0.85, off: 0.78, v: () => SystemStats.mem, line: () => "Memory " + Math.round(SystemStats.mem * 100) + "% · " + SystemStats.bytes(SystemStats.memUsed) + " of " + SystemStats.bytes(SystemStats.memTotal) },
            { k: "GPU", g: "circuitry", on: 0.70, off: 0.55, v: () => SystemStats.gpuState === "suspended" || !SystemStats.gpuRead ? 0 : SystemStats.gpu, line: () => SystemStats.gpuState === "suspended" ? "NVIDIA asleep · Intel drives the screens" : !SystemStats.gpuRead ? "GPU: no reading" : "GPU " + Math.round(SystemStats.gpu * 100) + "% · " + SystemStats.gpuTemp + "°" },
            { k: "Temp", g: "thermometer", on: 0.90, off: 0.85, v: () => Math.min(1, SystemStats.cpuTemp / (SystemStats.cpuTempCrit || 100)), line: () => "CPU " + SystemStats.cpuTemp + "° · GPU " + SystemStats.gpuTemp + "°", temp: true }
        ]
        delegate: StatRing {
            required property var modelData
            property bool lit: false
            readonly property real reading: modelData.v()
            onReadingChanged: lit = lit ? reading > modelData.off : reading > modelData.on
            onLitChanged: row.machineLit += lit ? 1 : -1
            Component.onDestruction: if (lit) row.machineLit -= 1
            visible: lit
            size: row.ring; stroke: 2.5
            value: reading
            text: ""; label: ""
            color: !modelData.temp ? Theme.accent : SystemStats.tempTone(SystemStats.cpuTemp) === "hot" ? Theme.red : SystemStats.tempTone(SystemStats.cpuTemp) === "warm" ? Theme.orange : Theme.green
            Icon {
                anchors.centerIn: parent
                name: parent.modelData.g
                size: Theme.sp(12)
                color: Theme.textSecondary
            }
            HoverHandler {
                cursorShape: Qt.PointingHandCursor
                onHoveredChanged: row.host.hotText = hovered ? parent.modelData.line() : (row.host.hotText === parent.modelData.line() ? "" : row.host.hotText)
            }
            TapHandler { onTapped: Island.open("system", row.host.bar.screenName, "pointer", "island") }
            Accessible.role: Accessible.Button
            Accessible.name: modelData.line()
            Accessible.description: "Opens System"
            Accessible.onPressAction: Island.open("system", row.host.bar.screenName, "pointer", "island")
        }
    }
    Rectangle {
        visible: row.host.agentsHere && row.machineLit > 0
        anchors.verticalCenter: parent.verticalCenter
        width: 1; height: 20
        color: Theme.cardEdge
    }
    Flickable {
        id: mediaFlick
        visible: row.host.agentsHere && row.tight.length > 0
        width: Math.max(0, Math.min(row.tight.length, row.room) * (row.ring + row.spacing) - row.spacing)
        height: row.ring
        clip: true
        contentWidth: mediaRings.width
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentWidth > width + 1
        WheelHandler {
            enabled: mediaFlick.interactive
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const d = event.angleDelta.x !== 0 ? event.angleDelta.x : event.angleDelta.y;
                mediaFlick.contentX = Math.max(0, Math.min(mediaFlick.contentWidth - mediaFlick.width, mediaFlick.contentX - d / 120 * (row.ring + row.spacing)));
                event.accepted = true;
            }
        }
        Row {
            id: mediaRings
            spacing: row.spacing
            Repeater {
                model: ScriptModel { values: row.host.agentsHere ? row.tight : []; objectProp: "pid" }
                delegate: Item {
                    id: mag
                    required property var modelData
                    readonly property var e: row.tight.find(a => a.pid === modelData.pid) || modelData
                    width: row.ring; height: row.ring
                    activeFocusOnTab: visible
                    function activateFromKey() { Limits.usageTab = mag.e.pid; Island.open("usage", row.host.bar.screenName, row.host.openVia, "island"); }
                    onActiveFocusChanged: {
                        if (activeFocus) mediaFlick.contentX = Math.max(0, Math.min(mediaFlick.contentWidth - mediaFlick.width, x - (mediaFlick.width - width) / 2));
                        if (row.agents) row.agents.hot = activeFocus ? e : (row.agents.hot === e ? null : row.agents.hot);
                    }
                    FocusRing { cornerRadius: Theme.r2 }
                    function ink(w) { return !w ? Theme.track : w.out ? Theme.activityCritical : w.near ? Theme.activityWarning : Theme.activityWorking; }
                    StatRing {
                        size: row.ring; stroke: 2.5
                        value: mag.e.session ? Math.max(0, mag.e.session.left) : 0
                        color: mag.ink(mag.e.session)
                        text: ""; label: ""
                    }
                    StatRing {
                        visible: !!mag.e.weekly
                        x: 5; y: 5
                        size: row.ring - 10; stroke: 2
                        value: mag.e.weekly ? Math.max(0, mag.e.weekly.left) : 0
                        color: mag.ink(mag.e.weekly)
                        text: ""; label: ""
                        opacity: 0.85
                    }
                    Image {
                        anchors.centerIn: parent
                        width: Theme.sp(10); height: width
                        source: Theme.mark(mag.e.brand)
                        sourceSize: Qt.size(20, 20)
                        asynchronous: true
                    }
                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                        onHoveredChanged: if (row.agents) row.agents.hot = hovered ? mag.e : (row.agents.hot === mag.e ? null : row.agents.hot)
                    }
                    TapHandler { onTapped: mag.activateFromKey() }
                    Accessible.role: Accessible.Button
                    Accessible.name: (mag.e.n > 1 ? mag.e.name : mag.e.label) + (mag.e.session && row.agents ? ", " + row.agents.line(mag.e.session) : "")
                    Accessible.description: mag.e.weekly && row.agents ? row.agents.line(mag.e.weekly) : ""
                    Accessible.onPressAction: mag.activateFromKey()
                }
            }
        }
    }
    ScrollFade { flickable: mediaFlick; horizontal: true }
}
