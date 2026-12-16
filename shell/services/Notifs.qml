// kuwai's notification server (org.freedesktop.Notifications). Replaces
// dunst while kuwai runs; bin/kuwai-shell hands the bus name over, and if
// this process dies D-Bus activation brings dunst back as the fallback.
//
// History, do-not-disturb and what's been seen persist in
// ~/.local/state/kuwai/notifications.json. Control it with `bin/kuwai notifs …`
// and `bin/kuwai center` (IPC targets "notifs" and "center").
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Notifications
import qs.config
// Quickshell watches QML files, not the JS modules they import: after
// changing otp.mjs, save a QML file too (or restart) or the old rule keeps
// running. Found 2026-11-17: two edits to otp.mjs, no reload.
import "otp.mjs" as Otp
import "notifUndo.mjs" as Undo
import "notifTidy.mjs" as Tidy
import "notifTriage.mjs" as Triage
import "notifMarkup.mjs" as Markup
import "notifPrivacy.mjs" as Privacy
import "links.mjs" as Links
import "panelToggle.mjs" as PanelToggle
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
    // Critical ones ride at the top of the stack; otherwise newest first.
    readonly property var popups: {
        const shown = items.filter(i => i.popup);
        return [...shown.filter(i => i.severity === "critical"), ...shown.filter(i => i.severity !== "critical")];
    }
    property bool dnd: false
    // Screen share / automation: mutes toasts without persisting Focus (saved dnd).
    property bool dndMute: false
    property bool shareKnown: false
    property int shareSyncTries: 0
    readonly property bool muted: root.dnd || root.dndMute || Caffeine.presenting
    Connections {
        target: SessionState
        function syncShare() {
            const sharing = SessionState.values.sharing;
            if (sharing === "0" || sharing === "1") {
                root.dndMute = sharing === "1";
                root.shareKnown = true;
            }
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
    property real closedAt: 0
    property string centerVia: "key"                // what opened/closed it: key | pointer
    property string centerModule: ""
    function openControls(module, via, screenName) {
        centerModule = module || "";
        const sameScreen = !screenName || screenName === (Island.hostsCenter ? Island.screen : centerScreen);
        if (centerOpen && centerTab === "controls" && sameScreen) return;
        toggleCenter("controls", via || "key", screenName || "");
    }
    property real lastSeen: 0
    function isRead(i) { return i.time <= lastSeen || (!!i.event && Kittymux.answered(i.event)); }
    readonly property int unread: items.filter(i => !isRead(i)).length
    // Bell badge: still in the center until dismissed (not cleared by opening the panel).
    readonly property int inbox: items.filter(i => !i.discard).length
    // Missed and worth acting on: unread, not on screen any more, and either
    // urgent (critical / a warning) or carrying something to do (an action).
    // The island keeps a dot for them and lists them, with their buttons, when
    // you hover its bell. Newest first.
    function urgent(i) { return !!i && (i.severity === "critical" || i.urgency === NotificationUrgency.Critical); }
    function notable(i) {
        return !!i && !isRead(i) && !i.discard && !i.quiet
            && (urgent(i) || i.severity === "warning" || i.hasDefault || (i.actions && i.actions.length > 0));
    }
    readonly property var missed: items.filter(i => notable(i) && !i.popup && !(Settings.bar === "island" && Triage.isAgent(i)))
        .sort((a, b) => b.time - a.time)
    // Of those, the ones a hidden island stays out for (IslandBar.outNow).
    readonly property bool missedUrgent: missed.some(i => i.severity === "critical" || i.urgency === NotificationUrgency.Critical)

    readonly property string bellBadge: inbox <= 0 ? "" : (inbox > 9 ? "9+" : String(inbox))
    readonly property color bellBadgeTone: missed.some(i => i.severity === "critical") ? Theme.critical
        : missed.some(i => i.severity === "warning") ? Theme.orange : Theme.accent
    readonly property string bellTip: !shareKnown ? "Screen-sharing state unconfirmed · previews held"
        : dnd ? "Do Not Disturb · notifications held"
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
        // Carried over by a hot reload (keepOnReload): it's already in the
        // history restored from disk, so reattach it there instead of adding
        // (and toasting) it twice.
        if (n.lastGeneration) {
            // Before the history is read, hold it: it was dropped, and its
            // row came back dead (Reply, Archive, Mark as Read did nothing).
            if (!loaded) { carried.push(n); return; }
            attachCarried(n);
            return;
        }
        const a = NotifAdapters.adapt(n);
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
        if (n.transient && !item.popup) { n.dismiss(); item.destroy(); return; }
        item.fleeting = fleeting;
        if (verdict === "toast" && !item.popup) { n.dismiss(); item.destroy(); return; }
        // One app, one toast: a burst (14 meeting reminders) replaces its own
        // toast on screen instead of pushing everyone else's off. The earlier
        // ones stay in the history; the toast counts them (+13).
        if (item.popup && item.severity !== "critical") {
            const prev = items.filter(i => i.popup && !i.leaving && i.app === item.app && i.severity !== "critical" && !(otpOf(i) !== "" && otpOf(item) === ""));
            for (const p of prev) { item.burst += 1 + p.burst; p.leaving = true; }
        }
        items = [item, ...items];
        for (const r of Tidy.repeats(items, item)) remove(r);
        // Sound only where it earns its place: critical alerts (they also
        // break through do-not-disturb), unless the sender asked for silence.
        if (item.severity === "critical" && !(n.hints && n.hints["suppress-sound"])) alertSound.running = true;

        deliver(item, a.calm);
        // Too many on screen: the oldest steps out.
        const shown = popups.filter(i => !i.leaving);
        for (let k = maxPopups; k < shown.length; k++) shown[k].leaving = true;
        trim();
        save();
    }

    function rank(i) { return Triage.rankOf(i); }
    readonly property bool fullscreenNow: !!Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.hasFullscreen
    function fullscreenRankOk(i, fullscreen = fullscreenNow) { return !fullscreen || Triage.fullscreenAllows(Settings.notifFullscreen, rank(i), muted); }
    function fullscreenLevelOk(level, fullscreen) { return !fullscreen || Triage.fullscreenAllows(Settings.notifFullscreen, Triage.levelRank(level), muted); }
    function fullscreenCardOk(card, fullscreen) { return !fullscreen || Triage.fullscreenAllows(Settings.notifFullscreen, Triage.cardRank(card), muted); }
    readonly property bool islandCovered: Assistant.open || Island.panel !== "" || Clipboard.open
    function placeOf(i) {
        return Triage.placeFor(i, { bar: Settings.bar, fullscreen: fullscreenNow, fullscreenMode: Settings.notifFullscreen, muted: muted,
                                    centerOpen: centerOpen, covered: islandCovered, agentsOpen: Island.panel === "agents" });
    }
    function interrupts(i) { const p = placeOf(i); return p === "notch" || p === "side"; }
    function islandFor(i) { return !Triage.isAgent(i) && placeOf(i) === "notch"; }
    function agentDone(i) { return Triage.kindOf(i) === "agent-done"; }
    function toastsFor(i) {
        const p = placeOf(i);
        if (p === "side") return true;
        return p === "notch" && Settings.notifSurface === "both" && !fullscreenNow && !Triage.isAgent(i);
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
    function privacyFor(place) { return { sharing: sharing, place: place, mode: Settings.notifPrivacy, privateSenders: Settings.notifPrivateSenders }; }
    function bodyRedacted(item) { return Privacy.hidden(item, privacyFor("desktop")); }
    function lockHidden(item) { return Privacy.hidden(item, privacyFor("lock")); }
    function senderOf(item) { return item ? String(sensitiveApps.test(String(item.app || "")) ? item.title || item.app : item.app || "") : ""; }
    function isPrivateSender(item) { return !!item && Privacy.fromPrivateSender(item, Settings.notifPrivateSenders); }
    function togglePrivate(item) { Settings.set("notifPrivateSenders", Privacy.toggleSender(Settings.notifPrivateSenders, senderOf(item))); }
    // reveal: the person opened it on purpose (expanded, selected, the bell
    // list). That shows a chat's body too, unless the screen is being shared.
    function bodyHidden(item, reveal) { return bodyRedacted(item) && (!reveal || sharing); }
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
    // Markdown and mail clutter to plain reading text (GitHub comments and
    // newsletters showed **, [text](url), # and long tracking links as-is).
    // Not Qt's MarkdownText: it could fetch remote images (tracking pixels).
    readonly property var entities: ({ amp: "&", lt: "<", gt: ">", quot: "\"", apos: "'", nbsp: " ", ndash: "–", mdash: "—", hellip: "…", rsquo: "’", lsquo: "‘", rdquo: "”", ldquo: "“", copy: "©", reg: "®", trade: "™", middot: "·", bull: "•" })
    function decodeEntities(t) {
        return t.replace(/&(#x[0-9a-f]{1,6}|#\d{1,7}|[a-z]{2,8});/gi, (m, e) => {
            if (e[0] === "#") {
                const n = e[1] === "x" || e[1] === "X" ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10);
                return n > 0 && n <= 0x10ffff && !(n >= 0xd800 && n <= 0xdfff) ? String.fromCodePoint(n) : m;
            }
            const v = root.entities[e.toLowerCase()];
            return v === undefined ? m : v;
        });
    }
    function styledSafe(t) { return Markup.styledSafe(t); }
    function plainStyled(t) { return Markup.plainStyled(t); }
    function readable(t) {
        return decodeEntities(String(t || "")
            .replace(/\r\n?/g, "\n")
            .replace(/[\u200b-\u200d\ufeff]/g, "")                        // zero-width
            .replace(/<!--[\s\S]*?-->/g, "")
            .replace(/<(br|\/p|\/div|\/li|\/tr|\/h\d)\b[^>]*>/gi, "\n")
            .replace(/<[^>]+>/g, ""))
            .replace(/^[ \t]*(```|~~~).*$/gm, "")                           // code fences (the code stays)
            .replace(/^[ \t]*\|?[ \t]*:?-{3,}:?[ \t]*(\|[ \t]*:?-{3,}:?[ \t]*)*\|?[ \t]*$/gm, "")  // table rules
            .replace(/^[ \t]*\|(.*)\|[ \t]*$/gm, (m, row) => row.split("|").map(c => c.trim()).filter(c => c).join("  ·  "))
            .replace(/!\[[^\]]*\]\([^)]*\)/g, "")                       // images
            .replace(/\[([^\]]+)\]\((?:[^()]|\([^)]*\))*\)/g, "$1")          // [text](url) → text
            .replace(/https?:\/\/(?:www\.)?([^\/\s?#]+)[^\s)]*/g, "$1…")    // bare links → their site
            .replace(/^\s{0,3}#{1,6}\s+/gm, "")                           // headings
            .replace(/^([ \t]*)[-*+]\s+(?:\[[ xX]\]\s+)?/gm, (m, ind) => "  ".repeat(Math.min(3, Math.floor(ind.replace(/\t/g, "  ").length / 2))) + "• ")  // bullets, nesting kept
            .replace(/(\*\*|__)(.+?)\1/g, "$2").replace(/`([^`]+)`/g, "$1")  // bold, code
            .replace(/\*\*/g, "")                                          // an unclosed **
            .replace(/^\s*>\s?/gm, "")                                    // quotes
            .replace(/[ \t]+\n/g, "\n").replace(/\n{3,}/g, "\n\n").trim();
    }

    property var peek: null
    function activateLatest() {
        if (root.peek) { const p = root.peek; root.dropPeek(); root.openOrRead(p, "key"); return; }
        const top = root.popups.find(i => !i.leaving);
        if (top) root.openOrRead(top, "key");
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
        peekExpanded = false; peekFor.interval = 5000;
        if (!peek) peekOn = ""; else if (!peekOn || !Screens.present(peekOn)) peekOn = Screens.focusedName;
    }
    readonly property bool peekObscured: Defer.obscured({ authShowing: Island.authShowing, panelOpen: Island.panel !== "", centerOpen: centerOpen, away: away })
    property real peekAwayAt: 0
    property real awaySince: 0
    onAwayChanged: {
        awaySince = away ? Date.now() : 0;
        if (away && peekAwayAt <= 0) peekAwayAt = Date.now();
    }
    readonly property bool awayNews: away && awaySince > 0 && items.some(i => i.time >= awaySince && notable(i))
    readonly property bool peekPaused: peekHeld || peekObscured
    readonly property int peekLine: peekObscured ? Defer.MAX_HELD - 1 : 2
    function peekEntry(i) { return Defer.entry(String(i.nid), Defer.classOfPeek({ critical: i.severity === "critical" }, isCode(i)), i.time || Date.now(), 5000, i); }
    onPeekObscuredChanged: {
        if (peekObscured) { peekFor.stop(); return; }
        const at = Defer.judgedAt(Date.now(), peekAwayAt);
        peekAwayAt = 0;
        if (!peek) return;
        const r = Defer.resume(peekEntry(peek), peekQueue.filter(i => !i.discard && !i.leaving).map(peekEntry), at, 2);
        peekQueue = r.rest.map(e => e.payload);
        peek = r.show ? r.show.payload : null;
        if (!peek) return;
        peekFor.interval = Defer.dwell(peekFor.interval);
        if (!peekPaused) peekFor.restart();
    }
    function showPeek(item) {
        if (!peek) { peek = item; if (!peekPaused) peekFor.restart(); return; }
        if (rank(item) < rank(peek)) {               // more urgent: it goes first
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
        if (!item.popup && interrupts(item)) item.popup = true;
    }
    function nextPeek() {
        const q = peekQueue.filter(i => !i.discard && !i.leaving);
        peek = q.length ? q[0] : null;
        peekQueue = q.slice(1);
        if (peek && !peekPaused) peekFor.restart();
    }
    function dropPeek() { peekExpanded = false; peekFor.interval = 5000; nextPeek(); }
    function dismissPeekItem(item) {
        const i = item || peek;
        if (!i) return;
        peekExpanded = false;
        if (peek === i) nextPeek();
        dismiss(i);
    }
    onPeekHeldChanged: if (peekHeld) peekFor.stop(); else if (peek && !peekObscured) peekFor.restart()
    Timer { id: peekFor; interval: 5000; onTriggered: if (!root.peekPaused && !root.peekWaits) root.nextPeek() }
    readonly property bool peekWaits: !!peek && rank(peek) > 0 && peek !== DictationLive.keptPeek && (DictationLive.live || DictationLive.writing)
    onPeekWaitsChanged: if (!peekWaits && peek && !peekPaused) peekFor.restart()

    // Read one in the island: the expanded peek (the whole message when the
    // sender gave it, Reply under it), from the bell's list or the center.
    // Held 45 s, and for as long as the pointer rests on it.
    // A window opening while the center holds the keyboard (a screenshot's
    // satty, an app from a notification): the center steps aside and the new
    // window gets focus. It kept the keyboard before, so Super+Q closed the
    // window behind instead of the one under your eyes.
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "openwindow" || !root.centerOpen || Island.hostsCenter) return;
            const addr = Island.windowToFollow(event.data, false);
            if (!addr) return;
            root.setCenter(false, "pointer");
            focusNew.addr = addr;
            focusNew.restart();
        }
    }
    Timer {
        id: focusNew
        property string addr: ""
        interval: 120
        onTriggered: Hyprland.dispatch("hl.dsp.focus({window = 'address:0x" + addr + "'})")
    }
    // Read it in the island: the Read & Reply panel (modules/island/
    // ReadPanel), with the keyboard, so you can answer right there. (It used
    // to expand the floating peek, which can't take typing.)
    property var reading: null

    // A one-time code in a notification (a sign-in mail, a bank, 2FA texts):
    // the code itself, so the card can show it big with Copy; "" when there
    // is none. The rule lives in otp.mjs with its tests (tests/shell/
    // otp.test.mjs): a number is a code only when the words beside it say so.
    function otpOf(item) { return Otp.otpOf(item); }
    // The lock screen's wider question: could this hold a code at all?
    function otpLikely(item) { return Otp.otpLikely(item); }
    // A line that itself shows something code-shaped.
    function codeShaped(text) { return Otp.codeShaped(text); }
    // "482913" → "482 913"; "12345678" → "1234 5678".
    function spacedCode(c) {
        if (c.length === 6) return c.slice(0, 3) + " " + c.slice(3);
        if (c.length === 8) return c.slice(0, 4) + " " + c.slice(4);
        return c;
    }
    function copyCode(item) {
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
        if (centerOpen) setCenter(false, "pointer");
        if (peek === item) dropPeek();
        if (item.popup && !item.leaving) item.leaving = true;
        reading = item;
        Island.open("read", Screens.focusedName, via || "pointer", "island");
    }
    function openable(item) {
        const n = item ? item.notification : null;
        const live = !!n;
        return !item ? null : { jump: item.jump, file: item.file, url: item.url, focusClass: item.focusClass, hasDefault: live && (item.hasDefault || n.actions.length === 1),
                                actions: live ? item.actions || [] : [], critical: item.severity === "critical", otp: sharing ? "" : otpOf(item) };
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
        if (!sharing && otpOf(item)) { copyCode(item); return; }
        const t = [String(item.title || ""), bodyHidden(item, true) ? "" : readable(String(item.full || item.body || "")).trim()].filter(x => x).join("\n");
        if (!t) return;
        Clipboard.run(["copy-temporary"], t);
        Moments.show({ kind: "copied", glyph: "copy", label: "Copied", value: "For 1 minute", ring: -1, tone: Theme.textPrimary }, 1400);
    }
    function snoozeHour(item) {
        if (!item) return;
        const first = snoozeChoices()[0];
        if (peek === item) dropPeek();
        snooze(item, first.until);
        Moments.show({ kind: "note", glyph: "clock", label: "Snoozed", value: first.label, ring: -1, tone: Theme.textPrimary }, 1400);
    }
    function expandPeek() {
        if (!peek) return;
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
        if (Crashes.isAlert(n)) {
            item.discard = true;
            if (item.popup) item.leaving = true;
            else forget.later(item);
            if (id === "default") Crashes.runDiagnose(n.hints["x-kuwai-brief"] || item.body);
            return;
        }
        if (n && n.hints && n.hints["x-kuwai-agent-limit"] === "1") {
            item.discard = true;
            if (item.popup) item.leaving = true;
            else forget.later(item);
            if (id === "default") Island.open("agents", Screens.focusedName, "pointer");
            return;
        }
        item.discard = true;
        if (item.popup) item.leaving = true;
        else forget.later(item);
        if ((id === "open" || id === "reveal") && openFile(item, id)) return;
        const argv = Platform.omarchy && n ? Omarchy.actionArgv(n.hints, id) : null;
        if (argv) { Apps.run(argv); return; }
        const act = n ? n.actions.find(x => x.identifier === id) : null;
        if (act) act.invoke();
    }

    // Reply from the notification (apps that offer it: chat apps). Sent
    // through the app, then the notification is handled, like an action.
    function canReply(item) { return !!item && !!item.notification && item.notification.hasInlineReply; }
    function reply(item, text) {
        const n = item.notification;
        if (!n || !n.hasInlineReply || !String(text || "").trim()) return;
        n.sendInlineReply(String(text));
        item.discard = true;
        if (item.popup) item.leaving = true;
        else forget.later(item);
    }

    // Snooze: out of the list (and the island's "missed") until `until`,
    // then back as a fresh toast. Kept across restarts.
    property var snoozed: []
    function snooze(item, until) {
        item.snoozedUntil = until;
        item.popup = false;
        item.leaving = false;
        items = items.filter(i => i !== item);
        snoozed = [...snoozed.filter(i => i !== item), item];
        save();
    }
    function wake(item) {
        item.snoozedUntil = 0;
        snoozed = snoozed.filter(i => i !== item);
        item.time = Date.now();
        item.discard = false;
        item.popup = toastsFor(item);
        items = [item, ...items];
        deliver(item, false);
        save();
    }
    Timer {
        interval: 20000; repeat: true; triggeredOnStart: true
        running: root.snoozed.length > 0
        onTriggered: { for (const i of root.snoozed.slice()) if (i.snoozedUntil <= Date.now()) root.wake(i); }
    }
    // The choices, from now: an hour; this evening (before 6 pm); tomorrow 9.
    function snoozeChoices() {
        const now = new Date(), out = [{ label: "1 hour", until: Date.now() + 3600000 }];
        if (now.getHours() < 18) { const e = new Date(now); e.setHours(19, 0, 0, 0); out.push({ label: "This evening", until: e.getTime() }); }
        const t = new Date(now); t.setDate(t.getDate() + 1); t.setHours(9, 0, 0, 0);
        out.push({ label: "Tomorrow", until: t.getTime() });
        return out;
    }

    // Close button, right click or swipe: gone from history as well.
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
    // Already off screen (flung away): no exit animation, just forget it.
    function drop(item) {
        item.discard = true;
        if (item.notification) item.notification.dismiss();
        left(item);
    }

    // Called by the card when its exit animation has finished.
    function left(item) {
        item.popup = false;
        item.leaving = false;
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
    function clear(gone, surface) {
        const r = surface ? Undo.take(undo, surface, items, gone, i => !i.discard && !isCode(i))
                          : { batch: undo, end: gone };
        const held = r.batch ? r.batch.held.filter(i => gone.includes(i)) : [];
        undo = r.batch;
        if (!undo) undoClock.stop();
        else if (surface) undoClock.restart();
        for (const i of r.end) endNow(i);
        if (!held.length) return;
        if (peek && held.includes(peek)) nextPeek();
        peekQueue = peekQueue.filter(i => !held.includes(i));
        // A toast leaves the screen as it always did (left() then parks it);
        // a row leaves the list now.
        for (const i of held) if (i.popup) { i.discard = true; i.leaving = true; }
        items = items.filter(i => i.popup || !held.includes(i));
        save();
    }
    function undoClear() {
        const b = undo;
        if (!b) return 0;
        undo = null;
        undoClock.stop();
        for (const i of b.held) { i.discard = false; i.leaving = false; i.popup = false; i.hovered = false; }
        items = Undo.restore(b, items);
        save();
        return b.held.length;
    }
    // The window passed: each one ends the way a clear always ended it.
    function commitUndo() {
        const b = undo;
        undo = null;
        undoClock.stop();
        if (!b) return;
        for (const i of b.held) if (!items.includes(i)) release(i);    // a toast still leaving: left() ends it
    }
    // Its app took it back during the window: it can't come back.
    function unhold(item) {
        undo = Undo.forget(undo, item);
        if (!undo) undoClock.stop();
    }
    Timer { id: undoClock; interval: Theme.undoMs; onTriggered: root.commitUndo() }
    // A reload ends the window: its senders are told now, not never.
    Component.onDestruction: commitUndo()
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

    // Toggle the center onto a tab; with it open on the other tab, switch.
    // `screenName`: the screen the click was on (a surface passes its own);
    // without it (a shortcut) Hyprland is asked which screen has focus.
    property string centerScreen: ""
    function toggleCenter(tab, via, screenName) {
        // Agents moved to the notch's Agents panel (one place to act on them).
        if (tab === "agents") { Island.toggle("agents", screenName || "", via || "key"); return; }
        const go = s => {
            const t = ["sound", "controls"].includes(tab) ? tab : "notifications";
            if (Island.hostsCenter) {
                const name = t === "notifications" ? "notifications" : "controls";
                const here = Island.isCenter(Island.panel) && PanelToggle.heldFrom(Island.shown, s);
                if (here && Island.panel === name && centerTab !== t) { centerTab = t; return; }
                if (here && Island.panel === name) { Island.close(); return; }
                if (via === "pointer" && Date.now() - closedAt < 350) return;
                centerTab = t;
                if (here) Island.switchTo(name); else Island.openOn(name, s, via || "key");
                return;
            }
            if (centerOpen && centerTab !== t && s === centerScreen) { centerTab = t; return; }
            if (centerOpen && s !== centerScreen) {           // open elsewhere: bring it here
                // (closedAt cleared: the reopen fell inside the click guard and was
                // dropped, so the center closed on one screen and never came up here)
                centerTab = t; centerScreen = s; setCenter(false, via); closedAt = 0; Qt.callLater(() => setCenter(true, via)); return;
            }
            centerTab = t;
            if (!centerOpen) centerScreen = s;
            setCenter(!centerOpen, via);
        };
        if (screenName) go(screenName); else Screens.refresh(go);
    }

    function setCenter(open, via) {
        console.info("center: " + (open ? "open" : "close") + " via " + via + (open === centerOpen ? " (no change)" : ""));
        if (open === centerOpen) return;
        if (Island.hostsCenter) {
            if (!open) { if (Island.isCenter(Island.panel)) Island.close(); return; }
            if (via === "pointer" && Date.now() - closedAt < 350) return;
            Island.openOn(centerTab === "notifications" ? "notifications" : "controls", centerScreen || Screens.focusedName, via);
            return;
        }
        centerVia = via === "pointer" ? "pointer" : "key";
        // A click on the bell while open first closes it (focus grab), then
        // the bell toggles: don't let that one click reopen it. Keys are
        // never swallowed.
        if (open && via === "pointer" && Date.now() - closedAt < 350) return;
        centerOpen = open;
        if (open && Island.panel !== "") Island.close();
        // Toasts on screen are handed to the center by Popups (it fades them
        // as the center morphs out of the front one).
        if (!open) {
            closedAt = Date.now();
            // Badge is the inbox (rows until dismissed). lastSeen only retires the
            // "missed" dot and the Unread filter after you've opened the center.
            markSeen();
        }
    }

    function centerBack() {
        if (Island.hostsCenter && Island.isCenter(Island.panel)) Island.back();
        else setCenter(false, "key");
    }
    Connections {
        target: Island
        function onPanelChanged() { root.followIsland(); }
        function onScreenChanged() { root.followIsland(); }
    }
    function followIsland() {
        if (!Island.hostsCenter) return;
        const here = Island.isCenter(Island.panel);
        if (here) {
            if (Island.panel === "notifications") centerTab = "notifications";
            else if (centerTab === "notifications") centerTab = "controls";
            centerScreen = Island.screen;
            centerVia = Island.via;
            centerMorphFrom = "";
            centerMorphFromRect = null;
        }
        if (here === centerOpen) return;
        centerOpen = here;
        if (!here) { closedAt = Date.now(); markSeen(); }
    }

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
            for (const i of root.items.filter(i => i.event && !i.popup && Triage.authAsk(i) && Kittymux.answered(i.event))) root.remove(i);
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
        for (const i of Tidy.t3Settled(items, T3Code, Date.now())) remove(i);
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
            root.lastSeen = data.lastSeen || 0;
            // Older entries may hold an in-memory image handle from a past run.
            for (const h of data.history || [])
                if (/^image:\/\/qsimage\/|\/tmp\//.test(h.icon || "")) h.icon = "";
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
            dnd: root.dnd,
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

    // ── IPC: `qs ipc -p <shell> call notifs <fn>` (wrapped by bin/kuwai) ──
    IpcHandler {
        target: "notifs"

        function toggleDnd(): bool {
            root.toggleUserDnd();
            return root.dnd;
        }
        function setDnd(on: bool): void {
            root.dnd = on;
        }
        function setDndMute(on: bool): void {
            root.dndMute = on;
            root.shareKnown = true;
        }
        function isDnd(): bool {
            return root.muted;
        }
        // Remove notifications by app and exact title (scripts, tests).
        function removeMatching(app: string, title: string): int {
            const hits = root.items.filter(i => i.app === app && i.title === title);
            for (const i of hits) {
                if (i.popup) root.dismiss(i);
                else root.remove(i);
            }
            return hits.length;
        }
        function count(): int {
            return root.items.length;
        }
        function dismissPopups(): void {
            for (const i of root.popups) i.leaving = true;
        }
        function clear(): void {
            root.clearAll();
        }
        // Undo the last clear while its line shows; how many came back.
        function undo(): int {
            return root.undoClear();
        }
        // Act on the newest toast on screen, as if it were clicked.
        function openLatest(): void { root.activateLatest(); }
        // Bring the most recent notification back on screen.
        function showLast(): void {
            const last = root.items.find(i => !i.popup);
            if (last) {
                last.remaining = last.expireMs || 5000;
                last.popup = true;
            }
        }
        // The bell: unread count (cleared by opening the center), DND state.
        function waybar(): string {
            const n = root.unread;
            const alt = (root.muted ? "dnd" : "") + (root.muted && n ? "-" : "") + (n ? "notification" : (root.muted ? "" : "none"));
            const recent = root.items.slice(0, 8).map(i => ` ${i.app}: ${i.title}`).join("\n");
            const why = root.dnd ? (root.dndMute ? " (focus + sharing)" : " (focus)") : (root.dndMute ? " (sharing)" : "");
            return JSON.stringify({
                text: n ? String(n) : "",
                alt: alt,
                class: alt,
                tooltip: "󰎟 Notifications" + (root.muted ? " (do not disturb)" + why : "")
                       + `\n${n} unread · ${root.items.length} total`
                       + "\n󰳽 click: open · right: do not disturb · middle: clear"
                       + (recent ? "\n\n" + recent : "")
            });
        }
    }

    IpcHandler {
        target: "center"

        // toggle/open take a tab: "notifications" (default), "sound" or "controls";
        // "agents" opens the notch's Agents panel instead.
        // Toggling to the other tab while open switches instead of closing.
        // via: "key" (shortcuts) or "pointer" (the bell). The center morphs
        // for the pointer and appears instantly for keys.
        function toggle(tab: string, via: string): void {
            root.toggleCenter(tab, via);
        }
        function open(tab: string, via: string): void {
            if (tab === "agents") { Island.open("agents", "", via || "key"); return; }
            root.centerTab = ["sound", "controls"].includes(tab) ? tab : "notifications";
            root.setCenter(true, via);
        }
        function close(): void {
            root.setCenter(false);
        }
    }
}
