import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { surface } from "../helpers/surfaces.mjs";

const ROOT = resolve(import.meta.dir, "../..");
const read = rel => readFileSync(resolve(ROOT, rel), "utf8");

describe("IslandRest full-mode click isolation and moment layout", () => {
    const rest = surface("shell/modules/island/IslandRest.qml");

    test("full-mode taps outside actChip/trailingBox do not open live activities or hijack the clock", () => {
        expect(rest).toMatch(/if \(!rest\.compact\) \{\s*const a = actChip\.mapFromItem\(rest, point\.position\.x, point\.position\.y\);/);
        expect(rest).toContain("if (!overAct && !overTrail) return;");
        expect(rest).toContain('if (button === Qt.RightButton && rest.activity !== "timer" && rest.activity !== "meet" && rest.activity !== "vox") return;');
    });

    test("full-mode taps outside momentLead/momentTrail do not fire agentMoment", () => {
        expect(rest).toMatch(/enabled: rest\.agentMoment\s*onTapped: point => \{\s*if \(!rest\.compact\) \{\s*const l = momentLead\.mapFromItem\(rest, point\.position\.x, point\.position\.y\);/);
        expect(rest).toContain("if (!overLead && !overTrail) return;");
    });

    test("hovering actChip in full mode holds the bar steady and uses a pointing cursor", () => {
        expect(rest).toContain('(actHover.hovered && !rest.compact && rest.activity !== "" && rest.activity !== "media")');
        expect(rest).toContain('HoverHandler { id: actHover; cursorShape: rest.activity !== "" && rest.activity !== "media" ? Qt.PointingHandCursor : Qt.ArrowCursor }');
    });

    test("momentUnified only centers in compact mode and full mode joins text moments on the left", () => {
        expect(rest).toContain("x: helloFocus || (rest.compact && momentUnified) || recSolo ? Math.round((rest.width - leftW) / 2)");
        expect(rest).toContain('readonly property bool momentJoined: !compact && activity === "moment" && !helloFocus');
        expect(rest).toContain('&& !(rest.momentJoined && m.kind !== "device" && m.kind !== "power" && m.kind !== "battery")');
    });
});

describe("Update completion Dynamic Island card", () => {
    const updates = read("shell/services/Updates.qml");
    const bar = surface("shell/modules/island/IslandBar.qml");
    const alarm = read("shell/modules/island/AlarmCard.qml");

    test("Updates.finishRun shows a Dynamic Island completion card when the panel is closed", () => {
        expect(updates).toContain('if (Island.panel !== "updates") {');
        expect(updates).toContain('key: "update-done", kind: "update"');
        expect(updates).toContain('title: review ? "Review update" : plan.undo ? undoCtl.ended(ok, result) : ok ? "System updated"');
        expect(updates).toContain('secondary: later ? ["Restart…"');
        expect(updates).toContain('primary: later ? ["Later", () => root.deferRestart(receipt)]');
        expect(updates).toContain('if (!root.running && !root.restartReview) root.restart()');
    });

    test("IslandBar and AlarmCard render kind update with green check or orange warning", () => {
        expect(bar).toContain('["alarm", "reminder", "timer", "meeting", "output", "update"].indexOf(c.kind || "") >= 0');
        expect(alarm).toContain('kind === "timer" || (kind === "update" && (!item || item.ok !== false)) ? Theme.green : Theme.orange');
        expect(alarm).toContain('card.kind === "update" ? (card.item && card.item.ok === false ? "warning" : "check")');
    });
});

describe("QML-doctor GPU layer guards", () => {
    test("Shimmer and ReasoningBlock gate offscreen sweep layers on sweep.visible", () => {
        expect(read("shell/components/Shimmer.qml")).toContain("layer.enabled: sweep.visible");
        expect(read("shell/modules/assistant/ai/ReasoningBlock.qml")).toContain("layer.enabled: sweep.visible");
    });
});
