// Wellbeing: two quiet nudges, never a nag.
//
// Breaks: after Settings.breakMins (50) of real use, one moment on the notch
// ("Time for a break · 50 min on screen"). Time away (idle, the screensaver,
// the screens off, the lock) never counts; five minutes away is a break and
// starts the count again. Never over a fullscreen video, a screen share or
// Focus: it waits, then asks once per stretch.
//
// Sleep: past Settings.sleepAt (00:30) while you're still here, one calm
// moment ("It's late · time to wind down"), then at most two softer ones,
// 45 minutes apart. Reset each morning.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import "wellbeing.mjs" as W
import "screentime.mjs" as ST

Singleton {
    id: root

    readonly property bool holdOff: Notifs.muted || Notifs.fullscreenNow || Notifs.sharing || Idle.inCall || Idle.dictating || Clipboard.recSince > 0
    readonly property bool away: Saver.showing || Saver.screensOff || Saver.locked || (Idle.stWant.idle && Idle.stWant.watching === "")
    property var track: W.create(Date.now(), false)
    Component.onCompleted: track = W.create(Date.now(), away)
    onAwayChanged: {
        const now = Date.now();
        const backMs = away ? ST.backdateSeconds(now, Idle.stQuietSince, Idle.stHeldUntil, Idle.stCounting && Idle.stWant.watching === "") * 1000 : 0;
        W.setAway(track, now, away, backMs);
    }
    IdleMonitor { id: here; enabled: Settings.sleepReminder; timeout: 120; respectInhibitors: false }
    function rested() { W.rest(track, Date.now()); }
    Connections { target: Settings; function onBreakRemindersChanged() { root.rested(); } }

    Timer {
        interval: W.TICK_MS; repeat: true
        running: Settings.breakReminders || Settings.sleepReminder
        onTriggered: { root.checkBreak(); root.checkSleep(); }
    }
    function checkBreak() {
        const nudge = W.shouldNudgeBreak(track, Date.now(), { enabled: Settings.breakReminders, holdOff: holdOff, breakMins: Settings.breakMins });
        if (!nudge.show) return;
        Moments.show({ kind: "break", glyph: "person-simple-walk", label: "Time for a break",
                       value: nudge.text, ring: -1, tone: Theme.green }, 5000);
    }

    property int sleepSaid: 0
    property real sleepLast: 0
    property string sleepDay: ""
    function minutesOf(hm) { const p = String(hm || "00:30").split(":"); return (+p[0] || 0) * 60 + (+p[1] || 0); }
    function checkSleep() {
        if (!Settings.sleepReminder) return;
        const d = new Date();
        const now = d.getHours() * 60 + d.getMinutes();
        const at = minutesOf(Settings.sleepAt);
        const night = at <= 300 ? (now >= at && now < 300) : (now >= at || now < 300);
        const day = Qt.formatDate(new Date(d.getTime() - 5 * 3600000), "yyyy-MM-dd");
        if (day !== sleepDay) { sleepDay = day; sleepSaid = 0; }
        if (!night || sleepSaid >= 3 || holdOff || root.away || here.isIdle || Date.now() - sleepLast < 45 * 60000) return;
        sleepSaid++;
        sleepLast = Date.now();
        Moments.show({ kind: "sleep", glyph: "moon-stars", label: sleepSaid === 1 ? "It's late" : "Still up",
                       value: sleepSaid === 1 ? "time to wind down" : Dates.time(d),
                       ring: -1, tone: Theme.indigo }, sleepSaid === 1 ? 5000 : 3600);
    }
}
