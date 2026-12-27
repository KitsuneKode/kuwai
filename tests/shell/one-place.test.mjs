import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { functions } from "../helpers/qml.mjs";
import * as Triage from "../../shell/services/notifTriage.mjs";
import { placeOn } from "../../shell/services/placement.mjs";
import * as Prefs from "../../shell/config/islandScreens.mjs";

const read = file => readFileSync(new URL("../../shell/" + file, import.meta.url), "utf8");
function outputs(focusedName) {
    return {
        focusedName, usable: ["L", "R"],
        place(name) { return placeOn(name, this.focusedName, this.usable); }
    };
}

test("blanked, dark and absent outputs cannot win", () => {
    const s = functions("shell/services/Screens.qml", ["eligible"], {
        Quickshell: { screens: ["L", "R", "B"].map(name => ({ name })) },
        Saver: { isOutputOff: name => name !== "L" }
    });
    expect(s.eligible()).toEqual(["L"]);
    expect(placeOn("R", "B", s.eligible())).toBe("L");
    expect(placeOn("R", "L", [])).toBe("");
});

test("a new call and the interrupted system card have independent homes and deadlines", () => {
    const body = read("services/Notifs.qml").split("onPeekChanged: {")[1].split("\n    }")[0];
    const change = new Function("s", "with(s){" + body + "}");
    let current = null;
    const s = functions("shell/services/Notifs.qml", ["showPeek", "nextPeek", "peekMs"], {
        Screens: outputs("L"), Qt: { callLater() {} }, endFleeting() {}, Calls: { ringLeft: () => 120000 },
        peekExpanded: false, peekFor: { restart() {} }, peekOn: "", peekQueue: [],
        peekLine: 2, peekPaused: false, rank: Triage.rankOf,
        get peek() { return current; },
        set peek(v) { current = v; change(this); }
    });
    const first = { island: true }, call = { category: "call.incoming", call: true };
    s.showPeek(first);
    const deadline = first.peekUntil;
    s.Screens.focusedName = "R";
    s.showPeek(call);
    expect(s.peekOn).toBe("R");
    expect(call.peekUntil).toBeGreaterThan(deadline);
    s.nextPeek();
    expect(s.peekOn).toBe("L");
    expect(s.peek.peekUntil).toBe(deadline);
    s.showPeek(call);
    first.peekUntil = 1;
    s.nextPeek();
    expect(s.peek).toBeNull();
});

test("battery refresh keeps the original screen and time", () => {
    let starts = 0;
    const s = functions("shell/services/Moments.qml", ["showCard"], {
        card: null, Screens: outputs("R"), heldCards: [], blocked: () => false,
        cardFor: { running: true, restart() { starts++; } }
    });
    s.showCard({ key: "d" });
    const first = s.card;
    s.Screens.focusedName = "L";
    s.showCard({ key: "d", battery: 0.6 });
    expect(s.card.screen).toBe("R");
    expect(s.card.battery).toBe(0.6);
    expect(s.card.until).toBeGreaterThan(0);
    expect(s.card.until).toBe(first.until);
    expect(starts).toBe(1);
});

test("replug cannot reclaim a toast or its reply, and the displaced editor releases keys", () => {
    const item = { screen: "R", draft: "hello" };
    const s = functions("shell/modules/notifications/Popups.qml", ["placeAll"], {
        stack: [item], Screens: outputs("L"), engaged: item, interacting: true
    });
    s.Screens.usable = ["L"];
    s.placeAll("L");
    expect(s.engaged).toBeNull();
    expect(s.interacting).toBeFalse();
    s.Screens.usable = ["L", "R"];
    s.placeAll("R");
    expect(item).toEqual({ screen: "L", draft: "hello" });
    const src = read("services/NotifItem.qml");
    expect(src).toContain("property string draft");
    expect(src.split("function toJson()")[1]).not.toContain("draft");
});

test("Waybar cannot reuse a fold on another display", () => {
    const s = functions("shell/modules/notifications/Center.qml", ["selectHost"], {
        shownScreen: "L", ui: {}, foldAnim: { running: true }, Notifs: { centerScreen: "R" },
        Screens: { screenNamed: n => n }
    });
    expect(s.selectHost()).toBeFalse();
    expect(s.shownScreen).toBe("R");
    expect(s.ui).toBeNull();
    expect(s.selectHost()).toBeTrue();
});

test("a film and panel on the other screen do not redirect an interruption", () => {
    const s = functions("shell/services/Notifs.qml", ["placeOf", "coveredOn"], {
        Screens: outputs("L"), Triage, GameSession: { playing: false },
        Settings: { bar: "island", notifFullscreen: "off" }, muted: false, listOpen: false,
        Island: { panel: "controls", screen: "L", spreadOn: {} }, Assistant: {}, Clipboard: {},
        centerOpen: false, filmOn: n => n === "L"
    });
    const call = { screen: "R", call: true, category: "call.incoming" };
    expect(s.placeOf(call)).toBe("notch");
    expect(s.placeOf({ ...call, screen: "L" })).toBe("centre");
    s.Island.screen = "R";
    expect(s.placeOf(call)).toBe("side");
});

test("quiet defaults to the active display and honors explicit local choices", () => {
    expect(Prefs.resolve("L", { onlyNeeded: true }, []).activities).toBe("focused");
    expect(Prefs.resolve("L", { onlyNeeded: true }, ["L:activities=all"]).activities).toBe("all");
    expect(Prefs.resolve("R", { onlyNeeded: true }, ["R:activities=quiet"]).activities).toBe("quiet");
    expect(read("modules/island/IslandBar.qml")).toContain("waitingHere: activitiesShown");
});
