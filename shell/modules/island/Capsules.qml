// Workspace pills, as in the reference: slim capsules side by side; the one
// you're on stands taller, wider and lit in the theme's colour with a soft
// glow; occupied ones are a quiet tint of it, empty ones darker still. Hover
// a pill for its number and what's open there.
// The height rides a spring with a little give, so moving between
// workspaces reads as one pill rising while the other settles.
//
// Each island speaks for its own screen: a click or a scroll acts on that
// screen. The focused screen's pills are fully lit; the others are quieter,
// so you can see where your keys will act.
//
// After them, one small dim pill for the workspace the other screen is
// showing. Hover for which; click to go there (your focus goes with it).
//
// The special (hidden, scratchpad) workspace shows as an extra ring that
// pops in on a bouncier spring while it's open, and the others dim behind
// it: it sits on top of your workspace, not beside it.
//
// Click to go there; scroll to step through (a wheel notch is one step, a
// touchpad swipe is one step). Hovering here never expands the island
// (`hovered`), so the pills stay clickable.
// `bar` is the island bar window (screenName, activeWs, wsList, mine, special, focusedHere, others).
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.components
import qs.services
import "wheelFlick.mjs" as Flick
import "panelSwipe.mjs" as PanelSwipe

Item {
    id: caps
    required property var bar
    property real scale: 1
    readonly property bool hovered: hover.hovered
    readonly property real spacing: px(5 * scale)
    implicitWidth: pillRow.implicitWidth
    implicitHeight: 20 * scale
    width: implicitWidth
    height: implicitHeight
    // Whole device pixels (the laptop runs at 1.33×: a 7 px pill there is
    // 9.33 real pixels, and its edges smear).
    readonly property real dpr: Theme.pixelRatio(this)
    function px(v) { return Math.round(v * dpr) / dpr; }
    // What's open on a workspace, for the tooltips: "Firefox, Kitty +2".
    function apps(id) {
        const names = [];
        for (const t of Hyprland.toplevels.values) {
            if (!t.workspace || t.workspace.id !== id) continue;
            const cls = (t.lastIpcObject && t.lastIpcObject.class) || (t.wayland ? t.wayland.appId : "") || "";
            const e = cls ? DesktopEntries.heuristicLookup(cls) : null;
            const n = e && e.name ? e.name : cls ? cls.charAt(0).toUpperCase() + cls.slice(1) : "";
            if (n && names.indexOf(n) < 0) names.push(n);
        }
        if (!names.length) return "empty";
        return names.slice(0, 3).join(", ") + (names.length > 3 ? " +" + (names.length - 3) : "");
    }
    function num(id) { return ((id - 1) % 10) + 1; }
    // The apps open on a workspace, for the island's hint: [{ name, icon }].
    function entries(id) {
        const out = [], seen = {};
        for (const t of Hyprland.toplevels.values) {
            if (!t.workspace || t.workspace.id !== id) continue;
            const cls = (t.lastIpcObject && t.lastIpcObject.class) || (t.wayland ? t.wayland.appId : "") || "";
            if (!cls || seen[cls]) continue;
            seen[cls] = true;
            const e = DesktopEntries.heuristicLookup(cls);
            out.push({ name: e && e.name ? e.name : cls, icon: e && e.icon ? e.icon : cls.toLowerCase() });
        }
        return out;
    }
    // The pill under the pointer, for the island to name in place of the
    // clock (IslandRest): { id, screen: "" here, or "Laptop"/"Acer" }.
    // Where nothing shows it (the expanded view), a tooltip does.
    property var hint: null
    property bool tips: true
    function hover(id, screen, on) {
        if (on) hint = { id: id, screen: screen || "" };
        else if (hint && hint.id === id) hint = null;
    }

    // Near counts as on: the pointer heading for a pill shouldn't grow the
    // island under it (IslandBar.overPills), so the zone reaches past the row.
    HoverHandler { id: hover; margin: 10 * caps.scale }
    // The same stepping as Super+Ctrl+← →, on this island's screen. A wheel
    // notch (120) is one step; a touchpad swipe sends many small deltas, so
    // it steps once per flick, its momentum never twice (wheelFlick.mjs).
    property real wheelAcc: 0
    property var flick: Flick.rest()
    function step(d) { Hyprland.dispatch("kuwai.ws_step(" + d + ", " + JSON.stringify(caps.bar.screenName) + ")"); }
    Timer { id: swipeEnd; interval: 250; onTriggered: { caps.wheelAcc = 0; caps.flick = Flick.rest(); } }
    MouseArea {
        anchors.fill: parent
        z: 5
        acceptedButtons: Qt.NoButton
        hoverEnabled: false
        onWheel: wheel => {
            swipeEnd.restart();
            wheel.accepted = true;
            const devType = wheel.device ? wheel.device.type : 0;
            const phased = wheel.phase !== Qt.NoScrollPhase;
            const touch = PanelSwipe.isTouchpadWheel(devType, wheel.pixelDelta.y, wheel.pixelDelta.x, wheel.phase, wheel.angleDelta.y, wheel.angleDelta.x);
            if (touch) {
                const dy = phased ? wheel.pixelDelta.y * 2 : (wheel.pixelDelta.y !== 0 ? wheel.pixelDelta.y * 2 : wheel.angleDelta.y);
                if (dy === 0) return;
                const r = Flick.feed(caps.flick, Date.now(), dy, 60);
                caps.flick = r.state;
                if (r.step) caps.step(r.step);
                return;
            }
            caps.wheelAcc += wheel.angleDelta.y;
            while (Math.abs(caps.wheelAcc) >= 120) {
                const d = caps.wheelAcc > 0 ? -1 : 1;
                caps.wheelAcc += d * 120;
                caps.step(d);
            }
        }
    }

    // One hit area over the pills: each pill owns its column with half of
    // each gap (the first a little more) and the island's height, and the
    // whole row is never under Theme.hitMin, though a pill is narrower.
    property Item hotCap: null
    function capsList() { const out = []; for (const k of pillRow.children) if (k.ws !== undefined) out.push(k); return out; }
    function capAt(x) {
        const ks = capsList();
        let best = null, gap = Infinity;
        for (const k of ks) {
            const lo = k.x - spacing / 2 - (k.index === 0 ? 6 * scale : 0), hi = k.x + k.width + spacing / 2;
            if (x >= lo && x < hi) return k;
            const d = Math.min(Math.abs(x - lo), Math.abs(x - hi));
            if (d < gap) { gap = d; best = k; }
        }
        return best;
    }
    function setHot(k) {
        if (hotCap === k) return;
        if (hotCap) caps.hover(hotCap.ws, "", false);
        hotCap = k;
        if (k) caps.hover(k.ws, "", true);
    }
    function go(k) {
        if (!k) return;
        Hyprland.dispatch(k.modelData.desktop ? "kuwai.desktop(" + k.modelData.desktop + ", " + JSON.stringify(bar.screenName) + ")" : "kuwai.show_ws(" + JSON.stringify(bar.screenName) + ", " + k.ws + ")");
    }
    readonly property var capSpan: {
        const ks = capsList();
        if (!ks.length || !pillRow.implicitWidth) return { lo: 0, hi: 0 };
        const a = ks[0], b = ks[ks.length - 1];
        return { lo: a.x - spacing / 2 - 6 * scale, hi: b.x + b.width + spacing / 2 };
    }
    MouseArea {
        id: capsArea
        Accessible.ignored: true
        readonly property real span: caps.capSpan.hi - caps.capSpan.lo
        visible: span > 0
        x: pillRow.x + caps.capSpan.lo - Math.max(0, Theme.hitMin - span) / 2
        y: -8 * caps.scale
        width: Math.max(Theme.hitMin, span)
        height: caps.height + 16 * caps.scale
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPositionChanged: mouse => caps.setHot(caps.capAt(mouse.x + capsArea.x - pillRow.x))
        onEntered: caps.setHot(caps.capAt(capsArea.mouseX + capsArea.x - pillRow.x))
        onExited: caps.setHot(null)
        onClicked: mouse => caps.go(caps.capAt(mouse.x + capsArea.x - pillRow.x))
    }

    Row {
        id: pillRow
        spacing: caps.spacing
        height: caps.height

    Repeater {
        model: ScriptModel { values: caps.bar.wsList; objectProp: "id" }
        Item {
            id: cap
            required property int index
            required property var modelData
            readonly property int ws: modelData.id
            objectName: "ws-" + ws
            readonly property bool guest: modelData.guest
            // Its number on its own screen (kuwai: 1–10 per screen).
            readonly property int label: caps.num(ws)
            readonly property var wsObj: caps.bar.mine.find(w => w.id === ws) || null
            readonly property int windows: modelData.windows !== undefined ? modelData.windows : (wsObj && wsObj.toplevels ? wsObj.toplevels.values.length : 0)
            readonly property bool on: ws === caps.bar.activeWs
            readonly property bool used: modelData.used !== undefined ? modelData.used : caps.bar.mine.some(w => w.id === ws && w.toplevels && w.toplevels.values.length > 0)
            // The first guest (another screen's workspace) keeps a little distance.
            readonly property bool firstGuest: guest && (index === 0 || !(caps.bar.wsList[index - 1] || {}).guest)
            // Sizes from the reference: short stubs, the current one a tall
            // capsule; snapped to whole device pixels so edges stay crisp at
            // fractional scales.
            width: caps.px(pill.width + (firstGuest ? 6 * caps.scale : 0))
            height: caps.height
            opacity: caps.bar.special ? 0.45 : 1
            Behavior on opacity { NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

            Spring { id: grow; tier: ({ stiffness: 520, damping: 38 }); target: cap.on ? 1 : 0; Component.onCompleted: settle() }   // settles with the workspace slide (kuwaiPage 520), a hint of give
            readonly property real g: Math.max(0, Math.min(1.1, grow.value))
            // Lit = full accent and a glow on the focused screen; on the other
            // screen the current one keeps its size but is lit at half.
            property real lit: caps.bar.focusedHere ? 1 : 0.42
            Behavior on lit { NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            readonly property bool hot: caps.hotCap === cap
            readonly property real rest: cap.used ? (cap.hot ? 0.45 : 0.3) : (cap.hot ? 0.3 : 0.16)
            RectangularShadow {
                anchors.fill: pill
                radius: pill.radius
                blur: 9
                spread: 0
                color: Qt.alpha(Theme.accentLive, 0.6 * Math.max(0, Math.min(1, cap.g)) * Math.max(0, (cap.lit - 0.42) / 0.58))
                visible: color.a > 0.01
            }
            Rectangle {
                id: pill
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                width: caps.px((7 + 2 * Math.min(1, cap.g)) * caps.scale)
                height: caps.px((12 + 6 * cap.g) * caps.scale)
                radius: width / 2
                color: cap.guest && !cap.on ? "transparent"
                     : Qt.alpha(Theme.accentLive, cap.rest + (cap.lit - cap.rest) * Math.max(0, Math.min(1, cap.g)))
                // Guests (from a screen that's gone): hollow, so they read as visiting.
                border.width: cap.guest && !cap.on ? 1.5 : 0
                border.color: Qt.alpha(Theme.accentLive, cap.hot ? 0.8 : 0.5)
            }
            Accessible.role: Accessible.PageTab
            Accessible.name: (cap.modelData.desktop ? "Desktop " : "Workspace ") + cap.label + (cap.guest ? ", from another screen" : "")
            Accessible.description: caps.apps(cap.ws)
            Accessible.selected: cap.on
            Accessible.onPressAction: caps.go(cap)
            Tip {
                text: (cap.modelData.desktop ? "Desktop " : "Workspace ") + cap.label + (cap.guest ? " (from another screen)" : "") + " · " + caps.apps(cap.ws)
                shown: caps.tips && cap.hot
                below: true
            }
        }
    }

    Repeater {
        // Only what the other screen is showing (all of its workspaces too
        // was a second row to read): one dim pill, on the right.
        model: ScriptModel { values: caps.bar.others.filter(o => o.list.some(w => w.on)).map(o => o.screen) }
        Dots {
            required property string modelData
            group: caps.bar.others.find(o => o.screen === modelData)
            divider: "left"
        }
    }

    // A special workspace (scratchpad, notes, console, minimized) open on this
    // screen: an accent capsule with its glyph pops in on a bouncy spring, and
    // the workspace pills dim behind it — it sits on top of your workspace.
    Item {
        id: sp
        readonly property string name: (caps.bar.special || "").replace(/^special:/, "")
        property string shown: ""
        onNameChanged: if (name) shown = name
        readonly property var glyphs: ({ special: "stack", notes: "note-pencil", console: "terminal", minimized: "minus-square" })
        visible: special.value > 0.01
        width: 24 * caps.scale * Math.min(1, special.value)
        height: caps.height
        Spring { id: special; tier: ({ stiffness: 380, damping: 16 }); target: caps.bar.special ? 1 : 0 }
        RectangularShadow {
            anchors.fill: chip
            radius: chip.radius
            blur: 10; spread: 1
            color: Qt.alpha(Theme.accentLive, 0.45 * Math.max(0, Math.min(1, special.value)))
        }
        Rectangle {
            id: chip
            anchors.centerIn: parent
            width: 22 * caps.scale; height: 16 * caps.scale
            radius: height / 2
            scale: Math.max(0, special.value)
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.accentLive }
                GradientStop { position: 1; color: Qt.lighter(Theme.accentLive, 1.35) }
            }
            border.width: 1
            border.color: Theme.edge(3)
            Icon {
                anchors.centerIn: parent
                color: Theme.inked(Qt.rgba(0, 0, 0, 0.75), Theme.white)
                nerd: sp.glyphs[sp.shown] || sp.glyphs.special
                size: 11 * caps.scale
            }
        }
        MouseArea {
            id: spArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: Hyprland.dispatch("hl.dsp.workspace.toggle_special('" + (sp.shown || "special").replace(/[^A-Za-z0-9_-]/g, "") + "')")
        }
        Accessible.role: Accessible.Button
        Accessible.name: "Hide " + (({ special: "the scratchpad", notes: "notes", console: "the console", minimized: "minimized windows" })[sp.shown] || sp.shown)
        Accessible.onPressAction: Hyprland.dispatch("hl.dsp.workspace.toggle_special('" + (sp.shown || "special").replace(/[^A-Za-z0-9_-]/g, "") + "')")
        Tip {
            text: ({ special: "Scratchpad", notes: "Notes", console: "Console", minimized: "Minimized windows" })[sp.shown] || ("Special: " + sp.shown)
            shown: spArea.containsMouse
            below: true
        }
    }
    }

    // Another screen's pills: smaller stubs after a gap, the one it shows
    // lit at half (like the current pill on a screen you're not on), the
    // ones with windows a faint tint.
    component Dots: Row {
        // The other screen's current workspace: in the same rhythm as the
        // pills (no extra gap), a touch larger than an idle one, lit at half
        // with a softer glow than this screen's lit pill: "current, elsewhere".
        id: dots
        property var group
        property string divider: "left"
        spacing: caps.spacing
        height: caps.height
        Repeater {
            model: ScriptModel { values: dots.group ? dots.group.list.filter(w => w.on) : []; objectProp: "id" }
            Item {
                id: dot
                required property var modelData
                objectName: "wsdot-" + modelData.id
                width: caps.px(8 * caps.scale)
                height: caps.height
                RectangularShadow {
                    anchors.fill: dotPill
                    radius: dotPill.radius
                    blur: 6; spread: 0
                    color: Qt.alpha(Theme.accentLive, dotArea.containsMouse ? 0.4 : 0.22)
                }
                Rectangle {
                    id: dotPill
                    anchors.centerIn: parent
                    width: parent.width
                    height: caps.px(14 * caps.scale)
                    radius: width / 2
                    color: Qt.alpha(Theme.accentLive, dotArea.containsMouse ? 0.7 : 0.48)
                    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                }
                MouseArea {
                    id: dotArea
                    anchors.fill: parent
                    anchors.leftMargin: -caps.spacing / 2
                    anchors.rightMargin: -caps.spacing / 2 - 6 * caps.scale
                    anchors.topMargin: -8 * caps.scale
                    anchors.bottomMargin: -8 * caps.scale
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onContainsMouseChanged: caps.hover(dot.modelData.id, dots.group.label, containsMouse)
                    onClicked: Hyprland.dispatch("kuwai.go_ws(" + JSON.stringify(dots.group.screen) + ", " + dot.modelData.id + ")")
                }
                Accessible.role: Accessible.Button
                Accessible.name: dots.group.label + ", workspace " + caps.num(dot.modelData.id) + ", showing"
                Accessible.description: caps.apps(dot.modelData.id)
                Accessible.onPressAction: Hyprland.dispatch("kuwai.go_ws(" + JSON.stringify(dots.group.screen) + ", " + dot.modelData.id + ")")
                Tip {
                    text: dots.group.label + " · workspace " + caps.num(dot.modelData.id) + " (showing) · " + caps.apps(dot.modelData.id)
                    shown: caps.tips && dotArea.containsMouse
                    below: true
                }
            }
        }
    }
}
