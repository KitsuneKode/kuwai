import { expect, test } from "bun:test";
import { readFileSync, readdirSync } from "node:fs";

const root = new URL("../../", import.meta.url);
const src = p => readFileSync(new URL(p, root), "utf8");
const island = p => src("shell/modules/island/" + p + ".qml");
const qml = dir => readdirSync(new URL(dir, root), { recursive: true }).filter(f => String(f).endsWith(".qml")).map(f => dir + "/" + f);

test("agent art has one source, and no surface keeps a table of its own", () => {
  const all = qml("shell").map(f => [f, src(f)]);
  for (const [f, text] of all) {
    expect([f, /Kittymux\.(brand|tile|icon)\(|brandDir/.test(text)]).toEqual([f, false]);
    if (f !== "shell/config/AgentArt.qml") expect([f, text.includes("assets/brands/tiles")]).toEqual([f, false]);
  }
  expect(src("shell/services/agentDesktops.mjs")).toContain('import { agentName } from "../config/agentRegistry.mjs"');
});

test("panels start at the one inset the design system names", () => {
  for (const p of ["CalendarPanel", "SystemPanel", "UpdatesPanel", "UpdatesReview", "PowerPanel", "TimerPanel", "CleanupPanel", "ReadPanel", "WelcomePanel", "CachesView", "KeysPanel", "ThemePanel", "LauncherPanel"]) {
    const text = island(p);
    expect([p, /\bx: (18|20|22|24); y|(leftMargin|rightMargin): (18|20|22|24); bottom/.test(text)]).toEqual([p, false]);
    expect([p, text.includes("Theme.s4 * 2") || text.includes("2 * Theme.s4")]).toEqual([p, true]);
  }
  expect(island("CommandsPanel")).toContain("pad: Theme.s4");
});

test("an ask you can answer leads, and its buttons fit the panel at a large Text size", () => {
  const a = island("AgentsPanel");
  expect(src("shell/services/finished.mjs")).toContain("(!!b.answerable - !!a.answerable)");
  expect(a).toContain("room: list.maxH - row.headH - lrow.line - answerSlot.y");
  const ask = src("shell/components/ui/AskAnswer.qml");
  expect(ask).toContain("Math.max(1, Math.min(8, fits))");
  expect(ask).toContain("readable: canAllow && !(chip.visible && chip.cut)");
});

test("no button says only Retry or Try again", () => {
  for (const f of qml("shell")) {
    const bare = src(f).split("\n").filter(l => /\b(action|actionLabel|text|tip):.*"(Retry|Try again)"/.test(l));
    expect([f, bare]).toEqual([f, []]);
  }
});

test("a note changed elsewhere says what each choice does to each version", () => {
  const n = src("shell/modules/notes/NotesPanel.qml");
  for (const said of ["Keep mine saves what you typed over the other version.", "Use the other drops what you typed."]) expect(n).toContain(said);
});

test("the launcher opens the agent desktops, and the empty panel says how to get one", () => {
  expect(island("LauncherActions")).toMatch(/name: "Agent desktops".*AgentDesktops\.open\(Island\.screen, "key"\)/);
  const d = island("DesktopsPanel");
  expect(d).toContain("kuwai mcp install claude");
  expect(d).toContain('actionLabel: "Show agents"');
});
