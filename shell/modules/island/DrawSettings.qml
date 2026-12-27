import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/drawGestures.mjs" as Draw

SettingsGroup {
    id: root
    title: "Drawing"
    readonly property bool forwardFree: (SessionState.values["mouse.thumb"] || "app") === "app"
    property int editing: -1
    readonly property bool enabledHere: Settings.drawGestures
    onEnabledHereChanged: editing = -1

    function assign(aid) {
        const ids = Settings.drawActions.slice();
        while (ids.length < Draw.strokes.length) ids.push("");
        ids[editing] = aid;
        if (Settings.set("drawActions", ids)) editing = -1;
    }

    SettingsRow {
        key: "drawGestures"
        label: "Draw gestures"
        detail: "Hold right Ctrl and move the pointer. Pause for hints, return to the start or press Esc to cancel."
        Toggle { on: root.enabledHere; onToggled: Settings.set("drawGestures", !root.enabledHere) }
    }
    SettingsRow {
        visible: root.enabledHere
        key: "drawForward"
        label: "Draw with Forward"
        detail: !root.forwardFree ? "Set Thumb buttons to Apps to use Forward here."
            : "Hold the forward thumb button to draw. This replaces Forward navigation."
        Toggle {
            enabled: root.forwardFree || Settings.drawForward
            on: Settings.drawForward
            onToggled: Settings.set("drawForward", !Settings.drawForward)
        }
    }
    SettingsRow {
        visible: root.enabledHere
        key: "drawActions"
        label: "Stroke actions"
        detail: KeyBinds.failed ? "Shortcuts unavailable" : !KeyBinds.loaded ? "Loading shortcuts…" : "Other shortcuts ask before running"
        Button {
            visible: KeyBinds.failed
            text: "Reload shortcuts"
            onClicked: KeyBinds.load()
        }
    }
    Repeater {
        model: root.enabledHere ? Draw.strokes : []
        Column {
            id: line
            required property var modelData
            required property int index
            readonly property string aid: Settings.drawActions[index] || ""
            readonly property var target: Draw.action(KeyBinds.byAid[aid])
            width: root.width
            SettingsRow {
                label: line.modelData.arrows + "   " + line.modelData.name
                detail: line.target ? line.target.text + (line.target.confirm ? " · Confirm" : "") : line.aid ? "Unavailable" : "Off"
                Button {
                    text: root.editing === line.index ? "Done" : "Change"
                    size: Theme.tSub
                    onClicked: root.editing = root.editing === line.index ? -1 : line.index
                }
            }
            Loader {
                active: root.editing === line.index
                width: line.width - Theme.s4 * 2
                x: Theme.s4
                sourceComponent: Column {
                    spacing: Theme.s2
                    property int limit: 8
                    readonly property var matches: Draw.choices(KeyBinds.entries, search.text)
                    SearchField {
                        id: search
                        width: parent.width
                        placeholder: "Search shortcuts"
                        onTextChanged: parent.limit = 8
                        Component.onCompleted: take(false)
                    }
                    Button {
                        text: "Turn off this stroke"
                        kind: "quiet"
                        size: Theme.tSub
                        onClicked: root.assign("")
                    }
                    Label {
                        visible: !parent.matches.length
                        text: "No matching shortcuts"
                        size: Theme.tSub
                    }
                    Repeater {
                        model: parent.matches.slice(0, parent.limit)
                        SettingsRow {
                            id: match
                            required property var modelData
                            label: modelData.text
                            detail: modelData.keys || modelData.group
                            Button {
                                text: "Use"
                                label: "Use " + match.modelData.text
                                size: Theme.tSub
                                onClicked: root.assign(match.modelData.aid)
                            }
                        }
                    }
                    Button {
                        visible: parent.matches.length > parent.limit
                        text: "Show more"
                        size: Theme.tSub
                        onClicked: parent.limit += 8
                    }
                    Item { width: parent.width; height: Theme.s2 }
                }
            }
        }
    }
    SettingsRow {
        visible: root.enabledHere
        key: "drawIgnore"
        label: "Excluded windows"
        detail: ignore.bad ? "Use app names separated by commas" : "Games and fullscreen windows are always skipped. Separate app names with commas."
        Field {
            id: ignore
            name: "Ignored app names"
            maximumLength: 256
            placeholder: "Blender, Krita"
            Component.onCompleted: text = Settings.drawIgnore
            Connections {
                target: Settings
                function onDrawIgnoreChanged() { ignore.text = Settings.drawIgnore; }
            }
            bad: !/^[a-zA-Z0-9_., +:-]*$/.test(text)
            function save() {
                if (bad) text = Settings.drawIgnore;
                else if (text !== Settings.drawIgnore) Settings.set("drawIgnore", text);
            }
            onAccepted: save()
            onTypingChanged: if (!typing) save()
        }
    }
}
