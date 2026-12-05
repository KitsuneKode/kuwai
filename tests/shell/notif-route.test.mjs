import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { PLACE, ECHO_MS, agentEcho, echoVerdict, heldEchoes, isAgent, kindOf, placeFor, rankOf } from "../../shell/services/notifTriage.mjs";

const island = { bar: "island" };
const row = (o) => ({ app: "", title: "", body: "", status: "", statusTone: "", severity: "normal", urgency: 1, category: "", replyable: false, island: false, quiet: false, jump: "", agentState: "", agentTool: false, echo: "", ...o });

const cases = [
    ["critical", row({ app: "Battery", title: "Battery at 4 %", urgency: 2, severity: "critical" }), "notch"],
    ["call", row({ app: "ZapZap", title: "Ada", category: "call.incoming" }), "notch"],
    ["auth", row({ app: "Sudo", title: "sudo", body: "sudo is asking for your password" }), "notch"],
    ["auth", row({ app: "Kitty", jump: "41:7", agentTool: true, agentState: "waiting" }), "notch"],
    ["agent-needs", row({ app: "Codex", jump: "41:7", agentState: "waiting", status: "Needs you" }), "notch"],
    ["agent-needs", row({ app: "T3 Code", title: "Port the configs", status: "Input needed", statusTone: "caution" }), "notch"],
    ["agent-limit", row({ app: "Claude", jump: "41:8", agentState: "limited" }), "notch"],
    ["agent-error", row({ app: "T3 Code", title: "Port", status: "Thread failed", statusTone: "critical" }), "notch"],
    ["assistant", row({ app: "Assistant", title: "Done: tidy the notes" }), "notch"],
    ["system", row({ app: "System", title: "kuwai-shell crashed", severity: "warning" }), "notch"],
    ["system", row({ app: "Shuush", title: "Microphone", island: true }), "notch"],
    ["warning", row({ app: "GitHub", title: "Build failed", severity: "warning" }), "side"],
    ["message", row({ app: "Signal", title: "Ada", replyable: true }), "side"],
    ["message", row({ app: "ZapZap", title: "Ada", category: "im.received" }), "side"],
    ["news", row({ app: "Google Chrome", title: "Invoice due" }), "side"],
    ["low", row({ app: "Updates", title: "3 updates", urgency: 0, severity: "low" }), "centre"],
    ["quiet", row({ app: "GitHub", title: "dependabot opened #12", quiet: true }), "centre"],
    ["echo", row({ app: "kitty", title: "Approval requested: rm", echo: "needs", quiet: true }), "centre"],
    ["agent-done", row({ app: "Codex", jump: "41:7", agentState: "done" }), "none"],
    ["agent-done", row({ app: "T3 Code", title: "Port", status: "Thread completed", statusTone: "positive" }), "none"],
];

test("each kind of event has one place (the DESIGN table, row by row)", () => {
    for (const [kind, item, place] of cases) {
        expect([kind, kindOf(item)]).toEqual([kind, kind]);
        expect([kind, placeFor(item, island)]).toEqual([kind, place]);
    }
});

test("DESIGN.md's table and PLACE say the same thing", () => {
    const doc = readFileSync(new URL("../../docs/DESIGN.md", import.meta.url), "utf8");
    const section = doc.split("## Where a notification goes")[1].split("\n## ")[0];
    const rows = [...section.matchAll(/^\|[^|]*\| `([a-z-]+)` \| (notch|side|centre|nothing) \|$/gm)];
    const said = Object.fromEntries(rows.map(m => [m[1], m[2] === "nothing" ? "none" : m[2]]));
    expect(said).toEqual(PLACE);
});

test("a message from a person is a toast at the side, not a peek in the notch", () => {
    expect(placeFor(row({ app: "Signal", replyable: true }), island)).toBe("side");
    expect(rankOf(row({ app: "Signal", replyable: true }))).toBe(2);
});

test("what changes the place", () => {
    const mail = row({ app: "Mail", title: "Lunch?" });
    const crit = row({ app: "Battery", urgency: 2, severity: "critical" });
    const chat = row({ app: "Signal", replyable: true });
    expect(placeFor(mail, { ...island, centerOpen: true })).toBe("centre");
    expect(placeFor(mail, { ...island, muted: true })).toBe("centre");
    expect(placeFor(crit, { ...island, muted: true })).toBe("notch");
    expect(placeFor(crit, { ...island, covered: true })).toBe("side");
    expect(placeFor(mail, { ...island, fullscreen: true, fullscreenMode: "important" })).toBe("centre");
    expect(placeFor(chat, { ...island, fullscreen: true, fullscreenMode: "important" })).toBe("notch");
    expect(placeFor(chat, { ...island, fullscreen: true, fullscreenMode: "critical" })).toBe("centre");
    expect(placeFor(crit, { ...island, fullscreen: true, fullscreenMode: "critical" })).toBe("notch");
    expect(placeFor(crit, { ...island, fullscreen: true, fullscreenMode: "off" })).toBe("centre");
});

