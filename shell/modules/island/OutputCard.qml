import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services

Item {
    id: card
    required property var item
    required property var bar
    enabled: !bar || !(bar.pull > 0)
    property real reveal: 1
    readonly property real rise: Theme.reduceMotion ? 0 : Theme.s2 * (1 - reveal)
    readonly property real battery: item && typeof item.battery === "number" ? item.battery : -1

    implicitWidth: Theme.cardW
    implicitHeight: Theme.s4 + Math.max(mark.height, words.implicitHeight) + Theme.s3 + acts.height + Theme.s4

    readonly property string shortcut: KeyBinds.chordFor("SUPER+CTRL+RETURN")
    function answer(which) {
        const a = item && item.act ? item.act[which] : null;
        Island.cardKeys = false;
        const f = a ? a[1] : null;
        Moments.dropCard();
        if (typeof f === "function") f();
    }
    function openSound(how) {
        Island.cardKeys = false;
        Moments.dropCard();
        Notifs.toggleCenter("sound", how, card.bar.screenName);
    }
    function focusFirst() { if (Island.cardKeys && visible) playBtn.forceActiveFocus(Qt.TabFocusReason); }
    Connections { target: Island; function onCardKeysChanged() { if (Island.cardKeys) Qt.callLater(card.focusFirst); } }
    Component.onCompleted: if (Island.cardKeys) Qt.callLater(card.focusFirst)
    Keys.onPressed: e => {
        if (!Island.cardKeys) return;
        if (e.isAutoRepeat) { e.accepted = true; return; }
        if (e.key === Qt.Key_Escape) { Island.cardKeys = false; Moments.dropCard(); }
        else if (e.key === Qt.Key_Down) card.openSound("key");
        else if (e.key === Qt.Key_Left) laterBtn.forceActiveFocus(Qt.TabFocusReason);
        else if (e.key === Qt.Key_Right) playBtn.forceActiveFocus(Qt.TabFocusReason);
        else if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) (playBtn.activeFocus ? laterBtn : playBtn).forceActiveFocus(Qt.TabFocusReason);
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) card.answer(laterBtn.activeFocus ? "secondary" : "primary");
        else return;
        e.accepted = true;
    }

    HoverHandler { onHoveredChanged: Moments.cardHeld = hovered || Island.cardKeys }
    Accessible.role: Accessible.Dialog
    Accessible.description: "Left and Right choose an action. Down opens Sound. Escape keeps the current output."
    Accessible.name: item ? [item.title, battery >= 0 ? "battery " + Math.round(battery * 100) + " percent" : ""].filter(x => x).join(", ") : ""

    Item {
        id: mark
        x: Theme.s4; y: Theme.s4 + Math.max(0, (words.implicitHeight - height) / 2)
        width: 52; height: 52
        scale: Theme.reduceMotion ? 1 : 0.9 + 0.1 * card.reveal
        Image {
            id: photo
            anchors.fill: parent
            source: card.item ? card.item.image || "" : ""
            sourceSize: Qt.size(104, 104)
            fillMode: Image.PreserveAspectFit
            asynchronous: true; mipmap: true
            visible: status === Image.Ready
        }
        Rectangle {
            anchors.fill: parent
            visible: photo.status !== Image.Ready
            radius: width / 2
            color: Theme.platter
            Icon {
                anchors.centerIn: parent
                nerd: card.item ? card.item.glyph || "speaker-high" : ""
                size: Theme.glyphXL
            }
        }
        Rectangle {
            readonly property string link: card.item ? card.item.link || "" : ""
            visible: link === "bluetooth" || link === "usb"
            x: parent.width - width + Theme.s1; y: -Theme.s1
            width: Theme.glyphL; height: width; radius: width / 2
            color: Theme.chip
            border.width: 2; border.color: Theme.cutout
            Icon {
                anchors.centerIn: parent
                name: parent.link
                size: Theme.s3
                color: parent.link === "bluetooth" ? Theme.blue : Theme.textPrimary
            }
        }
    }

    Column {
        id: words
        x: mark.x + mark.width + Theme.s3
        y: Theme.s4 + Math.max(0, (mark.height - implicitHeight) / 2)
        width: card.width - x - Theme.s4
        spacing: Theme.s1
        transform: Translate { y: card.rise }
        Label {
            width: parent.width; elide: Text.ElideRight
            wrapMode: Text.Wrap; maximumLineCount: 3
            text: card.item ? card.item.title || "" : ""
            size: Theme.tHeadline; weight: Theme.wSemibold
        }
        Row {
            width: parent.width
            spacing: Theme.s2
            BatteryIcon {
                id: level
                anchors.verticalCenter: parent.verticalCenter
                visible: card.battery >= 0
                pct: Math.round(Math.max(0, card.battery) * 100)
                tone: Battery.accessoryTone(card.battery)
                glides: false
            }
            Label {
                width: Math.max(0, parent.width - (level.visible ? level.width + parent.spacing : 0))
                text: Island.cardKeys ? "← → Choose   ↓ Sound" : card.shortcut
                size: Theme.tFootnote
                color: Theme.textSecondary
                elide: Text.ElideRight
                wrapMode: Text.Wrap
                maximumLineCount: 2
            }
        }
    }

    MouseArea {
        x: Theme.s4
        y: Theme.s4
        width: card.width - 2 * Theme.s4
        height: Math.max(mark.height, words.implicitHeight)
        cursorShape: Qt.PointingHandCursor
        Accessible.ignored: true
        onClicked: card.openSound("pointer")
    }

    Row {
        id: acts
        x: Theme.s4
        y: Theme.s4 + Math.max(mark.height, words.implicitHeight) + Theme.s3
        width: card.width - 2 * Theme.s4
        height: Math.max(Theme.controlMin, Theme.sp(36))
        spacing: Theme.s2
        transform: Translate { y: card.rise }
        Button {
            id: laterBtn
            label: "Keep current audio output"
            kind: "secondary"
            size: Theme.tCallout
            width: (acts.width - acts.spacing) / 2; height: acts.height
            text: card.item && card.item.act && card.item.act.secondary ? card.item.act.secondary[0] : "Not now"
            onClicked: card.answer("secondary")
        }
        Button {
            id: playBtn
            label: "Play on the new audio output"
            kind: "primary"
            size: Theme.tCallout
            width: (acts.width - acts.spacing) / 2; height: acts.height
            text: card.item && card.item.act && card.item.act.primary ? card.item.act.primary[0] : "Play"
            onClicked: card.answer("primary")
        }
    }
}
