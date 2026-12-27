import QtQuick
import Quickshell
import "notifTidy.mjs" as Tidy
import "notifTriage.mjs" as Triage

Scope {
    id: toast

    required property var notifs

    function stays(i) { return i.severity === "critical" || Triage.waitsForYou(i); }
    function sendOff(list) { for (const i of list.slice().reverse()) i.leaving = true; }

    function supersede(item) {
        const n = toast.notifs;
        item.waiting = n.held;
        if (item.severity === "critical") return [];
        const prev = Tidy.superseded(n.items, item, n.held, i => stays(i) || (n.otpOf(i) !== "" && n.otpOf(item) === ""));
        const front = n.popups.find(i => !i.leaving && !i.flung);
        const spot = prev.find(p => (!item.screen || item.screen === p.screen) && p.face && (p === front || p.waiting));
        if (spot) { item.screen = spot.screen; item.from = spot.face.snapshot(); }
        for (const p of prev) item.burst += 1 + p.burst;
        return prev.map(p => ({ item: p, spot: p === spot }));
    }
    function replace(prev) {
        for (const p of prev) {
            if (p.spot) toast.notifs.left(p.item);
            else p.item.leaving = true;
        }
    }
    function bound() {
        const n = toast.notifs;
        for (const i of Tidy.overflow(n.popups, n.maxPopups, n.held, i => stays(i))) i.leaving = true;
    }

    function putAway(item) {
        const n = toast.notifs;
        if (!item) return;
        n.peekQueue = n.peekQueue.filter(i => i !== item);
        if (n.peek === item) n.dropPeek();
        if (item.fleeting) { n.dismiss(item); return; }
        item.seen = true;
        if (item.popup) item.leaving = true;
        n.save();
    }
    function putAllAway(list) { for (const i of list.slice().reverse()) putAway(i); }
    function drop(item) {
        const n = toast.notifs;
        if (n.peek === item) n.dropPeek();
        item.seen = true;
        if (item.fleeting && item.notification) item.notification.dismiss();
        n.left(item);
        n.save();
    }
    function returned(item) {
        const n = toast.notifs;
        if (n.items.indexOf(item) < 0 || item.discard || item.flung || item.quiet || n.peek === item || n.peekQueue.indexOf(item) >= 0) return;
        if (item.popup) { item.leaving = false; return; }
        n.items = [item, ...n.items.filter(i => i !== item)];
        item.popup = n.toastsFor(item);
        n.deliver(item, false);
        n.save();
    }
    function settle(item) {
        if (!item.popup) { toast.notifs.remove(item); return; }
        item.discard = item.discard || Triage.authAsk(item) || item.app === "T3 Code";
        item.leaving = true;
    }

    Connections {
        target: toast.notifs
        function onHeldChanged() { if (!toast.notifs.held) for (const i of toast.notifs.popups) i.waiting = false; }
        function onMutedChanged() {
            const n = toast.notifs;
            if (!n.muted) return;
            const loud = i => Triage.kindOf(i) === "critical" || Triage.isAgent(i);
            toast.sendOff(n.popups.filter(i => Triage.kindOf(i) !== "critical"));
            n.peekQueue = n.peekQueue.filter(loud);
            if (n.peek && !loud(n.peek)) n.dropPeek();
        }
    }
}
