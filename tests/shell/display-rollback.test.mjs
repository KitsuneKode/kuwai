import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import {
    DEFAULT_ROLLBACK_SECONDS,
    observedRollback,
    samePreview,
    beginRollback,
    confirmRollback,
    emptyRollback,
    revertRollback,
    rollbackDetail,
    rollbackTitle,
    tickRollback
} from "../../shell/services/displayRollback.mjs";

describe("persistent display rollback state machine", () => {
    test("preserves original snapshot across repeated applies on the same screen", () => {
        let state = emptyRollback();
        state = beginRollback(state, "DP-3", "scale", 1);
        expect(state.active).toBe(true);
        expect(state.secondsLeft).toBe(DEFAULT_ROLLBACK_SECONDS);
        expect(state.snapshots).toEqual({ "DP-3": { scale: "1" } });

        const ticked = tickRollback(state);
        expect(ticked.expired).toBe(false);
        expect(ticked.state.secondsLeft).toBe(DEFAULT_ROLLBACK_SECONDS - 1);

        state = beginRollback(ticked.state, "DP-3", "scale", 1.5);
        expect(state.secondsLeft).toBe(DEFAULT_ROLLBACK_SECONDS);
        expect(state.snapshots["DP-3"].scale).toBe("1");

        state = beginRollback(state, "DP-3", "rate", 200);
        expect(state.snapshots["DP-3"]).toEqual({ scale: "1", rate: "200" });
    });

    test("expires automatically after countdown and returns all pending screens", () => {
        let state = beginRollback(emptyRollback(), "DP-3", "scale", 1, 2);
        state = beginRollback(state, "eDP-1", "rate", 165, 2);
        expect(rollbackTitle(state)).toBe("Keep display changes on 2 screens?");
        expect(rollbackDetail(state)).toBe("Reverting in 2s");

        const t1 = tickRollback(state);
        expect(t1.expired).toBe(false);
        expect(t1.state.secondsLeft).toBe(1);
        expect(rollbackDetail(t1.state)).toBe("Reverting in 1s");

        const t2 = tickRollback(t1.state);
        expect(t2.expired).toBe(true);
        expect(t2.state.active).toBe(false);
        expect(t2.screens.sort()).toEqual(["DP-3", "eDP-1"]);
    });

    test("confirm and revert clear active rollback state and report affected screens", () => {
        const active = beginRollback(emptyRollback(), "DP-3", "rate", 200);
        expect(rollbackTitle(active)).toBe("Keep display change on DP-3?");

        const kept = confirmRollback(active);
        expect(kept.state.active).toBe(false);
        expect(kept.screens).toEqual(["DP-3"]);

        const reverted = revertRollback(active);
        expect(reverted.state.active).toBe(false);
        expect(reverted.screens).toEqual(["DP-3"]);
        expect(reverted.snapshots).toEqual({ "DP-3": { rate: "200" } });
    });

    test("rebuilds the keep or revert prompt from pending monitors after shell restart", () => {
        const state = beginRollback(emptyRollback(), "DP-3", "mode", "");
        expect(state.active).toBe(true);
        expect(revertRollback(state).screens).toEqual(["DP-3"]);
    });

    test("reset removes only the reset screen from pending rollback", () => {
        let state = beginRollback(emptyRollback(), "DP-3", "scale", 1);
        state = beginRollback(state, "eDP-1", "scale", 1.25);
        state = beginRollback(state, "DP-3", "reset", "");
        expect(state.active).toBe(true);
        expect(Object.keys(state.snapshots)).toEqual(["eDP-1"]);
        state = beginRollback(state, "eDP-1", "reset", "");
        expect(state.active).toBe(false);
    });

    test("SettingsPanel delegates rollback ownership to persistent Display singleton outside Loader", () => {
        const panel = readFileSync(new URL("../../shell/modules/island/SettingsPanel.qml", import.meta.url), "utf8");
        expect(panel).toContain("id: rollbackBanner");
        expect(panel).toContain("visible: Display.screenRollbackActive");
        const page = readFileSync(new URL("../../shell/modules/island/SettingsDisplaysPage.qml", import.meta.url), "utf8");
        expect(/id: displaysPage\n\s*SettingsDisplaysPage \{/.test(panel)).toBe(true);
        expect(page).toContain("Display.applyScreenChange(name, field, value, prevValue)");
        expect(page).not.toContain("id: rollbackBanner");
        expect(page).not.toContain("id: revertTick");
        expect(panel).toContain("Display.keepScreenChange()");
        expect(panel).toContain("Display.revertScreenChange()");
        expect(panel).not.toContain("id: revertTick");
        expect(panel.indexOf("id: rollbackBanner")).toBeLessThan(panel.indexOf("id: pageFlick"));

        const display = readFileSync(new URL("../../shell/services/Display.qml", import.meta.url), "utf8");
        expect(display).toContain("id: screenRollbackTick");
        expect(display).toContain('Moments.dropCardByKey("display-rollback")');
        expect(display).toContain('key: "display-rollback"');
    });
});

test("compositor deadlines survive a late shell start and each output keeps its own generation", () => {
    const rows = [
        {name:"DP-3", pending:true, changeId:"90", deadline:110},
        {name:"eDP-1", pending:true, changeId:"92", deadline:115}
    ];
    const offer = observedRollback(rows, 107000);
    expect(samePreview(offer, observedRollback(rows, 109990))).toBe(true);
    expect(samePreview(offer, observedRollback(rows, 110000))).toBe(false);
    expect(samePreview(offer, observedRollback([{...rows[0], changeId:"93"}, rows[1]], 109000))).toBe(false);
    expect(observedRollback(rows, 107000).secondsLeft).toBe(3);
    expect(observedRollback(rows, 110000).snapshots).toEqual({"eDP-1": {mode:"92"}});
    expect(observedRollback(rows, 115000).active).toBe(false);
    expect(observedRollback([{...rows[0], changeId:""}], 100000).active).toBe(false);
});
