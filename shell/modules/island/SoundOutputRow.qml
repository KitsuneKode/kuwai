import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/outputs.mjs" as O

Column {
    id: row
    required property var item
    required property int count
    property bool open: false
    property string playing: ""
    property var route: ({})
    property var presets: []
    property real now: Date.now()
    signal toggled()
    width: parent ? parent.width : 480

    readonly property bool isPlaying: item.present && item.name === playing
    readonly property string iconName: item.icon || O.deviceIcon(item.form)
    readonly property string line: O.rowLine(item, playing, now, route)
    readonly property string volumeLine: item.limit > 0 && item.volume !== null ? "At " + Math.round(item.volume * 100) + " %, never above " + Math.round(item.limit * 100) + " %"
                                       : item.volume !== null ? (item.present ? "At " : "Left at ") + Math.round(item.volume * 100) + " %" : "Not played yet"
    readonly property string startedLine: item.started !== null ? "Started at " + Math.round(item.started * 100) + " % the first time it appeared" : ""
    readonly property var usbDiag: {
        if (item.present || item.kind !== "usb") return null;
        const key = Qt.md5(O.usbBase(item.name));
        return (Outputs.usbChecks || []).find(d => d && (d.deviceKey === key || (Outputs.pinned && d.title === item.title))) || null;
    }

    Accessible.role: Accessible.Grouping
    Accessible.name: item.title

    Item {
        id: head
        width: row.width
        height: Math.max(Theme.sp(Theme.rowMin + 14), words.implicitHeight + Theme.s4)
        Rectangle {
            visible: !row.Positioner.isFirstItem
            x: Theme.s3 + 2; width: parent.width - x; height: 1
            color: Theme.wash(1)
        }
        Rectangle {
            id: disc
            x: Theme.s3 + 2; anchors.verticalCenter: parent.verticalCenter
            width: Theme.sp(32); height: width; radius: width / 2
            color: row.isPlaying ? Theme.tint(Theme.green, 0.18) : Theme.wash(1)
            Icon {
                anchors.centerIn: parent
                color: row.isPlaying ? Theme.green : row.item.present ? Theme.textPrimary : Theme.textTertiary
                name: row.iconName
                size: Theme.sp(Theme.glyphM)
            }
        }
        Column {
            id: words
            anchors { left: disc.right; leftMargin: Theme.s3; right: moves.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
            spacing: 2
            Label {
                width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                text: row.item.title
                size: Theme.tBody; weight: Theme.wSemibold
                color: row.item.present ? Theme.textPrimary : Theme.textSecondary
            }
            Label {
                width: parent.width; wrapMode: Text.Wrap
                text: row.line
                size: Theme.tFootnote
                color: row.isPlaying ? Theme.green : Theme.textTertiary
            }
        }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: row.toggled()
            activeFocusOnTab: true
            FocusRing { cornerRadius: Theme.r1 }
            Accessible.role: Accessible.Button
            Accessible.name: row.item.title + ", " + row.line
            Accessible.description: row.open ? "Hide its choices" : "Show its choices"
            Accessible.onPressAction: row.toggled()
        }
        Icon {
            id: moves
            anchors { right: parent.right; rightMargin: Theme.s4; verticalCenter: parent.verticalCenter }
            color: Theme.textTertiary
            name: row.open ? "caret-up" : "caret-down"
            size: Theme.sp(Theme.glyphS)
        }
    }

    Column {
        width: row.width
        visible: row.open
        SettingsRow {
            visible: !row.item.present && row.item.kind === "usb"
            label: "USB connection"
            detail: Outputs.usbMessage(row.item) || "Check whether the computer can see this output."
            Button {
                visible: !!(row.usbDiag && row.usbDiag.state === "profile" && row.usbDiag.cardName)
                text: "Enable audio"
                label: "Enable audio profile for " + row.item.title
                kind: "primary"
                onClicked: Outputs.enableProfile(row.usbDiag.cardName)
            }
            Button {
                text: Outputs.checkingUsb ? "Checking…" : Outputs.usbMessage(row.item) ? "Check again" : "Check"
                label: "Check USB connection for " + row.item.title
                enabled: !Outputs.checkingUsb
                kind: "secondary"
                onClicked: Outputs.checkUsb()
            }
        }
        SettingsRow {
            label: "Device type"
            detail: row.item.worn ? "Worn on ears · included in hearing care" : "Not worn on ears · ear alerts off"
            Segmented {
                label: "Device type for " + row.item.title
                options: O.deviceTypeChoices()
                current: row.item.form || "speaker"
                onPicked: id => Outputs.setDeviceType(row.item, id)
            }
        }
        SettingsRow {
            visible: row.item.kind !== "builtin"
            label: "When it connects"
            detail: row.item.onConnect === "switch" ? "Plays through it as soon as it's here"
                  : row.item.onConnect === "never" ? "Sound stays where it is; choose it in Sound"
                  : "Asks before playing through it"
            Segmented {
                options: O.policyChoices()
                current: row.item.onConnect
                onPicked: id => Outputs.setPolicy(row.item, id)
            }
        }
        SettingsRow {
            label: "Sound profile"
            detail: !row.item.present ? "Connect it to choose its sound profile" : row.isPlaying ? "Changes the moment you choose" : "Plays the next time it's chosen"
            Segmented {
                enabled: row.item.present
                label: "Sound profile for " + row.item.title
                options: O.presetChoices(row.presets, row.item.eq, true)
                current: row.item.eq
                onPicked: id => Outputs.setEq(row.item, id)
            }
        }
        SettingsRow {
            label: "Volume limit"
            detail: row.startedLine ? row.volumeLine + " · " + row.startedLine : row.volumeLine
            Segmented {
                options: O.limitChoices()
                current: String(row.item.limit)
                onPicked: id => Outputs.setLimit(row.item, Number(id))
            }
        }
        SettingsRow {
            label: "Fallback order"
            detail: row.item.index === 0 ? "First: plays whenever it's here" : "Number " + (row.item.index + 1) + " of " + row.count
            Button {
                kind: "quiet"; glyph: "arrow-up"; label: "Move " + row.item.title + " up"
                enabled: row.item.index > 0
                onClicked: Outputs.move(row.item.name, -1)
            }
            Button {
                kind: "quiet"; glyph: "arrow-down"; label: "Move " + row.item.title + " down"
                enabled: row.item.index < row.count - 1
                onClicked: Outputs.move(row.item.name, 1)
            }
        }
        SettingsRow {
            visible: !row.item.present && row.item.known
            label: "Forget it"
            detail: "Comes back as new the next time it connects"
            Button { kind: "secondary"; height: Theme.sp(30); size: Theme.tSub; text: "Forget"; onClicked: Outputs.forget(row.item.name) }
        }
    }
}
