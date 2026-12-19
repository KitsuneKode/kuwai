import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "islandCarousel.mjs" as IslandCarousel

Item {
    id: capsules
    required property var split
    readonly property alias agents: agentsPill
    readonly property alias music: musicPill
    readonly property alias calc: calcPill
    readonly property alias shelf: shelfPill
    readonly property alias sys: sysPill
    readonly property alias updates: updatesPill
    readonly property alias limits: limitsPill
    readonly property alias custom: customPill
    readonly property alias caffeine: caffeinePill
    readonly property alias min: minPill
    readonly property alias sysWarnings: sysMarks
    readonly property alias updateNews: updatesMarks
    function focusedPill() { return split.pills.find(p => p.activeFocus) || null; }

    SplitPill {
        id: musicPill
        split: capsules.split
        name: "music"
        panel: "media"
        dismissible: true
        hasAlt: true
        mergeable: !!split.bar.canAttachMedia
        onMerged: if (split.bar.attachMedia) split.bar.attachMedia()
        onDismissed: { split.musicHiddenKey = split.musicKey; }
        onAltActivated: { if (split.player) split.player.togglePlaying(); }
        stateKey: (split.player ? (split.player.trackTitle || "") : "") + ":" + (Media.playing ? "1" : "0")
        readonly property var calm: IslandCarousel.calmTone(Media.artColor.r, Media.artColor.g, Media.artColor.b)
        tone: Media.playing ? Qt.rgba(calm.r, calm.g, calm.b, calm.a) : "transparent"
        attention: false
        Row {
            id: musicPillRow
            spacing: Theme.s1
            Item {
                width: Theme.glyphM; height: Theme.glyphM
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                    visible: Media.playing
                    anchors { fill: parent; margins: -2 }
                    radius: Theme.r1 - 1
                    color: Qt.rgba(musicPill.calm.r, musicPill.calm.g, musicPill.calm.b, 0.22)
                }
                ClippingRectangle {
                    anchors.fill: parent
                    radius: Theme.r1 - 3
                    color: Theme.wash(2)
                    ArtImage { anchors.fill: parent; source: split.player ? Media.cover : ""; px: 36; player: split.player; frame: MediaFrame }
                    Rectangle {
                        visible: !Media.playing
                        anchors.fill: parent
                        color: Qt.alpha(Theme.cutout, 0.48)
                        Row {
                            anchors.centerIn: parent
                            spacing: 2
                            Repeater {
                                model: 2
                                Rectangle { width: 2; height: Theme.s2; radius: 1; color: Theme.textPrimary }
                            }
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.r1 - 3
                        color: "transparent"
                        border.width: 1
                        border.color: Media.playing ? Qt.rgba(musicPill.calm.r, musicPill.calm.g, musicPill.calm.b, 0.5) : Theme.edge(1)
                    }
                }
            }
            Row {
                id: musicPillBars
                visible: Media.playing
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                property int tick: 0
                Timer {
                    running: musicPill.visible && Media.playing && !Saver.showing && !Saver.locked && !Saver.screensOff && !Theme.reduceMotion && (!split.bar || split.bar.screenName === Screens.focusedName)
                    interval: 90
                    repeat: true
                    onTriggered: musicPillBars.tick = (musicPillBars.tick + 1) % 12
                }
                Repeater {
                    model: 3
                    Rectangle {
                        required property int index
                        readonly property var phases: [[0.45, 0.9, 0.6], [0.85, 0.5, 0.95], [0.55, 1.0, 0.4], [0.95, 0.65, 0.8], [0.4, 0.85, 0.55], [0.75, 0.45, 0.9], [0.6, 0.95, 0.5], [0.9, 0.55, 0.75], [0.5, 0.8, 0.95], [0.8, 0.4, 0.65], [0.45, 0.9, 0.85], [0.7, 0.6, 0.45]]
                        anchors.verticalCenter: parent.verticalCenter
                        width: 2
                        height: Theme.reduceMotion ? [6, 10, 7][index] : Math.round(4 + 8 * phases[musicPillBars.tick][index])
                        radius: 1
                        color: Media.artAt(index / 2)
                        Behavior on color { ColorAnimation { duration: Theme.artMs } }
                    }
                }
            }
        }
    }
    SplitPill {
        id: agentsPill
        split: capsules.split
        name: "agents"
        panel: "agents"
        needs: split.agentsStatus === "needs"
        dismissible: true
        carousel: split.shownAskList.length > 1
        hasAlt: true
        onDismissed: { split.agentsHiddenKey = split.agentsKey; split.stopLinger("agents"); }
        onStepped: d => split.stepAsk(d)
        onAltActivated: {
            if (split.agentsStatus === "needs" && split.askActive) Agents.go(split.askActive);
            else if (split.agentsStatus === "error") Agents.goError();
            else if (split.agentsDone.length) split.goDone();
            else agentsPill.openPanel();
        }
        stateKey: split.agentsStatus + ":" + split.agentsSummary.total + ":" + split.agentsSummary.avatars.map(a => a.agent).join(",")
        tone: split.agentsStatus === "needs" ? Theme.orange
            : split.agentsStatus === "error" ? Theme.red
            : split.agentsStatus === "done" ? Theme.green
            : "transparent"
        attention: split.agentsStatus === "needs" || split.agentsStatus === "error"
        readonly property bool fanned: agentsPill.hovered || Island.rehearseHover === "agents" || Island.rehearseHover === "ask"
        Spring { id: fanSpring; tier: Theme.springFast; target: agentsPill.fanned ? 1 : 0; epsilon: 0.005; Component.onCompleted: settle() }
        Row {
            id: agentsContent
            spacing: Theme.s1
            transform: Translate { x: split.askSlide.value }
            opacity: 1 - Math.min(0.35, Math.abs(split.askSlide.value) / 28)
            MarkStack {
                id: avatarStack
                anchors.verticalCenter: parent.verticalCenter
                fan: fanSpring.value
                marks: split.agentsSummary.avatars.map(a => ({
                    source: Kittymux.brand(a.agent),
                    edge: a.state === "needs" ? Theme.orange : a.state === "error" ? Theme.red : ""
                }))
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.sp(7)
                height: width
                radius: width / 2
                color: split.agentsDotColor
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            }
        }
    }
    SplitPill {
        id: sysPill
        split: capsules.split
        name: "sys"
        stateKey: Alerts.active.length ? Alerts.active[0].level + Alerts.active[0].id : ""
        panel: "system"
        tone: Alerts.active.some(a => a.level === "crit") ? Theme.red : Alerts.active.length && !split.quiet ? Theme.orange : "transparent"
        attention: Alerts.active.some(a => !split.quiet || a.level === "crit")
        dismissible: true
        hasAlt: true
        onDismissed: { split.sysHidden = split.sysKey; split.stopLinger("sys"); }
        onAltActivated: sysPill.openPanel()
        SysMarks {
            id: sysMarks
            bar: split.bar
            interactive: false
            showLimit: false
            showUpdates: false
            suppressTip: true
        }
    }
    SplitPill {
        id: updatesPill
        split: capsules.split
        name: "updates"
        stateKey: Updates.running ? "run" : Updates.fresh ? "updates" : Sweep.fresh ? "sweep" : Updates.restartPending ? "restart" : ""
        panel: Updates.fresh || Updates.running ? "updates" : Sweep.fresh ? "sweep" : "updates"
        dismissible: true
        hasAlt: true
        onDismissed: { split.updatesHidden = split.updatesKey; split.stopLinger("updates"); }
        onAltActivated: { if (!Updates.running) Updates.check(); else updatesPill.openPanel(); }
        SysMarks {
            id: updatesMarks
            bar: split.bar
            interactive: false
            showLimit: false
            showWarn: false
            suppressTip: true
            quiet: split.activity !== "" && split.activity !== "media"
            yieldRestart: split.sysLive || split.limitsLive
            updateOffStage: Updates.running && split.activity !== "update"
        }
    }
    SplitPill {
        id: caffeinePill
        split: capsules.split
        name: "caffeine"
        dismissible: true
        hasAlt: true
        stateKey: Caffeine.mode + ":" + Caffeine.until
        onDismissed: { split.caffeineDismissed = true; split.caffeineHidden = true; split.stopLinger("caffeine"); }
        onAltActivated: Caffeine.stop()
        Icon {
            name: Caffeine.icon
            size: Theme.sp(Theme.tSub)
            active: true
            color: Caffeine.holdsUnlocked ? Theme.yellow : Qt.alpha(Theme.yellow, 0.9)
        }
        Accessible.name: Caffeine.markText
    }
    SplitPill {
        id: calcPill
        split: capsules.split
        name: "calc"
        panel: "launcher"
        dismissible: true
        hasAlt: true
        stateKey: Island.calcPin ? Island.calcPin.expr + "=" + Island.calcPin.value : ""
        onDismissed: Island.calcPin = null
        onAltActivated: calcPill.openPanel()
        Row {
            spacing: Theme.s1
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: "="
                size: Theme.tFootnote; weight: Theme.wMedium
                color: Theme.textTertiary
                rounded: true
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, Theme.sp(140))
                elide: Text.ElideRight
                text: Island.calcPin ? Island.calcPin.value : ""
                size: Theme.tFootnote; weight: Theme.wMedium
                rounded: true
                tabular: true
            }
        }
        Accessible.name: Island.calcPin ? "Pinned result " + Island.calcPin.value + ", from " + Island.calcPin.expr : ""
    }
    SplitPill {
        id: shelfPill
        split: capsules.split
        name: "shelf"
        dismissible: true
        hasAlt: true
        stateKey: String(Island.shelfFiles.length)
        onDismissed: { split.shelfHiddenKey = split.shelfKey; }
        onAltActivated: Island.shelfShow(split.bar.screenName)
        Row {
            spacing: Theme.s1
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                name: "tray"
                size: Theme.sp(Theme.tSub)
                color: Theme.textSecondary
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: String(Island.shelfFiles.length)
                size: Theme.tFootnote; weight: Theme.wMedium
                tabular: true
            }
        }
        Accessible.name: Island.shelfFiles.length === 1 ? "1 kept file" : Island.shelfFiles.length + " kept files"
    }
    SplitPill {
        id: customPill
        split: capsules.split
        name: "custom"
        stateKey: UserCapsules.latest ? UserCapsules.latest.name : ""
        tone: !UserCapsules.latest ? "transparent" : ({ green: Theme.green, orange: Theme.orange, red: Theme.red })[UserCapsules.latest.tone] || "transparent"
        dismissible: true
        hasAlt: true
        onDismissed: UserCapsules.dismiss()
        onAltActivated: split.pinHoverCard("custom")
        Row {
            spacing: Theme.s1
            Text {
                visible: !!UserCapsules.latest && !!UserCapsules.latest.glyph
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: UserCapsules.latest ? UserCapsules.latest.glyph || "" : ""
                font.family: Theme.fontGlyph; font.pixelSize: Theme.sp(Theme.glyphS)
                color: Theme.textSecondary
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: UserCapsules.latest ? UserCapsules.latest.text : ""
                size: Theme.tFootnote; weight: Theme.wMedium
                tabular: true
            }
        }
        Accessible.name: UserCapsules.latest ? UserCapsules.latest.text : ""
    }
    SplitPill {
        id: limitsPill
        split: capsules.split
        name: "limits"
        panel: "usage"
        stateKey: split.limitActive ? (split.limitActive.key + ":" + split.limitActive.tone + ":" + split.shownLimitList.length) : ""
        tone: split.quiet ? "transparent" : split.limitTint
        attention: false
        dismissible: true
        carousel: split.shownLimitList.length > 1
        hasAlt: true
        onDismissed: { split.limitsHidden = split.limitsKey; split.stopLinger("limits"); }
        onStepped: d => split.stepLimit(d)
        onAltActivated: Limits.refresh()
        Row {
            id: limitsContent
            spacing: Theme.s1
            transform: Translate { x: split.limitSlide.value }
            opacity: 1 - Math.min(0.35, Math.abs(split.limitSlide.value) / 28)
            MarkStack {
                id: limitStack
                anchors.verticalCenter: parent.verticalCenter
                fan: limitFan.value
                marks: {
                    const list = split.shownLimitList, n = list.length, out = [], seen = new Set();
                    for (let k = 0; k < n && out.length < 3; k++) {
                        const p = list[(split.limitIdx + k) % n];
                        const key = String((p && p.brand) || (p && p.name) || k);
                        if (seen.has(key)) continue;
                        seen.add(key);
                        out.push({ source: (p && p.brand) || "", icon: "timer", edge: !split.quiet && out.length === 0 ? split.limitTint : "" });
                    }
                    return out;
                }
                Spring { id: limitFan; tier: Theme.springFast; target: limitsPill.hovered || Island.rehearseHover === "limits" ? 1 : 0; epsilon: 0.005; Component.onCompleted: settle() }
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: split.limitActive ? split.limitActive.label : ""
                size: Theme.tSub
                weight: Theme.wSemibold
                tabular: true
                color: split.quiet ? Theme.textSecondary : split.limitActive && split.limitActive.tone === "out" ? Theme.redText : split.limitTint
            }
        }
    }
    SplitPill {
        id: minPill
        split: capsules.split
        name: "min"
        hasAlt: true
        onAltActivated: { if (split.orderedMinimized.length) split.bringBack(split.orderedMinimized[0]); }
        Row {
            spacing: split.minimized.length > 3 ? -4 : 6
            Repeater {
                model: split.orderedMinimized.slice(0, 3)
                delegate: Item {
                    id: mw
                    required property var modelData
                    required property int index
                    readonly property string cls: modelData.lastIpcObject ? (modelData.lastIpcObject.class || "") : ""
                    width: 18; height: 18
                    z: 3 - index
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                    Rectangle {
                        visible: split.minimized.length > 3
                        anchors.fill: parent; radius: width / 2
                        color: Theme.chip
                        border.width: 1; border.color: Theme.edge(1)
                    }
                    Icon {
                        visible: mwImg.status !== Image.Ready
                        anchors.centerIn: parent
                        name: "app-window"
                        size: split.minimized.length > 3 ? Theme.sp(Theme.tCaption) : Theme.sp(Theme.tBody)
                        color: Theme.textSecondary
                    }
                    Image {
                        id: mwImg
                        anchors.centerIn: parent
                        width: split.minimized.length > 3 ? 13 : 18
                        height: width
                        source: mw.cls ? NotifAdapters.iconForApp(mw.cls) : ""
                        sourceSize: Qt.size(36, 36)
                        asynchronous: true
                        opacity: mwHover.hovered ? 1 : 0.88
                    }
                    HoverHandler { id: mwHover; enabled: parent.enabled; margin: 3; cursorShape: Qt.PointingHandCursor }
                    TapHandler { gesturePolicy: TapHandler.WithinBounds; onTapped: split.bringBack(mw.modelData) }
                    Accessible.role: Accessible.Button
                    Accessible.name: "Bring back " + (mw.modelData.title || mw.cls)
                    Accessible.onPressAction: split.bringBack(mw.modelData)
                }
            }
            Item {
                visible: split.minimized.length > 3
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.s3
                height: 18
                Rectangle {
                    anchors.centerIn: parent
                    width: Theme.sp(4); height: width; radius: width / 2
                    color: Qt.alpha(Theme.textSecondary, 0.75)
                }
                HoverHandler { id: moreHover; enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                TapHandler { gesturePolicy: TapHandler.WithinBounds; onTapped: split.showAllMinimized() }
                Accessible.role: Accessible.Button
                Accessible.name: "Show all " + split.minimized.length + " minimized windows"
                Accessible.onPressAction: split.showAllMinimized()
            }
        }
    }
}
