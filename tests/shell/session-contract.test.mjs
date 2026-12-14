import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { SESSION_CONTRACT_VERSION, buildSessionV1, parseSessionV1 } from "../../shell/services/sessionContract.mjs";

test("session.v1 golden fixture parses cleanly and matches builder", () => {
    const raw = readFileSync(new URL("../../contracts/fixtures/session.v1.json", import.meta.url), "utf8");
    const parsed = parseSessionV1(raw);
    expect(parsed.ok).toBe(true);
    expect(parsed.data.v).toBe(SESSION_CONTRACT_VERSION);
    expect(parsed.data.locked).toBe(false);
    expect(parsed.data.keyboard_panel).toBe(false);
    expect(parsed.data.theme).toBe("kuwai-night");
    const built = buildSessionV1({
        locked: true,
        keyboardPanel: true,
        theme: "kuwai-night",
        palettePath: "/tmp/palette.json",
        updatedAtMs: 12345
    });
    expect(parseSessionV1(JSON.stringify(built)).ok).toBe(true);
    expect(built.open_panel).toBe("");
    const open = buildSessionV1({ keyboardPanel: true, openPanel: "launcher" });
    expect(parseSessionV1(JSON.stringify(open)).data.open_panel).toBe("launcher");
    expect(parseSessionV1(raw).data.open_panel).toBe("");
});

test("session.v1 fault injection rejects missing, truncated, garbage, and unknown versions", () => {
    expect(parseSessionV1("").ok).toBe(false);
    expect(parseSessionV1("{truncated").reason).toBe("invalid-json");
    expect(parseSessionV1("[]").reason).toBe("not-object");
    expect(parseSessionV1(JSON.stringify({ v: 99, locked: false, keyboard_panel: false, theme: "", palette_path: "" })).reason).toBe("unsupported-version");
    expect(parseSessionV1(JSON.stringify({ v: 1, locked: "yes", keyboard_panel: false, theme: "", palette_path: "" })).reason).toBe("bad-fields");
});

test("KeyOwner publishes session.json v1 alongside legacy keys", () => {
    const src = readFileSync(new URL("../../shell/services/KeyOwner.qml", import.meta.url), "utf8");
    expect(src).toContain('Paths.runtime + "/kuwai/session.json"');
    expect(src).toContain("SessionContract.buildSessionV1");
    expect(src).toContain("openPanel: openPanel");
    expect(src).toContain("onOpenPanelChanged: publish()");
});
