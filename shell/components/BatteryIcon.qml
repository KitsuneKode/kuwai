import QtQuick
import qs.config

Item {
    id: battery
    property real bodyH: Theme.sp(Theme.batteryH)
    property real pct: 0
    property color ink: Theme.textPrimary
    property color tone: ink
    property color track: Qt.alpha(ink, Theme.batteryTrack)
    property bool numbered: true
    property bool charging: false
    property bool glides: true

    readonly property int h: Math.round(bodyH)
    readonly property int bodyW: Math.round(h * Theme.batteryAspect)
    readonly property real corner: h * Theme.batteryRound
    readonly property int nubGap: Math.max(1, Math.round(h * Theme.batteryNubGap))
    readonly property int nubW: Math.max(1, Math.round(h * Theme.batteryNubW))
    readonly property int nubH: h - 2 * Math.round(h * (1 - Theme.batteryNubH) / 2)
    readonly property bool boltBeside: charging && numbered
    readonly property bool boltInside: charging && !numbered
    readonly property real boltSize: Math.round(h * Theme.batteryBolt)
    readonly property int boltGap: Math.round(h * Theme.batteryBoltGap)
    readonly property real shownPct: Math.max(0, Math.min(100, pct))
    readonly property real fillTarget: shownPct <= 0 ? 0 : Math.max(corner, bodyW * shownPct / 100)
    readonly property color knock: Theme.contrastInk(tone)
    readonly property int numeral: Math.max(Theme.tCaption, Math.round(h / Theme.textScale * Theme.batteryNumeral))
    readonly property real besideK: boltBeside ? 1 : 0

    implicitWidth: bodyW + nubGap + nubW + Math.round((boltGap + besideBolt.w) * besideK)
    implicitHeight: h
    width: implicitWidth
    height: implicitHeight

    property real fillW: fillTarget
    Behavior on fillW { enabled: battery.glides && !Theme.reduceMotion; NumberAnimation { duration: Theme.glideMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

    Accessible.ignored: true

    TextMetrics {
        id: digits
        font: number.font
        text: "0"
    }
    readonly property real numberY: Math.round(h / 2 - digits.tightBoundingRect.y - digits.tightBoundingRect.height / 2 - number.baselineOffset)
    readonly property bool numberOnFill: fillW >= numberBox.x + numberBox.width / 2

    Item {
        id: body
        width: battery.bodyW
        height: battery.h

        Rectangle {
            anchors.fill: parent
            radius: battery.corner
            color: battery.track
        }
        BatteryBolt {
            visible: battery.boltInside
            x: Math.round((body.width - width) / 2)
            y: Math.round((body.height - height) / 2)
            size: Math.round(battery.h * Theme.batteryBoltIn)
            color: battery.ink
        }
        Item {
            width: Math.round(battery.fillW)
            height: battery.h
            clip: true
            Rectangle {
                width: body.width
                height: body.height
                radius: battery.corner
                color: battery.tone
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            }
            BatteryBolt {
                visible: battery.boltInside
                x: Math.round((body.width - width) / 2)
                y: Math.round((body.height - height) / 2)
                size: Math.round(battery.h * Theme.batteryBoltIn)
                color: battery.knock
            }
        }
        Item {
            id: numberBox
            readonly property real capH: digits.tightBoundingRect.height
            readonly property real split: Math.max(0, Math.min(width, battery.fillW - x))
            readonly property rect inkBox: battery.numberOnFill ? Qt.rect(0, number.baselineOffset + digits.tightBoundingRect.y, split, capH)
                                                                : Qt.rect(split, number.baselineOffset + digits.tightBoundingRect.y, width - split, capH)
            visible: battery.numbered
            x: Math.round((body.width - width) / 2)
            y: battery.numberY
            width: number.implicitWidth
            height: number.implicitHeight
            Label {
                id: number
                text: Math.round(battery.shownPct)
                size: battery.numeral
                weight: Theme.wBold
                rounded: true
                tabular: true
                color: battery.numberOnFill ? battery.knock : battery.ink
            }
        }
        Item {
            id: otherSide
            visible: battery.numbered
            x: battery.numberOnFill ? Math.round(battery.fillW) : 0
            width: battery.numberOnFill ? body.width - x : Math.round(battery.fillW)
            height: battery.h
            clip: true
            Label {
                property bool inkTwin: true
                x: numberBox.x - otherSide.x
                y: numberBox.y
                text: number.text
                size: number.size
                weight: number.weight
                rounded: true
                tabular: true
                color: battery.numberOnFill ? battery.ink : battery.knock
            }
        }
    }
    Rectangle {
        x: body.width + battery.nubGap
        y: Math.round((battery.h - height) / 2)
        width: battery.nubW
        height: battery.nubH
        radius: width / 2
        color: Qt.alpha(battery.ink, Theme.batteryNub)
    }
    BatteryBolt {
        id: besideBolt
        visible: battery.besideK > 0
        x: body.width + battery.nubGap + battery.nubW + battery.boltGap
        y: Math.round((battery.h - height) / 2)
        size: battery.boltSize
        color: battery.ink
    }
}
