import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { KEY, MOD, digitTab, bracketStep } from "../../shell/services/keynav.mjs";
import { shellRows, stackSummary, shortPrint, fileName } from "../../shell/services/security.mjs";
import { snapshots, snapshotTime, whenText, whyText, hardware } from "../../shell/services/machine.mjs";

const lib = readFileSync(new URL("../../shell/services/settingsSearch.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "");
const { search } = new Function(lib + "\nreturn { search };")();
const contractLib = readFileSync(new URL("../../shell/config/settingsSchema.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "");
const { rows: schemaRows } = new Function(contractLib + "\nreturn {rows};")();
const schema = JSON.parse(readFileSync(new URL("../../shell/config/settings-schema.json", import.meta.url), "utf8"));
const indexSrc = readFileSync(new URL("../../shell/services/SettingsIndex.qml", import.meta.url), "utf8");
const sections = [...indexSrc.matchAll(/\{ id: "(\w+)", keys: "([^"]*)", label: "([^"]+)"/g)].map(m => ({ id: m[1], keys: m[2], label: m[3] }));
const rows = schemaRows(schema);
const first = q => search(sections, rows, q)[0];
const read = rel => readFileSync(new URL("../../" + rel, import.meta.url), "utf8");

describe("Settings search finds the new rows", () => {
  const cases = [
    ["backup", "about", "Backups", "Backups"],
    ["profile", "about", "Machine profile", "Backups"],
    ["hardware", "about", "Hardware", "Hardware"],
    ["gaming", "power", "Gaming background services", "Gaming"],
    ["secrets", "about", "Secrets and keys", "Privacy & security"],
    ["power mode", "power", "Power mode", "Performance"],
  ];
  for (const [q, page, label, group] of cases) {
    test(`"${q}" → ${page} / ${label}`, () => {
      const r = first(q);
      expect(r.section.id).toBe(page);
      expect(r.row && r.row.label).toBe(label);
      expect(r.row.group).toBe(group);
    });
  }
  test("each indexed row is a real SettingsRow under its group's title", () => {
    const src = read("shell/modules/island/MachineGroups.qml") + read("shell/modules/island/PowerModeGroups.qml");
    for (const [, , label, group] of cases) {
      expect(src.includes(`label: "${label}"`)).toBe(true);
      expect(src.includes(`title: "${group}"`)).toBe(true);
    }
  });
  test("the launcher's page search reaches them too", () => {
    const pageHit = (q, id) => sections.some(s => s.id === id && q.split(" ").every(w => (s.label + " " + s.keys).toLowerCase().includes(w)));
    for (const [q, id] of [["backup", "about"], ["profile", "about"], ["hardware", "about"], ["gaming", "power"], ["secrets", "about"], ["power mode", "power"]]) expect(pageHit(q, id)).toBe(true);
  });
});

describe("tab keys", () => {
  test("Alt+1..4 picks a tab, only with Alt alone", () => {
    expect(digitTab(KEY.Digit1, MOD.Alt, 4)).toBe(0);
    expect(digitTab(KEY.Digit1 + 3, MOD.Alt, 4)).toBe(3);
    expect(digitTab(KEY.Digit1 + 4, MOD.Alt, 4)).toBe(-1);
    expect(digitTab(KEY.Digit1, MOD.Control, 4)).toBe(-1);
    expect(digitTab(KEY.Digit1, 0, 4)).toBe(-1);
    expect(digitTab(KEY.Digit1, MOD.Control | MOD.Alt, 4)).toBe(-1);
    expect(digitTab(KEY.Digit1, MOD.Alt | MOD.Shift, 4)).toBe(-1);
  });
  test("[ and ] step tabs unless typing or chorded", () => {
    expect(bracketStep(KEY.BracketLeft, 0, false)).toBe("previous");
    expect(bracketStep(KEY.BracketRight, 0, false)).toBe("next");
    expect(bracketStep(KEY.BracketRight, 0, true)).toBe("");
    expect(bracketStep(KEY.BracketRight, MOD.Control, false)).toBe("");
    expect(bracketStep(KEY.Space, 0, false)).toBe("");
  });
  test("SystemPanel wires both and its power pill is a focusable button", () => {
    const src = read("shell/modules/island/SystemPanel.qml");
    expect(src).toContain("Nav.digitTab(e.key, e.modifiers, groups.length)");
    expect(src).toContain("Nav.bracketStep(e.key, e.modifiers, typing())");
    expect(src).toContain("PowerModePill {");
    const pill = read("shell/modules/island/PowerModePill.qml");
    expect(pill).toContain("FocusRing {}");
    expect(pill).toContain("activeFocusOnTab: true");
    expect(pill).toContain("Accessible.role: Accessible.Button");
    expect(pill).toContain("Nav.activates(e.key)");
  });
});

describe("security view logic", () => {
  test("shell rows never carry values and say where", () => {
    const out = shellRows([
      { name: "OPENAI_API_KEY", file: "/home/u/.zshrc", line: 4, kind: "line", movable: true, value: "sk-nope" },
      { name: "OPENAI_API_KEY", file: "/home/u/.zshrc", line: 4, kind: "line", movable: true },
      { name: "GH_TOKEN", file: "/home/u/.bashrc", line: 9, kind: "commented", movable: false },
      { name: "lower_case", file: "/x", line: 1 },
      null,
    ]);
    expect(out).toEqual([
      { name: "OPENAI_API_KEY", where: "In .zshrc, line 4", hint: "", movable: true },
      { name: "GH_TOKEN", where: "In .bashrc, line 9", hint: "commented out: delete the line", movable: false },
    ]);
    expect(JSON.stringify(out)).not.toContain("sk-nope");
    expect(shellRows("nope")).toEqual([]);
    expect(fileName("/a/b/.profile")).toBe(".profile");
  });
  test("stack summary: calm when all ok, worst first otherwise", () => {
    expect(stackSummary([{ level: "ok", message: "a" }, { level: "ok", message: "b" }])).toEqual({ total: 2, level: "ok", title: "Stack healthy · 2 checks pass", issues: [] });
    const s = stackSummary([{ level: "warn", message: "swap" }, { level: "ok", message: "a" }, { level: "bad", message: "qt" }, { level: "odd", message: "x" }]);
    expect(s.level).toBe("bad");
    expect(s.issues.map(i => i.message)).toEqual(["qt", "swap"]);
    expect(stackSummary([{ level: "warn", message: "swap" }]).title).toBe("1 stack warning");
    expect(stackSummary(undefined).total).toBe(0);
  });
  test("fingerprints shorten", () => {
    expect(shortPrint("SHA256:uqitExQk1MYCpcq3GttDrq")).toBe("uqitExQk1M…");
    expect(shortPrint("abc")).toBe("abc");
  });
});

describe("machine logic", () => {
  test("snapshots parse kuwai-backup list", () => {
    const list = snapshots("20261208-143000    12K  by hand\n20261207-090102-1   1.1M  before restoring 20261201-000000\nno snapshots yet (kuwai backup)\n");
    expect(list.map(s => s.name)).toEqual(["20261208-143000", "20261207-090102-1"]);
    expect(list[0].size).toBe("12K");
    expect(list[1].why).toBe("before restoring 20261201-000000");
    expect(snapshots("no snapshots yet (kuwai backup)")).toEqual([]);
    expect(snapshotTime("garbage")).toBe(0);
  });
  test("when reads like a person", () => {
    const now = new Date(2026, 11, 8, 18, 0).getTime();
    expect(whenText(new Date(2026, 11, 8, 14, 30).getTime(), now)).toBe("Today, 14:30");
    expect(whenText(new Date(2026, 11, 7, 9, 5).getTime(), now)).toBe("Yesterday, 09:05");
    expect(whenText(new Date(2026, 10, 30, 9, 5).getTime(), now)).toBe("Nov 30, 09:05");
    expect(whenText(new Date(2025, 10, 30, 9, 5).getTime(), now)).toBe("Nov 30, 2025, 09:05");
    expect(whyText("by hand")).toBe("By hand");
  });
  test("hardware from kuwai-hw --json", () => {
    const hw = hardware({ cpu: "intel", laptop: true, vm: "no", gpus: [{ vendor: "intel" }, { vendor: "nvidia", gsp: true }], external_displays: ["DP-1"] });
    expect(hw).toEqual({ form: "Laptop", cpu: "Intel", graphics: "Intel + NVIDIA", gsp: "Open kernel modules (GSP)", displays: "DP-1", ddc: true });
    const old = hardware({ cpu: "amd", laptop: false, vm: "kvm", gpus: [{ vendor: "nvidia", gsp: false }], external_displays: [] });
    expect(old.form).toBe("Virtual machine (kvm)");
    expect(old.gsp).toBe("Needs the older driver");
    expect(old.displays).toBe("None connected");
    expect(hardware(null)).toBe(null);
  });
});
