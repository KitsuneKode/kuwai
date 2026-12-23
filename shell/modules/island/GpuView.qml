import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/sizes.mjs" as Sizes
import "../../services/power.mjs" as Power
import "../../services/powerProbe.mjs" as PP

FocusScope {
    id: gv
    property real maxHeight: 400
    property var info: null
    property bool loaded: false

    implicitWidth: parent ? parent.width : Theme.panelM
    implicitHeight: Math.min(content.implicitHeight, maxHeight)
    height: implicitHeight
    focus: true
    Accessible.role: Accessible.Grouping
    Accessible.name: "GPU and power monitor"

    Component.onCompleted: { PowerMode.watchingNvidia = true; PowerProbe.watch(); }
    Component.onDestruction: { PowerMode.watchingNvidia = false; PowerProbe.unwatch(); }
    readonly property var why: PowerProbe.frame ? PP.whyAwake(PowerProbe.frame.gpu) : []

    readonly property var nv: info && info.nvidia ? info.nvidia : null
    readonly property var igpu: info && info.intel ? info.intel : null
    readonly property var plat: info && info.platform ? info.platform : null
    readonly property var sched: info && info.scheduler ? info.scheduler : null
    readonly property bool hasNv: (nv && nv.present) || SystemStats.gpuState !== ""
    readonly property bool hasIntel: (igpu && igpu.present) || SystemStats.igpuMax > 0
    readonly property bool nvAsleep: nv ? !!nv.asleep : SystemStats.gpuState === "suspended"
    readonly property string fwRaw: plat && plat.current ? plat.current : PowerMode.fw.id
    readonly property var fwInfo: Power.firmware(fwRaw)
    readonly property string modeKind: Power.kind(fwInfo, PowerMode.profile)
    readonly property string modeLabel: Power.labelFor(fwInfo, PowerMode.profile) || "Balanced"
    readonly property bool isEcOverride: modeKind === "extreme" || modeKind === "custom"
    readonly property color modeTone: modeKind === "extreme" ? Theme.red
        : modeKind === "performance" ? Theme.orange
        : modeKind === "custom" ? Theme.cyan
        : modeKind === "power-saver" ? Theme.green
        : Theme.accent
    readonly property string routeText: Power.gpuText(PowerMode.gpu.profile, PowerMode.gpu.primary)
    readonly property var procs: nv && Array.isArray(nv.processes) ? nv.processes : []
    readonly property real nvVramFrac: {
        const used = nv && nv.vramTotalMiB > 0 ? nv.vramUsedMiB : SystemStats.gpuMemUsed;
        const tot = nv && nv.vramTotalMiB > 0 ? nv.vramTotalMiB : SystemStats.gpuMemTotal;
        return tot > 0 ? Math.max(0, Math.min(1, used / tot)) : 0;
    }

    Process {
        id: probe
        command: [Paths.bin + "/kuwai-gpu-info"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    gv.info = JSON.parse(text);
                    gv.loaded = true;
                } catch (e) {}
            }
        }
    }
    TickListener {
        every: "fiveSeconds"
        running: gv.visible
        triggeredOnStart: true
        onTriggered: if (!probe.running) probe.running = true
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: content.implicitHeight
        clip: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
            id: content
            width: flick.width
            spacing: Theme.s3

            Card {
                spacing: Theme.s2
                Item {
                    width: parent.width
                    height: Math.max(powerTitle.implicitHeight, modePill.implicitHeight)
                    Column {
                        id: powerTitle
                        anchors { left: parent.left; right: modePill.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                        spacing: Theme.s1 / 2
                        Label { text: "Power & thermal"; size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary }
                        Label {
                            text: (PowerMode.sitLabel ? PowerMode.sitLabel + " · " : "") + (gv.sched && gv.sched.name ? gv.sched.name : "EEVDF")
                            size: Theme.tSub
                            weight: Theme.wMedium
                            color: Theme.textSecondary
                        }
                    }
                    Rectangle {
                        id: modePill
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        width: modeRow.implicitWidth + Theme.s3
                        height: Theme.sp(24)
                        radius: height / 2
                        color: Theme.tint(gv.modeTone, 0.16)
                        border.width: 1
                        border.color: Qt.alpha(gv.modeTone, 0.42)
                        Row {
                            id: modeRow
                            anchors.centerIn: parent
                            spacing: Theme.s1 + 2
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Theme.s1 + 2
                                height: width
                                radius: width / 2
                                color: gv.modeTone
                            }
                            Label {
                                anchors.verticalCenter: parent.verticalCenter
                                text: gv.modeLabel
                                size: Theme.tFootnote
                                weight: Theme.wSemibold
                                color: Theme.textPrimary
                            }
                        }
                    }
                }
                Label {
                    visible: gv.routeText !== ""
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: gv.routeText
                    size: Theme.tFootnote
                    color: Theme.textTertiary
                }
                Segmented {
                    visible: PowerMode.available
                    width: Math.min(implicitWidth, parent.width)
                    options: [
                        { id: "power-saver", label: "Quiet" },
                        { id: "balanced", label: "Balanced" },
                        { id: "performance", label: "Performance" }
                    ]
                    current: PowerMode.profile
                    onPicked: id => PowerMode.set(id)
                }
                Label {
                    visible: gv.isEcOverride
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: "Firmware EC is in " + gv.modeLabel + " mode (Fn+Q). Picking a profile above switches back."
                    size: Theme.tCaption
                    color: Theme.textTertiary
                }
            }

            Card {
                visible: gv.hasNv
                spacing: Theme.s2
                Item {
                    width: parent.width
                    height: Math.max(nvTitle.implicitHeight, nvStatePill.height)
                    Column {
                        id: nvTitle
                        anchors { left: parent.left; right: nvStatePill.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                        spacing: Theme.s1 / 2
                        Label {
                            text: (gv.nv && gv.nv.name ? gv.nv.name.replace(/^NVIDIA GeForce\s+/, "") : "NVIDIA GPU")
                            size: Theme.tSub
                            weight: Theme.wSemibold
                            color: Theme.textPrimary
                            elide: Text.ElideRight
                            width: parent.width
                        }
                        Label {
                            text: {
                                const parts = [];
                                if (gv.nv && gv.nv.driver) parts.push("Driver " + gv.nv.driver);
                                if (gv.nv && gv.nv.rtd3) parts.push("RTD3 " + gv.nv.rtd3.split(" ")[0]);
                                return parts.join(" · ");
                            }
                            visible: text !== ""
                            size: Theme.tCaption
                            color: Theme.textTertiary
                        }
                    }
                    Rectangle {
                        id: nvStatePill
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        width: nvPillLabel.implicitWidth + Theme.s3
                        height: Theme.sp(22)
                        radius: height / 2
                        color: gv.nvAsleep ? Theme.tint(Theme.green, 0.14) : Theme.wash(2)
                        border.width: 1
                        border.color: gv.nvAsleep ? Qt.alpha(Theme.green, 0.36) : Theme.edge(2)
                        Label {
                            id: nvPillLabel
                            anchors.centerIn: parent
                            text: gv.nvAsleep ? "D3cold · 0 W" : (gv.nv && gv.nv.pstate ? gv.nv.pstate : "Active")
                            size: Theme.tCaption
                            weight: Theme.wSemibold
                            tabular: true
                            color: gv.nvAsleep ? Theme.green : Theme.textSecondary
                        }
                    }
                }
                Meter {
                    readonly property int util: gv.nv && gv.nv.name ? gv.nv.utilGpu : Math.round(SystemStats.gpu * 100)
                    readonly property int temp: gv.nv && gv.nv.temp > 0 ? gv.nv.temp : SystemStats.gpuTemp
                    readonly property real watts: gv.nv && gv.nv.powerW > 0 ? gv.nv.powerW : SystemStats.gpuPower
                    title: "Core load" + (temp > 0 && !gv.nvAsleep ? " · " + temp + "°" : "") + (watts > 0 && !gv.nvAsleep ? " · " + Math.round(watts) + " W" : "")
                    value: gv.nvAsleep ? 0 : util / 100
                    big: gv.nvAsleep ? "Asleep" : util + "%"
                    detail: gv.nvAsleep ? "Powered down — nothing is holding the dGPU"
                        : (gv.nv && gv.nv.clockGrMHz > 0 ? "Core " + gv.nv.clockGrMHz + " MHz · Mem " + gv.nv.clockMemMHz + " MHz" : "")
                }
                Column {
                    visible: !gv.nvAsleep
                    width: parent.width
                    spacing: Theme.s1
                    Item {
                        width: parent.width
                        height: Theme.sp(18)
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "VRAM"
                            size: Theme.tFootnote
                            weight: Theme.wMedium
                            color: Theme.textTertiary
                        }
                        Label {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            readonly property int used: gv.nv && gv.nv.vramTotalMiB > 0 ? gv.nv.vramUsedMiB : SystemStats.gpuMemUsed
                            readonly property int tot: gv.nv && gv.nv.vramTotalMiB > 0 ? gv.nv.vramTotalMiB : SystemStats.gpuMemTotal
                            text: SystemStats.bytes(Sizes.fromMiB(used)) + " / " + SystemStats.bytes(Sizes.fromMiB(tot)) + " (" + Math.round(gv.nvVramFrac * 100) + "%)"
                            size: Theme.tFootnote
                            tabular: true
                            color: Theme.textSecondary
                        }
                    }
                    LevelBar {
                        width: parent.width
                        height: Theme.s2 - 2
                        value: gv.nvVramFrac
                        trackColor: Theme.platterDim
                        fillColor: gv.nvVramFrac > 0.9 ? Theme.red : gv.nvVramFrac > 0.75 ? Theme.orange : Theme.blue
                        Accessible.ignored: true
                    }
                }
            }

            Card {
                visible: gv.hasIntel
                spacing: Theme.s2
                Meter {
                    readonly property int act: gv.igpu && gv.igpu.present ? gv.igpu.actMHz : SystemStats.igpuMHz
                    readonly property int mx: gv.igpu && gv.igpu.maxMHz > 0 ? gv.igpu.maxMHz : SystemStats.igpuMax
                    readonly property bool measured: SystemStats.igpuBusy >= 0
                    title: "Intel Integrated GPU" + (gv.igpu && gv.igpu.driver ? " · " + gv.igpu.driver : "")
                    value: measured ? SystemStats.igpuBusy : mx > 0 ? act / mx : 0
                    big: measured ? Math.round(SystemStats.igpuBusy * 100) + "%" : act > 0 ? act + " MHz" : "Idle"
                    detail: "Clock " + act + " of " + mx + " MHz"
                }
            }

            Card {
                visible: gv.hasNv
                spacing: Theme.s2
                Item {
                    width: parent.width
                    height: Theme.sp(20)
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Using the GPU"
                        size: Theme.tFootnote
                        weight: Theme.wMedium
                        color: Theme.textTertiary
                    }
                    Label {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: gv.nvAsleep ? "dGPU asleep" : gv.procs.length ? gv.procs.length + " active" : PowerProbe.ready || PowerProbe.failed ? "Idle" : ""
                        size: Theme.tCaption
                        tabular: true
                        color: Theme.textTertiary
                    }
                }
                Label {
                    visible: gv.procs.length === 0
                    text: gv.nvAsleep ? "Nothing is waking it, so it's powered down."
                        : gv.why.length ? gv.why.join(" · ")
                        : PowerProbe.ready || PowerProbe.failed ? "Nothing reports using it." : "Checking what holds it…"
                    size: Theme.tFootnote
                    color: Theme.textTertiary
                    width: parent.width
                    wrapMode: Text.WordWrap
                }
                Column {
                    visible: gv.procs.length > 0
                    width: parent.width
                    spacing: Theme.s1
                    Repeater {
                        model: gv.procs
                        Item {
                            required property var modelData
                            width: parent.width
                            height: Theme.sp(24)
                            Row {
                                anchors { left: parent.left; right: procMeta.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                                spacing: Theme.s2
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: kindLbl.implicitWidth + Theme.s2
                                    height: Theme.sp(18)
                                    radius: Theme.r1 / 2
                                    color: modelData.kind && modelData.kind.indexOf("C") >= 0 ? Theme.tint(Theme.orange, 0.16) : Theme.wash(2)
                                    Label {
                                        id: kindLbl
                                        anchors.centerIn: parent
                                        text: modelData.kind || "G"
                                        size: Theme.tCaption
                                        weight: Theme.wSemibold
                                        color: modelData.kind && modelData.kind.indexOf("C") >= 0 ? Theme.orange : Theme.textSecondary
                                    }
                                }
                                Label {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.name || ("pid " + modelData.pid)
                                    size: Theme.tFootnote
                                    weight: Theme.wMedium
                                    color: Theme.textPrimary
                                    elide: Text.ElideRight
                                    width: Math.max(Theme.sp(60), parent.width - kindLbl.implicitWidth - Theme.s3)
                                }
                            }
                            Label {
                                id: procMeta
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                text: {
                                    const bits = [];
                                    if (modelData.sm >= 0) bits.push(modelData.sm + "%");
                                    if (modelData.vramMiB > 0) bits.push(SystemStats.bytes(Sizes.fromMiB(modelData.vramMiB)));
                                    else bits.push("Graphics");
                                    return bits.join(" · ");
                                }
                                size: Theme.tCaption
                                tabular: true
                                color: Theme.textTertiary
                            }
                        }
                    }
                }
            }
        }
    }
    ScrollFade { flickable: flick }
    ScrollHint { flickable: flick; anchors { right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: -Theme.s2 } }
}
