import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/inputCatalog.mjs" as Catalog
import "../../services/shortcutMeta.mjs" as SM

Column {
    required property var settings
    id: kbPage
    spacing: 18
    readonly property string kuwai: Paths.bin + "/kuwai"
    readonly property var kv: SessionState.values
    readonly property var layouts: String(kv.kb_layout || "us").split(",").filter(x => x)
    readonly property var choices: [
        { id: "us", label: "English (US)" }, { id: "gb", label: "English (UK)" }, { id: "de", label: "German" },
        { id: "fr", label: "French" }, { id: "es", label: "Spanish" }, { id: "it", label: "Italian" },
        { id: "pt", label: "Portuguese" }, { id: "ru", label: "Russian" }, { id: "ua", label: "Ukrainian" },
        { id: "pl", label: "Polish" }, { id: "in", label: "Hindi" }, { id: "jp", label: "Japanese" }]
    function toggle(id) {
        let l = layouts.includes(id) ? layouts.filter(x => x !== id) : layouts.concat([id]);
        if (!l.length) l = ["us"];
        Quickshell.execDetached([kuwai, "keyboard", l.join(",")]);
    }
    SettingsGroup {
        SettingsRow {
            label: "Layouts"
            detail: kbPage.layouts.length > 1 ? kbPage.layouts.join(" · ") : "Pick more to switch between them"
        }
        Flow {
            x: Theme.s2
            width: parent.width - Theme.s2 * 2
            bottomPadding: Theme.s2
            spacing: 6
            Repeater {
                model: kbPage.choices
                Button {
                    required property var modelData
                    readonly property bool active: kbPage.layouts.includes(modelData.id)
                    height: Theme.sp(30); size: Theme.tSub
                    kind: active ? "primary" : "quiet"
                    text: modelData.label
                    icon: active ? "check" : ""
                    onClicked: kbPage.toggle(modelData.id)
                }
            }
        }
        SettingsRow {
            label: "Switch layouts with"; detail: "Or any other combination"
            Segmented {
                options: [{ id: "none", label: "Off" }, { id: "alt-shift", label: "Alt+Shift" }, { id: "win-space", label: "Super+Space" }, { id: "caps", label: "Caps Lock" }]
                current: kbPage.kv.kb_switch || "none"
                onPicked: id => Quickshell.execDetached([kbPage.kuwai, "keyboard", "--switch", id])
            }
        }
    }
    SettingsGroup {
        title: "Key repeat"
        SettingsRow {
            label: "Delay before repeating"
            Segmented {
                options: [{ id: "200", label: "Short" }, { id: "250", label: "Normal" }, { id: "400", label: "Long" }]
                current: kbPage.kv["ptr.repeat-delay"] || "250"
                onPicked: id => Quickshell.execDetached([kbPage.kuwai, "pointer", "repeat-delay", id])
            }
        }
        SettingsRow {
            label: "Repeat speed"
            Segmented {
                options: [{ id: "25", label: "Slow" }, { id: "35", label: "Normal" }, { id: "50", label: "Fast" }]
                current: kbPage.kv["ptr.repeat-rate"] || "35"
                onPicked: id => Quickshell.execDetached([kbPage.kuwai, "pointer", "repeat-rate", id])
            }
        }
    }
    SettingsGroup {
        title: "Function keys"
        SettingsRow {
            key: "fKeys"
            label: "F7 to F10"
            detail: Settings.fKeys === "plain" ? "F7 to F10 go to apps" : "Brightness on F7, F8; dictation on F9, F10"
            Segmented {
                options: [{ id: "actions", label: "Actions" }, { id: "plain", label: "Plain" }]
                current: Settings.fKeys
                onPicked: id => Settings.set("fKeys", id)
            }
        }
    }
    SettingsGroup {
        title: "Mac key set"
        SettingsRow {
            key: "macKeys"
            label: "Mac key set"
            detail: "Super acts like Command for copy, paste, tabs, close and switching apps without breaking terminals"
            Toggle { on: Settings.macKeys; onToggled: Settings.set("macKeys", !Settings.macKeys) }
        }
        Repeater {
            model: Settings.macKeys ? Catalog.MAC_KEY_SUMMARY : []
            SettingsRow {
                required property var modelData
                label: modelData.text
                Row {
                    spacing: Theme.s1
                    Repeater {
                        model: modelData.keys
                        KeyCap { required property var modelData; text: modelData }
                    }
                }
            }
        }
        SettingsRow {
            label: "Starter shortcuts"
            detail: SM.STARTER.length + " everyday shortcuts shown first in the shortcuts sheet"
            Row {
                spacing: Theme.s2
                Button { height: Theme.sp(30); size: Theme.tSub; kind: "secondary"; text: "Shortcuts sheet"; onClicked: Island.open("keys", "", "pointer") }
                Button { height: Theme.sp(30); size: Theme.tSub; text: "Edit shortcuts"; onClicked: settings.goTo("shortcuts") }
            }
        }
    }
    SettingsGroup {
        SettingsRow {
            label: "Input method"
            detail: "Japanese, Chinese, Korean, Indic"
            Toggle {
                on: kbPage.kv["feature.input_method"] === "on"
                onToggled: Quickshell.execDetached([kbPage.kuwai, "feature", "input_method", kbPage.kv["feature.input_method"] === "on" ? "off" : "on"])
            }
        }
    }
}
