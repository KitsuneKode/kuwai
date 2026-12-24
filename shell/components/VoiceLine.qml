import QtQuick
import QtQuick.Window
import qs.config

ShaderEffect {
    id: line
    property real voice: 0
    property bool writing: false
    property bool still: Theme.reduceMotion
    property color ink: Theme.textTertiary
    property color tint: Theme.textPrimary
    property real glide: 0
    readonly property real level: still ? Math.min(0.35, voice) : glide
    property real phase: 0
    property real scan: -2
    property real reach: 1
    readonly property vector2d size: Qt.vector2d(width, height)
    readonly property real px: 1 / Math.max(1, Screen.devicePixelRatio)
    readonly property bool awake: visible && !still && (voice > 0 || glide > 0)
    blending: true
    fragmentShader: Qt.resolvedUrl("../shaders/voiceline.frag.qsb")

    function step(dt) {
        const t = Math.min(0.1, dt > 0 ? dt : 0.016);
        const next = glide + (voice - glide) * (1 - Math.exp(-t * 1000 / (voice > glide ? Theme.voiceRiseMs : Theme.voiceFallMs)));
        if (voice === 0 && next < 0.004) { glide = 0; return; }
        glide = next;
        phase = (phase + t * (0.9 + 1.5 * next)) % (20 * Math.PI);
    }

    FrameAnimation { running: line.awake; onTriggered: line.step(frameTime) }
    SequentialAnimation {
        running: line.visible && line.writing && !line.still
        loops: Animation.Infinite
        onRunningChanged: if (!running) line.scan = -2
        NumberAnimation { target: line; property: "scan"; from: -1.4; to: 1.4; duration: Theme.shimmerMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
        PauseAnimation { duration: Theme.durSettle }
    }
}