test("an agent's event is the island's, once: no toast beside its capsule", () => {
    const needs = row({ app: "Codex", jump: "41:7", agentState: "waiting" });
    expect(isAgent(needs)).toBe(true);
    expect(placeFor(needs, island)).toBe("notch");
    expect(placeFor(needs, { ...island, agentsOpen: true, covered: true })).toBe("centre");
    expect(placeFor(needs, { ...island, covered: true })).toBe("side");
    expect(placeFor(needs, { bar: "waybar" })).toBe("side");
    expect(placeFor(needs, { bar: "waybar", muted: true })).toBe("centre");
    expect(placeFor(needs, { bar: "waybar", fullscreen: true })).toBe("centre");
    expect(placeFor(row({ app: "Codex", jump: "41:7", status: "Needs you" }), island)).toBe("notch");
    expect(placeFor(row({ app: "Codex", jump: "41:7" }), island)).toBe("none");
});

test("kitty's own copy of an agent's notification is an echo; kitty's other news is not", () => {
    const kitty = (summary, body = "") => ({ app: "kitty", desktopEntry: "kitty", summary, body });
    expect(agentEcho(kitty("Approval requested: rm -rf build"))).toBe("needs");
    expect(agentEcho(kitty("Approval requested by Codex"))).toBe("needs");
    expect(agentEcho(kitty("Question requested"))).toBe("needs");
    expect(agentEcho(kitty("Plan mode prompt: ship it?"))).toBe("needs");
    expect(agentEcho(kitty("Codex wants to edit 3 files"))).toBe("needs");
    expect(agentEcho(kitty("Claude Code", "Claude needs your permission"))).toBe("needs");
    expect(agentEcho(kitty("Agent turn complete"))).toBe("done");
    expect(agentEcho(kitty("kitty", "Command make finished with status 0"))).toBe("");
    expect(agentEcho(kitty("Config reloaded"))).toBe("");
    expect(agentEcho({ app: "Signal", summary: "Approval requested" })).toBe("");
    expect(agentEcho({ app: "kittymux", summary: "api needs you" })).toBe("");
    expect(agentEcho({ app: "", desktopEntry: "kitty.desktop", summary: "Agent turn complete" })).toBe("done");
});

test("the dedupe rule: one agent event, one row, whichever source speaks first", () => {
    const t = 1_000_000;
    expect(echoVerdict("done", t, 0)).toBe("drop");
    expect(echoVerdict("needs", t, t - 10_000)).toBe("drop");
    expect(echoVerdict("needs", t, t - ECHO_MS - 1)).toBe("hold");
    const held = { echo: "needs", time: t - 5000, discard: false };
    const old = { echo: "needs", time: t - ECHO_MS - 5000, discard: false };
    const mail = { echo: "", time: t - 1000, discard: false };
    expect(heldEchoes([held, old, mail], t)).toEqual([held]);
});

test("Notifs routes through the policy and keeps agents out of the missed dot", () => {
    const src = readFileSync(new URL("../../shell/services/Notifs.qml", import.meta.url), "utf8");
    expect(src).toContain("Triage.placeFor(i, {");
    expect(src).toContain("!(Settings.bar === \"island\" && Triage.isAgent(i))");
    expect(src).toContain("Triage.echoVerdict(echo, Date.now(), muxAt) === \"drop\"");
    expect(src).toContain("for (const e of Triage.heldEchoes(items, muxAt)) remove(e);");
    const item = readFileSync(new URL("../../shell/services/NotifItem.qml", import.meta.url), "utf8");
    expect(item).toContain("!(jump && x.identifier === \"jump\")");
});

test("hints say one thing one way", () => {
    const peek = readFileSync(new URL("../../shell/modules/island/NotifPeek.qml", import.meta.url), "utf8");
    const notifs = readFileSync(new URL("../../shell/services/Notifs.qml", import.meta.url), "utf8");
    for (const src of [peek, notifs]) {
        expect(src).not.toContain("Hidden while you share your screen.");
        expect(src).not.toContain("Swipe up to put it away");
        expect(src).not.toContain("· Open to read");
    }
    expect(notifs).toContain("\"Message hidden · open to read\"");
});
