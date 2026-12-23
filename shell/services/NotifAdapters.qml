// Per-app adapters: turn whatever an app sends over D-Bus into what the card
// should say. Apps are inconsistent (T3 Code's summary is always "Thread
// completed" and the thread is in the body; Ghostty sends an empty app name),
// so each rule below rewrites one app, and everything else gets the generic
// treatment. To support a new app, add an entry to `rules`.
//
// adapt() returns a plain object:
//   app         label shown in the card header
//   title       the headline
//   body        secondary text (may be empty)
//   status      small status line under the text (may be empty)
//   statusGlyph Nerd Font glyph for the status line
//   statusTone  "positive" | "caution" | "critical" | ""
//   icon        image source for the app icon ("" → glyph fallback)
//   groupKey    cards with the same key replace each other instead of stacking
//   focusClass  Hyprland window class to focus after the default action
//   severity    "critical" | "warning" | "normal" | "low" (optional: derived
//               from urgency and wording when an adapter doesn't set it)
//   url         opened by a click once the sender has gone (optional)
//   quiet       to the center only: no toast, no peek (optional)
//   calm        a toast but no peek out of the island (optional)
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import qs.config
import "links.mjs" as Links
import "appmatch.mjs" as Match
import "notifWeb.mjs" as Web
import "../config/agentRegistry.mjs" as R

