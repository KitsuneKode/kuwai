import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.services

Row {
    id: row

    required property var host
    property var tight: []
    readonly property alias agents: agents
    spacing: row.host.agentsHere ? 14 : 22
    Item {
        id: machine
        readonly property bool paged: row.host.agentsHere
        property int page: 0
        width: paged ? Math.max(pageA.width, pageB.width) : pageA.width + 22 + pageB.width
        height: pageA.height
        HoverHandler { id: machineHover }
        Timer { interval: 700; running: machine.paged && machineHover.hovered && machine.page === 0; onTriggered: machine.page = 1 }
        Timer { interval: Theme.hoverLeaveMs; running: machine.page === 1 && !machineHover.hovered; onTriggered: machine.page = 0 }
        Spring { id: pageASpring; tier: Theme.springModerate; epsilon: 0.25; target: !machine.paged || machine.page === 0 || Theme.reduceMotion ? 0 : -4; Component.onCompleted: settle() }
        Spring { id: pageBSpring; tier: Theme.springModerate; epsilon: 0.25; target: !machine.paged || machine.page === 1 || Theme.reduceMotion ? 0 : 4; Component.onCompleted: settle() }
        Row {
            id: pageA
            spacing: row.host.agentsHere ? 14 : 22
            opacity: !machine.paged || machine.page === 0 ? 1 : 0
            y: pageASpring.value
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            StatRing {
                value: SystemStats.cpu; label: "CPU"; size: Theme.statRingSize
                HoverHandler { id: h1 }
                Tip { text: SystemStats.cores.length + " threads · load " + (SystemStats.load.split(" ")[0] || "–"); shown: h1.hovered }
            }
            StatRing {
                value: SystemStats.mem; label: "Memory"; size: Theme.statRingSize
                HoverHandler { id: h2 }
                Tip { text: SystemStats.bytes(SystemStats.memUsed) + " of " + SystemStats.bytes(SystemStats.memTotal) + (SystemStats.swapUsed > 1073741824 ? " · swap " + SystemStats.bytes(SystemStats.swapUsed) : ""); shown: h2.hovered }
            }
        }
        Row {
            id: pageB
            x: machine.paged ? 0 : pageA.width + 22
            spacing: row.host.agentsHere ? 14 : 22
            opacity: !machine.paged || machine.page === 1 ? 1 : 0
            y: pageBSpring.value
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            StatRing {
                value: SystemStats.gpuRead ? SystemStats.gpu : 0; label: "GPU"; size: Theme.statRingSize
                text: SystemStats.gpuState === "suspended" ? "off" : !SystemStats.gpuRead ? "–" : Math.round(SystemStats.gpu * 100) + "%"
                HoverHandler { id: h3 }
                Tip { text: SystemStats.gpuState === "suspended" ? "NVIDIA asleep · Intel drives the screens" : !SystemStats.gpuRead ? "NVIDIA: no reading · Intel " + SystemStats.igpuMHz + " MHz" : "NVIDIA " + SystemStats.gpuTemp + "° · " + Math.round(SystemStats.gpuPower) + " W · Intel " + SystemStats.igpuMHz + " MHz"; shown: h3.hovered }
            }
            StatRing {
                value: Math.min(1, SystemStats.cpuTemp / (SystemStats.cpuTempCrit || 100)); label: "Temp"; size: Theme.statRingSize
                text: SystemStats.cpuTemp ? SystemStats.cpuTemp + "°" : "–"
                color: SystemStats.tempTone(SystemStats.cpuTemp) === "hot" ? Theme.red : SystemStats.tempTone(SystemStats.cpuTemp) === "warm" ? Theme.orange : Theme.green
                HoverHandler { id: h4 }
                Tip { text: "CPU " + SystemStats.cpuTemp + "° · GPU " + SystemStats.gpuTemp + "°" + (SystemStats.fans.length ? " · fans " + SystemStats.fans.join(" / ") + " rpm" : ""); shown: h4.hovered }
            }
        }
        TapHandler { onTapped: Island.open("system", row.host.bar.screenName, "pointer", "island") }
        Accessible.role: Accessible.Button
        Accessible.name: "CPU " + Math.round(SystemStats.cpu * 100) + "%, memory " + Math.round(SystemStats.mem * 100) + "%, GPU " + (SystemStats.gpuState === "suspended" ? "off" : Math.round(SystemStats.gpu * 100) + "%") + (SystemStats.cpuTemp ? ", " + SystemStats.cpuTemp + "°" : "")
        Accessible.description: "Opens System"
        Accessible.onPressAction: Island.open("system", row.host.bar.screenName, "pointer", "island")
    }
    Rectangle {
        visible: row.host.agentsHere
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -8
        width: 1; height: 28
        color: Theme.cardEdge
    }
    Item {
        id: agents
        visible: row.host.agentsHere
        readonly property var all: row.tight
        readonly property int col: Theme.statRingSize + 26
        readonly property int room: Math.max(1, Math.floor((row.host.maxW - 2 * (row.host.sideW + row.host.gap) - machine.width - 29 + 6) / (col + 6)))
        readonly property int cols: Math.min(all.length, room)
        readonly property real peek: all.length > room && room > 1 ? (col + 6) / 2 : 0
        width: Math.max(col, cols * col + Math.max(0, cols - 1) * 6 - peek)
        height: Theme.statRingSize + Theme.sp(18)
        property var hot: null
        function line(w) {
            if (!w) return "";
            return w.label + ": " + (w.out ? "out · back in " : Math.round(w.left * 100) + "% left · resets in ") + Limits.resetsIn(w.window);
        }
        Flickable {
            id: agentsFlick
            anchors.fill: parent
            clip: true
            contentWidth: agentsRow.width
            contentHeight: height
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentWidth > width + 1
            WheelHandler {
                enabled: agentsFlick.interactive
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    const d = event.angleDelta.x !== 0 ? event.angleDelta.x : event.angleDelta.y;
                    agentsFlick.contentX = Math.max(0, Math.min(agentsFlick.contentWidth - agentsFlick.width, agentsFlick.contentX - d / 120 * (agents.col + 6)));
                    event.accepted = true;
                }
            }
            Row {
                id: agentsRow
                spacing: 6
                Repeater {
                    model: ScriptModel { values: agents.all; objectProp: "id" }
                    delegate: Item {
                        id: ag
                        required property var modelData
                        readonly property var e: modelData
                        width: agents.col
                        height: agents.height
                        readonly property real rx: (width - Theme.statRingSize) / 2
                        function ink(w) { return !w ? Theme.track : w.out ? Theme.red : w.near ? Theme.orange : Theme.accent; }
                        StatRing {
                            x: ag.rx
                            size: Theme.statRingSize; stroke: 3
                            value: ag.e.session ? Math.max(0, ag.e.session.left) : 0
                            color: ag.ink(ag.e.session)
                            text: ""; label: ""
                        }
                        StatRing {
                            visible: !!ag.e.weekly
                            x: ag.rx + 6; y: 6
                            size: Theme.statRingSize - 12; stroke: 2.5
                            value: ag.e.weekly ? Math.max(0, ag.e.weekly.left) : 0
                            color: ag.ink(ag.e.weekly)
                            text: ""; label: ""
                            opacity: 0.85
                        }
                        Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: Theme.statRingSize + 4
                            width: Math.min(implicitWidth, ag.width)
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            text: ag.e.n > 1 ? ag.e.name : ag.e.label
                            size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textSecondary
                        }
                        Image {
                            x: ag.rx + (Theme.statRingSize - width) / 2; y: (Theme.statRingSize - height) / 2
                            width: 12; height: 12
                            source: ag.e.brand
                            sourceSize: Qt.size(24, 24)
                            asynchronous: true
                        }
                        HoverHandler {
                            onHoveredChanged: agents.hot = hovered ? ag.e : (agents.hot === ag.e ? null : agents.hot)
                        }
                        TapHandler { onTapped: { Limits.usageTab = ag.e.pid; Island.open("usage", row.host.bar.screenName, "pointer", "island"); } }
                        Accessible.role: Accessible.Button
                        Accessible.name: (ag.e.n > 1 ? ag.e.name : ag.e.label) + (ag.e.session ? ", " + agents.line(ag.e.session) : "")
                        Accessible.description: ag.e.weekly ? agents.line(ag.e.weekly) : ""
                        Accessible.onPressAction: { Limits.usageTab = ag.e.pid; Island.open("usage", row.host.bar.screenName, "pointer", "island"); }
                    }
                }
            }
        }
        ScrollFade { flickable: agentsFlick; horizontal: true }
    }
}
