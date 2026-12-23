import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/lockDepth.mjs" as Depth
import "../lock/lockFaces.mjs" as Faces

Column {
    id: page
    required property var settings
    spacing: 18
    readonly property string face: Faces.faceOf(Settings.lockFace).id
    readonly property var cutout: LockDepth.of(big.wall)
    function pick(id) { Settings.set("lockFace", id); }
    Component.onCompleted: { Hyde.refresh(); looking(); }
    function looking() { if (face === "behind") LockDepth.ask([big.wall]); }
    onFaceChanged: looking()
    Connections { target: big; function onWallChanged() { page.looking(); } }

    Column {
        width: parent.width
        spacing: Theme.s3
        LockPreview {
            id: big
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.round(Math.min(parent.width, Theme.sp(220) / Math.min(0.62, shape)))
            face: page.face
            Accessible.role: Accessible.Graphic
            Accessible.name: "Preview of the lock screen with sample messages: " + Faces.faceOf(page.face).label
        }
        Grid {
            id: faces
            readonly property int across: Theme.textScale > 1.4 ? 2 : 3
            width: parent.width
            columns: across
            spacing: Theme.s3
            activeFocusOnTab: true
            function keyPlace() { return tiles.itemAt(keys.current); }
            property ListKeys keys: ListKeys {
                axis: "grid"
                columns: faces.across
                count: Faces.FACES.length
                current: Faces.FACES.findIndex(f => f.id === page.face)
                activate: false
                leaves: true
                onMoved: i => page.pick(Faces.FACES[i].id)
            }
            Keys.forwardTo: [stops]
            Accessible.role: Accessible.Grouping
            Accessible.name: "Lock screen face"
            Repeater {
                id: tiles
                model: Faces.FACES
                Column {
                    id: tile
                    required property var modelData
                    readonly property bool on: modelData.id === page.face
                    width: (faces.width - faces.spacing * (faces.across - 1)) / faces.across
                    spacing: Theme.s1
                    Item {
                        width: parent.width
                        height: small.height
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: tile.modelData.label
                        Accessible.description: tile.modelData.says
                        Accessible.checked: tile.on
                        Accessible.selected: tile.on
                        Accessible.onPressAction: page.pick(tile.modelData.id)
                        LockPreview { id: small; width: parent.width; face: tile.modelData.id }
                        Rectangle {
                            anchors.fill: parent
                            radius: Theme.r2
                            color: "transparent"
                            border.width: 2
                            border.color: tile.on ? Theme.accent : area.containsMouse ? Theme.edge(3) : "transparent"
                            Behavior on border.color { ColorAnimation { duration: Theme.hoverMs } }
                        }
                        FocusRing { focusOf: faces; visible: shown && tile.on; cornerRadius: Theme.r2 }
                        MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.pick(tile.modelData.id) }
                    }
                    Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: tile.modelData.label; size: Theme.tSub; weight: tile.on ? Theme.wSemibold : Theme.wRegular; color: tile.on ? Theme.textPrimary : Theme.textSecondary }
                }
            }
        }
        PressKeys { id: stops; command: e => faces.keys.handle(e) }
    }
    SettingsGroup {
        SettingsRow {
            key: "lockFace"
            label: Faces.faceOf(page.face).label
            detail: Faces.faceOf(page.face).says + (page.face === "listen" ? ". With nothing playing it’s Quiet" : "")
            Button { height: Theme.sp(Theme.rowMark); size: Theme.tSub; text: "Lock now"; onClicked: Island.lock() }
        }
        SettingsRow {
            visible: page.face === "behind"
            label: "This wallpaper"
            detail: !page.cutout ? "Looking for something to stand behind…" : page.cutout.ok ? "The clock can stand behind what’s in it" : Depth.reason(page.cutout.why)
        }
    }
    SettingsGroup {
        title: "Clock"
        LockLookRow { face: page.face; part: "style"; label: "Clock style"; disabled: Fonts.hasSfRounded ? [] : ["rounded"] }
        LockLookRow { face: page.face; part: "weight"; label: "Clock weight" }
        LockLookRow { face: page.face; part: "size"; label: "Clock size" }
        LockLookRow { face: page.face; part: "place"; label: "Clock position" }
        SettingsRow {
            key: "lockClockColor"
            label: "Clock color"
            detail: Settings.lockClockColor === "theme" ? "Your accent"
                : Settings.lockClockColor === "crisp" ? "Warm white, or dark on a bright wallpaper"
                : "From your wallpaper, always readable"
            Segmented {
                label: "Clock color"
                options: [{ id: "auto", label: "Auto" }, { id: "theme", label: "Accent" }, { id: "crisp", label: "Crisp" }]
                current: Settings.lockClockColor
                onPicked: id => Settings.set("lockClockColor", id)
            }
        }
    }
    SettingsGroup {
        title: "Picture"
        visible: page.face !== "night"
        LockLookRow { face: page.face; part: "picture"; label: "Wallpaper on the lock screen" }
        LockLookRow { face: page.face; part: "dim"; label: "Dim the picture" }
    }
    SettingsGroup {
        title: "What shows"
        LockLookRow { face: page.face; part: "date"; label: "Date" }
        LockLookRow { face: page.face; part: "weather"; label: "Weather" }
        LockLookRow { face: page.face; part: "status"; label: "Status"; detail: "Battery, network and Do Not Disturb. A low battery always shows" }
        LockLookRow { face: page.face; part: "event"; label: "Next event" }
        LockLookRow { face: page.face; part: "music"; label: "Music" }
        LockLookRow { face: page.face; part: "notifs"; label: "Notifications"; detail: look.notifs === "count" ? "How many; click or press Down to read them" : "" }
        SettingsRow {
            label: "What messages say"
            detail: Settings.notifPrivacy === "never" ? "Everything, even while locked" : "Only who sent them, while locked"
            Button { height: Theme.sp(Theme.rowMark); size: Theme.tSub; text: "Notifications"; label: "Change in Notifications"; onClicked: page.settings.goTo("notifs") }
        }
    }
    SettingsGroup {
        title: "When it locks"
        SettingsRow {
            key: "lockSaverMins"
            label: "Screensaver over the lock"
            detail: Settings.screensaverWhen === "off" ? "The screensaver is off" : Idle.steps.lockSaver > 0 ? "Screens turn off after " + Idle.lockedOffText
                : Settings.lockSaverMins > 0 && Idle.steps.lockedOff > 0 ? "Screens go off first, after " + Idle.lockedOffText : ""
            Segmented {
                label: "Screensaver over the lock"
                enabled: Settings.screensaverWhen !== "off"
                options: [{ id: "2", label: "2 min" }, { id: "5", label: "5 min" }, { id: "10", label: "10 min" }, { id: "30", label: "30 min" }, { id: "0", label: "Never" }]
                current: String(Settings.lockSaverMins)
                onPicked: id => Settings.set("lockSaverMins", Number(id))
            }
        }
        SettingsRow {
            label: "Lock by itself"
            detail: Idle.summary
            Button { height: Theme.sp(Theme.rowMark); size: Theme.tSub; text: "Power & Idle"; onClicked: page.settings.goTo("power") }
        }
    }
}
