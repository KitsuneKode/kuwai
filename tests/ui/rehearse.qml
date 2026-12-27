// The rehearsal stage (docs/design/REHEARSAL.md): every island panel, in each
// of its states, in a private window, as the island would hold it. For each
// scene it takes a picture and writes down what is on it (every text with its
// box, size and colour; every click target; every scrolling area), so
// bin/kuwai-rehearse can judge the frame by rule and put it on a contact sheet.
//
// Run by bin/kuwai-ui-test --case rehearse (never by hand in the session): the
// helpers are inert there, so a panel with no scene data shows what a new
// machine shows.
import QtQuick
import QtQuick.Window
import Quickshell
import qs.components
import qs.config
import qs.services
import qs.modules.island
import qs.modules.lock
import qs.modules.clipboard
import qs.modules.assistant
import qs.modules.osd
import qs.modules.overview
import qs.modules.notifications
import qs.modules.notes
import qs.modules.voxtype
import "stagepace.mjs" as Pace

ShellRoot {
    Window {
        id: stage
        visible: true
        // The island's window on a 1080p screen (IslandBar: 1120 x 640, and a
        // panel may take all but 40 of each).
        readonly property bool dialog: !!(cur && cur.open)
        readonly property int margin: dialog ? 0 : 40
        readonly property real tallness: cur && cur.size ? cur.size[1] || (panel.item ? Math.ceil(panel.item.implicitHeight) : 0) || 640 : 0
        readonly property bool fullOutput: !!Quickshell.env("KUWAI_REHEARSE_SCREEN")
        width: fullOutput ? Screen.width : cur && cur.size ? cur.size[0] + margin : 1120
        height: fullOutput ? Screen.height : cur && cur.size ? tallness + margin : 640
        // The brightest thing a wallpaper can put behind the island: the
        // island's black is 94 % opaque, so this is its lightest ground.
        color: Theme.light ? "#000000" : "#ffffff"

        readonly property var scenes: /*SCENES*/[]
        property int at: -1
        property var undo: []
        readonly property var settledSettings: ({})
        property var cur: null
        property Item ref: island
        property var hosted: null
        property Item borrowedFrom: null
        readonly property var windowComponents: new Map()

        QtObject {
            id: fakeLock
            property color accent: Theme.accent
            property bool checking: false
            property bool capsLock: false
            property int failures: 0
            property string desktopWall: ""
            property string error: ""
            property string face: ""
            property string farewell: ""
            property bool leaving: false
            property string name: "Kit"
            property string password: ""
            property bool powered: false
            property string wallpaper: ""
            property string challenge: ""
            property string note: ""
            property bool fingerReady: false
            property var openAfter: null
            function power(what) {}
            function submit() {}
        }

        QtObject {
            id: fakeCenter
            property string query: ""
            property Item ui: null
            function matchesText(text) { return true; }
            function highlight(text) { return String(text || "").replace(/&/g, "&amp;").replace(/</g, "&lt;"); }
        }

        function service(name) {
            switch (name) {
            /*SERVICES*/
            }
            return null;
        }

        readonly property bool screen: at >= 0 && at < scenes.length && !!scenes[at].screen
        Image {
            anchors.fill: parent
            visible: source != ""
            source: stage.cur && stage.cur.ground ? "file:///home/test/" + stage.cur.ground : ""
            fillMode: Image.PreserveAspectCrop
        }
        Item {
            id: island
            anchors.horizontalCenter: parent.horizontalCenter
            readonly property Item surfaceScrim: stageScrim
            width: stage.screen && !(stage.cur && stage.cur.size) ? 1066 : stage.cur && stage.cur.size ? Math.min(stage.cur.size[0], stage.width - stage.margin) : panel.item ? Math.min(panel.item.implicitWidth, stage.width - 40) : 0
            height: stage.screen && !(stage.cur && stage.cur.size) ? 600 : stage.cur && stage.cur.size ? Math.min(stage.tallness, stage.height - stage.margin) : panel.item ? Math.min(panel.item.implicitHeight, stage.height - 40) : 0
            Rectangle { visible: !stage.screen; anchors.fill: parent; radius: Theme.r4; color: Theme.notchFill }
            Loader { id: panel; anchors.fill: parent; focus: true }
            SurfaceScrim { id: stageScrim; shape: "rect"; cornerRadius: Theme.r4 }
        }

        function fail(reason) { console.log("UI_SMOKE_FAILED: " + reason); Qt.quit(); }
        property bool faulted: false
        function sceneFault(reason) {
            if (at < 0 || at >= scenes.length) { fail(reason); return; }
            if (faulted) return;
            faulted = true;
            settle.stop();
            watchdog.stop();
            console.log("REHEARSE_FAULT " + scenes[at].id + " " + String(reason).replace(/\s+/g, " "));
            next();
        }
        function r1(v) { return Math.round(v * 10) / 10; }
        function box(item, x, y, w, h) {
            const r = item.mapToItem(ref, x, y, w, h);
            return [r1(r.x), r1(r.y), r1(r.width), r1(r.height)];
        }
        function meet(a, b) {            // two boxes' common part
            if (!a) return b;
            const x = Math.max(a[0], b[0]), y = Math.max(a[1], b[1]);
            return [x, y, Math.max(0, Math.min(a[0] + a[2], b[0] + b[2]) - x), Math.max(0, Math.min(a[1] + a[3], b[1] + b[3]) - y)];
        }
        function kind(item) { return String(item).replace(/_QML.*|\(.*/g, "").replace(/^QQuick/, ""); }

        // What is on the frame. `ctx`: the clip in force, the opacity so far,
        // whether a scrolling area holds this, the path of types to here, and
        // how many floating surfaces it sits in (`layer`). A surface that floats
        // over the panel (a menu) says `floats: true`; what it covers is
        // recorded so the gate doesn't judge what lies beneath it.
        function walk(item, ctx, out) {
            if (!item.visible || item.opacity < 0.02) return;
            const name = kind(item);
            const here = { clip: ctx.clip, op: ctx.op * item.opacity, on: ctx.on !== false && item.enabled, scroll: ctx.scroll, path: ctx.path.concat(name).slice(-5), layer: ctx.layer, more: ctx.more, fades: ctx.fades };
            if (item.isScrim === true) {
                const b = box(item, 0, 0, item.width, item.height);
                out.scrims.push(b);
                out.covers.push({ box: b, layer: ctx.layer + 1 });
                return;
            }
            if (item.floats === true) {
                here.layer = ctx.layer + 1;
                out.covers.push({ box: box(item, 0, 0, item.width, item.height), layer: here.layer });
            }
            if (item instanceof Flickable) {
                const b = box(item, 0, 0, item.width, item.height);
                out.scrolls.push({ box: b, clips: item.clip, w: r1(item.contentWidth), h: r1(item.contentHeight) });
                here.scroll = true;
                here.clip = meet(here.clip, b);
                here.fades = [item.contentWidth + item.leftMargin + item.rightMargin > item.width + 1 && !item.atXBeginning,
                              item.contentHeight + item.topMargin + item.bottomMargin > item.height + 1 && !item.atYBeginning,
                              item.contentWidth + item.leftMargin + item.rightMargin > item.width + 1 && !item.atXEnd,
                              item.contentHeight + item.topMargin + item.bottomMargin > item.height + 1 && !item.atYEnd];
                here.more = item.contentWidth > item.width + 1
                    ? [item.contentX - item.originX > 1, item.originX + item.contentWidth - item.width - item.contentX > 1, b[0], b[2]] : null;
            } else if (item.clip || name === "ClippingRectangle") {
                here.clip = meet(here.clip, box(item, 0, 0, item.width, item.height));
            }
            if (item instanceof Text && item.text !== "" && item.inkTwin !== true) {
                const cw = item.contentWidth, ch = item.contentHeight;
                const freeW = item.width - item.leftPadding - item.rightPadding - cw;
                const freeH = item.height - item.topPadding - item.bottomPadding - ch;
                const ha = item.effectiveHorizontalAlignment, va = item.verticalAlignment;
                const cx = item.leftPadding + (ha === Text.AlignHCenter ? freeW / 2 : ha === Text.AlignRight ? freeW : 0);
                const cy = item.topPadding + (va === Text.AlignVCenter ? freeH / 2 : va === Text.AlignBottom ? freeH : 0);
                const morphed = item.parent && item.parent.capH !== undefined;
                const inked = morphed && item.parent.inkBox !== undefined;
                const ink = inked ? item.parent.inkBox : null;
                out.texts.push({
                    t: item.text.slice(0, 60), box: inked ? box(item.parent, ink.x, ink.y, ink.width, ink.height) : morphed ? box(item.parent, 0, 0, item.parent.width, item.parent.height) : box(item, cx, cy, cw, ch), own: morphed ? box(item.parent, 0, 0, item.parent.width, item.parent.height) : box(item, 0, 0, item.width, item.height),
                    size: item.font.pixelSize, weight: item.font.weight, family: item.font.family, drawn: item.fontInfo.family,
                    color: String(item.color), op: r1(here.op), on: item.enabled,
                    cut: item.truncated, elides: item.elide !== Text.ElideNone, wraps: item.wrapMode !== Text.NoWrap,
                    lines: item.lineCount, clip: here.clip, scroll: here.scroll, path: here.path.join(">"), layer: here.layer, more: here.more
                });
            }
            if (item instanceof ShaderEffect)
                out.shaders.push({ status: item.status === ShaderEffect.Error ? "error" : item.status === ShaderEffect.Compiled ? "compiled" : "uncompiled",
                                   log: String(item.log || "").slice(0, 200), path: here.path.join(">") });
            if (name === "Skeleton") out.waiting++;
            if (item.wordless === true) out.wordless = true;
            if (item.chosen === true) out.chosen.push({ box: box(item, 0, 0, item.width, item.height), clip: here.clip, scroll: here.scroll, fades: here.fades || null, path: here.path.join(">") });
            if (item instanceof MouseArea && here.on && item.acceptedButtons !== Qt.NoButton)
                out.targets.push({ box: box(item, 0, 0, item.width, item.height), how: "area", edge: item.screenEdge === true, clip: here.clip, scroll: here.scroll, path: here.path.join(">"), layer: here.layer });
            const more = item.resources || [];
            for (let i = 0; i < more.length; i++) {
                const h = more[i];
                if (h instanceof TapHandler && h.enabled && here.on && (h.acceptedButtons & Qt.LeftButton)) {
                    const m = h.margin || 0;
                    out.targets.push({ box: box(item, -m, -m, item.width + 2 * m, item.height + 2 * m), how: "tap", clip: here.clip, scroll: here.scroll, path: here.path.join(">"), layer: here.layer });
                }
            }
            const kids = item.children || [];
            for (let i = 0; i < kids.length; i++) walk(kids[i], here, out);
        }

        function walkOverlay(out) {
            const overlay = Array.from(stage.contentItem.children).find(c => kind(c) === "Overlay");
            if (!overlay) return;
            for (const c of Array.from(overlay.children)) {
                if (!c.visible || c.opacity < 0.02) continue;
                if (c.contentItem !== undefined) {
                    out.covers.push({ box: box(c, 0, 0, c.width, c.height), layer: 1 });
                    walk(c, { clip: null, op: 1, scroll: false, path: ["Overlay"], layer: 1 }, out);
                    continue;
                }
                const drawn = d => {
                    if (!d.visible || d.opacity < 0.02) return;
                    if ((d.color !== undefined && d.color.a > 0) || d instanceof ShaderEffect) out.scrims.push(box(d, 0, 0, d.width, d.height));
                    for (const k of Array.from(d.children || [])) drawn(k);
                };
                drawn(c);
            }
        }

        function restore() {
            for (const c of Array.from(holder.children)) {
                c.visible = false;
                c.parent = borrowedFrom;
            }
            borrowedFrom = null;
            if (hosted) { hosted.destroy(); hosted = null; }
            clipper.width = 0; clipper.height = 0;
            RehearsalWindows.store.list = [];
            ref = island;
            for (let i = undo.length - 1; i >= 0; i--) {
                if (undo[i][0] === Settings) Settings.set(undo[i][1], undo[i][2]);
                else undo[i][0][undo[i][1]] = undo[i][2];
            }
            undo = [];
        }
        Item {
            id: clipper
            x: 20; y: 20
            clip: true
            visible: stage.hosted !== null
            Rectangle { anchors.fill: parent; visible: !!(stage.cur && stage.cur.under); color: visible ? stage.cur.under : "transparent" }
            Item { id: holder }
        }
        function panelUrl(s) { return Qt.resolvedUrl(s.panel.indexOf("../../../shell-auth/") === 0 ? s.panel.slice(9) + ".qml" : s.panel.indexOf("../") === 0 ? "modules/" + s.panel.slice(3) + ".qml" : "modules/island/" + s.panel + ".qml"); }
        function setTray(item, count) {
            if (!item) return;
            if (item.targetSize !== undefined && item.items !== undefined && item.iconSize !== undefined)
                item.items = Array.from({ length: count }, (_, i) => ({ id: "tray" + i, title: "Tool " + i, icon: "file:///app/shell/assets/brands/" + ["claude", "cursor", "devin", "googlegemini", "kiro"][i % 5] + ".svg", hasMenu: false }));
            else for (const c of item.children || []) setTray(c, count);
        }
        function wordsIn(item) {
            let n = item instanceof Text && item.text !== "" ? 1 : 0;
            const kids = item.visible ? item.children || [] : [];
            for (let i = 0; i < kids.length; i++) n += wordsIn(kids[i]);
            return n;
        }
        function resolve(v) {
            if (v === "@screens") return Quickshell.screens.map(x => x.name);
            if (v === "@screen") return Quickshell.screens[0].name;
            if (typeof v === "string" && v.indexOf("@notif:") === 0) return Notifs.items[Number(v.slice(7))] || null;
            if (Array.isArray(v)) return v.map(x => resolve(x));
            if (v && typeof v === "object") { const o = {}; for (const k in v) o[k] = resolve(v[k]); return o; }
            return v;
        }
        function ofKind(item, name) {
            if (!item) return null;
            if (kind(item) === name) return item;
            const kids = item.children || [];
            for (let i = 0; i < kids.length; i++) { const found = ofKind(kids[i], name); if (found) return found; }
            return null;
        }
        function holderOf(path) {
            const parts = path.split(".");
            let h = hosted || panel.item;
            let i = 0;
            if (cur && cur.window && parts[0].charAt(0) === "~") h = windowsOf().map(w => w.contentItem).find(r => ofKind(r, parts[0].slice(1))) || null;
            if (parts.length > 1 && parts[0].charAt(0) === "~") { h = ofKind(h, parts[0].slice(1)); i = 1; }
            for (; i < parts.length - 1 && h; i++) h = h[parts[i]];
            return { on: h, name: parts[parts.length - 1] };
        }
        function pressKey(chord) {
            const names = chord.split("+");
            let mods = 0;
            const named = { Ctrl: Qt.ControlModifier, Shift: Qt.ShiftModifier, Alt: Qt.AltModifier };
            for (const m of names.slice(0, -1)) mods |= named[m];
            const ev = { key: Qt["Key_" + names[names.length - 1]], modifiers: mods, isAutoRepeat: false, accepted: false, text: "" };
            (hosted || panel.item).key(ev);
        }
        function stepReady(step) {
            const names = Object.keys(step.after || {}).concat((step.calls || []).map(c => c[0]));
            if ((step.keys || []).length) names.push("key");
            return names.every(n => { const t = holderOf(n); return !!t.on && t.on[t.name] !== undefined; });
        }
        function applyStep(s, step) {
            if (step.set && !applySets(s, step.set)) return false;
            for (const k in (step.after || {})) { const t = holderOf(k); t.on[t.name] = stage.resolve(step.after[k]); }
            for (const c of (step.calls || [])) { const t = holderOf(c[0]); t.on[t.name].apply(t.on, stage.resolve(c[1] || [])); }
            for (const k of (step.keys || [])) pressKey(k);
            return true;
        }
        function windowsOf() { return RehearsalWindows.store.list.filter(w => w && w.contentItem && w.visible); }
        function applySets(s, sets) {
            for (const one of sets) {
                if (one[0] === "@setting") {
                    if (!(one[1] in settledSettings)) settledSettings[one[1]] = Settings.value(one[1]);
                    undo.push([Settings, one[1], settledSettings[one[1]]]);
                    if (!Settings.set(one[1], one[2])) { sceneFault("scene " + s.id + ": setting " + one[1] + " refused"); return false; }
                    continue;
                }
                const svc = service(one[0]);
                if (!svc) { sceneFault("scene " + s.id + " names an unknown service: " + one[0]); return false; }
                if (one[1] === "call") { svc[one[2]].apply(svc, one[3] || []); continue; }
                if (one[1] === "at") {
                    const path = one[2].split(".");
                    let holder = svc;
                    for (let i = 0; i < path.length - 1; i++) holder = holder[path[i]];
                    undo.push([holder, path[path.length - 1], holder[path[path.length - 1]]]);
                    holder[path[path.length - 1]] = one[3];
                    continue;
                }
                if (!(one[1] in svc)) { sceneFault("scene " + s.id + ": " + one[0] + " has no " + one[1]); return false; }
                undo.push([svc, one[1], svc[one[1]]]);
                svc[one[1]] = stage.resolve(one[2]);
            }
            return true;
        }
        property bool lateDone: false
        property int stepAt: 0
        property bool hideDone: false
        property bool primed: false
        property bool openDone: false
        property bool focusDone: false
        property int windowWaits: 0
        property int pendingWaits: 0
        property int steadyWaits: 0
        function hideKinds(item, kinds) {
            if (kinds.indexOf(kind(item)) >= 0) { item.visible = false; return; }
            const kids = item.children || [];
            for (let i = 0; i < kids.length; i++) hideKinds(kids[i], kinds);
        }
        function caught(s) { return s.motion === true && s.lateSettle !== undefined && !Theme.reduceMotion; }
        function next() {
            restore();
            lateDone = false;
            stepAt = 0;
            hideDone = false;
            primed = false;
            openDone = false;
            focusDone = false;
            windowWaits = 0;
            pendingWaits = 0;
            steadyWaits = 0;
            watchdog.stop();
            panel.source = "";
            if (++at >= scenes.length) { Theme.dayTurn.stop(); console.log("UI_SMOKE_CAPTURED"); Qt.quit(); return; }
            gap.interval = Pace.startDelay(scenes[at], Date.now(), Theme.morphMs);
            gap.restart();
        }
        Timer { id: gap; interval: 60; onTriggered: { try { stage.stageScene(); } catch (e) { stage.sceneFault(e); } } }
        Timer { id: watchdog; onTriggered: stage.sceneFault("did not settle within " + interval + " ms") }
        function stageScene() {
            const s = scenes[at];
            cur = s;
            faulted = false;
            console.log("REHEARSE_BEGIN " + s.id);
            watchdog.interval = (s.settle || 900) + (s.lateSettle || 0) + 20000;
            watchdog.restart();
            if (!applySets(s, [["Island", "panel", s.name], ["@setting", "updatesAnnounce", false], ["Alerts", "banner", null]].concat(s.set || []))) return;
            for (const k in (s.fake || {})) { undo.push([fakeLock, k, fakeLock[k]]); fakeLock[k] = s.fake[k]; }
            // A property given as "@date:2026-11-18T10:10:00" is that moment (a
            // panel that shows today would otherwise differ every day).
            const props = {};
            for (const k in (s.props || {})) {
                const v = s.props[k];
                props[k] = v === "@lock" ? fakeLock : v === "@center" ? fakeCenter : typeof v === "string" && v.indexOf("@date:") === 0 ? new Date(v.slice(6)) : v;
            }
            if (s.window) {
                const url = String(stage.panelUrl(s));
                if (!windowComponents.has(url)) windowComponents.set(url, Qt.createComponent(url, Component.PreferSynchronous, stage));
                const comp = windowComponents.get(url);
                if (comp.status !== Component.Ready) { sceneFault("scene " + s.id + ": " + s.panel + " did not load: " + comp.errorString()); return; }
                hosted = comp.createObject(stage, props);
                if (!hosted) { sceneFault("scene " + s.id + ": " + s.panel + " did not start: " + comp.errorString()); return; }
                for (const w of windowsOf()) for (const k in (s.windows || {})) w[k] = stage.resolve(s.windows[k]);
                if (s.trayCount) for (const w of windowsOf()) setTray(w.hoverLoader?.item, s.trayCount);
                for (const c of (s.calls || [])) hosted[c[0]].apply(hosted, stage.resolve(c[1] || []));
                for (const k in (s.after || {})) hosted[k] = stage.resolve(s.after[k]);
                settle.interval = s.settle || 900;
                settle.restart();
                return;
            }
            panel.setSource(stage.panelUrl(s), props);
            if (s.typeSample) ofKind(panel.item, "TextInput").text = "sample";
            if (panel.status === Loader.Error) { sceneFault("scene " + s.id + ": " + s.panel + " did not load"); return; }
            settle.interval = s.settle || 700;
            settle.restart();
        }
        Timer {
            id: settle
            onTriggered: { try { stage.settled(); } catch (e) { stage.sceneFault(e); } }
        }
        function checkWindow(s, win) {
            if (!win) { sceneFault(s.id + ": missing window object"); return false; }
            for (const k in (s.expectWindow || {})) {
                if (win[k] !== s.expectWindow[k]) { sceneFault(s.id + ": expected " + k + " = " + s.expectWindow[k] + ", got " + win[k]); return false; }
            }
            if (s.expectKind && !ofKind(win.contentItem, s.expectKind)) { sceneFault(s.id + ": expected " + s.expectKind + " on screen, found none"); return false; }
            return true;
        }
        function settled() {
            const s = stage.scenes[stage.at];
            if (s.workspace) for (const w of RehearsalWindows.store.list) {
                if (w && "screenWs" in w && w.screenWs !== s.workspace) w.screenWs = s.workspace;
            }
            if (s.steps && stage.stepAt < s.steps.length) {
                const step = s.steps[stage.stepAt];
                if (!stage.stepReady(step) && stage.windowWaits < 20) { stage.windowWaits++; settle.interval = 250; settle.restart(); return; }
                stage.stepAt++;
                stage.windowWaits = 0;
                try {
                    if (!stage.applyStep(s, step)) return;
                } catch (err) {
                    stage.sceneFault("scene " + s.id + ": step " + stage.stepAt + " did not apply: " + err);
                    return;
                }
                settle.interval = step.wait || 300;
                settle.restart();
                return;
            }
            if (s.late && !stage.lateDone) {
                stage.lateDone = true;
                if (!stage.applySets(s, s.late)) return;
                settle.interval = s.lateSettle || 250;
                settle.restart();
                return;
            }
            if (s.focus && !stage.focusDone && panel.item) {
                stage.focusDone = true;
                panel.item[s.focus[0]].apply(panel.item, stage.resolve(s.focus[1] || []));
                settle.interval = 400;
                settle.restart();
                return;
            }
            if (s.open && !stage.openDone && panel.item) {
                stage.openDone = true;
                panel.item[s.open[0]].apply(panel.item, stage.resolve(s.open[1] || []));
                settle.interval = 600;
                settle.restart();
                return;
            }
            let it = panel.item, grab = s.open ? stage.contentItem : island;
            if (s.window && s.noWindow) {
                const wins = stage.windowsOf().filter(w => w.contentItem.width > 1 && w.contentItem.height > 1);
                if (wins.length && stage.windowWaits < 8) { stage.windowWaits++; settle.interval = 250; settle.restart(); return; }
                if (wins.length) { stage.sceneFault("scene " + s.id + ": expected no window, got " + wins.length); return; }
                if (s.expectWindow && !stage.checkWindow(s, RehearsalWindows.store.list.find(w => w && w.contentItem && !w.visible))) return;
                holder.width = 40; holder.height = 40;
                holder.x = 0; holder.y = 0;
                clipper.width = 40; clipper.height = 40;
                it = holder; grab = clipper; stage.ref = clipper;
            } else if (s.window && stage.ref !== clipper) {
                const wins = stage.windowsOf().filter(w => w.contentItem.width > 1 && w.contentItem.height > 1);
                if (!wins.length) { stage.sceneFault("scene " + s.id + ": " + s.panel + " opened no window"); return; }
                if (!stage.checkWindow(s, wins[0])) return;
                it = wins[0].contentItem;
                const all = Array.from(it.children).filter(c => c.visible && c.width > 1 && c.height > 1);
                const limit = 0.9 * it.width * it.height;
                const boxes = [];
                function collectBoxes(node, ox, oy) {
                    for (const c of Array.from(node.children || [])) {
                        if (!c.visible || c.opacity < 0.02 || c.width <= 1 || c.height <= 1) continue;
                        if (stage.kind(c) === "Elevation") continue;
                        if (c.width * c.height < limit) boxes.push([ox + c.x, oy + c.y, ox + c.x + c.width, oy + c.y + c.height]);
                        else collectBoxes(c, ox + c.x, oy + c.y);
                    }
                }
                collectBoxes(it, 0, 0);
                const seen = boxes.length ? boxes : all.map(c => [c.x, c.y, c.x + c.width, c.y + c.height]);
                const x0 = Math.max(0, Math.min(...seen.map(b => b[0]))), y0 = Math.max(0, Math.min(...seen.map(b => b[1])));
                const x1 = Math.min(it.width, Math.max(...seen.map(b => b[2]))), y1 = Math.min(it.height, Math.max(...seen.map(b => b[3])));
                holder.width = it.width; holder.height = it.height;
                holder.x = -x0; holder.y = -y0;
                clipper.width = Math.max(1, x1 - x0); clipper.height = Math.max(1, y1 - y0);
                stage.borrowedFrom = it;
                for (const c of all) c.parent = holder;
                it = holder; grab = clipper; stage.ref = clipper;
            } else if (s.window) {
                it = holder; grab = clipper;
            }
            if (!it) { stage.sceneFault("scene " + s.id + ": nothing loaded"); return; }
            if (s.hide && !stage.hideDone) {
                stage.hideDone = true;
                stage.hideKinds(it, s.hide);
                settle.interval = 250;
                settle.restart();
                return;
            }
            if (s.needsShader && !stage.primed) {
                stage.primed = true;
                grab.grabToImage(() => { settle.interval = 100; settle.restart(); });
                return;
            }
            if (Settings.pending && stage.pendingWaits < 30) {
                stage.pendingWaits++;
                settle.interval = 100;
                settle.restart();
                return;
            }
            const facts = () => {
                const out = { id: s.id, panel: s.panel, kind: s.kind || "typical", scale: Theme.textScale,
                              w: grab.width, h: grab.height, wants: stage.screen && !(stage.cur && stage.cur.size) ? [grab.width, grab.height] : [stage.r1(it.implicitWidth), stage.r1(it.implicitHeight)],
                              texts: [], targets: [], scrolls: [], chosen: [], covers: [], scrims: [], shaders: [], waiting: 0, wordless: s.wordless === true, midway: s.midway === true || stage.caught(s), motion: stage.caught(s), dialog: !!s.open, needsShader: s.needsShader === true };
                stage.walk(it, { clip: null, op: 1, scroll: false, path: [], layer: 0 }, out);
                if (s.open) {
                    stage.walk(stageScrim, { clip: null, op: 1, scroll: false, path: [], layer: 0 }, out);
                    stage.walkOverlay(out);
                }
                return JSON.stringify(out);
            };
            const json = facts();
            const px = Number(Quickshell.env("KUWAI_UI_PIXELS") || 1);
            const here = stage.at;
            grab.grabToImage(result => {
                if (stage.at !== here || stage.faulted) return;
                if (Pace.retake(stage.caught(s), stage.steadyWaits, json, facts())) {
                    stage.steadyWaits++;
                    settle.interval = 200;
                    settle.restart();
                    return;
                }
                for (let i = 0, n = 0; i < json.length; i += 3000, n++) console.log("REHEARSE_PART", s.id, n, json.slice(i, i + 3000));
                console.log("REHEARSE_END", s.id);
                if (!result.saveToFile("/out/" + s.id.replace(/[^\w.-]+/g, "_") + ".png")) { stage.sceneFault("capture failed: " + s.id); return; }
                if (!stage.fullOutput) { stage.next(); return; }
                const path = "/out/" + s.id.replace(/[^\w.-]+/g, "_") + ".screen.png";
                if (!stage.contentItem.grabToImage(frame => {
                    if (stage.at !== here || stage.faulted) return;
                    if (!frame.saveToFile(path)) { stage.sceneFault("screen capture failed: " + s.id); return; }
                    stage.next();
                })) stage.sceneFault("no screen capture: " + s.id);
            }, px === 1 ? Qt.size(0, 0) : Qt.size(Math.round(grab.width * px), Math.round(grab.height * px)));
        }
        Timer {
            // Settings answers through its helper; the first scene waits for it.
            interval: 900; running: true
            onTriggered: {
                if (Settings.pending || Settings.error) { stage.fail("settings did not acknowledge"); return; }
                stage.next();
            }
        }
        Component.onCompleted: {
            Alerts.quiet = true;
            Wellbeing.sleepLast = Infinity;
            Settings.set("textScale", Number(Quickshell.env("KUWAI_UI_TEXT_SCALE") || 1));
            // A service starts when it is first named, and reads its files a
            // moment later: every service a scene sets is woken now, so what a
            // seed file holds is loaded before the first scene and not into the
            // middle of one (a scene's "empty" list was filled behind its back).
            for (const s of scenes) for (const one of (s.set || [])) service(one[0]);
        }
    }
}
