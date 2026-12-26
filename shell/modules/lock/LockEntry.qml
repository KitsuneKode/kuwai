import QtQuick
import qs.config
import qs.components

Item {
    id: box
    required property var lock
    property bool preview: false
    property bool asking: false
    property real ask: 0
    property color tint: Theme.lockTint(Theme.accent)
    property color accent: Theme.accent
    property string words: ""
    property string placeholder: "Enter password"
    property real hintPlate: 0
    property real pillPlate: 0
    property Item keysFirst: null
    readonly property alias field: entry
    readonly property alias hint: hint
    readonly property alias picture: avatar
    readonly property real ceiling: y + height - Theme.sp(76) - Theme.s5
    readonly property rect pillBox: Qt.rect(x + entry.x + (entry.width - entry.pillWidth) / 2, y + entry.y, entry.pillWidth, entry.pillHeight)
    signal activity()
    signal dismissed()

    width: Theme.sp(Theme.lockPillW); height: Math.max(Theme.sp(76), entry.implicitHeight)

    Rectangle {
        anchors.centerIn: hint
        width: hint.width + Theme.s5; height: hint.height + Theme.s3
        radius: height / 2
        opacity: hint.opacity
        visible: hint.visible && box.hintPlate > 0.005
        color: Qt.alpha(Theme.glassBlack, box.hintPlate)
    }
    Label {
        id: hint
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        opacity: Math.max(0, 1 - box.ask * 2)
        visible: opacity > 0.01
        text: box.words
        size: Theme.tLockBody; weight: Theme.wMedium
        color: Qt.alpha(box.tint, Theme.lockHintAlpha)
    }
    PasswordPill {
        id: entry
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        opacity: Math.max(0, Math.min(1, (box.ask - 0.3) / 0.6))
        transform: Translate { y: (1 - Math.min(1, box.ask)) * 14 }
        lock: box.lock
        preview: box.preview
        asking: box.asking
        accent: box.accent
        plate: box.pillPlate
        keysFirst: box.keysFirst
        placeholder: box.placeholder
        onActivity: box.activity()
        onDismissed: box.dismissed()
    }
    Avatar {
        id: avatar
        x: entry.x + (entry.width - entry.pillWidth) / 2 - width - Theme.s2
        y: entry.y
        width: entry.pillHeight; height: width
        opacity: entry.opacity
        transform: Translate { y: (1 - Math.min(1, box.ask)) * 14 }
        visible: opacity > 0.01
        path: box.lock.face || ""
        stamp: box.lock.faceStamp || 0
        name: box.lock.name || ""
        user: box.lock.name || ""
        tint: box.tint
        textSize: Theme.tCallout
    }
}
