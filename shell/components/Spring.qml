// A value that follows `target` like a damped spring. Retargeting keeps the
// current velocity, so a morph grabbed mid-flight turns around without a
// seam (Apple: interruptible, velocity-preserving; Fluid Functionalism: tiers).
// `snap(v)` assigns the target (breaking a binding on it); `settle()` doesn't.
//
//   Spring { id: p; tier: Theme.springSlow }   p.target = 1   →   p.value
//
// Integrated per frame (semi-implicit Euler in ≤2ms substeps, stable for the
// stiffest tier). `snap(v)` jumps without motion; `settled` is true at rest.
import QtQuick
import qs.config

QtObject {
    id: s

    property var tier: Theme.springModerate
    property real target: 0
    property real value: 0
    property real velocity: 0
    property real epsilon: 0.0005       // rest threshold, in the value's own units
    property bool alive: true
    Component.onDestruction: alive = false
    property bool settled: true
    property bool monotonic: false
    property real lastTickMs: 0
    property real movedMs: 0

    // Reduce motion: no spring moves anything. A new target is simply where
    // the value is (STATES.md: fades only; the surfaces that grow fade
    // instead, see IslandBar's panel), and an impulse settles at once.
    onTargetChanged: {
        if (Theme.reduceMotion) { value = target; velocity = 0; settled = true; }
        else { settled = false; movedMs = Date.now(); }
    }
    onSettledChanged: if (!settled) { lastTickMs = Date.now(); movedMs = lastTickMs; }
    onValueChanged: wake()
    function wake() {
        if (settled && !Theme.reduceMotion && Math.abs(value - target) >= epsilon) settled = false;
    }
    function replay(from) {
        if (Theme.reduceMotion) return;
        if (settled) value = Math.min(value, from);
        settled = Math.abs(value - target) < epsilon && Math.abs(velocity) < epsilon * 20;
    }

    // Jump to the current target without motion (keeps a bound target bound).
    function settle() {
        value = target;
        velocity = 0;
        settled = true;
    }

    function snap(v) {
        target = v;
        value = v;
        velocity = 0;
        settled = true;
    }

    function step(dt) {
        if (Theme.reduceMotion) { settle(); return; }
        const now = Date.now();
        let given = dt;
        if (!(isFinite(dt) && dt > 0)) given = lastTickMs > 0 ? (now - lastTickMs) / 1000 : 0;
        if (!(given > 0)) return;
        lastTickMs = now;
        const k = tier.stiffness, c = tier.damping;
        let t = Math.min(given, 0.12);
        let x = isFinite(value) ? value : target, v = isFinite(velocity) ? velocity : 0;
        const direction = Math.sign(target - x);
        if (this.monotonic && direction * v < 0) v = 0;
        while (t > 0) {
            const h = Math.min(t, 0.002);
            v += (-k * (x - target) - c * v) * h;
            x += v * h;
            if (this.monotonic && direction * (target - x) <= 0) { settle(); return; }
            t -= h;
        }
        if (!isFinite(x) || !isFinite(v) || (Math.abs(x - target) < epsilon && Math.abs(v) < epsilon * 20)) {
            value = target;
            velocity = 0;
            settled = true;
        } else {
            value = x;
            velocity = v;
        }
    }

    function recover(now) {
        if (settled) return;
        if (now - movedMs > Theme.springGiveUpMs) { settle(); return; }
        if (now - lastTickMs >= Theme.springStallMs) step((now - lastTickMs) / 1000);
    }

    readonly property FrameAnimation ticker: FrameAnimation {
        running: !s.settled && s.alive
        onTriggered: if (s.alive && typeof s.step === "function") s.step(frameTime)
    }
    readonly property Timer watchdog: Timer {
        interval: Theme.springWatchMs
        repeat: true
        running: !s.settled && s.alive
        onTriggered: if (s.alive && typeof s.recover === "function") s.recover(Date.now())
    }
}
