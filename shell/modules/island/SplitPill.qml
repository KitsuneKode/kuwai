import QtQuick
import QtQuick.Effects
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "islandGestures.mjs" as IslandGestures
import "panelSwipe.mjs" as PanelSwipe

Item {
    id: pill
    required property var split
    property string name
    property string panel: ""
    property bool pullable: true
    function openPanel(how = "pointer") {
        if (name === "calc") Island.prefill = "= ";
        if (name === "limits" && split.limitActive && split.limitActive.id) Limits.usageTab = split.limitActive.id;
        if (panel) Island.open(panel, split.bar.screenName, how);
    }
    function pullOpen(how = "pointer") {
        if (panel) { openPanel(how); return; }
        if (name === "caffeine") { Notifs.openControls("", how, split.bar.screenName); return; }
        if (name === "shelf") { Island.shelfShow(split.bar.screenName); return; }
        if (name === "min") { split.pinHoverCard("min"); return; }
        if (name === "custom") { split.pinHoverCard("custom"); return; }
        activate(how);
    }
    function activate(how = "pointer") {
        if (name === "limits") {
            if (split.limitActive && split.limitActive.id) Limits.usageTab = split.limitActive.id;
            Island.open("usage", split.bar.screenName, how);
        } else if (name === "custom") UserCapsules.activate();
        else if (name === "caffeine") Notifs.openControls("", how, split.bar.screenName);
        else if (name === "calc") split.copyCalc();
        else if (name === "shelf") Island.shelfShow(split.bar.screenName);
        else if (panel) openPanel(how);
        else if (name === "min") {
            if (split.minimized.length === 1) split.bringBack(split.minimized[0]);
            else split.pinHoverCard("min");
        }
    }
    readonly property bool hovered: pillHover.hovered
    readonly property alias inputTarget: hitTarget
    property bool needs: false
    property color tone: needs ? Theme.orange : "transparent"
    property bool attention: needs
    readonly property bool toned: tone.a > 0
    property real flash: 0
    function celebrate() { if (!Theme.reduceMotion) flashIn.restart(); }
    SequentialAnimation {
        id: flashIn
        NumberAnimation { target: pill; property: "flash"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        NumberAnimation { target: pill; property: "flash"; to: 0; duration: Theme.breathOutMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
    }
    readonly property var lane: split.placement(name)
    readonly property int side: lane || 1
    readonly property bool belowNotch: lane === 0
    readonly property var stack: split.stackOf(name)
    readonly property bool stacked: !!stack && stack.members.length > 1
    readonly property bool stackFront: stacked && stack.front === name
    readonly property int stackDepth: stackFront ? Math.min(2, stack.members.length - 1) : 0
    readonly property bool cycles: carousel || stacked
    readonly property bool interacting: pullDrag.active || pillTap.pressed
    function step(delta) {
        if (stacked) split.stepStack(stack.side, delta);
        else if (carousel) stepped(delta);
    }
    z: stackFront ? 2 : stacked ? 1 : 0
    readonly property bool shown: split.atRest && split.arrangement.sides[name] !== undefined
    readonly property real from: split.fromOf(name)
    default property alias content: slot.data
    readonly property real naturalW: Math.max(split.minimumTarget, split.ph, Math.ceil(slot.childrenRect.width) + Theme.s4 + Theme.s1)
    readonly property real pillGap: belowNotch ? 0 : Math.min(split.gap, Math.max(0, split.spaceFor(name) - split.minimumTarget))
    readonly property real maximumW: Math.max(1, split.spaceFor(name) - pillGap)
    readonly property real reservedW: split.quiet && (name === "sys" || name === "limits") ? Theme.sp(Theme.s5 * 3) : 0
    readonly property real stackWidth: stacked ? Math.max(...stack.members.map(k => {
        const p = split.pillOf(k);
        return Math.max(p.naturalW, p.reservedW);
    })) : 0
    readonly property real bodyW: Math.min(Math.max(naturalW, reservedW, stackWidth), maximumW)
    readonly property bool compact: naturalW > maximumW + 0.5 || slot.childrenRect.width <= 0.5
    readonly property real w: Math.max(1, Math.min(wv.value, maximumW))
    Spring { id: wv; tier: pill.bodyW > wv.value ? Theme.surfaceIn : Theme.surfaceOut; epsilon: 0.25; target: pill.bodyW; Component.onCompleted: settle() }
    readonly property bool out: sv.value > 0.02
    readonly property real progress: Math.max(0, Math.min(1, sv.value))
    readonly property real room: (w + pillGap) * progress

    property string stateKey: ""
    property real reveal: 1
    property bool bare: false
    readonly property bool seen: out && split.atRest && !Saver.screensOff && !Saver.locked && !Saver.showing
    onStateKeyChanged: {
        swap.stop();
        if (!seen || Theme.reduceMotion) return;
        ghost.x = slot.x;
        ghost.show = 1;
        pill.reveal = 0;
        swap.start();
    }
    onSeenChanged: if (!seen) swap.stop()
    readonly property bool layered: swap.running && reveal < 0.999
    SequentialAnimation {
        id: swap
        onRunningChanged: if (!running) { pill.reveal = 1; ghost.show = 0; }
        onFinished: Qt.callLater(pill.snap)
        ParallelAnimation {
            NumberAnimation { target: ghost; property: "show"; to: 0; duration: Theme.durExit; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
            SequentialAnimation {
                PauseAnimation { duration: Theme.handoffMs }
                NumberAnimation { target: pill; property: "reveal"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
            }
        }
    }
    Spring { id: sv; tier: pill.shown ? Theme.surfaceIn : Theme.surfaceOut; epsilon: 0.002; target: pill.shown ? 1 : 0; Component.onCompleted: settle() }
    readonly property real off: stacked ? pillGap : -w * 0.6 + (w * 0.6 + pillGap) * progress
    x: (belowNotch ? (split.width - w) / 2 : side > 0 ? from + off : from - off - w) + swipeX.value
    readonly property real pullLine: Theme.swipeThreshold * 0.8
    readonly property real pullP: Math.max(0, Math.min(1, pull.value / pullLine))
    readonly property bool pullArmed: pullDrag.active && pull.value >= pullLine
    property bool dismissible: false
    property bool carousel: false
    property bool hasAlt: false
    property bool mergeable: false
    signal dismissed()
    signal stepped(int delta)
    signal altActivated()
    signal merged()
    y: split.topY + (belowNotch ? split.h + Theme.s2 : Math.round((split.h - split.ph) / 2)) + Math.max(0, pull.value) * 0.6 + Math.min(0, pull.value)
    Spring { id: pull; tier: Theme.springFast; target: 0; epsilon: 0.2 }
    Spring { id: swipeX; tier: Theme.springFast; target: 0; epsilon: 0.2 }
    onShownChanged: if (shown) resetOnReveal()
    function resetOnReveal() {
        if (!wv?.alive || !pull?.alive || !swipeX?.alive) return;
        if (out) {
            pull.target = 0;
            swipeX.target = 0;
        } else if (typeof wv.settle === "function" && typeof pull.snap === "function" && typeof swipeX.snap === "function") {
            wv.settle();
            pull.snap(0);
            swipeX.snap(0);
        }
    }
    DragHandler {
        id: pullDrag
        parent: hitTarget
        enabled: pill.enabled && (pill.pullable || pill.panel !== "" || pill.dismissible || pill.cycles || pill.mergeable)
        target: null
        dragThreshold: 4
        grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType
        property real grabY: 0
        property real grabX: 0
        property real rawX: 0
        property real rawY: 0
        property string axis: ""
        property int gesture: 0
        onCanceled: gesture++
        onActiveChanged: {
            if (active) {
                gesture++;
                axis = "";
                grabY = pull.value;
                grabX = swipeX.value;
                rawX = 0;
                rawY = 0;
                pull.snap(pull.value);
                swipeX.snap(swipeX.value);
                return;
            }
            const ended = gesture;
            if (!pill.enabled || !split.atRest) {
                pull.target = 0;
                swipeX.target = 0;
                return;
            }
            const usedAxis = axis || IslandGestures.lockAxis(rawX, rawY, "", 4);
            const vx = centroid.velocity.x, vy = centroid.velocity.y;
            const outcome = IslandGestures.pillSwipeOutcome({
                axis: usedAxis,
                rawX: rawX,
                rawY: rawY,
                pullY: pull.value,
                vx: vx,
                vy: vy,
                pullLine: pill.pullLine,
                dismissible: pill.dismissible,
                carousel: pill.cycles,
                mergeable: pill.mergeable,
                swipeThreshold: Theme.swipeThreshold,
                swipeFlick: Theme.swipeFlick
            });
            pull.velocity = Theme.reduceMotion ? 0 : vy;
            pull.target = outcome === "dismissUp" ? -Theme.swipeThreshold * 1.4 : 0;
            swipeX.velocity = Theme.reduceMotion ? 0 : vx;
            swipeX.target = outcome === "dismiss" ? -Theme.swipeThreshold * 1.4 : 0;
            if (outcome === "next") {
                Qt.callLater(() => { if (ended === gesture && pill.enabled && split.atRest && !active) pill.step(1); });
                return;
            }
            if (outcome === "prev") {
                Qt.callLater(() => { if (ended === gesture && pill.enabled && split.atRest && !active) pill.step(-1); });
                return;
            }
            if (outcome === "merge") {
                Qt.callLater(() => { if (ended === gesture && pill.enabled && split.atRest && !active) pill.merged(); });
                return;
            }
            if (outcome === "dismiss" || outcome === "dismissUp") {
                Qt.callLater(() => { if (ended === gesture && pill.enabled && split.atRest && !active) pill.dismissed(); });
                return;
            }
            if (outcome === "open" && (pill.pullable || pill.panel !== "")) Qt.callLater(() => {
                if (ended === gesture && pill.enabled && split.atRest && !active) pill.pullOpen();
            });
        }
        onTranslationChanged: {
            if (!active) return;
            rawX = translation.x;
            rawY = translation.y;
            axis = IslandGestures.lockAxis(rawX, rawY, axis, 6);
            if (axis === "x") {
                const dx = grabX + rawX;
                swipeX.snap(dx <= 0 ? ((pill.dismissible || pill.mergeable) && !pill.cycles ? dx : -Theme.swipeDamp(-dx) * (pill.cycles ? 0.65 : 0.25)) : Theme.swipeDamp(dx) * (pill.cycles ? 0.65 : 0.25));
                pull.snap(0);
                return;
            }
            if (axis === "y" && (pill.pullable || pill.panel !== "" || pill.dismissible)) {
                const d = grabY + rawY, L = pill.pullLine;
                const canDown = pill.pullable || pill.panel !== "";
                pull.snap(d <= 0 ? (pill.dismissible ? d : -Theme.swipeDamp(-d) * 0.25) : canDown ? (d <= L ? d : L + (d - L) * L * 0.55 / (L + 0.55 * (d - L))) : Theme.swipeDamp(d) * 0.25);
                swipeX.snap(0);
            }
        }
    }
    width: w
    height: split.ph + Math.max(0, pull.value) * 0.4
    visible: (out || (stackFront && shown)) && lane !== undefined
    readonly property bool masked: visible && (enabled || (stackFront && shown))
    readonly property bool interactiveTarget: shown && w >= split.minimumTarget - 0.5 && progress >= 0.995
    property bool interactive: interactiveTarget
    onInteractiveTargetChanged: Qt.callLater(() => { if (pill) pill.interactive = pill.interactiveTarget; })
    enabled: interactive
    activeFocusOnTab: enabled
    Accessible.role: Accessible.Button
    Accessible.name: split.labelFor(name)
    Accessible.description: stackFront ? (stack.index + 1) + " of " + stack.members.length
        + ". Also available: " + stack.members.filter(k => k !== name).map(k => split.labelFor(k)).join(", ")
        + ". Use Left or Right to switch." : ""
    Accessible.onPressAction: activate()
    Item {
        id: hitTarget
        width: pill.width
        height: Math.max(split.minimumTarget, pill.height)
        y: Math.max(-pill.y, (pill.height - height) / 2)
    }
    HoverHandler { id: pillHover; parent: hitTarget; cursorShape: Qt.PointingHandCursor }
    TapHandler {
        id: pillTap
        parent: hitTarget
        acceptedButtons: pill.hasAlt ? (Qt.LeftButton | Qt.RightButton) : Qt.LeftButton
        gesturePolicy: TapHandler.WithinBounds
        onTapped: (point, button) => {
            if (button === Qt.RightButton) {
                pill.altActivated();
                return;
            }
            const p = slot.mapFromItem(hitTarget, point.position.x, point.position.y);
            if (pill.name === "min" && !pill.compact && p.x >= 0 && p.x < slot.width && p.y >= 0 && p.y < slot.height) return;
            pill.activate();
        }
    }
    MouseArea {
        parent: hitTarget
        anchors.fill: parent
        enabled: pill.enabled && pill.cycles
        acceptedButtons: Qt.NoButton
        hoverEnabled: false
        property real sum: 0
        onEnabledChanged: if (!enabled) sum = 0
        onWheel: wheel => {
            if (wheelRest.running) { wheel.accepted = true; return; }
            const px = wheel.pixelDelta, ad = wheel.angleDelta;
            const devType = wheel.device ? wheel.device.type : 0;
            const phased = wheel.phase !== Qt.NoScrollPhase;
            const touch = PanelSwipe.isTouchpadWheel(devType, px.y, px.x, wheel.phase, ad.y, ad.x);
            const nat = touch ? SessionState.trackpadNatural : SessionState.mouseNatural;
            const dx = touch ? (phased ? px.x * 3 : (px.x ? px.x * 3 : ad.x)) : ad.x;
            const dy = touch ? (phased ? px.y * 3 : (px.y ? px.y * 3 : ad.y)) : ad.y;
            const raw = Math.abs(dx) > Math.abs(dy) ? dx : -dy;
            sum += (wheel.inverted || nat ? -1 : 1) * raw;
            wheel.accepted = true;
            if (Math.abs(sum) < 120) return;
            pill.step(sum > 0 ? 1 : -1);
            sum = 0;
            wheelRest.restart();
        }
    }
    Timer { id: wheelRest; interval: 280 }
    FocusRing { cornerRadius: Math.min(split.ph * 0.42, Theme.r3) }
    readonly property real fade: stacked ? Math.max(0, Math.min(1, shown ? (sv.value - 0.3) / 0.7 : (sv.value - 0.55) / 0.45))
                                         : Math.min(1, sv.value * 2)
    opacity: fade * (1 - Math.min(0.65, Math.max(0, -swipeX.value) / (Theme.swipeThreshold * 1.6))) * (1 - Math.min(0.65, Math.max(0, -pull.value) / (Theme.swipeThreshold * 1.4)))
    scale: 0.86 + 0.14 * sv.value
    transformOrigin: side > 0 ? Item.Left : Item.Right

    Repeater {
        model: pill.stackDepth
        SquirclePill {
            required property int index
            readonly property int depth: index + 1
            z: -1 - index
            x: -4 + pill.w * 0.07 * depth
            y: -4 + 3 * depth
            width: pill.w * (1 - 0.14 * depth) + 8
            height: split.ph + 8
            spread: 4
            radius: Math.min(split.ph * 0.42, Theme.r3)
            fill: Qt.alpha(Theme.glassIsland, 0.62 - 0.2 * depth)
            opacity: Math.max(0, Math.min(1, (pill.progress - 0.5) / 0.5))
        }
    }
    Row {
        visible: pill.stackFront && pill.stack.members.length > (split.quiet ? 1 : 2) && !pill.compact
        z: 3
        anchors.horizontalCenter: parent.horizontalCenter
        y: split.ph - 4
        spacing: 2
        Repeater {
            model: pill.stackFront ? pill.stack.members.length : 0
            Rectangle {
                required property int index
                width: 2.5; height: 2.5; radius: 1.25
                color: split.quiet ? (index === pill.stack.index ? Theme.textPrimary : Theme.textDim)
                    : Qt.rgba(1, 1, 1, index === pill.stack.index ? 0.55 : 0.2)
            }
        }
    }
    SquirclePill {
        visible: !pill.bare
        anchors { fill: parent; margins: -4 }
        spread: 4
        radius: Math.min(split.ph * 0.42, Theme.r3)
        fill: Theme.glassIsland
        tone: pill.toned ? (split.quiet ? Qt.alpha(pill.tone, pill.attention ? 0.6 : 0.42) : pill.tone) : !split.quiet && pill.flash > 0.01 ? Theme.activityDone : "transparent"
        aura: split.quiet ? 0 : Math.max(pill.toned && pill.attention ? 1 : 0, pill.flash)
        edgeBoost: pill.pullArmed ? 1.0 : pill.pullP * 0.7
        Behavior on aura { enabled: pill.flash < 0.01; NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    }
    Item {
      anchors.fill: parent
      clip: true
      Item {
        id: slot
        x: Math.round((pill.w - childrenRect.width) / 2)
        y: Math.round((split.ph - childrenRect.height) / 2)
        width: childrenRect.width; height: childrenRect.height
        readonly property real arrive: Math.max(0, Math.min(1, (sv.value - (pill.shown ? 0.45 : 0.6)) / 0.35))
        readonly property real fit: {
            const t = Math.max(0, Math.min(1, ((pill.bodyW > 0 ? pill.w / pill.bodyW : 1) - 0.8) / 0.2));
            return t * t * (3 - 2 * t);
        }
        opacity: pill.compact ? 0 : arrive * pill.reveal * fit
        enabled: !pill.compact
        readonly property real grown: Math.max(0, Math.min(1.05, (sv.value - 0.45) / 0.55))
        scale: (0.7 + 0.3 * grown) * (0.97 + 0.03 * pill.reveal)
        layer.enabled: pill.layered
        layer.smooth: true
        layer.effect: MultiEffect { blurEnabled: true; blurMax: 12; blur: (1 - pill.reveal) * 0.25; autoPaddingEnabled: true }
    }
    ShaderEffectSource {
        id: ghost
        y: slot.y
        width: slot.width; height: slot.height
        sourceItem: slot
        live: false
        hideSource: false
        property real show: 0
        opacity: Math.max(0.002, show)
        visible: pill.out && !pill.compact
    }
      Text {
        anchors.centerIn: parent
        visible: pill.compact
        textFormat: Text.PlainText
        text: split.glyphFor(pill.name)
        font.family: Theme.fontGlyph
        font.pixelSize: Theme.tSub * Theme.textScale
        font.weight: Theme.wSemibold
        color: pill.toned ? pill.tone : Theme.textPrimary
      }
    }
    function snap() { if (pill.out && !pill.compact && !Theme.reduceMotion && !swap.running) ghost.scheduleUpdate(); }
    readonly property bool arrived: slot.arrive >= 1
    onOutChanged: if (out) Qt.callLater(snap)
    onArrivedChanged: if (arrived) Qt.callLater(snap)
    onCompactChanged: if (!compact) Qt.callLater(snap)
    onNaturalWChanged: Qt.callLater(snap)
}
