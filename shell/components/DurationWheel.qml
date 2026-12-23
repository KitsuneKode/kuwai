import QtQuick
import qs.config

Item {
    id: dw
    property int seconds: 0
    signal edited(int seconds)
    signal accepted()
    property int rows: 5
    readonly property real rowH: Theme.sp(36)
    readonly property var hours: Array.from({ length: 24 }, (_, i) => String(i))
    readonly property var sixty: Array.from({ length: 60 }, (_, i) => String(i).padStart(2, "0"))
    readonly property var cols: [
        { key: "h", unit: "h", name: "Hours", model: hours },
        { key: "m", unit: "min", name: "Minutes", model: sixty },
        { key: "s", unit: "s", name: "Seconds", model: sixty }
    ]
    implicitWidth: Theme.sp(300)
    implicitHeight: rowH * rows

    function partsOf(secs) {
        const t = Math.max(0, Math.round(secs));
        return { h: Math.floor(t / 3600) % 24, m: Math.floor(t % 3600 / 60), s: t % 60 };
    }
    function show(secs) {
        const p = partsOf(secs);
        seconds = p.h * 3600 + p.m * 60 + p.s;
        for (let i = 0; i < wheels.count; i++) {
            const w = wheels.itemAt(i);
            if (w) w.wheel.value = p[cols[i].key];
        }
    }
    function take(reason) { const w = wheels.itemAt(1); if (w) w.wheel.forceActiveFocus(reason === undefined ? Qt.TabFocusReason : reason); }
    function side(i, by) { const w = wheels.itemAt(i + by); if (w) w.wheel.forceActiveFocus(Qt.TabFocusReason); }
    function commit() {
        const v = [0, 0, 0];
        for (let i = 0; i < wheels.count; i++) { const w = wheels.itemAt(i); if (w) v[i] = w.wheel.value; }
        seconds = v[0] * 3600 + v[1] * 60 + v[2];
        edited(seconds);
    }

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: dw.rowH
        radius: Theme.r2
        color: Theme.wash(2)
        border.width: 1
        border.color: Theme.edge(1)
    }
    Row {
        anchors.centerIn: parent
        Repeater {
            id: wheels
            model: dw.cols
            Item {
                id: col
                required property var modelData
                required property int index
                readonly property alias wheel: picker
                width: dw.width / dw.cols.length
                height: dw.height
                WheelPicker {
                    id: picker
                    anchors.fill: parent
                    inkWidth: Theme.sp(48)
                    inkX: unitLabel.x - Theme.s2 - inkWidth
                    rowH: dw.rowH; rows: dw.rows
                    model: col.modelData.model
                    loop: true
                    name: col.modelData.name
                    unit: col.modelData.unit
                    value: dw.partsOf(dw.seconds)[col.modelData.key]
                    onPicked: dw.commit()
                    onAccepted: dw.accepted()
                    onSideways: by => dw.side(col.index, by)
                }
                Label {
                    id: unitLabel
                    anchors { right: parent.right; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                    width: Theme.sp(30)
                    text: col.modelData.unit
                    size: Theme.tSub
                    weight: Theme.wMedium
                    color: Theme.textSecondary
                }
            }
        }
    }
}
