import QtQuick
import QtQuick.Effects
import qs.config
import qs.components
import qs.services

Item {
    id: mark

    property bool lead: true
    property bool moving: true
    property real room: Theme.sp(180)

    readonly property string phase: DictationLive.phase
    readonly property bool live: DictationLive.live
    readonly property bool writing: DictationLive.writing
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
                opacity: breathing.running ? breath : 1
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
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.sp(Theme.dictation.bar); radius: width / 2
                    height: mark.writing ? Math.round(Math.max(mark.barLow + 1, mark.barTop * shape * 0.7))
                          : Math.round(Math.max(mark.barLow, mark.barLow + mark.barTop * (mark.still ? shape * 0.35 : (DictationLive.bars[index] || 0))))
                    color: mark.writing ? Theme.dictation.writing : mark.phase === "quiet" ? Theme.dictation.warn : Theme.dictation.listening
                    opacity: lit * (mark.phase === "quiet" ? 0.7 : 0.95)
                    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                }
            }
        }
        Item {
            id: glyphs
            visible: mark.hasGlyph || a.k > 0.01 || b.k > 0.01
            width: mark.markH; height: mark.markH
            anchors.verticalCenter: parent.verticalCenter
            readonly property string want: DictationLive.glyph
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
            GlyphSlot { id: a; on: !glyphs.flip && !gone && name !== "" }
            GlyphSlot { id: b; on: glyphs.flip && !gone && name !== "" }
        }
    }
    readonly property bool boldGlyph: !live

    component GlyphSlot: Item {
        id: slot
        property string name: ""
        property color tone: Theme.textSecondary
        property bool bold: true
        property bool gone: false
        property bool on: false
        property real k: on ? 1 : 0
        function settle() { glide.enabled = false; k = Qt.binding(() => slot.on ? 1 : 0); glide.enabled = true; }
        Behavior on k { id: glide; NumberAnimation { duration: slot.on ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        anchors.fill: parent
        opacity: k
        visible: k > 0.01
        scale: Theme.reduceMotion ? 1 : 0.25 + 0.75 * k
        layer.enabled: !Theme.reduceMotion && k > 0.01 && k < 0.99
        layer.effect: MultiEffect { blurEnabled: true; blurMax: Theme.s1; blur: 1 - slot.k; autoPaddingEnabled: true }
        Icon {
            anchors.centerIn: parent
            name: slot.name
            size: mark.markH
            color: slot.tone
            style: slot.bold ? "bold" : "regular"
        }
    }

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
            active: mark.visible && !mark.lead && !Theme.reduceMotion
        }
        Label {
            readonly property string words: DictationLive.privateTake && mark.live && mark.phase === "listening" ? DictationLive.saidPrivate : DictationLive.said
            visible: !mark.writing && words !== ""
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, mark.room)
            elide: Text.ElideRight
            text: words
            size: mark.live ? Theme.tSub : Theme.tBody
            weight: mark.live ? Theme.wMedium : Theme.wSemibold
            color: mark.live ? (mark.phase === "listening" ? Theme.textSecondary : Theme.dictation.warn)
                 : mark.phase === "delivered" ? Theme.textPrimary
                 : mark.phase === "cancelled" || mark.phase === "nothing" || mark.phase === "private" ? Theme.textSecondary
                 : DictationLive.tone
        }
        Rectangle {
            visible: DictationLive.queued > 0
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(height, count.implicitWidth + Theme.s2)
            height: count.implicitHeight + 2
            radius: height / 2
            color: Theme.wash(2)
            Label {
                id: count
                anchors.centerIn: parent
                text: "+" + DictationLive.queued
                size: Theme.tCaption; weight: Theme.wSemibold; rounded: true
                color: Theme.textSecondary
                tabular: true
            }
            HoverHandler { id: queuedHover; margin: Theme.s2 }
            Tip { text: DictationLive.queued === 1 ? "One more take is being written" : DictationLive.queued + " more takes are being written"; shown: queuedHover.hovered; below: true }
        }
    }
}
