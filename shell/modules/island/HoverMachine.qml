import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.services

Row {
    id: row

    required property var host
    property var tight: []
    readonly property int ringSize: Theme.sp(Theme.statRingSize)
    readonly property alias agents: agents
    readonly property real machineWidth: machine.width
    readonly property real minAgentWidth: agents.moreW
    spacing: row.host.agentsHere ? 14 : 22

    function fitAgentSlots(total, availW, colW, gap, moreW) {
        const n = Math.max(0, Math.floor(total || 0));
        if (n === 0) return { shown: 0, overflow: 0, width: 0 };
        const avail = Math.max(0, Number(availW) || 0);
        const col = Math.max(1, Number(colW) || 1);
        const sp = Math.max(0, Number(gap) || 0);
        const more = Math.max(1, Number(moreW) || col);
        const allW = n * col + (n - 1) * sp;
        if (allW <= avail) return { shown: n, overflow: 0, width: allW };
        const maxShown = Math.floor((avail - more) / (col + sp));
        const shown = Math.max(0, Math.min(n - 1, maxShown));
        const overflow = n - shown;
        const width = shown > 0 ? shown * col + shown * sp + more : more;
        return { shown: shown, overflow: overflow, width: width };
    }

    Item {
        id: machine
        readonly property bool paged: row.host.agentsHere
        property int page: 0
        width: paged ? Math.max(pageA.width, pageB.width) : pageA.width + 22 + pageB.width
        height: pageA.height
        activeFocusOnTab: visible
        function activateFromKey() { Island.open("system", row.host.bar.screenName, row.host.openVia, "island") }
        FocusRing { cornerRadius: Theme.r2 }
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
                value: SystemStats.cpu; label: "CPU"; size: row.ringSize
                HoverHandler { id: h1 }
                Tip { text: SystemStats.cores.length + " threads · load " + (SystemStats.load.split(" ")[0] || "–"); shown: h1.hovered }
            }
            StatRing {
                value: SystemStats.mem; label: "Memory"; size: row.ringSize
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
                value: SystemStats.gpuRead ? SystemStats.gpu : 0; label: "GPU"; size: row.ringSize
                text: SystemStats.gpuState === "suspended" ? "off" : !SystemStats.gpuRead ? "–" : Math.round(SystemStats.gpu * 100) + "%"
                HoverHandler { id: h3 }
                Tip { text: SystemStats.gpuState === "suspended" ? "NVIDIA asleep · Intel drives the screens" : !SystemStats.gpuRead ? "NVIDIA: no reading · Intel " + SystemStats.igpuMHz + " MHz" : "NVIDIA " + SystemStats.gpuTemp + "° · " + Math.round(SystemStats.gpuPower) + " W · Intel " + SystemStats.igpuMHz + " MHz"; shown: h3.hovered }
            }
            StatRing {
                value: Math.min(1, SystemStats.cpuTemp / (SystemStats.cpuTempCrit || 100)); label: "Temp"; size: row.ringSize
                text: SystemStats.cpuTemp ? SystemStats.cpuTemp + "°" : "–"
                color: SystemStats.tempTone(SystemStats.cpuTemp) === "hot" ? Theme.red : SystemStats.tempTone(SystemStats.cpuTemp) === "warm" ? Theme.orange : Theme.green
                HoverHandler { id: h4 }
                Tip { text: "CPU " + SystemStats.cpuTemp + "° · GPU " + SystemStats.gpuTemp + "°" + (SystemStats.fans.length ? " · fans " + SystemStats.fans.join(" / ") + " rpm" : ""); shown: h4.hovered }
            }
        }
        TapHandler { onTapped: Island.open("system", row.host.bar.screenName, row.host.openVia, "island") }
        Accessible.role: Accessible.Button
        Accessible.name: "CPU " + Math.round(SystemStats.cpu * 100) + "%, memory " + Math.round(SystemStats.mem * 100) + "%, GPU " + (SystemStats.gpuState === "suspended" ? "off" : Math.round(SystemStats.gpu * 100) + "%") + (SystemStats.cpuTemp ? ", " + SystemStats.cpuTemp + "°" : "")
        Accessible.description: "Opens System"
        Accessible.onPressAction: Island.open("system", row.host.bar.screenName, row.host.openVia, "island")
    }
    Rectangle {
        visible: row.host.agentsHere && agents.all.length > 0
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -8
        width: 1; height: 28
        color: Theme.cardEdge
    }
    Item {
        id: agents
        visible: row.host.agentsHere && all.length > 0
        readonly property var all: row.tight
        readonly property int col: Math.max(row.ringSize + Theme.s2, Theme.sp(56))
        readonly property int itemGap: Theme.s2
        TextMetrics {
            id: moreMeasure
            text: "+" + Math.max(9, agents.all.length)
            font.family: Theme.fontText
            font.pixelSize: Math.round(Theme.tFootnote * Theme.textScale)
            font.features: Theme.numeralFeatures(false, true)
        }
        readonly property real morePillW: Math.max(row.ringSize, Math.ceil(moreMeasure.advanceWidth) + Theme.s3)
        readonly property real moreW: Math.max(col, morePillW)
        readonly property real availW: Math.max(0, row.host.agentAvailW - machine.width - 2 * row.spacing - 1)
        readonly property var fit: row.fitAgentSlots(all.length, availW, col, itemGap, moreW)
        readonly property var visibleAgents: all.slice(0, fit.shown)
        readonly property var overflowAgents: all.slice(fit.shown)
        readonly property int overflowCount: fit.overflow
        readonly property string overflowText: overflowCount > 0 ? ("+" + overflowCount + " more in Usage" + (overflowAgents.length ? " · " + overflowAgents.map(e => e.n > 1 ? e.name : e.label).join(", ") : "")) : ""
        width: fit.width
        height: row.ringSize + Theme.sp(18)
        property var hot: null
        property bool overflowHot: false
        function line(w) {
            if (!w) return "";
            return w.label + ": " + (w.out ? "out · back in " : Math.round(w.left * 100) + "% left · resets in ") + Limits.resetsIn(w.window);
        }
        Row {
            id: agentsRow
            spacing: agents.itemGap
            Repeater {
                model: ScriptModel { values: agents.visibleAgents; objectProp: "pid" }
                delegate: Item {
                    id: ag
                    required property var modelData
                    readonly property var e: agents.visibleAgents.find(a => a.pid === modelData.pid) || modelData
                    width: agents.col
                    height: agents.height
                    activeFocusOnTab: visible
                    readonly property real rx: (width - row.ringSize) / 2
                    function ink(w) { return !w ? Theme.track : w.out ? Theme.activityCritical : w.near ? Theme.activityWarning : Theme.activityWorking; }
                    function openUsage() { Limits.usageTab = ag.e.pid; Island.open("usage", row.host.bar.screenName, row.host.openVia, "island"); }
                    onActiveFocusChanged: agents.hot = activeFocus ? ag.e : (agents.hot === ag.e ? null : agents.hot)
                    function activateFromKey() { openUsage() }
                    FocusRing { cornerRadius: Theme.r2 }
                    StatRing {
                        x: ag.rx
                        size: row.ringSize; stroke: 3
                        value: ag.e.session ? Math.max(0, ag.e.session.left) : 0
                        color: ag.ink(ag.e.session)
                        text: ""; label: ""
                    }
                    StatRing {
                        visible: !!ag.e.weekly
                        x: ag.rx + 6; y: 6
                        size: row.ringSize - 12; stroke: 2.5
                        value: ag.e.weekly ? Math.max(0, ag.e.weekly.left) : 0
                        color: ag.ink(ag.e.weekly)
                        text: ""; label: ""
                        opacity: 0.85
                    }
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: row.ringSize + Theme.s1
                        width: Math.min(implicitWidth, ag.width)
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: ag.e.n > 1 ? ag.e.name : ag.e.label
                        size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textSecondary
                    }
                    Image {
                        x: ag.rx + (row.ringSize - width) / 2; y: (row.ringSize - height) / 2
                        width: Theme.sp(12); height: width
                        source: Theme.mark(ag.e.brand)
                        sourceSize: Qt.size(width * 2, height * 2)
                        asynchronous: true
                    }
                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                        onHoveredChanged: agents.hot = hovered ? ag.e : (agents.hot === ag.e ? null : agents.hot)
                    }
                    TapHandler { onTapped: ag.openUsage() }
                    Accessible.role: Accessible.Button
                    Accessible.name: (ag.e.n > 1 ? ag.e.name : ag.e.label) + (ag.e.session ? ", " + agents.line(ag.e.session) : "")
                    Accessible.description: ag.e.weekly ? agents.line(ag.e.weekly) : ""
                    Accessible.onPressAction: ag.openUsage()
                }
            }
            Item {
                id: moreAgents
                visible: agents.overflowCount > 0
                width: agents.moreW
                height: agents.height
                activeFocusOnTab: visible
                readonly property bool hot: moreHover.hovered || activeFocus
                function openAllUsage() { Limits.usageTab = ""; Island.open("usage", row.host.bar.screenName, row.host.openVia, "island"); }
                onActiveFocusChanged: agents.overflowHot = activeFocus || moreHover.hovered
                function activateFromKey() { openAllUsage() }
                FocusRing { cornerRadius: Theme.r2 }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: agents.morePillW
                    height: row.ringSize
                    radius: height / 2
                    color: moreAgents.hot ? Theme.wash(4) : Theme.wash(2)
                    border.width: 1
                    border.color: moreAgents.hot ? Theme.edge(3) : Theme.cardEdge
                    scale: moreTap.pressed ? Theme.pressScaleSmall : 1
                    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                    Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }
                    Behavior on scale { NumberAnimation { duration: moreTap.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    Label {
                        anchors.centerIn: parent
                        text: "+" + agents.overflowCount
                        size: Theme.tFootnote
                        weight: Theme.wSemibold
                        tabular: true
                        color: moreAgents.hot ? Theme.textPrimary : Theme.textSecondary
                    }
                }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: row.ringSize + Theme.s1
                    width: Math.min(implicitWidth, moreAgents.width)
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: "Usage"
                    size: Theme.tFootnote
                    weight: Theme.wMedium
                    color: Theme.textTertiary
                }
                HoverHandler {
                    id: moreHover
                    cursorShape: Qt.PointingHandCursor
                    onHoveredChanged: agents.overflowHot = hovered || moreAgents.activeFocus
                }
                TapHandler { id: moreTap; onTapped: moreAgents.openAllUsage() }
                Accessible.role: Accessible.Button
                Accessible.name: "+" + agents.overflowCount + " more in Usage"
                Accessible.description: agents.overflowText
                Accessible.onPressAction: moreAgents.openAllUsage()
            }
        }
    }
}
