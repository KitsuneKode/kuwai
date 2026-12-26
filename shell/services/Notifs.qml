// kuwai's notification server (org.freedesktop.Notifications). Replaces
// dunst while kuwai runs; bin/kuwai-shell hands the bus name over, and if
// this process dies D-Bus activation brings dunst back as the fallback.
//
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Notifications
import qs.config
import "gamePolicy.mjs" as Games
import "otp.mjs" as Otp
import "mailReply.mjs" as MailReply
import "calls.mjs" as Calls
import "notifUndo.mjs" as Undo
import "notifTidy.mjs" as Tidy
import "notifTriage.mjs" as Triage
import "notifMarkup.mjs" as Markup
import "notifReadable.mjs" as Readable
import "notifPrivacy.mjs" as Privacy
import "links.mjs" as Links
import "notchKeys.mjs" as NK
import "cardDeferral.mjs" as Defer

Singleton {
    property real copyAskedAt: 0
    property real lastShotAt: 0
    property real muxAt: 0
    Timer {
        id: copyFallback
        interval: 1200
        onTriggered: if (Clipboard.copiedAt < root.copyAskedAt - 300)
            Moments.show({ kind: "copied", glyph: "\u{f018f}", label: "Copied", value: "", ring: -1, tone: Theme.textPrimary }, 1400)
    }
    id: root

    property var items: []                    // newest first (NotifItem)
    readonly property var popups: items.filter(i => i.popup && (!GameSession.playing || gameAllows(i)))
    property bool dnd: false
    // Screen share / automation: mutes toasts without persisting Focus (saved dnd).
    property bool dndMute: false
    property bool shareKnown: false
    property int shareSyncTries: 0
    readonly property bool muted: root.dnd || root.dndMute || Caffeine.presenting
    readonly property string dndNote: !dnd ? "Off" : quiet.own ? "Until " + Settings.quietUntil : "On"
    QuietHours { id: quiet; notifs: root }
    Connections {
        target: SessionState
        function syncShare() {
            const sharing = SessionState.values.sharing;
            if (sharing === "0" || sharing === "1") root.dndMute = sharing === "1";
            root.shareKnown = sharing === "0" || sharing === "1";
        }
        function onValuesChanged() { syncShare(); }
        Component.onCompleted: syncShare()
    }
    function requestShareState() {
        root.shareSyncTries++;
        Hyprland.dispatch("kuwai.privacy_resync()");
    }
    function clearSharing() {
        Hyprland.dispatch("kuwai.privacy_clear(true)");
    }
    Timer {
        interval: [1000, 2000, 4000, 8000, 15000, 30000][Math.min(5, root.shareSyncTries)]
        repeat: true
        running: !root.shareKnown
        onTriggered: root.requestShareState()
    }
    // Toasts beyond the visible three wait (hidden) behind the stack, as in
    // Sonner; this only bounds how many can pile up.
    readonly property int maxPopups: 8
    readonly property int maxItems: 200

    // Set by the toast stack while it's expanded or being touched: every
    // toast's clock pauses (and resumes where it was).
    property bool held: false
    property bool toastsPinned: false

    // A new notification came in, shown or held: the lock's island hears it.
    signal arrived(var item)

    // The front toast as Popups last laid it out ({ screen, height } or
    // null): where the center morphs out of when it opens over the stack.
    property var frontToast: null

    // Notification center
    property bool centerOpen: false
    property string centerTab: "notifications"     // notifications | agents | sound | controls
    readonly property bool listOpen: centerOpen && centerTab === "notifications"
    onListOpenChanged: {
        if (!listOpen) { markSeen(); return; }
        peekQueue = [];
        peek = null;
    }
    property real closedAt: 0
    property string centerVia: "key"                // what opened/closed it: key | pointer
    property string centerModule: ""
    function openControls(module, via, screenName) { centerCtl.openControls(module, via, screenName); }
    property real lastSeen: 0
    function isRead(i) { return i.time <= lastSeen || !!i.seen || (!!i.event && Kittymux.answered(i.event)); }
    readonly property int unread: items.filter(i => !isRead(i)).length
    // Bell badge: still in the center until dismissed (not cleared by opening the panel).
    readonly property int inbox: items.filter(i => !i.discard && !i.seen).length
    // Missed and worth acting on: unread, not on screen any more, and either
    // urgent (critical / a warning) or carrying something to do (an action).
    // The island keeps a dot for them and lists them, with their buttons, when
    // you hover its bell. Newest first.
    function urgent(i) { return !!i && (i.severity === "critical" || i.urgency === NotificationUrgency.Critical); }
    function notable(i) {
        return !!i && !isRead(i) && !i.discard && !i.quiet
            && (urgent(i) || i.severity === "warning" || Triage.waitsForYou(i) || i.hasDefault || (i.actions && i.actions.length > 0));
    }
    readonly property var missed: items.filter(i => notable(i) && !i.popup && !(Settings.bar === "island" && Triage.isAgent(i)))
        .sort((a, b) => b.time - a.time)
    // Of those, the ones a hidden island stays out for (IslandBar.outNow).
    readonly property bool missedUrgent: missed.some(i => i.severity === "critical" || i.urgency === NotificationUrgency.Critical)

    readonly property string bellBadge: inbox <= 0 ? "" : (inbox > 9 ? "9+" : String(inbox))
    readonly property color bellBadgeTone: missed.some(i => i.severity === "critical") ? Theme.critical
        : missed.some(i => i.severity === "warning") ? Theme.orange : Theme.accent
    readonly property string bellTip: !shareKnown ? "Screen-sharing state unconfirmed · previews held"
        : dnd ? (quiet.own ? "Quiet hours until " + Settings.quietUntil : "Do Not Disturb") + " · notifications held"
        : dndMute ? "Sharing your screen · notifications held"
        : Caffeine.presenting ? "Presenting · notifications held"
        : inbox === 0 ? "Notifications"
        : (inbox > 9 ? "9+ in center" : inbox === 1 ? "1 in center" : inbox + " in center")

    readonly property string stateDir: Paths.stateHome + "/kuwai"
    property bool loaded: false
    property var carried: []            // reload-carried notifications waiting for the history
    onLoadedChanged: if (loaded && carried.length) {
        for (const n of carried) attachCarried(n);
        carried = [];
    }

    NotificationServer {
        id: server
        keepOnReload: true
        persistenceSupported: true
        actionsSupported: true
        inlineReplySupported: true
        bodyMarkupSupported: true
        imageSupported: true
        onNotification: n => root.receive(n)
    }

    function attachCarried(n) {
        const known = items.concat(snoozed).find(i => i.nid === n.id);
        if (!known) n.dismiss();
        else if (!known.notification) known.notification = n;
        else if (known.notification !== n) n.dismiss();
    }

    function receive(n) {
        n.tracked = true;
        if (n.lastGeneration) {
            // Before the history is read, hold it: it was dropped, and its
            // row came back dead (Reply, Archive, Mark as Read did nothing).
            if (!loaded) { carried.push(n); return; }
            attachCarried(n);
            return;
        }
        const a = NotifAdapters.adapt(n); if (AgentPrefs.mutes(n, a)) { n.dismiss(); return; }
        if (a.shot) { lastShotAt = Date.now(); copyFallback.stop(); }
        if (a.silent) {
            // The clipboard pill says it, with what was copied (a thumbnail,
            // the text): one "Copied", not a bare one here and that one too.
            // Only if the clipboard didn't change (the same thing again) is
            // it said here.
            if (a.copied) { copyAskedAt = Date.now(); copyFallback.restart(); }
            n.dismiss();
            return;
        }
        if (CommandDone.saysIt && Triage.kittyCommandDone({ app: n.appName, summary: n.summary, body: n.body })) { n.dismiss(); return; }
        const top = Hyprland.activeToplevel;
        const focused = top ? { appId: top.wayland ? String(top.wayland.appId || "") : "", class: top.lastIpcObject ? String(top.lastIpcObject["class"] || "") : "", title: String(top.title || "") } : null;
        if (Games.steamTwin(items, n, Date.now())) { n.dismiss(); return; }
        const verdict = Triage.triage({ app: n.appName, summary: n.summary, body: n.body, urgency: n.urgency, transient: n.transient,
                                        desktopEntry: n.desktopEntry, hints: n.hints, actions: (n.actions || []).map(x => ({ identifier: x.identifier })) }, focused);
        if (verdict === "drop") { n.dismiss(); return; }
        const echo = Kittymux.available ? Triage.agentEcho({ app: n.appName, summary: n.summary, body: n.body, desktopEntry: n.desktopEntry }) : "";
        if (echo && Triage.echoVerdict(echo, Date.now(), muxAt) === "drop") { n.dismiss(); return; }
        if (a.jump) {
            muxAt = Date.now();
            for (const e of Triage.heldEchoes(items, muxAt)) remove(e);
        }
        const fleeting = !!n.transient || verdict === "toast";
        if (!fleeting && NotifAdapters.mergeWebCopy(items, n, a)) { save(); return; }
        const near = a.groupKey ? items.find(i => i.groupKey === a.groupKey && !i.leaving && (i.popup || (!!a.jump && !i.discard))) : null;
        const twin = near && !(fleeting && !near.fleeting) ? near : null;
        if (twin) {
            twin.fleeting = fleeting;
            twin.absorb(n, a);
            save();
            return;
        }
        const item = itemComp.createObject(root, { notification: n });
        item.apply(n, a);
        if (echo) { item.echo = echo; item.quiet = true; }
        if (agentDone(item)) {
            deliver(item, a.calm);
            n.dismiss();
            retire.later(item);
            return;
        }
        // A kitty pane in front of you (its sudo prompt, an agent done there):
        // into the list, no toast, no notch, no missed dot.
        if (item.jump && Kittymux.onScreen(item.jump)) {
            if (item.agentState === "done") { n.dismiss(); item.destroy(); return; }
            item.quiet = true;
        }
        // While the center is open the new one just lands in its list; so
        // does a quiet one (a bot's pull request, say).
        item.popup = toastsFor(item);
        item.fleeting = fleeting;
        if (fleeting && !item.popup && !Triage.tellsAnyway(item, { away: away, calm: !!a.calm, place: placeOf(item) })) { n.dismiss(); item.destroy(); return; }
        // One app, one toast: a burst (14 meeting reminders) replaces its own
        // toast on screen instead of pushing everyone else's off. The earlier
        // ones stay in the history; the toast counts them (+13).
        const prev = item.popup ? toastCtl.supersede(item) : [];
        items = [item, ...items];
        toastCtl.replace(prev);
        for (const r of Tidy.repeats(items, item)) remove(r);
        // Sound only where it earns its place: critical alerts (they also
        // break through do-not-disturb), unless the sender asked for silence.
        if ((!GameSession.playing || gameAllows(item)) && item.severity === "critical" && !(n.hints && n.hints["suppress-sound"])) alertSound.running = true;

        deliver(item, a.calm);
        // Too many on screen: the oldest steps out.
        toastCtl.bound();
        trim();
        save();
    }

    function gameAllows(i) { return Games.gameInterrupt(i, GameSession.allowed, muted); }
    function rank(i) { return Triage.rankOf(i); }
    readonly property bool fullscreenNow: Island.filmWs(Hyprland.focusedWorkspace)
    function fullscreenRankOk(i, fullscreen = fullscreenNow) { return GameSession.playing ? gameAllows(i) : !fullscreen || Triage.fullscreenAllows(Settings.notifFullscreen, rank(i), muted); }
    function fullscreenLevelOk(level, fullscreen) { return !fullscreen || Triage.fullscreenAllows(Settings.notifFullscreen, Triage.levelRank(level), muted); }
    function fullscreenCardOk(card, fullscreen) { return !fullscreen || Triage.fullscreenAllows(Settings.notifFullscreen, Triage.cardRank(card), muted); }
    readonly property bool islandCovered: Assistant.open || Island.panel !== "" || Island.spread || Clipboard.open
    function placeOf(i) {
        if (GameSession.playing) return !centerOpen && gameAllows(i) ? "side" : "centre";
        return Triage.placeFor(i, { bar: Settings.bar, fullscreen: fullscreenNow, fullscreenMode: Settings.notifFullscreen, muted: muted,
                                    centerOpen: listOpen, covered: islandCovered, agentsOpen: Island.panel === "agents" });
    }
    function interrupts(i) { const p = placeOf(i); return p === "notch" || p === "side"; }
    function islandFor(i) { return !Triage.isAgent(i) && placeOf(i) === "notch"; }
    function agentDone(i) { return Triage.kindOf(i) === "agent-done"; }
    function toastsFor(i) {
        if (away) return false;
        const p = placeOf(i);
        return p === "side" || (p === "notch" && Settings.notifSurface === "both" && !fullscreenNow && !Triage.isAgent(i));
    }
    function deliver(item, calm) {
        if (!item.popup || Settings.notifSurface === "both") {
            const onIsland = Settings.bar === "island" && !Settings.islandTucked;
            const place = placeOf(item);
            if (item.app === "T3 Code") {
                if (onIsland && (place === "notch" || place === "none")) Moments.agentNote(item);
            } else if (item.jump) {
                if (onIsland && (place === "notch" || place === "none")) Moments.kittyNote(item);
            } else if (!calm && islandFor(item)) {
                showPeek(item);
            } else if (!calm && onIsland && place === "notch" && Triage.isAgent(item) && item.app !== "Assistant") {
                showPeek(item);
            }
        }
        arrived(item);
    }

    // ── Privacy: hide message bodies for chat/mail apps (title = who) ─────
    // Private chats, matched on the app's name only (a GitHub title that says
    // "mail" is not a chat). Gmail and GitHub are previews you asked for.
    readonly property var sensitiveApps: Privacy.chatApps
    // Sharing the screen: every body is private, even when opened.
    readonly property bool sharing: !shareKnown || dndMute
    // Sharing comes before urgency (review 2026-11-10, finding 04): a critical
    // message still arrives (its title, the island grows for it), but its body
    // is not in the capture. Outside a share, warnings and critical ones show.
    function privacyFor(place) { return { sharing: sharing, sealed: place === "lock" && Saver.firstLock, place: place, mode: Settings.notifPrivacy, privateSenders: Settings.notifPrivateSenders }; }
    function bodyRedacted(item) { return Privacy.hidden(item, privacyFor("desktop")); }
    function lockHidden(item) { return Privacy.hidden(item, privacyFor("lock")); }
    function senderOf(item) { return item ? String(sensitiveApps.test(String(item.app || "")) ? item.title || item.app : item.app || "") : ""; }
    function isPrivateSender(item) { return !!item && Privacy.fromPrivateSender(item, Settings.notifPrivateSenders); }
    function togglePrivate(item) { Settings.set("notifPrivateSenders", Privacy.toggleSender(Settings.notifPrivateSenders, senderOf(item))); }
    // reveal: the person opened it on purpose (expanded, selected, the bell
    // list). That shows a chat's body too, unless the screen is being shared.
    function bodyHidden(item, reveal) { return bodyRedacted(item) && (!reveal || sharing); }
    function titleForDisplay(item) {
        const title = item?.title || "";
        if (!title) return "";
        if (isCode(item) && codeShaped(title)) return "Verification code";
        return title;
    }
    function bodyForDisplay(item, reveal) {
        if (!item) return "";
        if (bodyHidden(item, reveal))
            return sharing ? "Hidden while sharing your screen" : "Message hidden · open to read";
        return Tidy.preview(item.body).replace(/\s+/g, " ");
    }
    // The reading view (expanded peek, a selected row): the whole message
    // when the sender sent it, paragraphs kept; else the body.
    function fullForDisplay(item) {
        if (!item) return "";
        if (bodyHidden(item, true)) return bodyForDisplay(item, true);
        return Tidy.preview(readable(String(item.full || item.body || "")));
    }
    function decodeEntities(t) { return Readable.decodeEntities(t); }
    function styledSafe(t) { return Markup.styledSafe(t); }
    function plainStyled(t) { return Markup.plainStyled(t); }
    function readable(t) { return Readable.readable(t); }

    property var peek: null
    function activateLatest() {
        if (root.peek) { const p = root.peek; root.dropPeek(); root.openOrRead(p, "key"); return true; }
        const top = root.popups.find(i => !i.leaving);
        return !!top && (root.openOrRead(top, "key"), true);
    }
    // The screen it came up on: it stays there while it shows (it jumped
    // to the other monitor mid-read when focus moved).
    property string peekOn: ""
    property var peekQueue: []
    property bool peekHeld: false
    property bool peekExpanded: false
    // After openInCenter: NotificationsView selects this row (and optional reply).
    property var centerFocusItem: null
    property bool centerFocusReply: false
    property string centerMorphFrom: ""          // "" | "peek" | "toast"
    property var centerMorphFromRect: null
    onPeekChanged: {
        peekExpanded = false; peekFor.interval = peekMs();
        Qt.callLater(endFleeting);
        if (!peek) peekOn = ""; else if (!peekOn || !Screens.present(peekOn)) peekOn = Screens.focusedName;
    }
    readonly property bool peekObscured: Defer.obscured({ authShowing: Island.authShowing, panelOpen: islandCovered || Alerts.showing, centerOpen: centerOpen, away: away })
    readonly property bool peekShowing: peek !== null && !peekObscured && !peekWaits && fullscreenRankOk(peek)
    readonly property bool peekAhead: peek !== null && !peek.discard && !peekWaits && !away && fullscreenRankOk(peek) && Triage.offersNow(peek)
    property real peekAwayAt: 0
    property real awaySince: 0
    onAwayChanged: {
        awaySince = away ? Date.now() : 0;
        if (away && peekAwayAt <= 0) peekAwayAt = Date.now();
        if (away) { toastsPinned = false; for (const i of popups.slice()) left(i); }
    }
    readonly property bool awayNews: away && awaySince > 0 && items.some(i => i.time >= awaySince && notable(i))
    readonly property bool peekPaused: peekHeld || peekObscured
    readonly property int peekLine: peekObscured ? Defer.MAX_HELD - 1 : 2
    function peekEntry(i) { return Defer.entry(String(i.nid), Defer.classOfPeek({ critical: i.severity === "critical" || !!i.call }, isCode(i)), i.time || Date.now(), 5000, i, !!i.call); }
    function peekMs() { return peek && peek.call ? Calls.ringLeft(peek.time, Date.now()) : 5000; }
    onPeekObscuredChanged: {
        if (peekObscured) { peekFor.stop(); return; }
        const at = Defer.judgedAt(Date.now(), peekAwayAt);
        peekAwayAt = 0;
        if (!peek) return;
        const r = Defer.resume(peekEntry(peek), peekQueue.filter(i => !i.discard && !i.leaving).map(peekEntry), at, 2);
        peekQueue = r.rest.map(e => e.payload);
        peek = r.show ? r.show.payload : null;
        if (!peek) return;
        peekFor.interval = peek.call ? peekMs() : Defer.dwell(peekFor.interval);
        if (!peekPaused) peekFor.restart();
    }
    function showPeek(item) {
        if (!peek) { peek = item; if (!peekPaused) peekFor.restart(); return; }
        if (rank(item) < rank(peek) || (item.call && !peek.call && rank(peek) > 0)) {               // more urgent: it goes first
            peekQueue = [peek, ...peekQueue].slice(0, peekLine);
            peek = item;
            if (!peekPaused) peekFor.restart();
            return;
        }
        if (peekQueue.length < peekLine) {
            peekQueue = [...peekQueue, item].sort((a, b) => rank(a) - rank(b) || b.time - a.time);
            return;
        }
        // The line is full: a toast instead, so nothing is lost or late.
        if (!item.popup && !away && interrupts(item)) item.popup = true;
    }
    function nextPeek() {
        const q = peekQueue.filter(i => !i.discard && !i.leaving);
        peek = q.length ? q[0] : null;
        peekQueue = q.slice(1);
        if (peek && !peekPaused) peekFor.restart();
    }
    function endFleeting() {
        for (const i of items.filter(i => i.fleeting && !i.discard && !i.popup && peek !== i && reading !== i && peekQueue.indexOf(i) < 0)) dismiss(i);
    }
    function dropPeek() { peekExpanded = false; peekFor.interval = 5000; nextPeek(); }
    function hangUp(item) { peekQueue = peekQueue.filter(i => i !== item); if (peek === item) dropPeek(); if (item.popup) item.leaving = true; }
    function dismissPeekItem(item) { putAway(item || peek); }
    NotifsToast { id: toastCtl; notifs: root }
    function putAway(item) { toastCtl.putAway(item); }
    function putAllAway(list) { toastCtl.putAllAway(list); }
    function sendOff(list) { toastCtl.sendOff(list); }
    function returned(item) { toastCtl.returned(item); }
    function drop(item) { toastCtl.drop(item); }
    onPeekHeldChanged: if (peekHeld) peekFor.stop(); else if (peek && !peekObscured) peekFor.restart()
    Timer { id: peekFor; interval: 5000; onTriggered: if (!root.peekPaused && !root.peekWaits) root.nextPeek() }
    readonly property bool peekWaits: !!peek && (Moments.cardFirst || rank(peek) > 0 && peek !== DictationLive.keptPeek && (DictationLive.live || DictationLive.writing))
    onPeekWaitsChanged: if (!peekWaits && peek && !peekPaused) peekFor.restart()

    // Read it in the island: the Read & Reply panel (modules/island/
    // ReadPanel), with the keyboard, so you can answer right there. (It used
    // to expand the floating peek, which can't take typing.)
    property var reading: null

    function otpOf(item) { return Otp.otpOf(item); }
    function otpLikely(item) { return Otp.otpLikely(item); }
    function codeShaped(text) { return Otp.codeShaped(text); }
    // "482913" → "482 913"; "12345678" → "1234 5678".
    function spacedCode(c) {
        if (c.length === 6) return c.slice(0, 3) + " " + c.slice(3);
        if (c.length === 8) return c.slice(0, 4) + " " + c.slice(4);
        return c;
    }
    function copyCode(item) {
        if (!item || sharing || Saver.sessionAway) return;
        const c = otpOf(item);
        if (!c) return;
        Clipboard.run(["copy-temporary"], c);
        Moments.show({ kind: "copied", glyph: "\u{f018f}", label: "Code copied", value: "For 1 minute", ring: -1, tone: Theme.textPrimary }, 1600);
        const n = item.notification;
        const rd = n ? n.actions.find(x => x.identifier === "read") : null;
        if (rd) rd.invoke();
        dismiss(item);
    }
    function readInIsland(item, via) {
        if (!item) return;
        if (centerOpen && !Island.hostsCenter) setCenter(false, "pointer");
        if (peek === item) dropPeek();
        if (item.popup && !item.leaving) item.leaving = true;
        reading = item;
        Island.open("read", Screens.focusedName, via || "pointer", "island");
    }
    function openable(item) {
        const n = item ? item.notification : null;
        const live = !!n;
        return !item ? null : { jump: item.jump, file: item.file, url: item.url, focusClass: item.focusClass, hasDefault: live && (item.hasDefault || n.actions.length === 1),
                                actions: live ? item.actions || [] : [], critical: item.severity === "critical", otp: sharing || Saver.sessionAway ? "" : otpOf(item) };
    }
    function jumpable(item) { return NK.jumpable(openable(item)); }
    function primaryOf(item) { return NK.primaryOf(openable(item)); }
    function primaryLabel(item) { return NK.primaryLabel(primaryOf(item), item ? item.actions || [] : []); }
    function openOrRead(item, via) {
        if (!item) return;
        if (jumpable(item)) activate(item);
        else readInIsland(item, via);
    }
    function runPrimary(item, via) {
        const p = primaryOf(item);
        if (p.kind === "otp") copyCode(item);
        else if (p.kind === "action") invokeAction(item, p.id);
        else openOrRead(item, via);
    }
    function openOrPreview(item, preview) {
        if (!item) return;
        if (NK.centerEnter(openable(item), preview) === "open") openItem(item);
        else readInIsland(item, "key");
    }
    function copyItem(item) {
        if (!item) return;
        if (!sharing && !Saver.sessionAway && otpOf(item)) { copyCode(item); return; }
        const t = [String(item.title || ""), bodyHidden(item, true) ? "" : readable(String(item.full || item.body || "")).trim()].filter(x => x).join("\n");
        if (!t) return;
        Clipboard.run(["copy-temporary"], t);
        Moments.show({ kind: "copied", glyph: "copy", label: "Copied", value: "For 1 minute", ring: -1, tone: Theme.textPrimary }, 1400);
    }
    function snoozeHour(item) {
        if (!item) return;
        const first = snoozeChoices()[0];
        if (peek === item) dropPeek();
        if (!snooze(item, first.until)) return;
        Moments.show({ kind: "note", glyph: "clock", label: "Snoozed", value: first.label, ring: -1, tone: Theme.textPrimary }, 1400);
    }
    function expandPeek() {
        if (!peek || peek.call) return;
        peekExpanded = true;
        peekFor.interval = 12000;
        if (!peekPaused) peekFor.restart();
    }

    // Focus (dnd) and sharing (dndMute) are separate reasons to hold
    // notifications, each with its own owner: ending Focus must not lift the
    // mute and redaction a screen share put on. Only the share's end does
    // (automation.lua → `kuwai notifs mute-off`).
    function toggleUserDnd() {
        dnd = !dnd;
    }

    // Island peek → notification center: select the row; Reply opens the inline field.
    function openInCenter(item, reply, screenName) {
        if (!item) return;
        centerFocusItem = item;
        centerFocusReply = !!reply;
        const morphPeek = peek === item;
        const morphH = morphPeek && peekExpanded ? 172 : 76;
        if (morphPeek) {
            centerMorphFrom = "peek";
            centerMorphFromRect = { w: 460, h: morphH, r: morphH > 100 ? 28 : 38 };
            nextPeek();
        } else {
            centerMorphFrom = "";
            centerMorphFromRect = null;
        }
        peekExpanded = false;
        peekFor.interval = 5000;
        const go = s => {
            centerTab = "notifications";
            if (centerOpen && centerScreen !== s) {
                centerScreen = s;
                setCenter(false, "pointer");
                Qt.callLater(() => setCenter(true, "pointer"));
                return;
            }
            if (!centerOpen) {
                centerScreen = s;
                setCenter(true, "pointer");
            }
        };
        if (screenName) go(screenName);
        else Screens.refresh(go);
    }

    function takeCenterFocus() {
        const out = { item: centerFocusItem, reply: centerFocusReply };
        centerFocusItem = null;
        centerFocusReply = false;
        return out.item ? out : null;
    }

    // ── Card interactions ────────────────────────────────────────────────
    // A notification you act on is handled: like macOS, it leaves the history
    // as well as the screen (click, an action button, opening it from the
    // center). Ones the app withdraws go too (NotifItem: read in the app).
    // Seen ones that nobody touched clear after Settings.notifKeepSeenHours.
    //
    // Click: run the app's default action (or its only one) and bring its
    // window forward.
    function activate(item) {
        const focusClass = item.focusClass;
        item.discard = true;
        item.leaving = true;
        if (item.jump) { jumpTo(item); return; }
        const acted = invokeDefault(item);
        if (!acted) {
            if (item.url) openUrl(item);
            else if (focusClass) { wakeApp(focusClass); return; }
        }
        if (focusClass) focusDelay.focus(focusClass);
    }
    function wakeApp(cls) {
        if (!cls) return;
        const entry = DesktopEntries.byId(cls);
        if (entry) Apps.launch(entry);
        else focusDelay.focus(cls);
    }
    function openFile(item, id) {
        const f = Links.savedFile(item.file);
        if (!f) return false;
        if (id === "reveal") Apps.run([Paths.bin + "/kuwai-reveal", f]);
        else Apps.open(f);
        return true;
    }
    function invokeDefault(item) {
        const n = item.notification;
        if (Crashes.isAlert(n)) { Crashes.act(n, "default"); return true; }
        if (openFile(item, "open")) return true;
        // A feed card (bin/kuwai-feeds) with a link: the shell opens the link
        // itself and asks the feed only to mark it read. Its "Open" lived in
        // the feed's memory, so after the feed restarted a click opened nothing.
        if (item.feed && item.url) {
            const rd = n ? n.actions.find(x => x.identifier === "read") : null;
            if (rd) rd.invoke();
            return false;          // → openUrl
        }
        const argv = Platform.omarchy && n ? Omarchy.clickArgv(n.hints) : null;
        if (argv) { Apps.run(argv); return true; }
        const act = n ? (n.actions.find(x => x.identifier === "default") || (n.actions.length === 1 ? n.actions[0] : null)) : null;
        if (act) act.invoke();
        return !!act;
    }
    // Its sender gone (a restart since), a link still opens (bin/kuwai-feeds).
    function openUrl(item) {
        // Web and mail links only, and never with a newline or NUL smuggled in.
        const u = Links.webLink(item.url);
        if (!u || /[\s\0]/.test(u)) return;
        Apps.open(u);
    }

    // A kittymux agent pane: kitty focuses it (and its tab), then exactly its
    // OS window (kittymux_wmfocus). The notification's own helper would do
    // the same, but only while it lives (30s); this works from history.
    function jumpTo(item) {
        const [pid, w] = item.jump.split(":");
        const p = jumper.createObject(root, { command: [Kittymux.muxBin(), "act", JSON.stringify({ op: "jump", pid: Number(pid), w: w })] });
        p.running = true;
        if (item.notification) item.notification.dismiss();     // its helper exits without acting
    }
    Component { id: jumper; Process { onExited: destroy() } }

    function invokeAction(item, id) {
        const n = item.notification;
        item.discard = true;
        if (item.popup) item.leaving = true;
        else forget.later(item);
        if (Crashes.isAlert(n)) { Crashes.act(n, id); return; }
        if (n && n.hints && n.hints["x-kuwai-agent-limit"] === "1") {
            if (id === "default") Island.open("agents", Screens.focusedName, "pointer");
            return;
        }
        if ((id === "open" || id === "reveal") && openFile(item, id)) return;
        const argv = Platform.omarchy && n ? Omarchy.actionArgv(n.hints, id) : null;
        if (argv) { Apps.run(argv); return; }
        const act = n ? n.actions.find(x => x.identifier === id) : null;
        if (act) act.invoke();
    }

    // Reply from the notification (apps that offer it: chat apps). Sent
    // through the app, then the notification is handled, like an action.
    function canReply(item) { return !!item && !!item.notification && item.notification.hasInlineReply; }
    function everyoneOf(item) {
        const n = canReply(item) && item.feed ? item.notification : null;
        return n && n.hints ? MailReply.everyone(n.hints["x-kuwai-reply-all"]) : null;
    }
    function replyPeople(item) { return MailReply.peopleLine(everyoneOf(item), bodyHidden(item, true)); }
    function reply(item, text, all) {
        const n = item.notification;
        if (!n || !n.hasInlineReply || !String(text || "").trim()) return;
        n.sendInlineReply(MailReply.wire(all ? everyoneOf(item) : null, String(text)));
        item.discard = true;
        if (item.popup) item.leaving = true;
        else forget.later(item);
    }

    property var snoozed: []
    NotifsHold { id: holdCtl; notifs: root }
    function snooze(item, until) { return holdCtl.snooze(item, until); }
    function wake(item) { holdCtl.wake(item); }
    function snoozeChoices() { return holdCtl.snoozeChoices(); }

    function dismiss(item) {
        item.discard = true;
        if (item.notification) item.notification.dismiss();
        if (item.popup) item.leaving = true;
        else Qt.callLater(() => { if (items.indexOf(item) >= 0) left(item); });
    }

    // Swiped or ×'d from a list (the notch's, the center's): gone from the
    // center; one on screen leaves too. A kittymux pane's "needs you" is
    // answered with it, so the notch and kittymux's inbox agree. `surface`
    // ("center" | "island"): that list offers Undo (see clear()).
    function discard(item, surface) {
        if (!item) return;
        if (item.event && !Kittymux.answered(item.event)) Kittymux.ack(item.event);
        clear([item], surface);
    }
    // Called by the card when its exit animation has finished.
    function left(item) {
        item.popup = false;
        item.leaving = false;
        item.flung = false;
        item.waiting = false;
        item.from = null;
        item.hovered = false;
        if (item.discard || item.fleeting) remove(item);
    }

    // Every notification from one app (the center's group "clear").
    function removeApp(app, surface) { clear(items.filter(x => x.app === app), surface); }
    function clearAll(surface) { clear(items.slice(), surface); }

    // ── Undo for clears (notifUndo.mjs, tests/shell/notif-undo.test.mjs) ──
    // A clear from a surface ("center", "island") is held for Theme.undoMs:
    // out of the list and out of the history file at once (a restart in the
    // window keeps the clear), but alive, its sender not yet told, so that
    // surface can say "Cleared N · Undo" (⌃Z there). Undo puts each back
    // where it stood, a toast only as its row; read/unread follows its time,
    // which is untouched. One-time codes are never held: a secret the person
    // just cleared isn't kept or shown again. Without a surface (scripts,
    // `kuwai notifs clear`) a clear ends at once, as before.
    property var undo: null
    readonly property string undoSurface: undo ? undo.surface : ""
    readonly property string undoLabel: Undo.label(undo)
    readonly property int undoCount: undo ? undo.held.length : 0
    function isCode(item) { return otpOf(item) !== "" || otpLikely(item); }
    function clear(gone, surface) { holdCtl.clear(gone, surface); }
    function undoClear() { return holdCtl.undoClear(); }
    function commitUndo() { holdCtl.commitUndo(); }
    function unhold(item) { holdCtl.unhold(item); }
    // End one for good: off the screen first if it's on it.
    function endNow(item) {
        if (!items.includes(item)) release(item);
        else if (item.popup) dismiss(item);
        else remove(item);
    }
    function release(item) {
        if (item.notification) item.notification.dismiss();
        item.destroy();
    }

    function markSeen() {
        lastSeen = Date.now();
        save();
    }

    // Open a notification from the center: its action if it's still live,
    // its app's window, and the center gets out of the way.
    function openItem(item) {
        if (!root.jumpable(item)) { readInIsland(item, "key"); return; }
        const focusClass = item.focusClass;
        if (item.jump) jumpTo(item);
        else {
            const acted = invokeDefault(item);
            if (!acted) {
                if (item.url) openUrl(item);
                else if (focusClass) { wakeApp(focusClass); setCenter(false); forget.later(item); return; }
            }
            if (focusClass) focusDelay.focus(focusClass);
        }
        setCenter(false);
        // Handled: out of the history once the center has folded away.
        forget.later(item);
    }
    Timer {
        id: retire
        property var queue: []
        function later(item) { queue = [...queue, item]; restart(); }
        interval: Theme.undoMs * 2
        onTriggered: { for (const i of queue) i.destroy(); queue = []; }
    }
    Timer {
        id: forget
        property var queue: []
        function later(item) { queue = [...queue, item]; restart(); }
        interval: 400
        onTriggered: { for (const i of queue) if (root.items.includes(i)) root.remove(i); queue = []; }
    }

    property string centerScreen: ""
    NotifsCenter { id: centerCtl; notifs: root }
    function toggleCenter(tab, via, screenName) { centerCtl.toggleCenter(tab, via, screenName); }
    function setCenter(open, via) { centerCtl.setCenter(open, via); }
    function centerBack() { centerCtl.centerBack(); }

    function remove(item) {
        items = items.filter(i => i !== item);
        if (snoozed.indexOf(item) >= 0) snoozed = snoozed.filter(i => i !== item);
        if (!Undo.isHeld(undo, item)) release(item);        // held for Undo: parked, not ended
        save();
    }

    // What is no longer news leaves on its own (notifTidy.mjs): seen ones after
    // notifKeepSeenHours, low ones an hour after seen, sudo prompts, T3 threads opened.
    Connections {
        target: Kittymux
        function onInboxChanged() {
            for (const i of root.items.filter(i => i.event && (i.popup ? Triage.waitsForYou(i) : Triage.authAsk(i)) && Kittymux.answered(i.event))) toastCtl.settle(i);
        }
    }
    function sweepSeen() {
        if (!loaded) return;
        for (const i of Tidy.expired(items, Date.now(), lastSeen, Settings.notifKeepSeenHours)) remove(i);
        for (const i of Tidy.olderTwins(items)) remove(i);
        settleT3();
    }
    function settleT3() {
        if (!loaded) return;
        for (const i of Tidy.t3Settled(items, T3Code, Date.now())) toastCtl.settle(i);
    }
    Connections { target: T3Code; function onRawItemsChanged() { root.settleT3(); } }
    readonly property bool away: Saver.sessionAway
    Timer { interval: 600000; running: root.loaded && !root.away; repeat: true; triggeredOnStart: true; onTriggered: root.sweepSeen() }

    // History: at most maxItems, and at most perApp from any one app, so a
    // noisy app can't push everyone else's out.
    readonly property int perApp: 50
    readonly property int liveMax: 24
    function trim() {
        const seen = {};
        const over = items.filter(i => !i.popup && (seen[i.app] = (seen[i.app] || 0) + 1) > perApp);
        const rest = items.filter(i => !over.includes(i));
        const extra = over.concat(rest.slice(maxItems).filter(i => !i.popup));
        if (extra.length) items = items.filter(i => !extra.includes(i));
        for (const i of extra) {
            if (i.notification) i.notification.dismiss();
            i.destroy();
        }
        for (const i of Tidy.pastLive(items, liveMax)) if (i !== peek && peekQueue.indexOf(i) < 0) i.letGo();
    }

    Process {
        id: alertSound
        command: ["pw-play", "--volume", "0.7", "/usr/share/sounds/freedesktop/stereo/dialog-warning.oga"]
    }

    // The app's own activation may lose the race for focus on Wayland, so
    // focus its window from here too, just after the action is delivered.
    Timer {
        id: focusDelay
        property string cls
        interval: 120
        function focus(c) { cls = c; restart(); }
        // The class comes from the sending app: keep app-ID characters only, so
        // nothing it contains can end the Lua string this is pasted into.
        onTriggered: {
            const safe = String(cls).replace(/[^A-Za-z0-9._-]/g, "");
            if (safe) Hyprland.dispatch(`hl.dsp.focus({window = [[class:^(${safe.replace(/\./g, "\\.")})$]]})`);
        }
    }

    // ── Persistence ──────────────────────────────────────────────────────
    Component.onCompleted: {
        mkdir.running = true;
        // A share may already be running (this shell restarted mid-share): the
        // compositor knows, and mutes us again (hypr/kuwai/automation.lua).
        root.requestShareState();
        // Desktop entries are scanned lazily on first access; start the scan
        // now so the first notification can already find its app's icon.
        void DesktopEntries.applications.values.length;
    }

    Process {
        id: mkdir
        command: ["sh", "-c", "mkdir -p -m 700 -- \"$1\" && chmod 700 -- \"$1\"", "sh", root.stateDir]
        onExited: store.path = root.stateDir + "/notifications.json"
    }

    FileView {
        id: store
        printErrors: false
        onLoaded: {
            let data = {};
            try { data = JSON.parse(text()); } catch (e) {}
            root.dnd = !!data.dnd;
            quiet.own = !!data.quiet;
            quiet.handled = data.quietFrom || 0;
            root.lastSeen = data.lastSeen || 0;
            // Older entries may hold an in-memory image handle from a past run.
            for (const h of data.history || []) {
                if (/^image:\/\/qsimage\/|\/tmp\//.test(h.icon || "")) h.icon = "";
                NotifAdapters.brandWebNotification(h);
            }
            let dropped = 0;
            const restored = (data.history || []).map(h => itemComp.createObject(root, h)).filter(i => {
                if (!Otp.secretForHistory(i) && !(i.severity !== "critical" && Triage.storedStatus({ app: i.app, title: i.title }))) return true;
                i.destroy();
                dropped++;
                return false;
            });
            if (dropped) Qt.callLater(root.save);
            root.items = [...root.items, ...restored.filter(i => !(i.snoozedUntil > 0))];
            root.snoozed = restored.filter(i => i.snoozedUntil > 0);
            root.loaded = true;
        }
        onLoadFailed: root.loaded = true
    }

    function save() {
        if (loaded) saveDelay.restart();
    }
    onDndChanged: save()

    Timer {
        id: saveDelay
        interval: 800
        onTriggered: store.setText(JSON.stringify({
            dnd: root.dnd, quiet: quiet.own, quietFrom: quiet.handled,
            lastSeen: root.lastSeen,
            history: Undo.persisted(root.items, root.snoozed, root.undo, i => Otp.secretForHistory(i)).map(i => i.toJson())
        }))
    }

    Component {
        id: itemComp
        NotifItem {}
    }
    function stageItems(list) { items = (list || []).map(h => itemComp.createObject(root, h)); }
    function stageRoute(list) {
        for (const h of list || []) {
            const echo = Triage.agentEcho({ app: h.app, summary: h.title, body: h.body });
            if (echo && Triage.echoVerdict(echo, Date.now(), muxAt) === "drop") continue;
            if (h.jump) {
                muxAt = Date.now();
                for (const e of Triage.heldEchoes(items, muxAt)) remove(e);
            }
            const item = itemComp.createObject(root, h);
            if (echo) { item.echo = echo; item.quiet = true; }
            if (agentDone(item)) { item.destroy(); continue; }
            item.popup = toastsFor(item);
            items = [item, ...items];
            if (islandFor(item)) showPeek(item);
        }
    }

    NotifsIpc { notifs: root }
}
