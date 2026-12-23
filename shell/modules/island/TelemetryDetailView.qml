import QtQuick
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/powerProbe.mjs" as PP

FocusScope {
    id: tv
    property string kind: "cpu"
    property real maxHeight: 400
    signal picked(string kind)
    signal leave()

    readonly property var f: PowerProbe.frame
    readonly property bool hasGpu: (SystemStats.gpuState !== "" && SystemStats.gpuVendor !== "amd") || (!!f && f.gpu.present)
    readonly property bool hasBattery: Battery.present || (!!f && f.battery.present)
    readonly property var kinds: PP.kinds({ gpu: hasGpu, battery: hasBattery })
    readonly property string savings: PP.savings(f)
    readonly property real topH: Math.max(kindTabs.height, status.implicitHeight)

    implicitWidth: parent ? parent.width : Theme.panelM
    implicitHeight: Math.min(maxHeight, topH + Theme.s3 + body.implicitHeight)
    height: implicitHeight
    focus: true
    activeFocusOnTab: true
    Accessible.role: Accessible.Grouping
    Accessible.name: PP.title(kind) + " details"
    FocusRing { cornerRadius: Theme.r2 }

    Component.onCompleted: { PowerProbe.watch(); if (kind === "battery") Battery.readLimit(); }
    Component.onDestruction: PowerProbe.unwatch()
    onKindChanged: { flick.contentY = 0; if (kind === "battery") Battery.readLimit(); }

    Keys.onPressed: e => {
        Island.noteKey();
        const plain = !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier | Qt.ShiftModifier));
        if (!plain) return;
        if (e.key >= Qt.Key_1 && e.key <= Qt.Key_3) {
            const k = PP.kindAt(tv.kinds, e.key - Qt.Key_0);
            if (k !== "" && k !== tv.kind) tv.picked(k);
            e.accepted = true;
        } else if (e.key === Qt.Key_Left) {
            tv.leave();
            e.accepted = true;
        }
    }

    Item {
        id: top
        width: parent.width
        height: tv.topH
        Segmented {
            id: kindTabs
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width - status.width - Theme.s3)
            label: "Telemetry"
            options: tv.kinds.map(k => ({ id: k, label: PP.title(k) }))
            current: tv.kind
            onPicked: id => tv.picked(id)
        }
        Label {
            id: status
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            width: Math.min(implicitWidth, parent.width * 0.4)
            elide: Text.ElideRight
            text: PowerProbe.failed ? "Not available" : PowerProbe.ready ? "Live" : "Reading…"
            size: Theme.tFootnote
            color: Theme.textTertiary
        }
    }

    Flickable {
        id: flick
        y: tv.topH + Theme.s3
        width: parent.width
        height: Math.max(0, tv.height - y)
        contentHeight: body.implicitHeight
        clip: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
            id: body
            width: flick.width
            spacing: Theme.s3

            Ui.Notice {
                visible: PowerProbe.failed
                width: parent.width
                glyph: "\u{f0026}"
                title: "Can't read power right now"
                detail: "The live readings aren't available on this machine at the moment."
                action: "Read power again"
                onActed: PowerProbe.retry()
            }

            Ui.Card {
                visible: !PowerProbe.failed && !PowerProbe.ready
                Label { text: "Reading the sensors…"; size: Theme.tSub; color: Theme.textTertiary }
            }

            Column {
                id: cpuPage
                visible: tv.kind === "cpu" && !!tv.f
                width: parent.width
                spacing: Theme.s3
                readonly property var c: tv.f ? tv.f.cpu : null
                readonly property real ratio: c ? PP.limitRatio(c.packageW, c.pl1W) : 0
                Ui.Card {
                    Item {
                        width: parent.width
                        height: Math.max(pkg.implicitHeight, plat.implicitHeight)
                        Column {
                            id: pkg
                            spacing: Theme.s1
                            Label { text: "CPU package"; size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary }
                            Label { text: cpuPage.c ? PP.watts(cpuPage.c.packageW) : "–"; size: Theme.tTitle1; weight: Theme.wSemibold; rounded: true; tabular: true }
                        }
                        Column {
                            id: plat
                            anchors.right: parent.right
                            spacing: Theme.s1
                            Label { anchors.right: parent.right; text: "Whole machine"; size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary }
                            Label { anchors.right: parent.right; text: cpuPage.c ? PP.watts(cpuPage.c.platformW) : "–"; size: Theme.tTitle3; weight: Theme.wMedium; rounded: true; tabular: true; color: Theme.textSecondary }
                        }
                    }
                    Ui.LevelBar {
                        width: parent.width
                        height: Theme.s2 - 2
                        value: cpuPage.ratio
                        trackColor: Theme.platterDim
                        Accessible.ignored: true
                    }
                    Label {
                        width: parent.width
                        elide: Text.ElideRight
                        visible: text !== ""
                        text: cpuPage.c ? [PP.limitsLine(cpuPage.c), cpuPage.ratio > 0 ? Math.round(cpuPage.ratio * 100) + "% of sustained" : ""].filter(x => x).join(" · ") : ""
                        size: Theme.tFootnote; color: Theme.textTertiary; tabular: true
                    }
                }
                Ui.Card {
                    spacing: Theme.s1
                    Repeater {
                        model: cpuPage.c ? PP.cpuRows(cpuPage.c, SystemStats.cpuTemp, SystemStats.tempTone(SystemStats.cpuTemp)) : []
                        TelemetryRow { required property var modelData; label: modelData.label; value: modelData.value; tone: modelData.tone }
                    }
                }
            }

            Column {
                id: gpuPage
                visible: tv.kind === "gpu" && !!tv.f
                width: parent.width
                spacing: Theme.s3
                readonly property var g: tv.f ? tv.f.gpu : null
                readonly property bool asleep: !!g && PP.gpuAsleep(g)
                readonly property bool costly: !!g && g.present && !asleep && Battery.onBattery
                Ui.Card {
                    Label {
                        width: parent.width
                        elide: Text.ElideRight
                        text: gpuPage.g && gpuPage.g.smi && gpuPage.g.smi.name ? gpuPage.g.smi.name : "Discrete GPU"
                        size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary
                    }
                    Label {
                        width: parent.width
                        elide: Text.ElideRight
                        text: gpuPage.g ? PP.gpuState(gpuPage.g) : "–"
                        size: Theme.tTitle2; weight: Theme.wSemibold; rounded: true; tabular: true
                        color: gpuPage.costly ? Theme.orange : Theme.textPrimary
                    }
                    Label {
                        visible: gpuPage.costly
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: "Awake on battery: it draws power until whatever holds it lets go."
                        size: Theme.tFootnote; color: Theme.textTertiary
                    }
                }
                Ui.Card {
                    spacing: Theme.s1
                    visible: gpuRepeater.count > 0
                    Repeater {
                        id: gpuRepeater
                        model: gpuPage.g ? PP.gpuRows(gpuPage.g, Battery.onBattery) : []
                        TelemetryRow { required property var modelData; label: modelData.label; value: modelData.value; tone: modelData.tone }
                    }
                }
            }

            Column {
                id: batPage
                visible: tv.kind === "battery" && !!tv.f
                width: parent.width
                spacing: Theme.s3
                readonly property var b: tv.f ? tv.f.battery : null
                readonly property var info: b ? PP.batteryState(b) : ({ mode: "none", title: "", detail: "" })
                readonly property int pct: b && b.capacity !== null ? Math.round(b.capacity) : Battery.pct
                Ui.Card {
                    Item {
                        width: parent.width
                        height: Math.max(batBig.implicitHeight, batSide.implicitHeight)
                        Column {
                            id: batBig
                            spacing: Theme.s1
                            Label { text: "Battery"; size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary }
                            Label { text: batPage.pct >= 0 ? batPage.pct + "%" : "–"; size: Theme.tTitle1; weight: Theme.wSemibold; rounded: true; tabular: true; color: Battery.critical ? Theme.red : Theme.textPrimary }
                        }
                        Column {
                            id: batSide
                            anchors.right: parent.right
                            readonly property real room: batSide.parent.width - batBig.width - Theme.s3
                            spacing: Theme.s1
                            Label { anchors.right: parent.right; width: Math.min(implicitWidth, batSide.room); elide: Text.ElideRight; text: batPage.info.title; size: Theme.tSub; weight: Theme.wMedium; tabular: true }
                            Label { anchors.right: parent.right; width: Math.min(implicitWidth, batSide.room); elide: Text.ElideRight; visible: text !== ""; text: batPage.info.detail; size: Theme.tFootnote; color: Theme.textTertiary; tabular: true }
                        }
                    }
                    Ui.LevelBar {
                        width: parent.width
                        height: Theme.s2 - 2
                        value: Math.max(0, batPage.pct) / 100
                        trackColor: Theme.platterDim
                        marker: Battery.limit.enabled ? 0.8 : -1
                        Accessible.ignored: true
                    }
                }
                Ui.Card {
                    spacing: Theme.s1
                    visible: batRepeater.count > 0
                    Repeater {
                        id: batRepeater
                        model: batPage.b ? PP.batteryRows(batPage.b, tv.f.wakeups) : []
                        TelemetryRow { required property var modelData; label: modelData.label; value: modelData.value; tone: modelData.tone }
                    }
                }
                Ui.Card {
                    visible: Battery.limit.supported
                    Item {
                        width: parent.width
                        height: Math.max(limitText.implicitHeight, limitAct.height)
                        Column {
                            id: limitText
                            anchors { left: parent.left; right: limitAct.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                            spacing: Theme.s1
                            Label { text: "Charge limit"; size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary }
                            Label { width: parent.width; wrapMode: Text.Wrap; text: Battery.limitDetail; size: Theme.tSub }
                        }
                        Ui.Button {
                            id: limitAct
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            height: Theme.sp(28); size: Theme.tFootnote
                            kind: "secondary"
                            enabled: !Battery.limitBusy && (!Battery.limit.enabled || Battery.canTopUp)
                            text: Battery.limit.enabled ? "Top up once" : "Limit to 80%"
                            label: Battery.limit.enabled ? "Charge to full once, then back to 80%" : "Limit charge to 80%"
                            onClicked: Battery.limit.enabled ? Battery.topUpOnce() : Battery.setLimit(true)
                        }
                    }
                }
            }

            Label {
                visible: tv.savings !== "" && !!tv.f
                x: Theme.s1
                width: parent.width - Theme.s1 * 2
                wrapMode: Text.Wrap
                text: tv.savings
                size: Theme.tFootnote
                color: Theme.textTertiary
            }
        }
    }
    ScrollFade { flickable: flick }
    ScrollHint { flickable: flick; anchors { right: parent.right; top: flick.top; bottom: flick.bottom; rightMargin: -Theme.s2 } }
}
