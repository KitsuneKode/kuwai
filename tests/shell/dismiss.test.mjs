import { describe, expect, test } from "bun:test";
import { CLOSE_REASONS, createStack, normalizeReason, resolveFocusTarget } from "../../shell/services/dismiss.mjs";

describe("dismiss: unified layer stack", () => {
    test("Escape goes to the top layer only and never falls through on decline", () => {
        const stack = createStack();
        const closed = [];
        let fieldHasText = true;
        stack.push({ id: "panel", onClose: r => closed.push(["panel", r]) });
        stack.push({
            id: "menu",
            onBeforeClose: r => {
                if (r === "escape" && fieldHasText) {
                    fieldHasText = false;
                    return false;
                }
                return true;
            },
            onClose: r => closed.push(["menu", r]),
        });

        const first = stack.handleEscape();
        expect(first.closed).toBe(false);
        expect(first.handled).toBe(true);
        expect(first.declined).toBe(true);
        expect(first.id).toBe("menu");
        expect(stack.depth()).toBe(2);
        expect(closed).toEqual([]);

        const second = stack.handleEscape();
        expect(second.closed).toBe(true);
        expect(second.id).toBe("menu");
        expect(second.reason).toBe("escape");
        expect(stack.top().id).toBe("panel");
        expect(closed).toEqual([["menu", "escape"]]);

        const third = stack.handleEscape();
        expect(third.closed).toBe(true);
        expect(third.id).toBe("panel");
        expect(stack.depth()).toBe(0);
        expect(closed).toEqual([["menu", "escape"], ["panel", "escape"]]);
    });

    test("top layer with escape disabled blocks lower layers from receiving Escape", () => {
        const stack = createStack();
        const closed = [];
        stack.push({ id: "panel", onClose: r => closed.push(["panel", r]) });
        stack.push({ id: "modal", escape: false, onClose: r => closed.push(["modal", r]) });

        const res = stack.handleEscape();
        expect(res.closed).toBe(false);
        expect(res.handled).toBe(true);
        expect(res.declined).toBe(true);
        expect(stack.depth()).toBe(2);
        expect(closed).toEqual([]);
    });

    test("outside press closes top layer and suppresses pass-through unless opted in", () => {
        const stack = createStack();
        const closed = [];
        stack.push({ id: "popover", passThrough: true, onClose: r => closed.push(["popover", r]) });
        stack.push({ id: "dialog", onClose: r => closed.push(["dialog", r]) });

        const r1 = stack.handleOutside();
        expect(r1.closed).toBe(true);
        expect(r1.id).toBe("dialog");
        expect(r1.reason).toBe("outside");
        expect(r1.passThrough).toBe(false);

        const r2 = stack.handleOutside();
        expect(r2.closed).toBe(true);
        expect(r2.id).toBe("popover");
        expect(r2.reason).toBe("outside");
        expect(r2.passThrough).toBe(true);
        expect(closed).toEqual([["dialog", "outside"], ["popover", "outside"]]);
    });

    test("focus-out closes only layers configured for focusOut", () => {
        const stack = createStack();
        stack.push({ id: "sticky", focusOut: false });
        const r1 = stack.handleFocusOut("sticky");
        expect(r1.closed).toBe(false);
        expect(r1.declined).toBe(true);
        expect(stack.has("sticky")).toBe(true);

        stack.push({ id: "transient", focusOut: true });
        const r2 = stack.handleFocusOut();
        expect(r2.closed).toBe(true);
        expect(r2.id).toBe("transient");
        expect(r2.reason).toBe("focus-out");
    });

    test("closing returns focus to prior item, else owner, else null", () => {
        const stack = createStack();
        const prior = { name: "button", visible: true, enabled: true };
        const owner = { name: "toolbar", visible: true, enabled: true };

        stack.push({ id: "a", owner, returnFocus: prior });
        const r1 = stack.close("a", "select");
        expect(r1.closed).toBe(true);
        expect(r1.reason).toBe("select");
        expect(r1.focusTarget).toBe(prior);

        const gone = { name: "gone", _destroyed: true };
        stack.push({ id: "b", owner, returnFocus: gone });
        const r2 = stack.close("b", "program");
        expect(r2.focusTarget).toBe(owner);

        const hiddenOwner = { name: "hidden", visible: false };
        stack.push({ id: "c", owner: hiddenOwner, returnFocus: gone });
        const r3 = stack.close("c", "escape");
        expect(r3.focusTarget).toBeNull();
        expect(resolveFocusTarget(null)).toBeNull();
    });

    test("re-pushing an existing id promotes it to the top without duplicating", () => {
        const stack = createStack();
        stack.push({ id: "first" });
        stack.push({ id: "second" });
        stack.push({ id: "first" });
        expect(stack.depth()).toBe(2);
        expect(stack.top().id).toBe("first");
        expect(stack.remove("second").id).toBe("second");
        expect(stack.depth()).toBe(1);
    });

    test("validates close reasons", () => {
        expect(CLOSE_REASONS).toEqual(["escape", "outside", "focus-out", "select", "program"]);
        expect(normalizeReason("select")).toBe("select");
        expect(normalizeReason("unknown")).toBe("program");
    });
});
