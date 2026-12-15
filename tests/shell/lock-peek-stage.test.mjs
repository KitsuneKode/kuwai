import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { functions } from "../helpers/qml.mjs";

const read = path => readFileSync(new URL("../../" + path, import.meta.url), "utf8");
const scenes = JSON.parse(read("tests/ui/scenes.json")).scenes;
const scene = id => scenes.find(s => s.id === id);

test("a staged peek opens the lock's island only in a preview; live, only an arriving notification does", () => {
    const item = { title: "Mira Okafor" };
    const live = functions("shell/modules/lock/LockIsland.qml", ["stagePeek"], { preview: false, peeked: null });
    live.stagePeek(item);
    expect(live.peeked).toBe(null);
    const shown = functions("shell/modules/lock/LockIsland.qml", ["stagePeek"], { preview: true, peeked: null });
    shown.stagePeek(item);
    expect(shown.peeked).toBe(item);
    shown.stagePeek(undefined);
    expect(shown.peeked).toBe(null);
});

test("the Look panel's Lock tab, the lock's notification peek and the saver's unread dot are rehearsed", () => {
    for (const id of ["theme/lock", "theme/lock-login", "lock/notif-peek", "lock/notif-peek-code", "saver/unread-dot"]) expect(scene(id)).toBeTruthy();
    const lock = scene("theme/lock").props;
    const stem = lock.info.themes.find(t => t.current).pair.lock;
    expect(lock.info.wallpapers.some(w => w.name === stem)).toBe(true);
    expect(scene("theme/lock-login").props.lockTarget).toBe("login");
    expect(scene("lock/notif-peek").steps[0].calls[0][0]).toBe("~LockIsland.stagePeek");
    const dot = scene("saver/unread-dot").set.map(s => s.slice(0, 2).join("."));
    expect(dot.indexOf("Saver.showing")).toBeLessThan(dot.indexOf("Notifs.awaySince"));
    const stage = read("tests/ui/rehearse.qml");
    expect(stage).toContain('if (parts.length > 1 && parts[0].charAt(0) === "~") { h = ofKind(h, parts[0].slice(1)); i = 1; }');
});
