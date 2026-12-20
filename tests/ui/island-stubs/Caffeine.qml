pragma Singleton
import QtQml
QtObject {
    property string mode: "off"
    property real until: 0
    property bool news: false
    property bool loaded: true
    readonly property bool on: mode !== "off"
    readonly property bool presenting: mode === "presentation"
    readonly property bool stayAwake: mode === "stay"
    readonly property bool jobActive: false
    readonly property real jobDeadline: 0
    readonly property bool holdsUnlocked: mode === "stay" || mode === "presentation"
    readonly property bool notificationsHeld: presenting
    readonly property bool displays: false
    readonly property bool needsPower: false
    readonly property bool working: false
    readonly property string why: ""
    readonly property string label: presenting ? "Presentation" : stayAwake ? "Stay awake" : "Caffeine"
    readonly property string icon: holdsUnlocked ? "sun" : "coffee"
    readonly property string purpose: label
    readonly property string endsText: on ? "until you turn it off" : ""
    readonly property string markText: holdsUnlocked ? label + " · Automatic lock paused · " + endsText : "Caffeine on, " + endsText
    function toggle() { mode = on ? "off" : "normal"; }
    function toggleStay() { mode = mode === "stay" ? "off" : "stay"; }
    function stay(arg) { mode = arg === "off" ? (mode === "stay" ? "off" : mode) : "stay"; }
    function present(span) { mode = "presentation"; }
    function start(span, present) { mode = present ? "presentation" : "normal"; }
    function stop() { mode = "off"; }
}
