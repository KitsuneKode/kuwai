// Now playing, on the lock screen (bottom right): the art, the song, a
// level visualiser that moves with what you hear, and play / skip, so music
// can be paused or skipped without unlocking. Hidden when nothing plays.
// The visualiser is driven by the output's real level (PipeWire peaks), its
// bars shaped so the middle reads loudest; not a spectrum (no FFT here).
import QtQuick
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services
import "lockKeys.mjs" as LockKeys

Item {
    id: media
    readonly property var player: Media.active && (Media.active.playbackState === MprisPlaybackState.Playing || Media.active.playbackState === MprisPlaybackState.Paused) ? Media.active : null
    property real plate: 0
    visible: player !== null
    signal ended()
    function focusAt(i) { transport.focusAt(i); }
    onPlayerChanged: if (!player && transport.keyed) ended()
    width: Theme.sp(430); height: Math.max(76, words.implicitHeight + Theme.s5)

    PwObjectTracker { objects: media.visible && !Saver.screensOff && PwState.defaultSink ? [PwState.defaultSink] : [] }
    PwNodePeakMonitor {
        id: peak
        node: PwState.defaultSink
        enabled: media.visible && media.live && !Saver.screensOff && !over.hovered && !Theme.reduceMotion && media.player && media.player.isPlaying
        onEnabledChanged: if (!enabled) media.shown = 0
    }
    // Someone's at the lock screen (LockView.awake): without them the bars
    // rest at a still shape instead of redrawing 20 times a second all night.
    property bool live: true
    readonly property real level: peak.peaks && peak.peaks.length ? Math.max(...peak.peaks) : (peak.peak || 0)
    // The bars, 20 times a second and set straight, with their small
    // randomness on the same tick (as the notch's, IslandRest). They followed
    // every peak at 1.8× gain, so ordinary music held all four at full height
    // and they looked frozen; and each peak restarted an animation.
    property real shown: 0
    property var jitter: [1, 1, 1, 1]
    property int tick: 0
    Timer {
        running: peak.enabled; interval: 50; repeat: true
        onTriggered: {
            media.tick++;
            if (!Theme.reduceMotion && media.tick % 3 === 0) media.jitter = media.jitter.map(() => 0.6 + Math.random() * 0.6);
            media.shown = media.level;
        }
    }
    HoverHandler { id: over }

    // Glass: a light frost over the blurred wallpaper, a hairline edge.
    Rectangle {
        anchors.fill: parent
        radius: Theme.r4
        visible: media.plate > 0.005
        color: Qt.alpha(Theme.glassBlack, media.plate)
    }
    Rectangle {
        anchors.fill: parent
        radius: Theme.r4
        color: Qt.rgba(1, 1, 1, over.hovered ? 0.2 : 0.14)
        border.width: 1
        border.color: Theme.edge(3)
        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
    }
    ClippingRectangle {
        id: art
        x: 13; anchors.verticalCenter: parent.verticalCenter
        width: 50; height: 50; radius: Theme.r2
        color: Theme.wash(2)
        Image { anchors.fill: parent; source: { if (!media.visible || Saver.screensOff) return ""; const u = media.player ? (media.player.trackArtUrl || "") : ""; return /^file:\/\//i.test(u) ? u : Media.art === u ? Media.safeArt : ""; } sourceSize: Qt.size(100, 100); fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false }
    }
    Column {
        id: words
        anchors { left: art.right; leftMargin: 14; right: trail.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
        spacing: 2
        Label { width: parent.width; elide: Text.ElideRight; text: media.player ? (Media.title(media.player) || "Unknown") : ""; size: Theme.tLockBody; weight: Theme.wSemibold }
        Label { width: parent.width; elide: Text.ElideRight; text: Media.byline(media.player); size: Theme.tBody; color: Qt.rgba(1, 1, 1, 0.72) }
    }
    Item {
        id: trail
        anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
        width: Theme.sp(104); height: Theme.sp(34)
        // Bars that follow what you hear; the controls when the pointer is here.
        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3
            opacity: over.hovered || transport.keyed ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    readonly property real shape: [0.6, 1, 0.8, 0.5][index]
                    anchors.bottom: parent.bottom
                    width: 4; radius: 1.5
                    // sqrt: quiet passages still move, loud ones don't pin every bar at the top
                    height: Math.round(Math.max(4, 4 + 14 * Math.min(1, Math.sqrt(media.shown) * shape * media.jitter[index] * 0.95)))
                    color: Media.artAt(index / 3)            // the cover's colours, as the notch's bars
                    Behavior on height { enabled: !peak.enabled; NumberAnimation { duration: Theme.waveSettleMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                }
            }
        }
        Row {
            id: transport
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            // Shown for the pointer, and for the keyboard while Tab is on one of them.
            property bool keyed: false
            property int last: 1
            readonly property var able: { const p = media.player; return [!!p && p.canGoPrevious, !!p && p.canTogglePlaying, !!p && p.canGoNext]; }
            readonly property int stop: LockKeys.stop(last, able, 1)
            function focusAt(i) { const b = buttons.itemAt(i); if (b) b.forceActiveFocus(Qt.TabFocusReason); }
            opacity: over.hovered || keyed ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Repeater {
                id: buttons
                model: ["previous", "toggle", "next"]
                Rectangle {
                    id: b
                    required property int index
                    required property string modelData
                    readonly property bool big: modelData === "toggle"
                    readonly property string g: modelData === "previous" ? "skip-back" : modelData === "next" ? "skip-forward" : media.player && media.player.isPlaying ? "pause" : "play"
                    readonly property bool ok: !!media.player && (modelData === "previous" ? media.player.canGoPrevious : modelData === "next" ? media.player.canGoNext : media.player.canTogglePlaying)
                    function press() {
                        const p = media.player;
                        if (!p || !ok) return;
                        if (modelData === "previous") p.previous();
                        else if (modelData === "next") p.next();
                        else p.togglePlaying();
                    }
                    width: Theme.sp(34); height: width; radius: width / 2
                    opacity: b.ok ? 1 : 0.35
                    color: bArea.containsMouse ? Theme.wash(4) : "transparent"
                    scale: bArea.pressed ? Theme.pressScaleSmall : 1
                    Behavior on scale { NumberAnimation { duration: bArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    Icon { anchors.centerIn: parent; color: "white"; name: b.g; style: "fill"; size: Theme.sp(b.big ? 22 : 17) }
                    MouseArea { id: bArea; anchors.fill: parent; enabled: b.ok; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: b.press() }
                    activeFocusOnTab: activeFocus || b.ok && b.index === transport.stop
                    onActiveFocusChanged: { transport.keyed = activeFocus; if (activeFocus) transport.last = index; }
                    onOkChanged: if (!ok && activeFocus) transport.focusAt(transport.stop)
                    Keys.onPressed: e => {
                        if (b.ok && (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter)) { b.press(); e.accepted = true; return; }
                        const to = LockKeys.across(e.key, b.index, transport.able);
                        if (to < 0) return;
                        transport.focusAt(to);
                        e.accepted = true;
                    }
                    FocusRing {}
                    Accessible.role: Accessible.Button
                    Accessible.name: b.big ? (media.player && media.player.isPlaying ? "Pause" : "Play") : b.modelData === "previous" ? "Previous track" : "Next track"
                    Accessible.onPressAction: b.press()
                }
            }
        }
    }
}
