import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "panelSwipe.mjs" as PanelSwipe

Scope {
    id: pullGesture
    required property var win
    function rubber(d, dim) { return d * dim * 0.55 / (dim + 0.55 * d); }
    function pushBack(v) {
        win.committing = true;
        win.sh.value = win.sh.value - win.pull;
        win.sh.velocity = Math.min(0, v || 0);
        win.pull = 0;
        win.committing = false;
        win.pushed = true;
        Alerts.held = false; Notifs.peekHeld = false; Moments.cardHeld = false;
        if (win.bannerHere) Alerts.dismiss();
        else if (win.peekHere) Notifs.putAway(Notifs.peek);
        else if (win.deviceHere) Moments.dropCard();
    }
    property bool panelTracking: false
    function panelPull(up) {
        panelTracking = true;
        win.pull = PanelSwipe.pullFor(up, win.sh.value);
    }
    function panelLet(vy) {
        panelTracking = false;
        if (!win.panelHere || !PanelSwipe.closes(win.pull, vy, Theme.swipeThreshold, Theme.swipeFlick)) { win.pull = 0; return false; }
        win.committing = true;
        win.sh.value = win.sh.value - win.pull;
        win.sh.velocity = Math.min(0, vy * 1000);
        win.pull = 0;
        win.committing = false;
        Island.close();
        return true;
    }
    function resetPanelDrag() {
        const had = panelTracking;
        panelTracking = false;
        if (had) win.pull = 0;
    }
    property bool menuTracking: false
    function menuPull(up) {
        menuTracking = true;
        win.pull = PanelSwipe.pullFor(up, win.sh.value);
    }
    function menuLet(vy) {
        menuTracking = false;
        if (!win.notchMenuOpen || !PanelSwipe.closes(win.pull, vy, Theme.swipeThreshold, Theme.swipeFlick)) { win.pull = 0; return false; }
        win.committing = true;
        win.sh.value = win.sh.value - win.pull;
        win.sh.velocity = Math.min(0, vy * 1000);
        win.pull = 0;
        win.committing = false;
        Island.closeNotchMenu();
        return true;
    }
    function resetMenuDrag() {
        const had = menuTracking;
        menuTracking = false;
        if (had) win.pull = 0;
    }
    property bool glanceDragging: false
    function glancePull(dy) {
        glanceDragging = true;
        if (win.hoverFull) win.pull = PanelSwipe.pullFor(-dy, Math.max(0, win.sh.value - win.restH));
        else win.pull = dy > 0 ? -rubber(dy, 90) : rubber(-dy, 40);
    }
    function glanceRelease(dy, v) {
        glanceDragging = false;
        const folds = !(dy > 28 || v > Theme.swipeFlick) && (dy < -18 || v < -Theme.swipeFlick);
        if (dy > 28 || v > Theme.swipeFlick) {
            win.committing = true;
            win.sh.value = win.sh.value - win.pull;
            win.sh.velocity = Math.max(0, v * 1000);
            win.pull = 0;
            win.committing = false;
            win.full = true;
        } else if (dy < -18 || v < -Theme.swipeFlick) {
            win.committing = true;
            win.sh.value = Math.max(win.restH, win.sh.value - win.pull);
            win.sh.velocity = Math.min(0, v * 1000);
            win.pull = 0;
            win.committing = false;
            win.pushed = true;
            win.grown = false;
        } else win.pull = 0;
        return folds;
    }
    property real glanceWheelUp: 0
    property real glanceWheelV: 0
    property int glanceWheelSeq: 0
    readonly property Fling glanceWheelFling: Fling {}
    function resetGlanceWheel() {
        glanceWheelLet.stop();
        const had = glanceDragging || glanceWheelUp !== 0;
        glanceWheelUp = 0;
        glanceWheelV = 0;
        glanceWheelFling.reset();
        glanceDragging = false;
        if (had) win.pull = 0;
    }
    Timer {
        id: glanceWheelLet
        interval: 80
        onTriggered: {
            if (!win.grown || win.panelHere || pullGesture.glanceWheelSeq !== win.glanceSeq) { pullGesture.resetGlanceWheel(); return; }
            const d = -pullGesture.glanceWheelUp, v = pullGesture.glanceWheelV;
            pullGesture.glanceWheelUp = 0;
            pullGesture.glanceWheelV = 0;
            if (pullGesture.glanceRelease(d, v)) win.foldedByWheel();
        }
    }
    function glanceWheel(up) {
        if (!win.grown || win.panelHere) return;
        if (!glanceDragging) {
            if (up === 0 || (win.hoverFull && up < 0)) return;
            glanceWheelUp = 0;
            glanceWheelFling.reset();
        }
        glanceWheelSeq = win.glanceSeq;
        glanceWheelUp = win.hoverFull ? Math.max(0, glanceWheelUp + up) : glanceWheelUp + up;
        glanceWheelFling.add(0, -glanceWheelUp);
        glanceWheelV = glanceWheelFling.vy();
        glancePull(-glanceWheelUp);
        glanceWheelLet.restart();
    }
}
