// One notification as kuwai sees it: the adapted text (see NotifAdapters)
// plus popup state. Live items hold the D-Bus Notification so actions can be
// invoked; items restored from history have none.
import QtQuick
import Quickshell.Services.Notifications
import qs.config
import "notifTriage.mjs" as Triage
import "notifTidy.mjs" as Tidy
import "calls.mjs" as Calls

QtObject {
    id: item

    property Notification notification
    property int nid: -1              // D-Bus id, to reattach after a reload
    property real time: Date.now()
    property int rev: 0

    property string app
    property string title
    property string body
    property real part: -1
    // The whole text when the sender gave it (kuwai-feeds: a mail, a GitHub
    // comment): what the expanded preview reads; body stays the short line.
    property string full
    property string thread               // a conversation (bin/kuwai-feeds): JSON [{ who, me, when, text, skipped? }], oldest first
    property string status
    property string statusGlyph
    property string statusTone
    property string icon
    property string savedIcon            // what history keeps (see NotifAdapters.lastingIcon)
    property string groupKey
    property string focusClass
    property string jump                 // "pid:window" of a kittymux agent pane (works after the sender is gone)
    property string event                // its kittymux inbox event id (answered once that's read)
    property string agentState           // kittymux's x-kittymux-state: waiting | limited | done | error
    property bool agentTool: false       // a tool in the pane (sudo, ssh) asked, not the agent
    property string url                  // what a click opens once the sender is gone (bin/kuwai-feeds)
    property string file
    property bool bulk: false
    property bool quiet: false           // straight to the center: no toast, no peek, not "missed"
    property bool island: false
    property string category
    property string echo
    property int urgency: NotificationUrgency.Normal
    property string severity: "normal"   // critical | warning | normal | low
    property var actions: []          // [{ id, text }] besides the default one
    property bool hasDefault: false
    property int count: 1             // times this card was replaced in place
    property real snoozedUntil: 0     // snoozed: out of the list until then (ms)
    property int burst: 0             // earlier ones from the same app this toast replaced on screen
    property int bumps: 0             // ticks when replaced, the card pulses
    property bool feed: false
    property var call: null
    property bool replyable: false    // feeds offered inline reply when live

    // ── Popup state ──────────────────────────────────────────────────────
    property bool fleeting: false
    property bool popup: false        // on screen (including while leaving)
    property bool leaving: false      // exit animation requested
    property bool flung: false
    property real reach: 0
    property bool waiting: false
    property bool seen: false
    property Item face: null
    property var from: null
    property string screen: ""
    property real peekUntil: 0
    property string draft: ""
    onPopupChanged: if (!popup) screen = ""
    property bool discard: false      // drop from history once it has left
    property bool hovered: false
    property int expireMs: 5000
    property int remaining: 5000      // counts down; pauses, never restarts (Sonner)
    property real cardHeight: 0       // the toast's natural height, for the stack

    // All toasts count down together and all pause while the stack is
    // expanded or touched, or nobody can see it, then resume where they were.
    readonly property bool counting: popup && !leaving && !flung && expireMs > 0 && !Notifs.held && !Notifs.away && Screens.present(screen) && Notifs.fullscreenRankOk(item)
    property double expirySince: 0
    function timeLeft() {
        return expiry.running ? Math.max(1, remaining - Math.max(0, Date.now() - expirySince)) : remaining;
    }
    function syncExpiry() {
        if (!counting) {
            const left = timeLeft();
            expiry.stop();
            remaining = left;
            return;
        }
        remaining = Math.max(remaining, Math.min(expireMs, Theme.toastLingerMs));
        expirySince = Date.now();
        expiry.interval = Math.max(1, remaining);
        expiry.restart();
    }
    onCountingChanged: syncExpiry()
    readonly property Timer expiry: Timer {
        onTriggered: if (item.counting) item.leaving = true
    }

    readonly property Connections live: Connections {
        target: item.notification
        function onSummaryChanged() { item.refresh(); }
        function onBodyChanged() { item.refresh(); }
        function onImageChanged() { item.refresh(); }
        function onActionsChanged() { item.refresh(); }
        function onHintsChanged() { if (item.notification) item.part = Tidy.partOf(item.notification.hints); }
        function onClosed(reason) {
            item.notification = null;
            // The app took it back: it was read or answered there, so it
            // leaves the center as well as the screen.
            if (reason === NotificationCloseReason.CloseRequested) {
                Notifs.unhold(item);           // cleared and waiting on Undo: not any more
                item.discard = true;
                if (item.call) Notifs.hangUp(item);
                if (item.popup) item.leaving = true;
                else Qt.callLater(() => Notifs.remove(item));
            }
        }
    }

    function apply(n, a) {
        rev += 1;
        nid = n.id;
        app = a.app || "";
        title = a.title || "";
        body = a.body || "";
        part = Tidy.partOf(n.hints);
        status = a.status || "";
        statusGlyph = a.statusGlyph || "";
        statusTone = a.statusTone || "";
        icon = a.icon || "";
        savedIcon = NotifAdapters.lastingIcon(n, a.icon || "");
        groupKey = a.groupKey || "";
        focusClass = a.focusClass || "";
        jump = a.jump || "";
        event = a.event || "";
        agentState = a.agentState || "";
        agentTool = !!a.agentTool;
        url = a.url || "";
        file = a.file || "";
        full = a.full || "";
        thread = a.thread || "";
        quiet = !!a.quiet;
        feed = !!a.feed;
        bulk = !!a.bulk;
        island = !!a.island;
        category = String((n.hints && n.hints.category) || "");
        call = Calls.ringing({ app: app, desktopEntry: n.desktopEntry, title: title, body: body, category: category });
        category = call ? "call.incoming" : String(a.category || category);
        urgency = n.urgency;
        severity = call ? "normal" : a.severity;
        hasDefault = n.actions.some(x => x.identifier === "default") || !!a.clickArgv;
        actions = n.actions.filter(x => x.identifier !== "default" && x.text && !(jump && x.identifier === "jump"))
                           .map(x => ({ id: x.identifier, text: x.text }))
                           .concat(a.extraActions || []);
        replyable = n.hasInlineReply || n.actions.some(x => x.identifier === "inline-reply");
        if (!quiet && Triage.kindOf(item) === "quiet") quiet = true;
        // Critical stays until dealt with; warnings get time to be read;
        // low-priority ones get out of the way sooner.
        expireMs = call ? Calls.CALL_MS : severity === "critical" || (Triage.waitsForYou(item) && (event !== "" || actions.length > 0)) ? 0
                 : n.expireTimeout > 0 ? Math.max(3000, n.expireTimeout)
                 : Notifs.otpOf(item) !== "" ? 12000
                 : severity === "warning" ? 9000
                 : severity === "low" ? 3500 : 5500;
        remaining = expireMs;
        syncExpiry();
    }

    function letGo() {
        const n = notification;
        if (!n) return;
        icon = savedIcon;
        notification = null;
        n.expire();
    }

    readonly property bool running: part >= 0 && part < 1
    function refresh() {
        if (!notification) return;
        const was = { title: title, body: body };
        const rang = !!call;
        apply(notification, NotifAdapters.adapt(notification));
        if (rang && !call) Notifs.hangUp(item);
        if (Tidy.changeOf(was, item, running) !== "news") return;
        time = Date.now();
        seen = false;
        Notifs.returned(item);
    }

    // A newer notification with the same group key: take its content, keep
    // this card where it is, and restart its clock.
    function absorb(n, a) {
        const old = notification, was = { title: title, body: body };
        notification = n;
        apply(n, a);
        time = Date.now();
        seen = false;
        if (Tidy.changeOf(was, item, running) !== "quiet") {
            count += 1;
            bumps += 1;
        }
        if (old && old !== n) old.dismiss();
    }

    function toJson() {
        return Object.assign({ nid, time, app, title, body, status, statusGlyph, statusTone, icon: savedIcon || icon, groupKey, focusClass, jump, event, agentState, url, full, thread, quiet, bulk, urgency, severity, count, snoozedUntil, feed, replyable, seen },
                             file ? { file, actions } : {});
    }
}
