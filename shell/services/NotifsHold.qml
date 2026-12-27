import QtQuick
import Quickshell
import qs.config
import "notifUndo.mjs" as Undo
import "memoryHygiene.mjs" as Hygiene

Scope {
    id: hold

    required property var notifs

    function snooze(item, until) {
        const n = hold.notifs;
        const others = n.snoozed.filter(i => i !== item);
        if (!Hygiene.snoozeFits(others.length)) {
            Moments.show({ kind: "note", glyph: "bell-z", label: "Can't snooze", value: Hygiene.SNOOZED_CAP + " already waiting", ring: -1, tone: Theme.textPrimary }, 2400);
            return false;
        }
        item.snoozedUntil = until;
        item.popup = false;
        item.leaving = false;
        n.items = n.items.filter(i => i !== item);
        n.snoozed = [...others, item];
        n.save();
        return true;
    }
    function wake(item) {
        const n = hold.notifs;
        item.snoozedUntil = 0;
        item.screen = "";
        item.peekUntil = 0;
        n.snoozed = n.snoozed.filter(i => i !== item);
        item.time = Date.now();
        item.seen = false;
        item.discard = false;
        item.popup = n.toastsFor(item);
        n.items = [item, ...n.items];
        n.deliver(item, false);
        n.save();
    }
    Timer {
        interval: 20000; repeat: true; triggeredOnStart: true
        running: hold.notifs.snoozed.length > 0
        onTriggered: { for (const i of hold.notifs.snoozed.slice()) if (i.snoozedUntil <= Date.now()) hold.wake(i); }
    }
    function snoozeChoices() {
        const now = new Date(), out = [{ label: "1 hour", until: Date.now() + 3600000 }];
        if (now.getHours() < 18) { const e = new Date(now); e.setHours(19, 0, 0, 0); out.push({ label: "This evening", until: e.getTime() }); }
        const t = new Date(now); t.setDate(t.getDate() + 1); t.setHours(9, 0, 0, 0);
        out.push({ label: "Tomorrow", until: t.getTime() });
        return out;
    }

    function clear(gone, surface) {
        const n = hold.notifs;
        const r = surface ? Undo.take(n.undo, surface, n.items, gone, i => !i.discard && !n.isCode(i))
                          : { batch: n.undo, end: gone };
        const held = r.batch ? r.batch.held.filter(i => gone.includes(i)) : [];
        n.undo = r.batch;
        if (!n.undo) undoClock.stop();
        else if (surface) undoClock.restart();
        for (const i of r.end) n.endNow(i);
        if (!held.length) return;
        if (n.peek && held.includes(n.peek)) n.nextPeek();
        n.peekQueue = n.peekQueue.filter(i => !held.includes(i));
        for (const i of held.slice().reverse()) if (i.popup) { i.discard = true; i.leaving = true; }
        n.items = n.items.filter(i => i.popup || !held.includes(i));
        n.save();
    }
    function undoClear() {
        const n = hold.notifs;
        const b = n.undo;
        if (!b) return 0;
        n.undo = null;
        undoClock.stop();
        for (const i of b.held) { i.discard = false; i.leaving = false; i.flung = false; i.popup = false; i.hovered = false; }
        n.items = Undo.restore(b, n.items);
        n.save();
        return b.held.length;
    }
    function commitUndo() {
        const n = hold.notifs;
        const b = n.undo;
        n.undo = null;
        undoClock.stop();
        if (!b) return;
        for (const i of b.held) if (!n.items.includes(i)) n.release(i);
    }
    function unhold(item) {
        const n = hold.notifs;
        n.undo = Undo.forget(n.undo, item);
        if (!n.undo) undoClock.stop();
    }
    Timer { id: undoClock; interval: Theme.undoMs; onTriggered: hold.commitUndo() }
    Component.onDestruction: commitUndo()
}
