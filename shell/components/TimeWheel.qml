import QtQuick
import qs.config

Item {
    id: tw
    property int hour: 7
    property int minute: 0
    readonly property bool twelve: !Settings.clock24
    signal edited(int hour, int minute)
    signal accepted()
    property int rows: 5
    readonly property real rowH: Theme.sp(36)
    readonly property var hours24: Array.from({ length: 24 }, (_, i) => String(i).padStart(2, "0"))
    readonly property var hours12: Array.from({ length: 12 }, (_, i) => String(i === 0 ? 12 : i))
    readonly property var sixty: Array.from({ length: 60 }, (_, i) => String(i).padStart(2, "0"))
    readonly property var halves: [Qt.locale().amText || "AM", Qt.locale().pmText || "PM"]
    implicitWidth: Theme.sp(twelve ? 260 : 200)
    implicitHeight: rowH * rows

    function show(h, m) {
        hour = h;
        minute = m;
        hw.value = twelve ? h % 12 : h;
        mw.value = m;
        if (twelve) pw.value = h >= 12 ? 1 : 0;
    }
    function take(reason) { hw.forceActiveFocus(reason === undefined ? Qt.TabFocusReason : reason); }
    function side(from, by) {
        const order = twelve ? [hw, mw, pw] : [hw, mw];
        const i = order.indexOf(from) + by;
        if (i >= 0 && i < order.length) order[i].forceActiveFocus(Qt.TabFocusReason);
    }
    function commit() {
        const h = twelve ? (hw.value % 12) + (pw.value === 1 ? 12 : 0) : hw.value;
        hour = h;
        minute = mw.value;
        edited(hour, minute);
    }

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: tw.rowH
        radius: Theme.r2
        color: Theme.wash(2)
        border.width: 1
        border.color: Theme.edge(1)
    }
    Item {
        id: cols
        anchors.fill: parent
        readonly property real inkRow: hw.inkWidth + Theme.s1 + colon.implicitWidth + Theme.s1 + mw.inkWidth + (tw.twelve ? Theme.s1 + pw.inkWidth : 0)
        readonly property real hourX: (width - inkRow) / 2
        readonly property real colonX: hourX + hw.inkWidth + Theme.s1
        readonly property real minuteX: colonX + colon.implicitWidth + Theme.s1
        readonly property real halfX: minuteX + mw.inkWidth + Theme.s1
        readonly property real hourEnd: colonX + colon.implicitWidth / 2
        readonly property real minuteEnd: tw.twelve ? halfX - Theme.s1 / 2 : width
        WheelPicker {
            id: hw
            onAccepted: tw.accepted()
            onSideways: by => tw.side(hw, by)
            anchors.verticalCenter: parent.verticalCenter
            x: 0
            width: cols.hourEnd
            inkWidth: Theme.sp(56)
            inkX: cols.hourX
            rowH: tw.rowH; rows: tw.rows
            model: tw.twelve ? tw.hours12 : tw.hours24
            loop: true
            name: "Hour"
            value: tw.twelve ? tw.hour % 12 : tw.hour
            onPicked: tw.commit()
        }
        Label {
            id: colon
            anchors.verticalCenter: parent.verticalCenter
            x: cols.colonX
            text: ":"
            size: Theme.tTitle2
            weight: Theme.wSemibold
            color: Theme.textSecondary
        }
        WheelPicker {
            id: mw
            onAccepted: tw.accepted()
            onSideways: by => tw.side(mw, by)
            anchors.verticalCenter: parent.verticalCenter
            x: cols.hourEnd
            width: cols.minuteEnd - x
            inkWidth: Theme.sp(56)
            inkX: cols.minuteX - x
            rowH: tw.rowH; rows: tw.rows
            model: tw.sixty
            loop: true
            name: "Minute"
            value: tw.minute
            onPicked: tw.commit()
        }
        WheelPicker {
            id: pw
            onAccepted: tw.accepted()
            onSideways: by => tw.side(pw, by)
            visible: tw.twelve
            anchors.verticalCenter: parent.verticalCenter
            x: cols.minuteEnd
            width: tw.twelve ? cols.width - x : 0
            inkWidth: Theme.sp(64)
            inkX: cols.halfX - x
            rowH: tw.rowH; rows: tw.rows
            model: tw.halves
            labelSize: Theme.tHeadline
            name: "AM or PM"
            value: tw.hour >= 12 ? 1 : 0
            onPicked: tw.commit()
        }
    }
}
