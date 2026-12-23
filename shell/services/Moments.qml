pragma Singleton

// Brief moments the island shows by itself, Apple's compact activities: one
// thing on the left, its state on the right, for a few seconds.
//
//   ☾  Focus                                  On    Do Not Disturb on / off
//   Low Battery                        20 %  ▭      on battery, at 20 %
//
// `now` is the moment showing ({ kind, glyph, image, label, value, ring, tone })
// or null. IslandRest draws it; anything urgent (a password) still wins.
// Devices get more room: `card`, grown out of the island (DeviceCard).
// (No braces before the pragma: Quickshell's scanner stops at the first.)

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Networking
import qs.config
import "moments.mjs" as MomentsLogic
import "outputs.mjs" as OutputsLogic
import "sizes.mjs" as Sizes
import "power.mjs" as PowerLogic
import "netExtras.mjs" as Net
import "cardDeferral.mjs" as Defer

Singleton {
    id: root

    // One at a time, in order: a moment arriving while another shows waits
    // its turn, unless it's the same kind (Focus on, then off), which just
    // updates. Only the newest of each kind waits. "Copied" answers a key
    // press, so it cuts in and what it interrupted goes next.
    property var now: null
    property int nowMs: 0
    property var queue: []            // [{ m, ms }]
    // Who may grow the notch, in one place (owner, 11-12: approvals must reach
    // you, nothing else may interrupt focus or a film):
    //   an agent asking you (sticky, or a password in kitty)
    //       everywhere; over a fullscreen window too (IslandBar lifts it onto
    //       the overlay for that moment). Under Focus / DND it doesn't grow:
    //       its capsule's orange light says it, and the Agents panel has it.
    //   an agent finished, failed or out of its limit; updates; a break; hello
    //       not under Focus / DND, not over a fullscreen window (the capsule's
    //       ✓ and the Agents panel keep them).
    //   what you just did (copied, a timer you set, a toggle) always.
    function allowed(m) { return MomentsLogic.allowedMoment(m, { muted: Notifs.muted, fullscreen: Notifs.fullscreenNow }); }
    IpcHandler {
        target: "moment"
        function say(text: string): void { root.show({ kind: "note", glyph: "chat-text", label: String(text).slice(0, 80), value: "", ring: -1, tone: Theme.textPrimary }, 1600); }
    }
    function show(m, ms) {
        if (!allowed(m)) return;
        // Answered while it waited in the queue: not shown again.
        if (m.sticky && m.event && Kittymux.answered(m.event)) return;
        if (m.sticky && m.t3 && t3Answered(m)) return;
        if (MomentsLogic.waitsBehind(now, m)) {
            queue = queue.filter(q => q.m.kind !== m.kind).concat([{ m: m, ms: ms }]).slice(-3);
            return;
        }
        // A sticky one (an agent waiting on you) steps aside for anything else
        // and comes back after it, instead of holding the rest in the queue.
        if (now && now.sticky && now !== m && !(m.sticky && m.event && m.event === now.event)) {
            const was = now;
            queue = [{ m: was, ms: nowMs }].concat(queue.filter(q => q.m !== was && !(was.event && q.m.event === was.event) && !(was.t3 && q.m.t3 && q.m.sticky))).slice(0, 3);
            now = null;
        }
        if (MomentsLogic.cutsIn(now, m)) {
            queue = [{ m: now, ms: nowMs }].concat(queue).slice(0, 3);
            now = null;
        } else if (now && now.kind !== m.kind) {
            queue = queue.filter(q => q.m.kind !== m.kind).concat([{ m: m, ms: ms }]).slice(-3);
            return;
        }
        if (!now && gap.running) {
            queue = [{ m: m, ms: ms }].concat(queue.filter(q => q.m.kind !== m.kind)).slice(0, 3);
            return;
        }
        now = m;
        nowMs = ms || 3200;
        hide.interval = nowMs;
        hide.restart();
    }
    // The island closes between two, so the next reads as new. A moment
    // under the pointer (held, IslandBar) waits: an agent's "needs you" no
    // longer timed out just as you reached it; let go and it stays 2 s more.
    property bool held: false
    onHeldChanged: if (!held && now) { hide.interval = MomentsLogic.nextHideInterval(now, hide.interval, held); hide.restart(); }
    readonly property bool covered: Defer.obscured({ authShowing: Island.authShowing, panelOpen: Notifs.islandCovered, centerOpen: Notifs.centerOpen })
    onCoveredChanged: {
        if (covered) return;
        queue = queue.filter(q => MomentsLogic.outlasts(q.m));
        if (now) hide.restart();
    }
    Timer { id: hide; onTriggered: { if (root.held || (root.covered && MomentsLogic.outlasts(root.now))) { restart(); return; } root.now = null; if (root.queue.length) gap.start(); } }
    // Pulled down: the notch opens into its list of recent important ones
    function t3Answered(m) {
        const same = (T3Code.liveItems || []).filter(i => i.title === m.t3Title);
        if (same.length) return !same.some(i => i.status === "waiting" || i.status === "woke");
        return T3Code.waiting === 0;
    }
    function settleT3() {
        queue = queue.filter(q => !(q.m.sticky && q.m.t3 && t3Answered(q.m)));
        if (now && now.sticky && now.t3 && t3Answered(now)) dismissNow();
    }
    function openRecent(screen) { Notifs.toggleCenter("notifications", "pointer", screen || ""); }
    // A T3 thread that waited is answered: its sticky moment goes.
    Connections {
        target: T3Code
        function onWaitingChanged() { root.settleT3(); }
        function onLiveItemsChanged() { root.settleT3(); }
    }
    readonly property bool splitOwnsNeeds: Settings.islandSplit && !Settings.islandTucked
    onSplitOwnsNeedsChanged: {
        if (!splitOwnsNeeds) return;
        if (root.now && root.now.sticky) root.dismissNow();
        root.queue = root.queue.filter(q => !(q.m && q.m.sticky));
    }
    // The center's Agents tab: every one waiting, each a jump (opens it, never closes it).
    function openAgents() { if (Island.panel !== "agents") Island.open("agents", "", "pointer"); }
    // Gone now (it was acted on: tapped, pulled down, swiped up).
    function dismissNow() {
        hide.stop();
        const d = MomentsLogic.dismissMoment({ now: now, held: held, queue: queue });
        held = d.held;
        now = d.now;
        if (d.startGap) gap.start();
    }
    Timer {
        id: gap
        interval: 450
        onTriggered: {
            const q = root.queue[0];
            root.queue = root.queue.slice(1);
            if (q) root.show(q.m, q.ms);
            if (!root.now && root.queue.length) gap.restart();
        }
    }

    // Nothing at startup: devices and settings arriving aren't news.
    property bool armed: false
    Timer { interval: 4000; running: true; onTriggered: root.armed = true }

    // ── Devices: what's connected, as it happens ────────────────────────
    // A card grows out of the island (DeviceCard): the device's photo
    // (DeviceArt) or its kind, its name, what happened, its battery. For any
    // Bluetooth device connecting or going (earbuds, a speaker, a mouse, a
    // pad); the sound moving to another output (Osd says so: it knows the
    // IEMs behind a DAC); and once at login, what's already connected.
    //
    //   card: { key, glyph, image, title, state, tone, detail, battery (0..1 or -1), gone, link, quiet, open }
    //   link: "bluetooth" | "usb" | "", a badge on the device
    //   quiet: chosen, not connected (an output picked in Sound): no link ring
    //   open: what a click does (Sound in the center if unset)
    property var card: null
    // The screen it came up on: it stays there while it shows (it jumped
    // to the other monitor mid-read when focus moved).
    property string cardOn: ""
    onCardChanged: { cardOn = card ? Screens.focusedName : ""; cardAt = card ? Date.now() : 0; }
    property bool cardHeld: false
    property real cardAt: 0
    property var heldCards: []
    readonly property bool cardObscured: covered || Alerts.showing || Notifs.peekShowing
    function filmHides(c) { return !!c.failed && !Notifs.fullscreenCardOk(c, Notifs.fullscreenNow); }
    readonly property bool filmOver: !Notifs.fullscreenNow
    onFilmOverChanged: if (filmOver && !card) nextHeldCard()
    function failed(f, ms) { return showCard(MomentsLogic.failedCard(f, Date.now()), ms || 8000); }
    onCardObscuredChanged: {
        if (cardObscured) { cardFor.stop(); return; }
        resumeCards();
    }
    function cardEntry(c, at, ms) { return Defer.entry(c.key, Defer.classOfCard(c), at, ms, c, Defer.keeps(c)); }
    function resumeCards() {
        const r = Defer.resume(card ? cardEntry(card, cardAt || Date.now(), cardFor.interval) : null, heldCards.filter(e => !filmHides(e.payload)), Date.now());
        heldCards = r.rest.concat(heldCards.filter(e => filmHides(e.payload)));
        if (!r.show) { if (card) { cardHeld = false; card = null; } return; }
        if (r.show.payload !== card) card = r.show.payload;
        cardFor.interval = Defer.dwell(r.show.ms);
        cardFor.restart();
    }
    function nextHeldCard() {
        if (cardObscured || !heldCards.length) return;
        const r = Defer.release(heldCards.filter(e => !filmHides(e.payload)), Date.now());
        heldCards = r.rest.concat(heldCards.filter(e => filmHides(e.payload)));
        if (r.next) showCard(r.next.payload, Defer.dwell(r.next.ms));
    }
    function showCard(c, ms) {
        console.info("[moments] card", c.key, c.state || c.title || "", c.detail || c.sub || "");
        if (cardObscured || filmHides(c)) {
            if (card && card.key === c.key)
                card = Object.assign({}, card, c, { battery: c.battery >= 0 ? c.battery : card.battery, detail: c.detail || card.detail });
            else heldCards = Defer.hold(heldCards, cardEntry(c, Date.now(), ms || 4000), Date.now());
            return true;
        }
        // Something asking for an answer (an alarm ringing, a reminder) isn't
        // pushed aside by a device coming and going.
        if (card && card.key === "alarm" && c.key !== "alarm" && cardFor.running) return false;
        if (card && card.sticky && !c.sticky && cardFor.running) return false;
        // The same device again (its link, then its sound): fill in, don't replay.
        if (card && card.key === c.key && cardFor.running)
            card = Object.assign({}, card, c, { battery: c.battery >= 0 ? c.battery : card.battery, detail: c.detail || card.detail });
        else card = c;
        cardFor.interval = ms || 4000;
        cardFor.restart();
        return true;
    }
    function dropCard() { cardFor.stop(); cardHeld = false; card = null; nextHeldCard(); }
    function dropCardByKey(key) {
        heldCards = heldCards.filter(e => e.key !== key);
        if (card && card.key === key) dropCard();
    }
    Timer { id: cardFor; onTriggered: if (root.cardHeld || root.cardObscured) restart(); else { root.card = null; root.nextHeldCard(); } }

    // ── What's been said about each device ──────────────────────────────
    // A card says a device came or went, once. The same device "Connected"
    // again (voxtype opening the mic, the screens waking from power-off, a
    // shell restart, a lock and back) is not news: nothing changed. While
    // nobody is looking (locked, screens off, the seconds after: Saver.away)
    // changes are only noted, so coming back replays nothing. Kept in the
    // runtime dir: a shell restart remembers, a new login starts over.
    //   told: { key: "on" | "off" }
    property var told: ({})
    FileView {
        id: toldFile
        atomicWrites: true
        path: Paths.runtime + "/kuwai/devices-told.json"
        printErrors: false
        onLoaded: { try { root.told = JSON.parse(text()) || {}; } catch (e) { root.told = {}; } }
    }
    Timer { id: toldSave; interval: 1000; onTriggered: toldFile.setText(JSON.stringify(root.told) + "\n") }
    // on: it's here now. chosen: picked in Sound (an answer to you, said
    // unless nobody's looking). Returns whether to show the card.
    function deviceNews(key, on, chosen) {
        if (!key) return !Saver.away;
        const now = on ? "on" : "off";
        const was = told[key];
        if (was !== now) { const t = Object.assign({}, told); t[key] = now; told = t; toldSave.restart(); }
        if (Saver.away) return false;
        return chosen ? true : was !== now;
    }
    // What's here at login, said once: noted so it isn't said again.
    function noteDevice(key, on) { deviceNews(key, on, true); }

    readonly property var kindGlyph: ({
        earbuds: "ear", iem: "ear", headphones: "headphones", "hearing-aid": "ear", speaker: "speaker-high", car: "car", tv: "television",
        mouse: "mouse", keyboard: "keyboard", gamepad: "game-controller", phone: "device-mobile", watch: "watch",
        usb: "usb", laptop: "laptop", display: "monitor", bluetooth: "bluetooth"
    })
    // BlueZ calls most audio gear "audio-headset" (earbuds and speakers
    // alike), so the name decides first; devices.json beats both.
    function btKind(d) {
        const art = DeviceArt.lookup(d.name || "");
        if (art && art.kind) return art.kind;
        const s = ((d.icon || "") + " " + (d.name || "")).toLowerCase();
        if (/mouse|trackpad|mx (master|anywhere)/.test(s)) return "mouse";
        if (/keyboard|keychron|\bkeys\b/.test(s)) return "keyboard";
        if (/gaming|joystick|gamepad|controller|dualsense|dualshock|xbox|8bitdo|joy-con/.test(s)) return "gamepad";
        if (/phone|iphone|pixel|galaxy s/.test(s)) return "phone";
        if (/watch|band\b/.test(s)) return "watch";
        const sound = OutputsLogic.soundKind(s);
        if (sound) return sound;
        if (/audio|head|\bear|\bwh-|dac|btr|qudelix/.test(s)) return "headphones";
        return "bluetooth";
    }
    function btCard(d) {
        const name = d.name || d.deviceName || "Device";
        const art = DeviceArt.lookup(name);
        return { key: name.toLowerCase(), glyph: kindGlyph[btKind(d)], image: art ? art.image : "",
                 title: art ? art.label : name, state: "Connected", tone: Theme.green,
                 detail: art && art.via ? "via " + art.via : "", battery: d.batteryAvailable ? d.battery : -1, gone: false,
                 link: "bluetooth" };
    }

    readonly property var connected: Bluetooth.devices.values.filter(d => d.connected)
    property var known: []            // [{ address, name, kind }]
    property var pending: []
    onConnectedChanged: btChanged.restart()
    Timer { id: btChanged; interval: Theme.handoffMs; onTriggered: root.takeConnected() }
    function takeConnected() {
        const live = connected.filter(d => d);
        const now = live.map(d => ({ address: d.address, name: d.name || d.deviceName || "Device", kind: btKind(d) }));
        const fresh = live.filter(d => !known.some(k => k.address === d.address));
        const gone = known.filter(k => !now.some(n => n.address === k.address));
        known = now;
        if (!armed) return;
        for (const g of gone) deviceGone(g);
        if (fresh.length) { pending = pending.concat(fresh); settle.restart(); }
    }
    // BlueZ reports the battery a moment after the link comes up.
    Timer {
        id: settle
        interval: 1500
        onTriggered: {
            const ds = root.pending.filter(d => d && d.connected && root.deviceNews((d.name || d.deviceName || "Device").toLowerCase(), true));
            root.pending = [];
            if (!ds.length) return;
            const last = ds[ds.length - 1];
            const c = root.btCard(last);
            if (ds.length > 1) c.detail = "and " + ds.slice(0, -1).map(d => d.name || "a device").join(", ");
            const audio = ["earbuds", "iem", "headphones", "speaker"].indexOf(root.btKind(last)) >= 0;
            if (audio && Outputs.speaking()) return;
            if (audio && ds.length === 1 && Outputs.expect(c, last.address)) return;
            root.showCard(c);
            if (audio) { stays.key = c.key; stays.restart(); }
        }
    }
    // Sound gear connected while sound stays elsewhere (the IEMs still
    // plugged in): say where it is, once the sound has had time to move.
    Timer {
        id: stays
        property string key: ""
        interval: 2500
        onTriggered: {
            if (!root.card || root.card.key !== key || !root.output || root.output.key === key || Outputs.speaking()) return;
            root.showCard(Object.assign({}, root.card, { detail: "Sound stays on " + root.short(root.output.title) }), 3000);
        }
    }
    property var lastGone: null
    // Osd: the output sound is on now ({ key, title, wired, bt, … }).
    property var output: null
    function deviceGone(g) {
        if (Outputs.quiet()) return;
        if (Outputs.armed && ["earbuds", "iem", "headphones", "speaker"].indexOf(g.kind) >= 0) { goneLater.gone = goneLater.gone.concat([g]); goneLater.restart(); return; }
        sayGone(g);
    }
    Timer {
        id: goneLater
        property var gone: []
        interval: 1200
        onTriggered: {
            const gs = gone;
            gone = [];
            if (Outputs.speaking()) { for (const g of gs) root.deviceNews(g.name.toLowerCase(), false); return; }
            for (const g of gs) root.sayGone(g);
        }
    }
    function sayGone(g) {
        if (!deviceNews(g.name.toLowerCase(), false)) return;
        const art = DeviceArt.lookup(g.name);
        lastGone = { key: g.name.toLowerCase(), at: Date.now(), output: true };
        showCard({ key: lastGone.key, glyph: kindGlyph[g.kind], image: art ? art.image : "", title: art ? art.label : g.name,
                   state: "Disconnected", tone: Theme.textSecondary, detail: "", battery: -1, gone: true, link: "bluetooth" }, 3400);
    }
    // Osd, when wired gear (a DAC, the IEMs behind it) is unplugged:
    // { key, glyph, image, title }. Then outputSwitched says where sound went.
    function wiredGone(o) {
        if (!deviceNews(o.key, false)) return;
        lastGone = { key: o.key, at: Date.now(), output: true };
        showCard({ key: o.key, glyph: o.glyph, image: o.image, title: o.title,
                   state: "Disconnected", tone: Theme.textSecondary, detail: "", battery: -1, gone: true, link: "usb" }, 3400);
    }
    // Osd, when the sound moves: { key, glyph, image, title, via, battery, live, boot }.
    // `live`: a device that comes and goes (Bluetooth, USB, a known DAC).
    function outputSwitched(o) {
        // Headphones just went: say where the sound went instead.
        if (lastGone && lastGone.output && Date.now() - lastGone.at < 4000 && card && card.gone && lastGone.key !== o.key) {
            showCard(Object.assign({}, card, { detail: "Sound on " + short(o.title) }), 3400);
            return;
        }
        // Plugged in or just connected: "Connected". Already there, picked
        // in Sound: which output it is now, quietly.
        const linked = o.live && o.fresh;
        // Login's look at what's here (boot) is said once; then only changes.
        if (o.boot) noteDevice(o.key, true);
        else if (!deviceNews(o.key, true, !linked)) return;
        showCard({ key: o.key, glyph: o.glyph, image: o.image, title: o.title,
                   state: linked ? "Connected" : "Sound output", tone: linked ? Theme.green : Theme.textSecondary,
                   detail: [o.via ? "via " + o.via : "", o.note || ""].filter(x => x).join(" · "), battery: o.battery, gone: false, link: o.link || "", quiet: !linked,
                   level: linked ? o.level : -1, muted: !!o.muted }, linked ? 4800 : 2600);
    }
    // Osd, for inputs: a USB microphone plugged in or out, or the input
    // picked in Sound (quiet): { key, glyph, image, title, link, gone, quiet, detail }.
    // "Sony WF-C510" → "WF-C510", "Kiwi Ears Cadenza" → "Cadenza": the maker
    // goes where a detail line is short of room; a name that is the model
    // ("AirPods Pro", "Galaxy Buds 2") stays whole.
    function short(t) { return OutputsLogic.short(t); }
    function inputCard(c) {
        if (c.login) noteDevice(c.key, !c.gone);
        else if (!deviceNews(c.key, !c.gone, !!c.quiet)) return;
        if (c.gone) lastGone = { key: c.key, at: Date.now() };
        showCard({ key: c.key, glyph: c.glyph, image: c.image, title: c.title, link: c.link, gone: c.gone, quiet: !!c.quiet,
                   state: c.gone ? "Disconnected" : c.quiet ? "Sound input" : "Connected",
                   tone: c.gone || c.quiet ? Theme.textSecondary : Theme.green, detail: c.detail || "", battery: -1 },
                 c.gone ? 3400 : c.quiet ? 2600 : 4000);
    }
    // Once per login, after the hello: what's already here. Bluetooth if any
    // (sound gear first), else Osd's output if it's a DAC or known IEMs. A
    // shell restart in the session already knows.
    signal askOutput()
    Timer {
        interval: 5800; running: true
        onTriggered: {
            if (!root.freshLogin) return;
            const audio = ["earbuds", "iem", "headphones", "speaker"];
            const ds = root.connected.slice().sort((a, b) => (audio.indexOf(root.btKind(a)) < 0) - (audio.indexOf(root.btKind(b)) < 0));
            // The gear sound is on comes first (the IEMs, though the earbuds
            // are connected too); then Bluetooth, sound gear first.
            const out = root.output;
            if (!ds.length || (out && (out.wired || out.bt))) { root.askOutput(); return; }
            for (const d of ds) root.noteDevice((d.name || d.deviceName || "Device").toLowerCase(), true);
            const c = root.btCard(ds[0]);
            if (ds.length > 1) c.detail = "and " + ds.slice(1).map(d => d.name || "a device").join(", ");
            root.showCard(c, 4200);
        }
    }

    // ── Hello: once per login, and back from the lock ───────────────────
    // Your picture and a greeting. Once per login: the flag lives in the
    // runtime dir, which goes with the session, so a shell restart doesn't
    // greet you again.
    readonly property string face: Quickshell.env("HOME") + "/.face"
    readonly property string userName: { const u = Quickshell.env("USER") || ""; return u.charAt(0).toUpperCase() + u.slice(1); }
    function greeting() {
        const h = new Date().getHours();
        // "Good night" is a goodbye (Farewell says it); arriving late is "Up late".
        return h < 5 ? "Up late" : h < 12 ? "Good morning" : h < 17 ? "Good afternoon" : "Good evening";
    }
    FileView {
        id: hello
        atomicWrites: true
        path: Paths.runtime + "/kuwai/welcomed"
        printErrors: false
        onLoadFailed: { root.freshLogin = true; setText(String(Date.now()) + "\n"); helloLater.start(); }
    }
    // Settled: the greeting and the first look at what's here are over, and
    // news that can wait (updates) may come. A fresh login gets a minute to
    // breathe; a shell restart in the session, less.
    property bool freshLogin: false
    property bool settled: false
    Timer { interval: root.freshLogin ? 60000 : 20000; running: !root.settled; onTriggered: root.settled = true }
    // After the desktop has drawn, so it's seen.
    Timer { id: helloLater; interval: 1800; onTriggered: root.show({ kind: "hello", image: root.face, round: true, label: root.greeting(), value: root.userName, ring: -1, tone: Theme.textPrimary }, 3600) }
    function awayCounts(since) {
        const kittyDone = (Kittymux.attention || []).filter(e => e.kind === "done" && (e.t || 0) * 1000 >= since).length;
        const t3Done = T3Code.liveItems.filter(i => i.status === "completed" && Date.parse(i.at || "") >= since).length;
        const waiting = Agents.tally.needs;
        const alerts = Notifs.items.filter(i => !i.discard && i.time >= since && (i.severity === "critical" || i.severity === "warning")).length;
        const since2 = s => (s.t || 0) >= since;
        const failed = Agents.sessions.filter(s => s.state === "error" && since2(s)).length;
        const limited = Agents.sessions.filter(s => s.state === "limited" && since2(s)).length;
        return { waiting: waiting, done: kittyDone + t3Done, alerts: alerts, failed: failed, limited: limited };
    }
    function recap(since) {
        if (!Settings.awayRecap || Notifs.muted || Notifs.sharing || Date.now() - since < 120000) return false;
        const s = MomentsLogic.awaySummary(awayCounts(since));
        if (!s) return false;
        const open = scr => s.opens === "agents" ? Island.open("agents", scr || "", "pointer", "island") : Notifs.toggleCenter("notifications", "pointer", scr || "");
        show({ kind: "away", glyph: "clock-counter-clockwise", label: s.label, value: s.value, ring: -1,
               tone: s.tone === "attention" ? Theme.orange : s.tone === "caution" ? Theme.orange : Theme.green,
               go: () => open(""), list: open, dismiss: () => {} }, 9000);
        return true;
    }
    readonly property bool screenAway: Saver.sessionAway
    property real awaySince: 0
    property bool awayWasLocked: false
    onScreenAwayChanged: {
        if (screenAway) {
            awaySince = Date.now();
            awayWasLocked = Saver.locked;
            return;
        }
        if (awayWasLocked || !awaySince) return;
        const t = awaySince;
        awaySince = 0;
        awayLater.since = t;
        awayLater.restart();
    }
    Connections {
        target: Saver
        function onLockedChanged() { if (Saver.locked) root.awayWasLocked = true; }
    }
    Timer { id: awayLater; property real since: 0; interval: 700; onTriggered: root.recap(since) }

    // Lock.qml, on the right password: how long you were away.
    function welcomeBack(since) {
        const from = awaySince > 0 ? Math.min(awaySince, since) : since;
        awaySince = 0;
        awayWasLocked = false;
        const m = Math.round((Date.now() - from) / 60000);
        // A short lock is not an absence: the lock island already said
        // "Unlocked", so no second greeting saying the same thing.
        if (m < 2) return;
        if (recap(from)) return;
        const away = m < 60 ? "Away " + m + " min" : "Away " + Math.floor(m / 60) + " h" + (m % 60 ? " " + (m % 60) + " min" : "");
        // Hours away is arriving: say the time of day ("Good morning · away 7 h").
        show({ kind: "hello", image: face, round: true, label: m >= 180 ? greeting() : "Welcome back", value: away.replace("Away", "away"), ring: -1, tone: Theme.textSecondary }, m >= 180 ? 3600 : 2800);
    }

    // ── Focus (Do Not Disturb) ──────────────────────────────────────────
    function focusMomentValue() {
        if (!Notifs.muted) return "Off";
        if (Notifs.dnd) return Notifs.dndMute ? "On · sharing" : "On";
        return "Sharing";
    }
    Connections {
        target: Notifs
        function onDndChanged() { root.focusMoment(); }
        function onDndMuteChanged() { root.focusMoment(); }
    }
    function focusMoment() {
        if (!root.armed || !Notifs.loaded) return;
        root.show({ kind: "focus", glyph: "moon-stars", label: "Do Not Disturb", value: focusMomentValue(), ring: -1, tone: Theme.textPrimary }, 2400);
    }

    // ── Caffeine (Super+\, Super+Shift+C, Controls, the cup) ───────────
    // In place of the old "Caffeine Mode · Activated" notification.
    Connections {
        target: Caffeine
        function onModeChanged() {
            if (!root.armed || !Caffeine.loaded) return;
            root.show({ kind: "caffeine", glyph: Caffeine.on ? Caffeine.icon : "coffee", label: Caffeine.on ? Caffeine.label : "Caffeine",
                value: !Caffeine.on ? "Off" : Caffeine.holdsUnlocked ? "Lock paused" : "", ring: -1, tone: Caffeine.on ? Theme.yellow : Theme.textSecondary }, 2400);
        }
    }

    // ── An event soon (services/Calendar): "Standup · in 10 min" ─────────
    // Ten minutes before, and again as it starts. Each once. What was said
    // is forgotten an hour after the event started (it grew by two keys per
    // event for the shell's life).
    property var announced: ({})
    Timer {
        interval: 30000; repeat: true; running: !Saver.sessionAway && Calendar.events.length > 0; triggeredOnStart: true
        onTriggered: {
            const now = Date.now();
            root.announced = MomentsLogic.forgetAnnounced(root.announced, now);
            for (const e of Calendar.events) {
                if (e.allDay) continue;
                const left = e.start - now;
                const key10 = e.start + "|" + e.title + "|10", key0 = e.start + "|" + e.title + "|0";
                if (left > 0 && left <= 10 * 60000 && left > 8 * 60000 && !root.announced[key10]) {
                    root.announced[key10] = true;
                    root.show({ kind: "event", glyph: "calendar-blank", label: e.title, value: "in " + Math.ceil(left / 60000) + " min", ring: -1, tone: Theme.textPrimary }, 6000);
                } else if (left <= 0 && left > -60000 && !root.announced[key0]) {
                    root.announced[key0] = true;
                    root.show({ kind: "event", glyph: "calendar-blank", label: e.title, value: "Now", ring: -1, tone: Theme.green }, 6000);
                }
            }
        }
    }

    // ── Power: the charger in and out, and charged ───────────────────────
    // Plugging in grows a card out of the island for 2.5 s (PowerCard): the
    // charging battery, "Connected", its ring filling to the charge. Unplugging
    // is a quieter, shorter moment (PowerMoment). Battery says when (plugNews:
    // a change the adapter kept for SETTLE_MS, never the first reading or a
    // reload). A loose plug says so once: a second change within 20 s only
    // updates one still showing.
    property real powerToldAt: 0
    readonly property bool powerShowing: (!!now && now.kind === "power") || (!!card && card.key === "power")
    Connections {
        target: Battery
        function onPlugNews(plug) {
            if (!root.armed) return;
            if (!root.powerShowing && Date.now() - root.powerToldAt < 20000) return;
            root.powerToldAt = Date.now();
            root.toldDone = false;
            root.sawCharging = Battery.raw.kind === "charging";
            root.plugMoment(plug);
        }
        function onKindChanged() { root.chargeDone(Battery.kind); }
        function onInfoChanged() { root.freshenPowerCard(); }
        function onRawChanged() { root.freshenPowerCard(); }
    }
    function powerReading() { return PowerLogic.plugOf(Battery.info.kind) === "in" ? Battery.info : Battery.raw; }
    function plugMoment(plug, ms) {
        if (plug === "in") return powerCard("in", ms);
        if (card && card.key === "power") dropCard();
        const m = PowerLogic.unplugMoment(Battery.info);
        const same = !!now && now.kind === "power" && now.mark === m.mark;
        show(Object.assign(m, { tone: Battery.toneOf(Battery.info), at: same ? now.at : Date.now() }), ms || PowerLogic.PLUG_OUT_MS);
    }
    function powerCard(how, ms) {
        if (now && now.kind === "power") dismissNow();
        const r = powerReading();
        const c = PowerLogic.plugCard(r, how === "done" ? "done" : "in");
        const same = !!card && card.key === "power" && card.title === c.title;
        return showCard(Object.assign(c, { at: same ? card.at : Date.now(), open: () => Island.open("power", Screens.focusedName, "pointer", "island") }), ms || PowerLogic.PLUG_CARD_MS);
    }
    function freshenPowerCard() {
        if (!card || card.key !== "power" || card.done || PowerLogic.plugOf(powerReading().kind) !== "in") return;
        const c = PowerLogic.plugCard(powerReading(), "in");
        if (c.title === card.title && c.detail === card.detail && c.battery === card.battery && c.mark === card.mark) return;
        card = Object.assign({}, card, c);
    }
    // Done charging, once each time it's plugged in: to the full, or to the
    // charge limit. Only a charge you watched finish.
    property bool toldDone: false
    property bool sawCharging: false
    function chargeDone(k) {
        if (k === "battery" || k === "none") { toldDone = false; sawCharging = false; return; }
        if (k === "charging") { sawCharging = true; return; }
        if (!armed || toldDone || !sawCharging || k !== "plugged") return;
        toldDone = true;
        powerCard("done");
    }

    // ── Displays: one plugged in or out ──────────────────────────────────
    // Its model and its mode; Hyprland fills those in a moment after.
    property var displays: ({})       // name → title
    function displayTitle(name) {
        const m = Hyprland.monitors.values.find(x => x.name === name);
        const o = m ? m.lastIpcObject || {} : {};
        const model = /^0x[0-9a-f]+$/i.test(o.model || "") ? "" : o.model;
        return { title: /^(eDP|LVDS|DSI)-/.test(name) ? "Built-in Display" : model || o.description || name,
                 detail: o.width ? o.width + " × " + o.height + (o.refreshRate ? " · " + Math.round(o.refreshRate) + " Hz" : "") : "" };
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "monitoraddedv2") {
                const name = String(event.data).split(",")[1] || "";
                if (!name || /^HEADLESS|^FALLBACK/.test(name)) return;
                displayAdded.names = displayAdded.names.concat([name]);
                Hyprland.refreshMonitors();
                displayAdded.restart();
            } else if (event.name === "monitorremovedv2") {
                const name = String(event.data).split(",")[1] || "";
                const t = root.displays[name];
                if (!t || !root.armed) return;
                root.lastGone = { key: "display:" + name, at: Date.now() };
                root.showCard({ key: "display:" + name, glyph: "monitor", image: "", title: t, state: "Disconnected",
                                tone: Theme.textSecondary, detail: "", battery: -1, gone: true, link: "" }, 3400);
                powerAfterDisplay.restart();
            }
        }
    }
    Timer {
        id: displayAdded
        property var names: []
        interval: 600
        onTriggered: {
            const name = names[names.length - 1];
            names = [];
            const t = root.displayTitle(name);
            const d = Object.assign({}, root.displays); d[name] = t.title; root.displays = d;
            if (!root.armed) return;
            Display.meetScreen(name, t, () => {
                root.showCard({ key: "display:" + name, glyph: "monitor", image: "", title: t.title, state: "Connected",
                                tone: Theme.green, detail: t.detail, battery: -1, gone: false, link: "",
                                open: () => Notifs.toggleCenter("controls", "pointer", Screens.focusedName) }, 4000);
                powerAfterDisplay.restart();
            });
        }
    }
    Timer {
        id: powerAfterDisplay
        interval: 2400
        onTriggered: {
            const c = root.card;
            if (!c || String(c.key).indexOf("display:") !== 0 || !PowerMode.switchedLately() || !PowerMode.label) return;
            if (String(c.detail || "").indexOf(PowerMode.label) >= 0) return;
            root.showCard(Object.assign({}, c, { detail: [c.detail, PowerMode.label].filter(x => x).join(" · ") }), 2600);
        }
    }
    Component.onCompleted: {
        Hyprland.refreshMonitors();
        const d = {};
        for (const m of Hyprland.monitors.values) d[m.name] = displayTitle(m.name).title;
        displays = d;
        netSeen();
    }

    // ── Drives: a USB stick or disk plugged in or out ───────────────────
    // udev says something changed; lsblk says what's there. Pulled out
    // while still mounted: it says so, in orange.
    property var drives: []           // [{ path, title, size, removable, mounted }]
    property bool drivesKnown: false
    property int driveRetry: 0
    property real driveStarted: 0
    Process {
        id: udevWatch
        running: true
        command: ["setpriv", "--pdeathsig", "KILL", "--", "udevadm", "monitor", "--udev", "--subsystem-match=block"]
        stdout: SplitParser { onRead: line => { if (/ (add|remove) /.test(line)) drivesLater.restart(); } }
        onStarted: root.driveStarted = Date.now()
        onExited: {
            const stable = root.driveStarted > 0 && Date.now() - root.driveStarted >= Theme.panelPollMs;
            root.driveRetry = stable ? 1 : root.driveRetry + 1;
            if (root.driveRetry > 6) return;
            udevRetry.interval = 1000 * Math.pow(2, root.driveRetry - 1);
            udevRetry.restart();
        }
    }
    Timer { id: udevRetry; onTriggered: udevWatch.running = true }
    Timer { id: drivesLater; interval: 1200; onTriggered: if (!lsblk.running) lsblk.running = true }
    Timer { interval: 2000; running: true; onTriggered: lsblk.running = true }
    function bytes(n) { return Sizes.bytes(n); }
    Process {
        id: lsblk
        command: ["lsblk", "-J", "-b", "-o", "PATH,TYPE,TRAN,HOTPLUG,RM,SIZE,LABEL,MODEL,VENDOR,MOUNTPOINTS"]
        stdout: StdioCollector {
            onStreamFinished: {
                let devs = [];
                try { devs = JSON.parse(text).blockdevices || []; } catch (e) { return; }
                const now = devs.filter(d => d.type === "disk" && d.tran === "usb" && d.hotplug).map(d => {
                    const parts = d.children || [];
                    const label = (parts.find(p => p.label) || {}).label || "";
                    const name = [d.vendor, d.model].filter(x => x && x.trim()).map(x => x.trim()).join(" ");
                    const mounts = parts.concat([d]).flatMap(p => (p.mountpoints || []).filter(m => m));
                    return { path: d.path, title: label || name || "USB Drive", size: root.bytes(d.size),
                             removable: !!d.rm, mounted: mounts.length > 0, part: (parts[0] || d).path };
                });
                const was = root.drives;
                root.drives = now;
                if (!root.drivesKnown) { root.drivesKnown = true; return; }
                if (!root.armed) return;
                const added = now.filter(x => !was.some(w => w.path === x.path));
                const gone = was.filter(w => !now.some(x => x.path === w.path));
                const glyph = d => d.removable ? "usb" : "hard-drive";
                if (added.length) {
                    const d = added[added.length - 1];
                    root.showCard({ key: "drive:" + d.path, glyph: glyph(d), image: "", title: d.title, state: "Connected",
                                    tone: Theme.green, detail: d.size, battery: -1, gone: false, link: "usb",
                                    open: () => root.openDrive(d.part) }, 4000);
                } else if (gone.length) {
                    const d = gone[gone.length - 1];
                    root.lastGone = { key: "drive:" + d.path, at: Date.now() };
                    root.showCard({ key: "drive:" + d.path, glyph: glyph(d), image: "", title: d.title,
                                    state: "Disconnected", tone: d.mounted ? Theme.orange : Theme.textSecondary,
                                    detail: d.mounted ? "Removed without ejecting" : "", battery: -1, gone: true, link: "usb" }, d.mounted ? 5000 : 3400);
                }
            }
        }
    }
    // Mounted already (an automounter), or mount it now; then the files.
    function openDrive(dev) {
        Apps.run(["sh", "-c", 'm=$(lsblk -nro MOUNTPOINT "$1" | head -n1); [ -n "$m" ] || m=$(udisksctl mount -b "$1" | sed -n "s/.* at //p"); [ -n "$m" ] && xdg-open "$m"', "sh", dev]);
    }

    // ── Network: the connection coming and going ─────────────────────────
    // NetworkManager's own connectivity (the property `nmcli general` reads),
    // pushed over D-Bus through Quickshell.Networking: nothing polls (this
    // was nmcli every 20 s). Unknown (NetworkManager not there yet) says
    // nothing either way.
    property bool online: true
    property string reach: "full"
    property bool onlineKnown: false
    readonly property int connectivity: Networking.connectivity
    onConnectivityChanged: netSeen()     // and once at start (Component.onCompleted above)
    function netSeen() {
        const c = Networking.connectivity;
        if (c === NetworkConnectivity.Unknown) return;
        const now = c === NetworkConnectivity.Full || c === NetworkConnectivity.Limited || c === NetworkConnectivity.Portal;
        const reach = c === NetworkConnectivity.Portal ? "portal" : c === NetworkConnectivity.Limited ? "limited" : now ? "full" : "none";
        const said = root.onlineKnown && root.armed ? Net.news(root.reach, reach) : null;
        if (said) root.show({ kind: "net", glyph: said.glyph, label: said.label, value: "", ring: -1, tone: Theme[said.tone] }, said.ms);
        root.reach = reach;
        root.online = now;
        root.onlineKnown = true;
    }

    // ── Agents (kittymux panes): one needs you, or finished ─────────────
    // From kittymux's own popup (Notifs.deliver), not its inbox: kittymux
    // already chose what deserves one (no idle notice after a finish, no
    // second report of the same question, no short run, nothing in the pane
    // you're looking at). Reading the inbox instead showed all of those, and
    // a merged repeat (its time moves on) twice. The inbox says when it's
    // answered.
    function kittyNote(item) {
        if (!item || item.popup || Settings.bar !== "island" || Settings.islandTucked) return;
        const st = item.agentState || (/needs you|asks|permission/i.test(item.status + " " + item.title) ? "waiting" : "done");
        const ev = Kittymux.eventById(item.event);
        const pane = { jump: item.jump };          // not the item: the center may drop it before you tap
        if (item.event && Kittymux.answered(item.event)) return;     // went there before the popup came
        if (Kittymux.onScreen(item.jump)) return;                     // you're looking at it
        const name = String((ev && ev.agent) || item.app || "Agent");
        // A tool asking for a password in a pane (sudo, ssh, git, pacman…)
        // isn't an agent: say what it is, with a key, not a robot.
        if (item.agentTool || (ev && ev.source === "tool")) {
            root.show({ kind: "agent", glyph: "key", label: "Password", value: name.toLowerCase() + " in kitty", ring: -1, tone: Theme.orange,
                        asks: true, go: () => Notifs.jumpTo(pane), list: root.openRecent }, 6000);
            return;
        }
        const needs = st === "waiting";
        if (root.splitOwnsNeeds && (needs || st === "done" || st === "limited")) return;
        const [kpid, kw] = String(item.jump || "").split(":");
        if (kpid && kw && !Agents.claim("pane:w" + kpid + "." + kw, needs ? "needs" : st)) return;
        const answerable = needs && Kittymux.canAnswer(Kittymux.running.find(r => r.key === "w" + kpid + "." + kw));
        // Which one: two Codex panes otherwise look the same. The tab's title
        // (the adapter moved the state out of it), kept short for the notch.
        let tab = String((ev && ev.tab) || item.title || "").replace(/\s+/g, " ").trim();
        if (tab.length > 22) tab = tab.slice(0, 21) + "…";
        const who = Kittymux.agentLabel(name);
        const id = item.event;
        root.show({
            kind: "agent", image: AgentArt.mark(name) || item.icon, glyph: "robot",
            label: tab && tab.toLowerCase() !== name.toLowerCase() ? who + " · " + tab : who,
            value: (needs ? (ev && ev.kind === "question" ? "Waiting" : "Needs you")
                    : st === "limited" ? "Hit a limit" : st === "error" ? "Error" : "Done"),
            ring: -1, tone: st === "error" ? Theme.red : needs || st === "limited" ? Theme.orange : Theme.green,
            // What the notch does with it (IslandRest): tap goes to that pane,
            // pull down lists the recent ones, swipe up marks it read.
            go: () => id ? Kittymux.jumpEvent(id) : Notifs.jumpTo(pane),
            dismiss: () => { if (id) Kittymux.ack(id); },
            // A prompt you can answer from here (Claude Code, Codex): pulled
            // down, the Agents panel with its Allow / Deny; else the list.
            list: needs && answerable ? (scr => Island.open("agents", scr || "", "pointer", "island")) : root.openRecent,
            // Waiting on you: it stays until it's answered (you went there, or
            // swiped it away), ten minutes at most.
            sticky: needs && !!id, event: id
        }, needs ? 600000 : st === "error" ? 8000 : 5000);
    }
    Connections {
        target: Kittymux
        function onInboxChanged() {
            // A waiting one that's been answered goes, showing or queued.
            if (root.now && root.now.sticky && root.now.event && Kittymux.answered(root.now.event)) root.dismissNow();
            if (root.queue.some(q => q.m.sticky && q.m.event && Kittymux.answered(q.m.event)))
                root.queue = root.queue.filter(q => !(q.m.sticky && q.m.event && Kittymux.answered(q.m.event)));
        }
    }

    // T3 Code's threads (Notifs, through its adapter): the thread, and how it
    // ended, in the adapter's tone.
    function agentNote(item) {
        if (!item || item.popup || Settings.bar !== "island" || Settings.islandTucked) return;
        const s = String(item.status || "").toLowerCase();
        const tone = item.statusTone;
        if (tone !== "critical" && root.splitOwnsNeeds) return;
        const value = tone === "critical" ? "Failed" : /limit/.test(s) ? "Hit a limit"
                    : tone === "caution" ? "Needs you" : "Done";
        const t = String(item.title || item.app);
        const hits = (T3Code.items || []).filter(i => i.title === t && i.provider);
        const thread = hits.length === 1 ? hits[0].thread : "";
        if (thread && !Agents.claim("t3:" + thread, tone === "critical" ? "error" : tone === "caution" ? "needs" : "done")) return;
        const provs = [...new Set(hits.map(i => Agents.t3Agent(i.provider)).filter(Boolean))];
        const ag = provs.length === 1 ? provs[0] : "";
        const brand = ag ? AgentArt.mark(ag) : "";
        const t3Icon = item.icon || NotifAdapters.entryIcon("t3code") || AgentArt.t3;
        show({
            kind: "agent", image: brand || t3Icon, t3Badge: brand ? t3Icon : "", glyph: "robot",
            label: t.length > 28 ? t.slice(0, 27).trim() + "…" : t,
            value: value, ring: -1,
            tone: tone === "critical" ? Theme.red : tone === "caution" ? Theme.orange : Theme.green,
            // T3 Code's own notification action opens that thread; once it's
            // gone, the thread that matters most.
            go: () => { if (item.notification && Notifs.invokeDefault(item)) T3Code.focus(); else if (thread) T3Code.openThread(thread); else root.openAgents(); },
            list: root.openRecent,
            sticky: tone === "caution", t3: true, t3Title: t
        }, tone === "caution" ? 600000 : tone === "critical" ? 8000 : 5000);
    }

    // ── Timers (services/Timers) ending ─────────────────────────────────
    Connections {
        target: Timers
        function onFinished(t) {
            if (t.pomo) {
                const n = t.pomo.phase === "work" ? (t.pomo.round === Timers.pomoRounds ? "Long break" : "Break") : "Focus";
                root.showCard({ key: "timer", kind: "timer", id: t.id, title: t.label + " done", sub: "Pomodoro · " + n + " now",
                                act: { secondary: ["Stop", () => { Sound.hush("phase"); Timers.stopPomo(); }], primary: ["Next phase", () => { Sound.hush("phase"); Timers.nextPhase(); }] } }, 8000);
                return;
            }
            const secs = Math.round((t.end - t.start) / 1000);
            root.showCard({ key: "timer", kind: "timer", id: t.id, title: t.label, sub: "Timer · " + Timers.label(secs) + " done",
                            act: { secondary: ["Repeat", () => { Sound.hush("timer"); Timers.start(secs, t.label); }], primary: ["Done", () => Sound.hush("timer")] } }, 8000);
        }
    }

    // ── Low battery (20 %, on battery; 10 % is the Alerts banner) ────────
    readonly property int pct: Battery.present ? Battery.pct : 100
    property bool warned: false
    onPctChanged: {
        if (!Battery.onBattery || pct > PowerLogic.LOW + 5) { warned = false; return; }
        if (armed && !warned && Battery.low) {
            warned = true;
            show({ kind: "battery", label: "Low Battery", value: pct + "%", ring: -1, tone: Battery.tone, glyph: "" }, 5000);
        }
    }
}
