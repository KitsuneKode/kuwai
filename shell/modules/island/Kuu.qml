import QtQuick
import qs.config

Item {
    id: kuu
    property bool thinking: false
    property bool moving: true
    property real energy: 0
    readonly property bool animate: visible && moving && !Theme.reduceMotion
    readonly property color coat: Theme.dictation.writing
    readonly property color tips: Theme.dictation.listening

    Item {
        id: face
        anchors.fill: parent
        transformOrigin: Item.Bottom
        rotation: kuu.thinking ? Theme.kuuTiltThink : kuu.animate ? Theme.kuuTiltWave - kuu.energy * Theme.kuuTiltSpan : 0
        scale: kuu.animate ? Theme.kuuScaleRest + kuu.energy * Theme.kuuScaleSpan : 1
        Behavior on rotation {
            enabled: kuu.animate
            NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        }
        Canvas {
            id: fur
            anchors.centerIn: parent
            width: face.width * 2; height: face.height * 2
            scale: 0.5
            onCanvasSizeChanged: requestPaint()
            Connections {
                target: kuu
                function onCoatChanged() { fur.requestPaint(); }
                function onTipsChanged() { fur.requestPaint(); }
            }
            onPaint: {
                const c = getContext("2d");
                c.reset();
                c.scale(canvasSize.width / 100, canvasSize.height / 100);
                const tint = c.createLinearGradient(20, 4, 60, 85);
                tint.addColorStop(0, kuu.tips);
                tint.addColorStop(1, kuu.coat);
                c.fillStyle = tint;
                c.beginPath();
                c.moveTo(8, 50);
                c.bezierCurveTo(5, 35, 6, 3, 13, 4);
                c.quadraticCurveTo(23, 5, 36, 22);
                c.quadraticCurveTo(50, 18, 64, 22);
                c.quadraticCurveTo(77, 5, 87, 4);
                c.bezierCurveTo(94, 3, 95, 35, 92, 50);
                c.bezierCurveTo(107, 99, -7, 99, 8, 50);
                c.fill();
                c.fillStyle = Theme.textPrimary;
                c.beginPath();
                c.moveTo(7, 58);
                c.bezierCurveTo(16, 31, 38, 43, 50, 54);
                c.bezierCurveTo(62, 43, 84, 31, 93, 58);
                c.bezierCurveTo(96, 97, 4, 97, 7, 58);
                c.fill();
                for (let side = 0; side < 2; ++side) {
                    c.save();
                    if (side) { c.translate(100, 0); c.scale(-1, 1); }
                    c.fillStyle = Qt.alpha(Theme.glassBlack, 0.52);
                    c.beginPath();
                    c.moveTo(15, 15); c.lineTo(29, 27); c.lineTo(14, 37);
                    c.quadraticCurveTo(12, 24, 15, 15);
                    c.fill();
                    c.fillStyle = Qt.alpha(Theme.pink, 0.45);
                    c.beginPath(); c.ellipse(15, 64, 12, 6); c.fill();
                    c.restore();
                }
                c.fillStyle = Theme.textPrimary;
                c.beginPath();
                c.moveTo(50, 25); c.lineTo(56, 34); c.lineTo(50, 43); c.lineTo(44, 34); c.fill();
                c.fillStyle = Theme.glassBlack;
                c.beginPath(); c.ellipse(45, 63, 10, 8); c.fill();
            }
        }
        Repeater {
            model: 2
            Rectangle {
                required property int index
                width: face.width * 0.11; height: face.height * 0.17
                x: face.width * (index ? 0.62 : 0.27)
                y: face.height * 0.49
                radius: width / 2
                color: Theme.glassBlack
                transform: Scale {
                    origin.y: face.height * 0.085
                    yScale: kuu.thinking ? 0.32 : 1
                    Behavior on yScale { enabled: kuu.animate; NumberAnimation { duration: Theme.microMs } }
                }
                Rectangle {
                    visible: !kuu.thinking
                    x: parent.width * 0.16; y: x
                    width: parent.width * 0.38; height: width; radius: width / 2
                    color: Theme.textPrimary
                }
            }
        }
    }
    Repeater {
        model: 2
        Rectangle {
            required property int index
            width: kuu.width * 0.19; height: kuu.height * 0.14
            x: kuu.width * (index ? 0.59 : 0.22)
            y: kuu.height * 0.81
            radius: height / 2
            color: kuu.coat
            transform: Translate {
                id: paw
                y: 0
                SequentialAnimation on y {
                    running: kuu.animate && kuu.thinking
                    loops: Animation.Infinite
                    onStopped: paw.y = 0
                    NumberAnimation { to: (index ? -1 : 1) * kuu.height * 0.035; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
                    NumberAnimation { to: (index ? 1 : -1) * kuu.height * 0.035; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
                }
            }
        }
    }
}
