pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

Singleton {
    id: root
    signal schedule(string text)
    TickListener {
        every: "minute"
        triggeredOnStart: true
        running: Settings.wallDayNight || Settings.appearance === "auto"
        onTriggered: if (!probe.running) probe.running = true
    }
    Process {
        id: probe
        command: ["hyprctl", "repl", "return kuwai.sun_schedule()"]
        stdout: StdioCollector { onStreamFinished: root.schedule(text) }
    }
}
