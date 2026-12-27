import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import qs.config
import qs.modules.voxtype

ShellRoot {
    Window {
        id: stage
        visible: true
        width: 1200; height: 320
        color: "#000000"

        readonly property real scale: Number(Quickshell.env("KUWAI_UI_TEXT_SCALE") || 1)
        readonly property string only: Quickshell.env("KUWAI_PILL_FRAMES") || ""
        readonly property string rt: "/run/test"
        readonly property var pal: Theme.dictation
        property var pill: null
        property var pillComp: null
        property int at: -1
        property real t0: Date.now()
        property string voice: "none"

        readonly property string seen: "so the idea is we cache the tokens"
        function now() { return Date.now(); }
        function rec(o) { return JSON.stringify(Object.assign({ at_ms: Date.now() }, o)); }
        function ask(o) { return rec(Object.assign({ result: "ask", until_ms: Date.now() + 6000, ask_id: "k1a2b3", choices: ["c0ffee01", "c0ffee02", "c0ffee03"] }, o)); }

        readonly property var states: [
            ["d-listening", "Listening, words on the ticker", {}, { take: "101" }, [[200, () => st("streaming")], [260, () => voice = "loud"], [700, () => words("so the idea is we")], [1100, () => words(seen)], [1600, null]]],
            ["d-press", "The key, before the daemon (vox-press)", {}, { take: "101" }, [[200, () => pressKey("hold")], [520, null]]],
            ["d-private", "Private field", {}, { take: "101", sensitive: true }, [[200, () => st("streaming")], [260, () => voice = "loud"], [1300, null]]],
            ["d-quiet", "Too quiet", {}, { take: "101" }, [[200, () => { st("streaming"); pill.localStart = Date.now() - 3200; }], [260, () => voice = "quiet"], [1500, null]]],
            ["d-mic", "Mic not reaching dictation (live)", {}, { take: "101", mic: "unfed" }, [[200, () => { st("streaming"); pill.localStart = Date.now() - 3000; }], [260, () => voice = "muted"], [1800, null]]],
            ["d-writing", "Writing (polishing)", {}, { take: "101" }, [[200, () => st("streaming")], [260, () => voice = "loud"], [600, () => words(seen)], [900, () => { voice = "none"; st("transcribing"); }], [1500, null]]],
            ["d-cleaning", "Cleaning up, no words shown", {}, { take: "101" }, [[200, () => pressKey("hold")], [240, () => st("streaming")], [260, () => voice = "loud"], [900, () => { voice = "none"; pressKey("release"); }], [980, () => st("transcribing")], [2300, null]]],
            ["d-cleaning-private", "Cleaning up in a private field", {}, { take: "101", sensitive: true }, [[200, () => st("streaming")], [260, () => voice = "loud"], [900, () => { voice = "none"; st("transcribing"); }], [1500, null]]],
            ["d-queued", "Queued (+1): one take still writing", {}, { take: "101" }, [[200, () => st("streaming")], [260, () => voice = "loud"], [600, () => st("transcribing")], [700, () => put("voxtype/take_id", "102")], [1000, () => st("streaming")], [1600, null]]],
            ["d-delivered", "Delivered", {}, { take: "101" }, ending("delivered", 420)],
            ["d-clipboard", "Copied · paste it", {}, { take: "101" }, ending("clipboard_only", 700)],
            ["d-recovered", "Kept: bring it back", {}, { take: "101" }, ending("recovered", 700)],
            ["d-failed", "Couldn’t write that out", {}, { take: "101" }, ending("failed", 700)],
            ["d-untyped", "Couldn’t type it", {}, { take: "101" }, ending("output_failed", 700)],
            ["d-silent", "Silent: mic not reaching", {}, { take: "101", mic: "unfed" }, ending("no_input", 900)],
            ["d-nothing", "Didn’t hear anything", {}, { take: "101" }, ending("no_speech", 600)],
            ["d-cancelled", "Cancelled", {}, { take: "101" }, ending("cancelled", 400)],
            ["d-private-end", "Private · not typed", {}, { take: "101" }, ending("private_not_inserted", 700)],
            ["d-stopped", "Daemon gone: stopped", {}, { take: "101", pid: "999999" }, [[200, () => st("streaming")], [260, () => voice = "loud"], [800, () => pill._checkDaemon()], [1500, null]]],
            ["c-listening", "Command: listening", {}, { take: "201" }, [[100, () => put("voxtype/do.json", rec({ result: "listening", take_id: "201", class: "kitty", verb: "listen" }))], [200, () => st("streaming")], [260, () => voice = "loud"], [1300, null]]],
            ["c-heard", "Command: the words heard", {}, { take: "201" }, [[100, () => put("voxtype/do.json", rec({ result: "listening", take_id: "201", class: "kitty", verb: "listen" }))], [200, () => st("streaming")], [260, () => voice = "loud"], [700, () => { pill.liveText = "go to workspace three"; }], [1300, null]]],
            ["c-agent", "Command over an agent asking", {}, { take: "201" }, [[100, () => put("voxtype/do.json", rec({ result: "listening", take_id: "201", class: "kitty", verb: "listen", ask: "Claude · rice wants to run bun test" }))], [200, () => st("streaming")], [260, () => voice = "loud"], [1300, null]]],
            ["c-working", "Command: matching what was said", {}, { take: "201" }, [[100, () => put("voxtype/do.json", rec({ result: "listening", take_id: "201", class: "kitty" }))], [200, () => st("streaming")], [260, () => voice = "loud"], [700, () => { pill.liveText = "press enter"; }], [900, () => { put("voxtype/do.json", rec({ result: "hearing", take_id: "201", class: "kitty" })); voice = "none"; st("transcribing"); }], [1500, null]]],
            ["c-did", "Command done: Pressed Enter", {}, { take: "201" }, command(() => rec({ result: "did", take_id: "201", class: "kitty", verb: "keys", say: "Pressed Enter" }), 600)],
            ["c-sent", "F10 tap: Sent · T3 Code", {}, {}, [[200, () => put("voxtype/do.json", rec({ result: "sent", take_id: "101", class: "com.t3tools.T3Code" }))], [800, null]]],
            ["c-miss", "Didn’t catch that", {}, { take: "201" }, command(() => rec({ result: "miss", take_id: "201", class: "kitty", verb: "miss", heard: "frobnicate the widget" }), 700)],
            ["c-near", "Did you mean …? (a card)", {}, { take: "201" }, command(() => ask({ take_id: "201", class: "kitty", verb: "teach", say: "Did you mean “go to zen”?", heard: "go to then", choices: ["c0ffee01"] }), 800)],
            ["c-not", "Can’t read it all · go to it", {}, { take: "201" }, command(() => rec({ result: "not", take_id: "201", class: "kitty", verb: "allow", say: "Can’t read it all · go to it" }), 700)],
            ["c-help", "What can I say", {}, { take: "201" }, command(() => rec({ result: "help", take_id: "201", class: "kitty", verb: "help", say: "You can say", hint: ["send", "scratch that", "go to T3 Code", "workspace 3"] }), 700)],
            ["c-yesno", "Card: yes or no (voice)", {}, { take: "201" }, command(() => ask({ take_id: "201", class: "kitty", verb: "close", say: "Close kitty?", voice: true, choices: ["c0ffee01"] }), 800)],
            ["c-which", "Card: Allow which?", {}, { take: "201" }, command(() => ask({ take_id: "201", class: "kitty", verb: "allow", say: "Allow which?", voice: true, options: [{ n: 1, say: "Claude · rice" }, { n: 2, say: "Codex · shuush" }], choices: ["c0ffee01", "c0ffee02"] }), 800)],
            ["c-doit", "Card: Do it in …?", {}, { take: "201" }, command(() => ask({ take_id: "201", class: "kitty", verb: "keys", say: "Do it in T3 Code?", voice: true, what: "T3 Code isn’t in front any more · Pressed Enter", choices: ["c0ffee01"] }), 800)],
            ["c-hidden", "Card while the screen is shared", { hide: true }, { take: "201" }, command(() => ask({ take_id: "201", class: "kitty", verb: "allow", say: "Allow which?", voice: true, options: [{ n: 1, say: "Claude · rice" }, { n: 2, say: "Codex · shuush" }], choices: ["c0ffee01", "c0ffee02"] }), 800)],
            ["v-contrast", "Card, high contrast", { contrast: true }, { take: "201" }, command(() => ask({ take_id: "201", class: "kitty", verb: "close", say: "Close kitty?", voice: true, choices: ["c0ffee01"] }), 800)],
            ["v-still", "Kept, reduced motion", { still: true }, { take: "101" }, ending("recovered", 300)],
            ["s-floating", "Under the floating island", { under: { "": 48 } }, { take: "101", island: [6, 34, 200] }, listening(seen)],
            ["s-peek", "Under the island, grown for a notification", { under: { "": 204 } }, { take: "101", island: [6, 196, 360] }, listening(seen)],
            ["s-glide", "The island grows mid-take: the pill glides down", {}, { take: "101" }, [[200, () => st("streaming")], [260, () => voice = "loud"], [500, () => words(seen)], [700, () => { put("kuwai/voxtype-pill.json", JSON.stringify(Object.assign(stage.wishOf(stage.states[stage.at]), { under: { "": 204 } }))); stage.island = [6, 196, 360]; }], [760, null]]],
            ["s-other", "The island on another screen only: the pill's own place", { under: { "DP-9": 48 } }, { take: "101", island: [] }, listening(seen)],
            ["s-away", "Focus moved off the take's window", { away: true }, { take: "101" }, [[200, () => st("streaming")], [260, () => voice = "loud"], [1300, null]]],
            ["s-long", "A long take: one line, the oldest words fade out", {}, { take: "101" }, listening(long)],
            ["f-final", "Live words, then the cleaned text replaces them", {}, { take: "101" }, [[200, () => st("streaming")], [260, () => voice = "loud"], [400, () => words("so the idea is")], [600, () => words("so the idea is so the idea is we cache")], [800, () => { voice = "none"; st("transcribing"); }], [900, () => put("voxtype/pp_final", Date.now() + "\nSo the idea is we cache.")], [1400, null]]],
            ["f-burst", "Twenty new words in one update", {}, { take: "101" }, [[200, () => st("streaming")], [260, () => voice = "loud"], [400, () => words("first words here")], [600, () => words("first words here " + burst)], [1100, null]]],
            ["x-seat-gone", "After an ending the seat file is gone", {}, { take: "101" }, ending("ok", 1600)],
            ["k-listen", "Kuu out, F10 held: the pill docked beside it", {}, { take: "201", kuu: "listen" }, [[100, () => put("voxtype/do.json", rec({ result: "listening", take_id: "201", class: "kitty", verb: "listen" }))], [200, () => st("streaming")], [260, () => voice = "loud"], [700, () => { pill.liveText = "show displays"; }], [1300, null]]],
            ["k-wake", "Kuu out on the wake phrase: which panel", {}, { kuu: "listen" }, [[200, () => put("voxtype/do.json", rec({ result: "listening", verb: "wake" }))], [900, null]]],
            ["k-think", "Kuu thinking: the pill matches what was said", {}, { take: "201", kuu: "think" }, [[100, () => put("voxtype/do.json", rec({ result: "listening", take_id: "201", class: "kitty" }))], [200, () => st("streaming")], [260, () => voice = "loud"], [700, () => { pill.liveText = "close kitty"; }], [900, () => { put("voxtype/do.json", rec({ result: "hearing", take_id: "201", class: "kitty" })); voice = "none"; st("transcribing"); }], [1500, null]]],
            ["k-ask", "Kuu asks a wake question: Open or Leave it", {}, { kuu: "ask" }, [[200, () => put("voxtype/do.json", ask({ verb: "wake", say: "Show displays?", voice: true, choices: ["c0ffee01"] }))], [1000, null]]],
            ["k-review", "Kuu asks: Review beside the answer", {}, { take: "201", kuu: "ask" }, command(() => ask({ take_id: "201", class: "kitty", verb: "close", say: "Close kitty?", voice: true, choices: ["c0ffee01"] }), 800)],
            ["k-speak", "Kuu speaks the wake reply: its words in the pill", {}, { kuu: "speak" }, [[200, () => put("voxtype/do.json", rec({ result: "did", verb: "wake", say: "Show sound" }))], [400, () => put("voxtype/wake-speaking.json", JSON.stringify({ at_ms: Date.now(), command: "show sound" }))], [1100, null]]],
            ["k-done", "Kuu done", {}, { take: "201", kuu: "done" }, command(() => rec({ result: "did", take_id: "201", class: "kitty", verb: "keys", say: "Pressed Enter" }), 600)],
            ["k-miss", "Kuu missed it", {}, { take: "201", kuu: "miss" }, command(() => rec({ result: "miss", take_id: "201", class: "kitty", verb: "miss", heard: "frobnicate the widget" }), 700)],
            ["k-cancel", "Kuu leaves it", {}, { take: "201", kuu: "rest" }, command(() => rec({ result: "cancelled", take_id: "201", class: "kitty", verb: "cancel" }), 500)],
            ["k-fold", "Kuu about to hop: the pill folds toward it and says so", {}, { take: "201", kuu: "done" }, command(() => rec({ result: "did", take_id: "201", class: "kitty", verb: "keys", say: "Pressed Enter" }), 300).slice(0, -1).concat([[1500, () => put("kuwai/voxtype-pill.json", JSON.stringify(Object.assign(stage.wishOf(stage.states[stage.at]), stage.kuuWish("fold", 2))))], [1900, null]])],
            ["k-gone", "Kuu gone: the pill takes its own seat again", {}, { take: "201", kuu: "gone" }, command(() => rec({ result: "did", take_id: "201", class: "kitty", verb: "keys", say: "Pressed Enter" }), 200).slice(0, -1).concat([[1350, () => put("kuwai/voxtype-pill.json", JSON.stringify(Object.assign(stage.wishOf(stage.states[stage.at]), stage.kuuWish("gone", 3))))], [1700, null]])],
            ["f-queued", "The next take while the last is written", {}, { take: "101" }, [[200, () => st("streaming")], [260, () => voice = "loud"], [400, () => words("the first take")], [600, () => st("transcribing")], [700, () => put("voxtype/take_id", "102")], [800, () => st("streaming")], [900, () => words("")], [1000, () => words("second")], [1200, () => words("second take")], [1600, null]]]
        ]
        readonly property string long: "okay so for the pill I think the thing that matters most is that it never reads the same words out twice"
        readonly property string burst: "one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty"
        function listening(t) { return [[200, () => st("streaming")], [260, () => voice = "loud"], [600, () => words(t)], [1300, null]]; }
        property var island: [0, 34, 200]

        function ending(outcome, after) {
            return [[200, () => st("streaming")], [260, () => voice = "loud"], [600, () => words(seen)], [900, () => { voice = "none"; st("transcribing"); }],
                    [1150, () => put("voxtype/outcome.json", rec({ outcome: outcome, take_id: "101", session_started_at_ms: t0, chars: outcome === "ok" ? 34 : 0 }))],
                    [1200, () => st("idle")], [1200 + after, null]];
        }
        function command(result, after) {
            return [[100, () => put("voxtype/do.json", rec({ result: "listening", take_id: "201", class: "kitty" }))], [200, () => st("streaming")], [260, () => voice = "loud"],
                    [700, () => { put("voxtype/do.json", rec({ result: "hearing", take_id: "201", class: "kitty" })); voice = "none"; st("transcribing"); }],
                    [900, () => st("idle")], [1100, () => put("voxtype/do.json", result())], [1100 + after, null]];
        }
        function st(s) { pill.daemonState = s; }
        function words(t) { pill.liveText = t; }
        property int presses: 0
        function pressKey(kind) { pressAt = Date.now(); put("kuwai/vox-press", kind + " " + (++presses) + "\n"); }
        property real pressAt: 0
        FrameAnimation {
            running: stage.pressAt > 0 && !!stage.pill
            onTriggered: {
                const c = stage.cardOf();
                if (c && c.opacity > 0.02) { console.log("PRESS_FRAME " + (Date.now() - stage.pressAt)); stage.pressAt = 0; }
            }
        }

        QtObject {
            id: fakeAudio
            property bool running: true
            signal frameReceived(real peak, real rms, bool vad, real tsMs)
            signal disconnected()
        }
        QtObject {
            id: fakeTheme
            property var config: ({ position: "bottom-center", margin_px: 48, offset_x: 0, offset_y: 0 })
            function color(role, fallback) { return fallback; }
        }
        Timer {
            interval: 20; repeat: true; running: stage.voice !== "none"
            onTriggered: {
                const t = (Date.now() - stage.t0) / 1000;
                const noise = 0.0011 + Math.random() * 0.0003;
                let p = noise;
                if (stage.voice === "loud") p = Math.max(noise, 0.06 * Math.abs(Math.sin(t * 9)) * (0.55 + 0.45 * Math.sin(t * 1.7)) + Math.random() * 0.01);
                else if (stage.voice === "quiet") p = noise + Math.random() * 0.0004;
                else if (stage.voice === "muted") p = 0;
                fakeAudio.frameReceived(p, p * 0.6, p > 0.01, Date.now());
            }
        }

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: "#2b3a55" }
                GradientStop { position: 0.55; color: "#4a3f63" }
                GradientStop { position: 1; color: "#1d2433" }
            }
        }
        Rectangle {
            x: 120; y: 24; width: 960; height: 300; radius: 18
            color: "#0e0e11"; border.width: 2; border.color: "#33333a"
            Column {
                x: 32; y: 232; spacing: 10
                Repeater {
                    model: ["kuwai · Dictation pill states", "The pill owns every take: dictation and commands.", "Endings, cards and the microphone, at the pill's own quality."]
                    Text { required property string modelData; required property int index; text: modelData; color: index === 0 ? "#e4e4e7" : "#a1a1aa"; font.pixelSize: index === 0 ? 15 : 13 }
                }
            }
        }
        Rectangle {
            visible: stage.island.length === 3
            x: (stage.width - width) / 2
            y: stage.island[0] || 0
            width: stage.island[2] || 0
            height: stage.island[1] || 0
            radius: stage.island[0] > 0 ? Math.min(height / 2, 22) : 14
            color: "#000000"
            Rectangle { visible: stage.island[0] === 0; width: parent.width; height: parent.radius; color: "#000000" }
        }
        Item { id: pillLayer; anchors.fill: parent }

        function fail(r) { console.log("UI_SMOKE_FAILED: " + r); Qt.quit(); }
        function find(item, pred) { if (pred(item)) return item; for (const c of item.children || []) { const f = find(c, pred); if (f) return f; } return null; }
        function cardOf() { return pill ? find(pill, c => c.fullW !== undefined && c.morph !== undefined) : null; }

        property var views: ({})
        Component { id: viewComp; FileView { blockWrites: true; printErrors: false } }
        function put(name, text) {
            let v = views[name];
            if (!v) { v = viewComp.createObject(stage, { path: rt + "/" + name }); const n = Object.assign({}, views); n[name] = v; views = n; }
            v.setText(text);
        }
        Process { id: files; onExited: stage.afterFiles() }
        property var afterFiles: function() {}
        function wishOf(s) {
            const w = Object.assign({ style: "ticker", textScale: scale, under: { "": 42 }, palette: { listening: pal.listening, writing: pal.writing, done: pal.done, warn: pal.warn, bad: pal.bad }, skin: { fill: String(Theme.satelliteFill), ink: String(Theme.textPrimary), edge: String(Theme.edge(0)) } }, s[2]);
            return s[3].kuu ? Object.assign(w, { under: { "R": 42 } }, kuuWish("open", 1)) : w;
        }
        readonly property real kuuSize: Math.min(Theme.sp(124), 158)
        readonly property var kuuBox: ({ x: width - 140 - kuuSize, y: height - Theme.s4 - kuuSize, w: kuuSize, h: kuuSize })
        function kuuWish(state, seq) {
            const b = kuuBox;
            const k = { v: 1, turn: "t_rehearse", seq: seq, state: state, monitor: "R" };
            if (state !== "gone") Object.assign(k, { anchor: { x: Math.round(b.x + b.w / 2), y: Math.round(b.y + b.h / 2) }, side: "left",
                                                     room: { x: Theme.s4, y: Theme.s4, w: Math.round(b.x - Theme.s2 - Theme.s4), h: height - Theme.s4 * 2 }, maxW: Theme.sp(Theme.cardWNarrow) });
            return { seat: state === "gone" ? "" : "kuu", kuu: k };
        }
        readonly property string kuuPose: at >= 0 && at < states.length ? String(states[at][3].kuu || "") : ""
        CompanionCard {
            id: kuuCard
            z: 1
            visible: stage.kuuPose !== "" && stage.kuuPose !== "gone" && !!stage.pill
            cue: ({ pose: stage.kuuPose || "rest" })
            x: stage.kuuBox.x + stage.kuuBox.w - width
            y: stage.kuuBox.y - (height - stage.kuuBox.h) / 2
        }
        function prepare(s, then) {
            afterFiles = then;
            const wish = wishOf(s);
            island = s[3].island || [0, 34, 200];
            const before = s[3];
            const mic = before.mic === "unfed" ? JSON.stringify({ ok: false, why: "unfed", say: "Your microphone isn’t reaching dictation", detail: "Easy Effects has no microphone to use" }) : JSON.stringify({ ok: true, why: "ok" });
            files.command = ["sh", "-c", 'mkdir -p "$1/voxtype" "$1/kuwai"; cd "$1"; rm -f voxtype/sensitive_field voxtype/do.json voxtype/wake-speaking.json voxtype/outcome.json voxtype/pid kuwai/vox-press kuwai/voxtype-pill-seat.json;'
                             + ' printf %s "$2" > kuwai/voxtype-pill.json; printf %s "$3" > voxtype/take_id; printf %s "$4" > mic.json;'
                             + ' printf %s \'{"address":"0xa","class":"com.t3tools.T3Code","title":"kuwai","pid":7}\' > voxtype/target_window;'
                             + ' [ "$5" = 1 ] && : > voxtype/sensitive_field; [ -n "$6" ] && printf %s "$6" > voxtype/pid; :',
                             "sh", rt, JSON.stringify(wish), before.take || "", mic, before.sensitive ? "1" : "0", before.pid || ""];
            files.running = true;
        }

        property var steps: []
        Timer { id: stepper; onTriggered: stage.runStep() }
        property real stepT0: 0
        function runStep() {
            const s = steps.shift();
            if (!s) return;
            if (s[1] === null) { capture(); return; }
            s[1]();
            if (steps.length) { stepper.interval = Math.max(1, steps[0][0] - s[0]); stepper.restart(); }
        }
        function next() {
            if (pill) { pill.destroy(); pill = null; }
            voice = "none";
            for (const k in views) views[k].destroy();
            views = ({});
            do { at++; } while (at < states.length && only && only.split(",").indexOf(states[at][0]) < 0);
            if (at >= states.length) { console.log("UI_SMOKE_CAPTURED"); Qt.quit(); return; }
            const s = states[at];
            gap.restart();
        }
        Timer { id: gap; interval: 300; onTriggered: stage.prepare(stage.states[stage.at], stage.begin) }
        function begin() {
            const s = states[at];
            t0 = Date.now();
            pill = pillComp.createObject(pillLayer, Object.assign({ width: stage.width, height: stage.height, theme: fakeTheme, audio: fakeAudio }, s[3].kuu ? { screenName: "R" } : {}));
            if (!pill) { fail("the pill did not start: " + pillComp.errorString()); return; }
            steps = s[4].slice();
            stepper.interval = steps[0][0];
            stepper.restart();
        }
        function rect(item) { const r = item.mapToItem(stage.contentItem, 0, 0, item.width, item.height); return [Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height)]; }
        FileView { id: seatRead; path: stage.rt + "/kuwai/voxtype-pill-seat.json"; blockLoading: true; blockAllReads: true; printErrors: false }
        function capture() {
            const s = states[at];
            const card = cardOf();
            seatRead.reload();
            const seat = seatRead.text() || "";
            if (s[0].indexOf("x-") === 0) {
                console.log("PILL_SEAT " + JSON.stringify({ id: s[0], seat: seat.trim(), showing: !!card && card.opacity > 0.01 }));
                stage.next();
                return;
            }
            if (!card || card.opacity < 0.5) { fail(s[0] + ": the pill isn't showing"); return; }
            const said = find(card, c => c.text !== undefined && c.visible && c.opacity > 0.3 && String(c.text) !== "" && c.elide !== undefined && c.font && c.font.weight === Font.Medium);
            const kuu = kuuCard.visible ? rect(kuuCard) : null;
            const r = rect(card);
            const both = kuu ? [Math.min(r[0], kuu[0]), Math.min(r[1], kuu[1]), Math.max(r[0] + r[2], kuu[0] + kuu[2]) - Math.min(r[0], kuu[0]), Math.max(r[1] + r[3], kuu[1] + kuu[3]) - Math.min(r[1], kuu[1])] : r;
            console.log("PILL_STATE " + JSON.stringify({ id: s[0], label: s[1], pill: both, card: r, kuu: kuu, docked: pill.kuuHere === true, folded: pill.kuuFolded === true, said: said ? String(said.text) : "", take: pill.takeId, pending: pill.pending, queued: pill.queued,
                                                         line: [pill.tickOldText || "", pill.tickFreshText || ""].filter(x => x).join(" "), seat: pill.seatTop === true, seatFile: seat.trim() }));
            stage.contentItem.grabToImage(result => {
                if (!result.saveToFile("/out/" + s[0] + ".png")) { stage.fail("capture failed: " + s[0]); return; }
                stage.next();
            });
        }
        Timer {
            interval: 600; running: true
            onTriggered: {
                stage.pillComp = Qt.createComponent("file:///app/pill/KitsuneHud.qml");
                if (stage.pillComp.status !== Component.Ready) { stage.fail("the pill did not load: " + stage.pillComp.errorString()); return; }
                stage.next();
            }
        }
    }
}
