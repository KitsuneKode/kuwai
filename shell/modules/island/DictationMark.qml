import QtQuick
import QtQuick.Effects
import qs.config
import qs.components
import qs.services
import "../../services/dictationLive.mjs" as D

Item {
    id: mark

    property bool lead: true
    property bool moving: true
    property real room: Theme.sp(180)
    property real companionSize: Theme.sp(Theme.glyphL)

    readonly property string phase: DictationLive.phase
    readonly property bool live: DictationLive.live
    readonly property bool writing: DictationLive.writing
    readonly property bool working: DictationLive.working
    readonly property bool hearing: phase === "do-listening"
    readonly property bool still: Theme.reduceMotion || !moving
    readonly property bool hasGlyph: DictationLive.glyph !== ""
    readonly property color liveTone: phase === "listening" ? Theme.textPrimary : Theme.dictation.warn

    readonly property real markH: Theme.sp(Theme.glyphS)
    readonly property real barTop: Theme.sp(Theme.s3 + 1)
    readonly property real barLow: Theme.sp(3)
    implicitWidth: lead ? leadRow.implicitWidth : trail.implicitWidth
    implicitHeight: Math.max(markH, lead ? leadRow.implicitHeight : trail.implicitHeight)

    Row {
        id: leadRow
        visible: mark.lead
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.sp(Theme.s2)

        Item {
            visible: mark.phase === "listening" || mark.phase === "quiet"
            width: Theme.sp(Theme.s2 + 2); height: mark.markH
            anchors.verticalCenter: parent.verticalCenter
            Rectangle {
                anchors.centerIn: parent
                width: parent.width; height: width; radius: width / 2
                color: Theme.dictation.listening
                property real breath: 1
                readonly property var voice: mark.lead && mark.phase === "listening" ? D.voiceDot(DictationLive.level.glow, mark.still) : null
                scale: voice ? voice.scale : 1
                opacity: breathing.running ? Math.max(breath, voice ? voice.floor : 0) : voice ? voice.floor : 1
                SequentialAnimation on breath {
                    id: breathing
                    running: mark.visible && mark.lead && mark.phase === "listening" && !mark.still
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.45; duration: Theme.breatheMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
                    NumberAnimation { to: 1; duration: Theme.breatheMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
                }
            }
        }
        Row {
            id: wave
            visible: mark.phase === "listening" || mark.phase === "quiet" || mark.writing
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.sp(Theme.dictation.barGap)
            property real sweep: 0
            NumberAnimation on sweep {
                running: mark.visible && mark.lead && mark.writing && !mark.still
                from: 0; to: 1; duration: Theme.shimmerMs; loops: Animation.Infinite
            }
            Repeater {
                model: 5
                Rectangle {
                    required property int index
                    readonly property real shape: [0.55, 0.8, 1, 0.8, 0.55][index]
                    readonly property real lit: {
                        if (!mark.writing) return 1;
                        if (mark.still) return 0.75;
                        const d = Math.abs(wave.sweep * 1.6 - 0.3 - index / 4);
                        return 0.3 + 0.7 * Math.max(0, 1 - d * 2.5);
                    }
                    anchors.verticalCenter: wave.verticalCenter
                    width: Theme.sp(Theme.dictation.bar); radius: width / 2
                    height: mark.writing ? Math.round(Math.max(mark.barLow + 1, mark.barTop * shape * 0.7))
                          : Math.round(Math.max(mark.barLow, mark.barLow + mark.barTop * (mark.still ? shape * 0.35 : (DictationLive.bars[index] || 0))))
                    Behavior on height { enabled: !mark.still; NumberAnimation { duration: Theme.durFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    color: mark.writing ? Theme.dictation.writing : mark.phase === "quiet" ? Theme.dictation.warn : Theme.dictation.listening
                    opacity: lit * (mark.phase === "quiet" ? 0.7 : 0.95)
                    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                }
            }
        }
        Loader {
            active: mark.visible && mark.lead && DictationLive.commanding && !DictationLive.hidden && !Settings.voiceCompanion
            visible: active
            width: mark.companionSize; height: width
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: Kuu {
                thinking: mark.phase === "do-working"
                moving: !mark.still
                energy: moving && mark.hearing && !DictationLive.waking
                    ? Math.max(0, Math.min(1, DictationLive.level.glow || 0)) : 0
            }
        }
        Icon {
            visible: DictationLive.commanding && (DictationLive.hidden || Settings.voiceCompanion)
            anchors.verticalCenter: parent.verticalCenter
            name: DictationLive.hidden ? "lock-simple" : mark.hearing ? "microphone" : "command"
            size: mark.markH
            style: "regular"
            color: Theme.textSecondary
        }
        Item {
            id: glyphs
            visible: !DictationLive.commanding && (mark.hasGlyph || a.k > 0.01 || b.k > 0.01)
            width: mark.markH; height: mark.markH
            anchors.verticalCenter: parent.verticalCenter
            readonly property string want: DictationLive.commanding ? "" : DictationLive.glyph
            property bool flip: false
            onWantChanged: swap()
            Component.onCompleted: { a.name = want; a.tone = DictationLive.tone; a.bold = mark.boldGlyph; a.settle(); }
            function swap() {
                const cur = flip ? b : a, next = flip ? a : b;
                if (want === "") { cur.gone = true; return; }
                if (want === cur.name) { cur.tone = DictationLive.tone; cur.bold = mark.boldGlyph; cur.gone = false; return; }
                next.name = want; next.tone = DictationLive.tone; next.bold = mark.boldGlyph; next.gone = false;
                cur.gone = true;
                flip = !flip;
            }
            GlyphSlot { id: a; size: mark.markH; on: !glyphs.flip && !gone && name !== "" }
            GlyphSlot { id: b; size: mark.markH; on: glyphs.flip && !gone && name !== "" }
        }
    }
    readonly property bool boldGlyph: !live && !DictationLive.commanding

    Row {
        id: trail
        visible: !mark.lead
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s2
        Label {
            visible: mark.live
            anchors.verticalCenter: parent.verticalCenter
            text: DictationLive.clock
            size: Theme.tBody; weight: Theme.wSemibold; rounded: true
            color: mark.liveTone
            tabular: true
        }
        Icon {
            visible: DictationLive.privateTake && (mark.live || mark.writing)
            anchors.verticalCenter: parent.verticalCenter
            name: "lock-simple"
            size: mark.markH
            style: "regular"
            color: Theme.textSecondary
        }
        Shimmer {
            visible: mark.writing
            anchors.verticalCenter: parent.verticalCenter
            text: DictationLive.app ? "Writing into " + DictationLive.app : "Writing it out"
            size: Theme.tBody; weight: Theme.wMedium
            color: Theme.textSecondary
            active: visible && !mark.lead && !mark.still
        }
        Label {
            readonly property string words: DictationLive.privateTake && mark.live && mark.phase === "listening" ? DictationLive.saidPrivate : DictationLive.said
            visible: !mark.writing && words !== ""
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, mark.room)
            elide: Text.ElideRight
            text: words
            size: mark.live || mark.hearing ? Theme.tSub : Theme.tBody
            weight: mark.live || mark.hearing ? Theme.wMedium : Theme.wSemibold
            color: mark.live ? (mark.phase === "listening" ? Theme.textSecondary : Theme.dictation.warn)
                 : mark.hearing ? Theme.textSecondary
                 : mark.phase === "delivered" || mark.phase === "did" ? Theme.textPrimary
                 : mark.phase === "cancelled" || mark.phase === "nothing" || mark.phase === "private" ? Theme.textSecondary
                 : DictationLive.tone
        }
        Item {
            visible: DictationLive.queued > 0
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.s3; height: Theme.s5
            Rectangle {
                anchors.centerIn: parent
                width: Theme.sp(4); height: width; radius: width / 2
                color: Qt.alpha(Theme.textSecondary, 0.75)
            }
            HoverHandler { id: queuedHover; margin: Theme.s2 }
            Tip { text: DictationLive.queued === 1 ? "Writing one more take" : "Writing " + DictationLive.queued + " more takes"; shown: queuedHover.hovered; below: true }
        }
    }
}
