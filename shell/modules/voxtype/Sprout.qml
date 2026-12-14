import QtQuick
import qs.config

Item {
    id: sprout
    property string pose: "listen"
    property bool moving: true
    property real energy: 0
    property real lean: 0
    readonly property bool thinking: pose === "think"
    readonly property bool speaking: pose === "speak"
    readonly property bool asking: pose === "ask"
    readonly property bool happy: pose === "done"
    readonly property bool listen: pose === "listen"
    readonly property bool animate: moving && visible && !Theme.reduceMotion
    readonly property bool joyful: happy || pose === "rest"
    readonly property string mouth: speaking ? "talk" : thinking || asking ? "oh" : pose === "miss" ? "hmm" : "smile"
    readonly property int pixels: Math.ceil(width * (Screen.devicePixelRatio || 1))
    property real beat: 0
    property real jaw: 0
    property real hop: 0

    component Part: Image {
        required property string part
        property bool shown: true
        width: sprout.width
        height: width
        source: sprout.pixels > 0 ? "../../assets/kuu/" + part + ".png" : ""
        sourceSize: Qt.size(sprout.pixels, sprout.pixels)
        asynchronous: true
        smooth: true
        mipmap: true
        opacity: shown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            enabled: sprout.visible
            NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        }
    }
    component Tilt: NumberAnimation {
        duration: Theme.enterMs
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.easeOut
    }
    SequentialAnimation on beat {
        running: sprout.animate && (sprout.listen || sprout.thinking || sprout.speaking)
        loops: Animation.Infinite
        NumberAnimation { to: 1; duration: sprout.thinking ? Theme.durSlow : Theme.breatheMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
        NumberAnimation { to: 0; duration: sprout.thinking ? Theme.durSlow : Theme.breatheMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
    }
    SequentialAnimation on jaw {
        running: sprout.animate && sprout.speaking
        loops: Animation.Infinite
        Tilt { to: 1; duration: Theme.durInstant }
        Tilt { to: 0.2; duration: Theme.durFast }
        Tilt { to: 0.86; duration: Theme.durExit }
        Tilt { to: 0; duration: Theme.durBase }
    }
    SequentialAnimation {
        id: skip
        running: sprout.animate && sprout.happy
        Tilt { target: sprout; property: "hop"; from: 0; to: 1; duration: Theme.durFast }
        Tilt { target: sprout; property: "hop"; to: 0 }
    }
    readonly property real pulse: animate && (thinking || listen || speaking) ? beat : 0
    readonly property real lift: animate && happy ? hop : 0
    Item {
        width: parent.width
        height: width
        transformOrigin: Item.Bottom
        y: -height * (sprout.pulse * 0.024 + sprout.lift * 0.095)
        rotation: sprout.lean + sprout.lift * 7
        Part { part: "boots"; y: sprout.lift * height * 0.04 }
        Part { part: "coat" }
        Item {
            anchors.fill: parent
            rotation: sprout.asking ? 12 : sprout.thinking ? -9 : sprout.pose === "miss" ? -13 : sprout.listen ? -4 : 0
            Behavior on rotation { enabled: sprout.animate; Tilt {} }
            Part { part: "head" }
            Part {
                part: "tuft"
                transform: Rotation {
                    origin.x: sprout.width * 0.5
                    origin.y: sprout.width * 0.22
                    angle: sprout.thinking ? 22 * sprout.pulse - 11 : sprout.pose === "miss" ? -33
                        : sprout.listen ? 8 * sprout.pulse + 15 * sprout.energy : -sprout.lean
                }
            }
            Item {
                width: sprout.width
                height: width
                x: sprout.width * (sprout.thinking ? 0.043 : sprout.asking ? -0.025 : 0)
                y: sprout.height * (sprout.thinking ? -0.038 : sprout.pose === "miss" ? 0.035 : 0)
                Behavior on x { enabled: sprout.animate; Tilt {} }
                Behavior on y { enabled: sprout.animate; Tilt {} }
                Part { part: "eyes"; shown: !sprout.joyful }
                Part { part: "joy"; shown: sprout.joyful }
                transform: Scale {
                    id: lids
                    origin.y: sprout.height * 0.47
                    yScale: 1
                    SequentialAnimation on yScale {
                        running: sprout.animate && !sprout.joyful
                        loops: Animation.Infinite
                        PauseAnimation { duration: Theme.breatheMs * 3 }
                        NumberAnimation { to: 0.08; duration: Theme.durInstant }
                        NumberAnimation { to: 1; duration: Theme.durInstant }
                        onStopped: lids.yScale = 1
                    }
                }
            }
            Item {
                width: sprout.width
                height: width
                transform: Scale {
                    origin.y: sprout.height * 0.55
                    yScale: sprout.speaking && sprout.animate ? 0.3 + 0.8 * sprout.jaw : 1
                }
                Repeater {
                    model: ["talk", "oh", "hmm", "smile"]
                    Part {
                        required property string modelData
                        part: modelData
                        shown: modelData === sprout.mouth
                    }
                }
            }
        }
        Part {
            part: "left"
            x: sprout.thinking ? width * 0.15 : 0
            y: -height * (sprout.thinking ? 0.1 : sprout.asking ? 0.13 : 0)
            Behavior on x { enabled: sprout.animate; Tilt {} }
            Behavior on y { enabled: sprout.animate; Tilt {} }
            transform: Translate { y: -sprout.width * (sprout.thinking ? 0.025 * sprout.pulse : sprout.asking ? 0 : sprout.lift * 0.08) }
        }
        Part {
            part: "right"
            x: sprout.listen ? width * 0.084 : 0
            y: -height * (sprout.listen ? 0.16 : sprout.happy ? 0.13 : 0)
            Behavior on x { enabled: sprout.animate; Tilt {} }
            Behavior on y { enabled: sprout.animate; Tilt {} }
            transform: Translate { y: -sprout.width * (sprout.listen ? 0.026 * sprout.energy : sprout.happy ? sprout.lift * 0.08 : 0) }
        }
    }
}
