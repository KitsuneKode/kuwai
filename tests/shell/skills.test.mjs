import { describe, expect, test } from "bun:test";
import { parse, shown, owners, askOf, find, commandFor, copied, rowOf, originOf } from "../../shell/services/skills.mjs";
import { modeOf, bodyOf, verbOf, rowKeyOf, commitOf } from "../../shell/modules/island/launcherModes.mjs";
import { copyOf } from "../../shell/modules/island/launcher/launcherKeys.mjs";
import { markOf } from "../../shell/services/tileMarks.mjs";

const skill = (name, about = "", agents = ["claude"], shared = false) => ({ name, about, agents, shared });
const list = [
    skill("pdf", "Read, merge and fill PDF forms"), skill("break-ui", "Feed a screen its worst case"),
    skill("review-animations", "Judge motion on a page"), skill("pstack:reflect", "Keep what was learned"),
    skill("seo", "Rank better in search", ["codex", "claude", "cursor"], true)
];
const names = (text, how = {}) => find(list, text, { asked: true, limit: 20, ...how }).map(s => s.name);

describe("skills in the launcher", () => {
    test("the word asks for skills, a slash stays with files and a word that only starts so stays a search", () => {
        for (const q of ["skill ", "skill pdf", "Skills pdf", " skill pdf form"]) expect(modeOf(q)).toBe("skill");
        for (const q of ["/etc/hosts", "/pdf", "skill", "skillshare", "pdf", "~/x", "1/2"]) expect(modeOf(q)).toBe("search");
        expect(bodyOf("skill pdf form")).toBe("pdf form");
        expect(askOf("skills merge pdf")).toBe("merge pdf");
    });
    test("found by name first, then by what it does", () => {
        expect(names("pdf")).toEqual(["pdf"]);
        expect(names("ui")).toEqual(["break-ui"]);
        expect(names("search")).toEqual(["seo"]);
        expect(names("worst screen")).toEqual(["break-ui"]);
        expect(names("reflect")).toEqual(["pstack:reflect"]);
        expect(names("$seo")).toEqual(["seo"]);
        expect(names("nothing like it")).toEqual([]);
        expect(names("").length).toBe(list.length);
        expect(names("(*[")).toEqual([]);
    });
    test("one ordinary word only looks at names, so skills don't crowd a search", () => {
        expect(names("search", { asked: false })).toEqual([]);
        expect(names("review", { asked: false })).toEqual(["review-animations"]);
        expect(names("fill forms", { asked: false })).toEqual(["pdf"]);
        expect(names("", { asked: false })).toEqual([]);
        expect(names("e", { limit: 2 }).length).toBeLessThanOrEqual(2);
    });
    test("each agent gets the name the way it takes it, and the note says where it goes", () => {
        const claude = { agent: "claude", place: "Claude Code" }, codex = { agent: "codex", place: "Codex" }, t3 = { agent: "", place: "T3 Code" };
        expect(commandFor(list[4], claude)).toBe("/seo");
        expect(commandFor(list[4], codex)).toBe("$seo");
        expect(commandFor(list[0], null)).toBe("/pdf");
        expect(commandFor(skill("x", "", ["codex"]), null)).toBe("$x");
        expect(copied(list[0], null)).toEqual({ label: "Copied", value: "/pdf" });
        expect(copied(list[0], claude)).toEqual({ label: "Copied /pdf", value: "Paste it in Claude Code" });
        expect(copied(list[0], t3).value).toBe("Paste it in T3 Code");
        expect(copied(list[0], codex).value).toBe("Codex doesn’t have it");
        expect(copied(list[4], codex).value).toBe("Paste it in Codex");
    });
    test("the window you came from decides the agent, T3 Code by its own name", () => {
        const sessions = [{ src: "t3", agent: "codex" }, { src: "kitty", agent: "codex", at: 1 }, { src: "kitty", agent: "claude", at: 2 }];
        const at = n => ({ windowClass: "kitty", sessions, onScreen: s => s.at === n });
        expect(originOf(at(2))).toEqual({ agent: "claude", place: "Claude" });
        expect(originOf(at(9))).toBeNull();
        expect(originOf({ ...at(2), windowClass: "com.t3tools.T3Code" })).toEqual({ agent: "", place: "T3 Code" });
    });
    test("an agent switched off takes its own skills along, shared ones stay", () => {
        const left = shown(list, a => a === "claude");
        expect(left.map(s => s.name)).toEqual(["seo"]);
        expect(owners(left[0])).toBe("Codex, Cursor");
        expect(owners(list[4])).toBe("Codex, Claude +1");
        expect(owners(skill("x", "", [], true))).toBe("Shared");
    });
    test("what the helper says is checked before it's shown", () => {
        expect(parse("nope")).toBeNull();
        expect(parse("{}")).toBeNull();
        const got = parse(JSON.stringify({ skills: [{ name: "ok", about: 3, agents: [1, "claude"] }, { name: "a b" }, { name: "x\ny" }, { name: "" }, null] }));
        expect(got).toEqual([{ name: "ok", about: "3", shared: false, agents: ["claude"] }]);
    });
    test("a row copies on Enter and keeps its place in the list", () => {
        const row = rowOf(list[0], null);
        expect(row.name).toBe("/pdf");
        expect(row.sub).toBe("Claude · Read, merge and fill PDF forms");
        expect(verbOf(row)).toBe("Copy");
        expect(commitOf(row)).toBe("tap");
        expect(rowKeyOf(row)).toBe("skill:pdf");
        expect(copyOf(row)).toEqual({ text: "/pdf", what: "skill" });
        expect(markOf(row).brand).toBe("claude");
    });
});
