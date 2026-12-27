import QtQuick
import qs.config

Text {
    required property string name
    property int size: Theme.sp(Theme.tHeadline)
    readonly property var marks: ({"eye": 57888, "eye-slash": 57892, "lock-key": 58110, "caret-up": 57660, "caret-down": 57654, "caret-right": 57658, "arrow-circle-up": 57392, "check-circle": 57732, "terminal-window": 60136})
    FontLoader { id: symbols; source: "Prompt.ttf" }
    textFormat: Text.PlainText
    text: String.fromCharCode(marks[name] || 0)
    font.family: symbols.name
    font.pixelSize: size
    color: Theme.textSecondary
    Accessible.ignored: true
}