Singleton {
    id: root

    readonly property var agentTitle: new RegExp("^(" + R.namePattern() + ")\\b", "i")
    readonly property var rules: [
        {
            match: n => !!(n.hints && n.hints["x-kuwai-agent-limit"]),
            adapt: n => {
                const h = n.hints;
                const driver = h["x-kuwai-driver"] || "";
                const icon = AgentArt.tile(driver) || root.entryIcon("t3code") || root.entryIcon("com.t3tools.T3Code");
                const sev = h["x-kuwai-severity"] || "warning";
                return {
                    app: n.appName || "Agent",
                    title: n.summary,
                    body: n.body,
                    status: h["x-kuwai-status"] || "",
                    statusGlyph: sev === "critical" ? "\u{f04c5}" : "\u{f04c5}",
                    statusTone: sev === "critical" ? "critical" : "caution",
                    icon: icon,
                    groupKey: h["x-kuwai-group"] || "agent-limit",
                    severity: sev === "critical" ? "critical" : "warning"
                };
            }
        },
        {
            match: n => Crashes.isAlert(n),
            adapt: n => ({
                app: "System",
                title: n.summary,
                body: n.body,
                status: n.hints["x-kuwai-app"] ? "Click to reopen" : "Click to find out why",
                statusGlyph: "\u{f0028}",
                statusTone: "caution",
                icon: root.entryIcon(n.hints["x-kuwai-app"] || "") || root.entryIcon("dialog-warning") || "",
                groupKey: "crash:" + (n.summary || ""),
                severity: "warning"
            })
        },
        {
            // hints: the status, the thread to group by, the link, and
            // whether it's quiet (a bot's: the center only) or calm (a toast,
            // no peek).
            match: n => !!(n.hints && n.hints["x-kuwai-feed"]),
            adapt: n => {
                const h = n.hints;
                return {
                    app: n.appName,
                    title: n.summary,
                    body: n.body,
                    status: h["x-kuwai-status"] || "",
                    statusGlyph: h["x-kuwai-glyph"] || "",
                    statusTone: h["x-kuwai-tone"] || "",
                    icon: root.imageOrIcon(n),
                    groupKey: h["x-kuwai-group"] || "",
                    focusClass: "",
                    url: h["x-kuwai-url"] || "",
                    feed: true,
                    full: h["x-kuwai-full"] || "",
                    thread: h["x-kuwai-thread"] || "",
                    quiet: h["x-kuwai-quiet"] === "1",
                    bulk: h["x-kuwai-bulk"] === "1",
                    calm: h["x-kuwai-calm"] === "1",
                    // The feed knows what this is (a failed run is its
                    // "warning"); with nothing from it the answer is
                    // "normal", not "let the wording decide": the body of a
                    // feed item is someone else's words. A bot's review
                    // comment quoting "[!WARNING] Review limit reached" was
                    // a warning nine times in one day's history.
                    severity: h["x-kuwai-severity"] || "normal"
                };
            }
        },
        {
            match: n => n.appName === "Shuush",
            adapt: n => {
                const h = n.hints || {};
                return {
                    app: "Shuush",
                    title: n.summary,
                    body: n.body,
                    status: h["x-kuwai-status"] || "",
                    statusGlyph: h["x-kuwai-glyph"] || "",
                    statusTone: h["x-kuwai-tone"] || "",
                    icon: root.imageOrIcon(n),
                    groupKey: h["x-kuwai-group"] || "shuush",
                    focusClass: "",
                    island: h["x-kuwai-island"] === "1",
                    calm: h["x-kuwai-calm"] === "1",
                    severity: "normal"
                };
            }
        },
        {
            // T3 Code: "Thread completed" / "Usage limit reached" + thread title
            match: n => /^T3 Code/.test(n.appName),
            adapt: n => {
                const thread = n.body || n.summary;
                const s = n.summary.toLowerCase();
                const tone = /fail|error/.test(s) ? "critical"
                           : /limit|input|approv|waiting|question|permission/.test(s) ? "caution"
                           : /complet|done|finish/.test(s) ? "positive" : "";
                const glyph = tone === "critical" ? "\u{f0028}"          // alert-circle
                            : /limit/.test(s) ? "\u{f04c5}"              // speedometer
                            : tone === "caution" ? "\u{f0b79}"           // chat-question
                            : tone === "positive" ? "\u{f05e0}" : "";   // check-circle
                return {
                    app: "T3 Code",
                    title: thread,
                    body: "",
                    status: n.body ? n.summary : "",
                    statusGlyph: glyph,
                    statusTone: tone,
                    icon: root.entryIcon("t3code") || root.entryIcon("com.t3tools.T3Code"),
                    severity: tone === "caution" || tone === "critical" ? "warning" : "",
                    groupKey: "t3:" + thread,
                    focusClass: "com.t3tools.T3Code"
                };
            }
        },
        {
            // Ghostty (OSC 9/777, command-finished, and Claude Code inside it)
            // sends no app name; its icon name comes through the image hint.
            match: n => n.desktopEntry === "com.mitchellh.ghostty" || /^ghostty$/i.test(n.appName),
            adapt: n => {
                const sum = String(n.summary || "").trim();
                const body = String(n.body || "").trim();
                const am = root.agentTitle.exec(sum);
                const agentApp = am ? R.productName(am[1]) : "";
                const bare = !!agentApp && sum.toLowerCase() === agentApp.toLowerCase() && !!body;
                const said = (sum + " " + body).toLowerCase();
                const tone = !agentApp ? "" : /fail|error/.test(said) ? "critical"
                           : /limit|input|approv|waiting|question|permission|needs/.test(said) ? "caution"
                           : /complet|done|finish/.test(said) ? "positive" : "";
                return {
                    app: agentApp || "Ghostty",
                    title: bare ? body : (n.summary || "Ghostty"),
                    body: bare ? "" : n.body,
                    status: "",
                    statusGlyph: "",
                    statusTone: tone,
                    icon: root.entryIcon("com.mitchellh.ghostty"),
                    groupKey: "ghostty:" + n.summary + "\n" + n.body,
                    focusClass: ""
                };
            }
        },
        {
            match: n => n.desktopEntry === "com.rtosta.zapzap" || /^(zapzap|whatsapp)$/i.test(String(n.appName || "").trim()),
            adapt: n => ({
                app: "WhatsApp",
                title: n.summary || "WhatsApp",
                body: n.body || "",
                status: "",
                statusGlyph: "",
                statusTone: "",
                icon: root.imageOrIcon(n) || root.entryIcon("com.rtosta.zapzap"),
                groupKey: n.summary ? "whatsapp:" + n.summary : "",
                focusClass: "com.rtosta.zapzap",
                category: "im",
                severity: "normal"
            })
        },
        {
            // Cider (4.0.9+) sends track changes as title + artist only: no
            // icon, no image hint. Its MPRIS player already has the new cover
            // (it updates just before the notification), so take it from there.
            match: n => n.desktopEntry === "cider" || /^cider$/i.test(n.appName),
            adapt: n => {
                const out = root.generic(n);
                const p = Array.from(Media.players || []).find(p => /cider/i.test((p.dbusName || "") + " " + (p.identity || "")));
                if (p && p.trackArtUrl && (!p.trackTitle || p.trackTitle === n.summary)) out.icon = p.trackArtUrl;
                return out;
            }
        }
    ]

    // "Copied to clipboard" confirmations (satty, grimblast, pickers…): the
    // clipboard island already shows every copy, with the thing itself, so
    // these would only say it twice. They're dropped, not shown or kept.
    function isCopyConfirmation(n) {
        // The title, the body, or both together (Satty: "Satty" / "Copied to clipboard").
        const rx = /^(the )?(image|screenshot|text|filepath|colou?r|link|path)?\s*(was )?copied (to|into) (the )?clipboard\b/i;
        const s = (n.summary || "").trim(), b = (n.body || "").trim(), t = (s + " " + b).trim();
        return t.length < 140 && (rx.test(t) || rx.test(b) || rx.test(s));
    }

    // kittymux's x-kittymux-state → the chip (bin/mux-notify; _TEXT in kittymux_scan).
    readonly property var kittymuxStates: ({
        waiting: { suffix: "needs you", label: "Needs you", glyph: "\u{f0026}", tone: "caution", plain: "Waiting for your input" },
        limited: { suffix: "hit a limit", label: "Hit a limit", glyph: "\u{f029a}", tone: "caution", plain: "Usage limit reached" },
        done: { suffix: "finished", label: "Done", glyph: "\u{f012c}", tone: "positive", plain: "Ready for your next prompt" },
        error: { suffix: "reported an error", label: "Error", glyph: "\u{f0159}", tone: "critical", plain: "Reported an error" }
    })
    function adapt(n) {
        const rule = rules.find(r => r.match(n));
        const out = rule ? rule.adapt(n) : generic(n);
        out.file = Links.savedFile(n.hints && n.hints["x-kuwai-file"]);
        out.shot = (n.hints && n.hints["x-kuwai-shot"] === "1") || (/^screenshot$/i.test(out.app || "") && !!out.file);
        if (out.shot && !out.groupKey) out.groupKey = "shot:" + (out.file || out.title);
        out.silent = isCopyConfirmation(n) || isNowPlaying(n);
        // A copy you asked for (a screenshot, the colour picker, a capture
        // tool): the island says "Copied" instead of a toast. Plain Ctrl+C
        // sends nothing, so nothing shows for it.
        out.copied = isCopyConfirmation(n);
        // kittymux sends its own art (the agent's mark with its mascot); show
        // the agent's real brand mark instead.
        // Its hints say which agent (x-kittymux-agent / -brand); the icon's
        // file name is the fallback for an older kittymux. The row then reads
        // as the agent ("Codex"), not the transport.
        const h = n.hints || {};
        if (/^kittymux$/i.test(n.appName || "")) {
            const m = String(n.appIcon || n.image || "").match(/notify\/([\w-]+)\.png$/);
            const agent = String(h["x-kittymux-agent"] || "").replace(/[^\w-]/g, "");
            const b = AgentArt.tile(String(h["x-kittymux-brand"] || "")) || AgentArt.tile(agent) || (m ? AgentArt.tile(m[1]) : "");
            if (b) out.icon = b;
            if (agent) out.app = R.agentName(agent);
            // Hierarchy: the app is the agent, the title which session (its
            // tab), the chip the state, the body what it asks. kittymux's
            // title is a sentence ("<tab> needs you") for any daemon; here
            // the state moves to the chip. Older ones without the hint keep
            // their title.
            const st = kittymuxStates[String(h["x-kittymux-state"] || "")];
            if (st) {
                const t = String(n.summary || "");
                if (t.endsWith(" " + st.suffix)) out.title = t.slice(0, -st.suffix.length - 1);
                out.status = st.label;
                out.statusGlyph = st.glyph;
                out.statusTone = st.tone;
                // A menu's own footer read as the question (kittymux before
                // affd54f): the plain wording instead.
                if (/enter to (select|confirm)|to navigate|esc to cancel/i.test(String(n.body || ""))) out.body = st.plain;
            }
        }
        // kittymux names the agent pane it's about (bin/mux-notify hints):
        // a click jumps there through kittymux, even from history later.
        // Only kittymux itself: any app can set hints, and one claiming to be
        // a waiting agent would get the notch's sticky "needs you".
        const fromMux = /^kittymux$/i.test(n.appName || "");
        const kpid = h["x-kittymux-pid"], kwin = h["x-kittymux-window"];
        out.jump = fromMux && /^\d+$/.test(String(kpid || "")) && /^\d+$/.test(String(kwin || "")) ? kpid + ":" + kwin : "";
        // Which inbox event it is and what state: the notch's moment follows
        // this popup (kittymux already chose what deserves one), and the
        // inbox says when it was answered.
        const kev = String(h["x-kittymux-event"] || ""), kst = String(h["x-kittymux-state"] || "");
        out.event = out.jump && /^[\w.-]{1,80}$/.test(kev) ? kev : "";
        if (out.event) out.groupKey = "kittymux:" + out.event;
        out.agentState = out.jump && kittymuxStates[kst] ? kst : "";
        out.agentTool = out.jump && h["x-kittymux-source"] === "tool";
        brandWebNotification(out);
        if (!out.icon) out.icon = imageOrIcon(n);
        out.severity = severityOf(n, out.severity);
        if (Platform.omarchy) Omarchy.adaptNotif(h, out);
        return out;
    }

    // A music player announcing the song (Cider, Spotify…): the island
    // already shows what's playing, so it neither toasts nor piles up in the
    // center. Its errors and anything else it says (sign-in, updates) still
    // come through: only the "now playing" kind is dropped — the song's own
    // title or artist, or the album art with nothing to act on.
    readonly property var playerApps: /^(cider|spotify|music|apple music|rhythmbox|amberol|tidal|tidal-hifi|youtube music|elisa|strawberry|lollypop|ncspot|mpd|mpdris|g4music|gapless|feishin|supersonic)$/i
    function isNowPlaying(n) {
        if (!playerApps.test(String(n.appName || "").trim())) return false;
        if (n.urgency === NotificationUrgency.Critical) return false;
        const text = (n.summary || "") + " " + (n.body || "");
        if (warns(text)) return false;
        const p = Media.active;
        const norm = x => String(x || "").toLowerCase().trim();
        const t = norm(text);
        const song = p && ((norm(p.trackTitle).length > 1 && t.includes(norm(p.trackTitle))) || (norm(p.trackArtist).length > 1 && t.includes(norm(p.trackArtist))));
        const art = !!n.image && !(n.actions && n.actions.some(a => a.identifier !== "default"));
        return song || art;
    }

    // Critical is the sender's call (urgency); it always wins. Warnings are
    // the adapter's call, or the wording's: "battery low", "failed", …
    readonly property var warningWords: /\b(warning|battery low|low battery|critically low|failed|failure|errors?|limit reached|disconnected|overheat\w*)\b/i
    // Good news that mentions failure isn't a warning: "0 failed", "no
    // errors", or a title that says it passed / succeeded.
    function warns(text) {
        const t = String(text || "").replace(/\b(0|no|zero)\s+(failed|failures?|errors?|warnings?)\b/gi, "");
        return warningWords.test(t);
    }
    function severityOf(n, suggested) {
        if (n.urgency === NotificationUrgency.Critical) return "critical";
        if (suggested) return suggested;
        const category = (n.hints && n.hints.category) || "";
        const good = /\b(passed|succeeded|successful(ly)?|completed|done)\b/i.test(n.summary || "") && !warns(n.summary);
        if (/error|warning/.test(category) || (!good && warns(n.summary + " " + n.body))) return "warning";
        if (n.urgency === NotificationUrgency.Low) return "low";
        return "normal";
    }

    function generic(n) {
        const entry = lookupEntry(n);
        return {
            app: n.appName || (entry ? entry.name : "") || "Notification",
            title: n.summary,
            body: n.body,
            status: "",
            statusGlyph: "",
            statusTone: "",
            icon: imageOrIcon(n),
            groupKey: "",
            focusClass: ""
        };
    }

    // ── Icon resolution ──────────────────────────────────────────────────
    // Order: the notification's own image (screenshots, album art, avatars),
    // its app icon, then the icon of its desktop entry, looked up by the
    // desktop-entry hint or, failing that, by app name.
    function localImage(src) { return /^(file:|image:\/\/|\/)/.test(String(src || "")) ? (String(src).startsWith("/") ? "file://" + src : String(src)) : ""; }
    function imageOrIcon(n) {
        if (localImage(n.image)) return localImage(n.image);
        const own = iconSource(n.appIcon);
        if (own) return own;
        const entry = lookupEntry(n);
        return entry ? iconSource(entry.icon) : "";
    }

    // An icon that survives a restart: the notification's own image may be
    // an in-memory handle (image://qsimage/…) or a temp file that's gone.
    function lastingIcon(n, icon) {
        if (!/^image:\/\/qsimage\//.test(icon) && !/^file:\/\/\/tmp\//.test(icon)) return icon;
        const own = iconSource(n.appIcon);
        if (own && !/^file:\/\/\/tmp\//.test(own)) return own;
        const entry = lookupEntry(n);
        return entry ? iconSource(entry.icon) : "";
    }

    function resolveIcon(item) {
        if (!item) return "";
        return item.icon ? AgentArt.tileOf(item.icon) : appIcon(item);
    }
    function appIcon(item) {
        const app = String(item.app || "");
        const agent = AgentArt.tile(app.replace(/\s+(Code|CLI|Agent)$/i, ""));
        if (agent) return agent;
        const alias = ({ "t3 code": "t3code", "t3": "t3code", "whatsapp": "com.rtosta.zapzap", "zapzap": "com.rtosta.zapzap" })[app.toLowerCase()];
        return (alias && entryIcon(alias)) || iconForApp(app);
    }
    function iconChain(item) {
        if (!item) return [];
        const own = resolveIcon(item), app = appIcon(item);
        return own === app ? [own].filter(s => s) : [own, app].filter(s => s);
    }
    readonly property string tileDir: AgentArt.tiles

    function brandWebNotification(item) {
        Web.brand(item, tileDir);
    }

    function mergeWebCopy(items, n, a) {
        const row = Web.copyOf(items, a, n, Date.now());
        if (!row) return false;
        if (row.notification === n) return true;
        if (row.app === Web.service(a.app) && row.app !== a.app) {
            n.expire();
        } else {
            const remaining = row.timeLeft ? row.timeLeft() : row.remaining;
            row.letGo();
            row.notification = n;
            row.apply(n, a);
            row.remaining = remaining;
            if (row.syncExpiry) row.syncExpiry();
        }
        return true;
    }

    function iconForApp(app) {
        const tile = Web.icon(app, tileDir);
        if (tile) return tile;
        const parts = String(app || "").split(" · ").filter(p => p);
        for (const name of [app].concat(parts.length > 1 ? parts : [])) {
            if (parts.length > 1 && name === "WhatsApp" && entryIcon("com.rtosta.zapzap")) return entryIcon("com.rtosta.zapzap");
            const e = DesktopEntries.heuristicLookup(name) || entryNamed(name);
            const icon = e ? iconSource(e.icon) : "";
            if (icon) return icon;
        }
        return "";
    }
    readonly property var namedEntries: ({ all: null, names: {} })
    function entryNamed(name) {
        const all = DesktopEntries.applications.values, c = namedEntries;
        if (c.all !== all || c.count !== all.length) { c.all = all; c.count = all.length; c.names = {}; }
        if (!Object.prototype.hasOwnProperty.call(c.names, name)) c.names[name] = Match.entryNamed(name, all);
        return c.names[name];
    }

    function lookupEntry(n) {
        return (n.desktopEntry && (DesktopEntries.byId(n.desktopEntry) || DesktopEntries.heuristicLookup(n.desktopEntry)))
            || (n.appName && (DesktopEntries.heuristicLookup(n.appName) || entryNamed(n.appName)))
            || null;
    }

    function entryIcon(id) {
        const e = DesktopEntries.byId(id);
        return e ? iconSource(e.icon) : "";
    }

    // Each theme icon name is looked up once a session. Qt's icon loader
    // crashed the shell inside this lookup as the center opened (2026-11-20
    // 21:47, a segfault in QIconLoader::findIconHelper during a binding):
    // opening it asked for every row's and every stream's icon again, each
    // time. A name already asked is answered from here.
    // Mutated in place, never reassigned: bindings call this, and writing a
    // property they read would be a binding loop.
    readonly property var iconCache: ({ names: {}, count: 0, misses: {} })
    property int iconRev: 0
    function iconSource(icon) {
        void root.iconRev;
        if (!icon) return "";
        if (icon.startsWith("/")) return "file://" + icon;
        if (/^(file|image):/.test(icon)) return icon;
        if (/^[a-z][a-z0-9+.-]*:/i.test(icon)) return "";
        const c = iconCache;
        if (Object.prototype.hasOwnProperty.call(c.names, icon)) return c.names[icon];
        const p = Quickshell.iconPath(icon, true);
        if (c.count >= 500) { c.names = {}; c.count = 0; }
        c.names[icon] = p; c.count++;
        if (!p) {
            const keys = Object.keys(c.misses);
            if (keys.length >= 200) for (const k of keys) delete c.misses[k];
            c.misses[icon] = true;
            iconScan.restart();
        }
        return p;
    }

    function applyIconResolutions(text) {
        const c = iconCache;
        let hit = false;
        for (const line of String(text || "").split("\n")) {
            const tab = line.indexOf("\t");
            if (tab < 1) continue;
            const path = line.slice(tab + 1).trim();
            if (!path) continue;
            const name = line.slice(0, tab);
            c.names[name] = "file://" + path; c.count++;
            delete c.misses[name];
            hit = true;
        }
        if (hit) root.iconRev++;
    }

    Timer {
        id: iconScan
        interval: Theme.durSettle
        onTriggered: {
            if (iconResolve.running) { restart(); return; }
            const names = Object.keys(root.iconCache.misses);
            if (!names.length) return;
            iconResolve.command = [Paths.bin + "/kuwai-icons", "resolve"].concat(names);
            iconResolve.running = true;
        }
    }
    Process {
        id: iconResolve
        stdout: StdioCollector { onStreamFinished: root.applyIconResolutions(text) }
    }
    readonly property bool away: Saver.sessionAway
    property bool refreshIcons: false
    onAwayChanged: if (!away && refreshIcons) { refreshIcons = false; iconScan.restart(); }
    Connections {
        target: DesktopEntries
        function onApplicationsChanged() {
            root.namedEntries.names = {};
            if (!Object.keys(root.iconCache.misses).length) return;
            if (root.away) root.refreshIcons = true;
            else iconScan.restart();
        }
    }
}
