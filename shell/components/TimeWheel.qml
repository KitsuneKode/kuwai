import QtQuick
import qs.config

Item {
    id: tw
    property int hour: 7
    property int minute: 0
    readonly property bool twelve: !Settings.clock24
    signal edited(int hour, int minute)
    signal accepted()
    readonly property real rowH: Theme.sp(36)
    readonly property var hours24: Array.from({ length: 24 }, (_, i) => String(i).padStart(2, "0"))
    readonly property var hours12: Array.from({ length: 12 }, (_, i) => String(i === 0 ? 12 : i))
    readonly property var sixty: Array.from({ length: 60 }, (_, i) => String(i).padStart(2, "0"))
    readonly property var halves: [Qt.locale().amText || "AM", Qt.locale().pmText || "PM"]
    implicitWidth: Theme.sp(twelve ? 260 : 200)
    implicitHeight: rowH * 5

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
    Row {
        anchors.centerIn: parent
        spacing: Theme.s1
        WheelPicker {
            id: hw
            onAccepted: tw.accepted()
            onSideways: by => tw.side(hw, by)
            width: Theme.sp(56)
            rowH: tw.rowH
            model: tw.twelve ? tw.hours12 : tw.hours24
            loop: true
            name: "Hour"
            value: tw.twelve ? tw.hour % 12 : tw.hour
            onPicked: tw.commit()
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            text: ":"
            size: Theme.tTitle2
            weight: Theme.wSemibold
            color: Theme.textSecondary
        }
        WheelPicker {
            id: mw
            onAccepted: tw.accepted()
            onSideways: by => tw.side(mw, by)
            width: Theme.sp(56)
            rowH: tw.rowH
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
            width: tw.twelve ? Theme.sp(64) : 0
            rowH: tw.rowH
            model: tw.halves
            labelSize: Theme.tHeadline
            name: "AM or PM"
            value: tw.hour >= 12 ? 1 : 0
            onPicked: tw.commit()
        }
    }
}
