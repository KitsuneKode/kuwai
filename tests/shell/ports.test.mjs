import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { ageText, compare, cpuText, empty, keepArmed, monogram, openable, parseRows, phase, portName, press, scopeOf, step, WELL_KNOWN } from "../../shell/services/ports.mjs";

function raw(extra = {}) {
  return Object.assign({
    port: 3000, host: "127.0.0.1", proc: "node", what: "next dev", project: "shop", pid: 42, start: 99,
    age: 125, agent: "Codex", parentApp: "Kitty", memBytes: 1536000, cpu: 12.4, local: true
  }, extra);
}

test("rows keep a stable pid, start and port identity and expose host-derived scope", () => {
  const rows = parseRows(JSON.stringify([raw(), raw({ port: 3001 })]));
  expect(rows).not.toBeNull();
  expect(rows.length).toBe(2);
  expect(rows[0].key).toBe("42:99:3000");
  expect(rows[1].key).toBe("42:99:3001");
  expect(rows[0].scope).toBe("local");
  expect(rows[0].memText).toBe("2 MB");
  expect(rows[0].sub).toBe("next dev · Codex · Kitty · 2m");
  expect(scopeOf("192.168.1.20")).toBe("lan");
  expect(scopeOf("::1")).toBe("local");
  const snap = step(empty(), rows, { sortKey: "port", sortDir: 1 });
  expect(snap.keys).toEqual(["42:99:3000", "42:99:3001"]);
});

test("malformed helper output is an error, never an empty list", () => {
  expect(parseRows("not json")).toBeNull();
  expect(parseRows("{}")).toBeNull();
  expect(parseRows("[]")).toEqual([]);
});

test("framework monograms use product initials and unknown servers use two letters", () => {
  expect(monogram("next dev", "node")).toBe("NX");
  expect(monogram("vite", "node")).toBe("VT");
  expect(monogram("astro dev", "node")).toBe("AS");
  expect(monogram("bun dev", "bun")).toBe("BN");
  expect(monogram("uvicorn", "python3")).toBe("PY");
  expect(monogram("postgres", "postgres")).toBe("PG");
  expect(monogram("redis-server", "redis-server")).toBe("RD");
  expect(monogram("docker-proxy", "docker-proxy")).toBe("DK");
  expect(monogram("caddy", "caddy")).toBe("CA");
});

test("wildcard and loopback listeners may open localhost, LAN-only ones may not", () => {
  expect(openable("0.0.0.0")).toBe(true);
  expect(openable("::")).toBe(true);
  expect(openable("127.0.0.1")).toBe(true);
  expect(openable("192.168.1.20")).toBe(false);
});

test("a hovered or armed row freezes the sorted order until the hold ends", () => {
  const a = parseRows(JSON.stringify([raw(), raw({ port: 3001, pid: 43, start: 100 })]));
  let snap = step(empty(), a, { sortKey: "port", sortDir: 1 });
  expect(snap.keys).toEqual(["42:99:3000", "43:100:3001"]);
  const busy = parseRows(JSON.stringify([raw({ port: 3001, pid: 43, start: 100 }), raw()]));
  snap = step(snap, busy, { sortKey: "memory", sortDir: -1, freeze: true });
  expect(snap.keys).toEqual(["42:99:3000", "43:100:3001"]);
  snap = step(snap, busy, { sortKey: "memory", sortDir: -1, freeze: false });
  expect(snap.keys).toEqual(["42:99:3000", "43:100:3001"]);
});

test("sort order changes only on the slow beat unless the list is fresh", () => {
  const rows = parseRows(JSON.stringify([
    raw({ port: 3002, pid: 44, start: 101, cpu: 1 }),
    raw({ port: 3000, cpu: 30 }),
    raw({ port: 3001, pid: 43, start: 100, cpu: 10 })
  ]));
  let snap = step(empty(), rows, { sortKey: "cpu", sortDir: -1 });
  expect(snap.keys).toEqual(["42:99:3000", "43:100:3001", "44:101:3002"]);
  expect(compare(rows[1], rows[0], "port", 1)).toBeLessThan(0);
});

test("stop and force both arm first and fire only on the same second press", () => {
  let r = press({ key: "", action: "" }, "42:99", "stop");
  expect(r.fire).toBe(false);
  expect(r.armed).toEqual({ key: "42:99", action: "stop" });
  r = press(r.armed, "42:99", "stop");
  expect(r.fire).toBe(true);
  r = press({ key: "", action: "" }, "42:99", "force");
  expect(r.fire).toBe(false);
  r = press(r.armed, "42:99", "force");
  expect(r.fire).toBe(true);
  expect(keepArmed({ key: "42:99", action: "stop" }, [])).toEqual({ key: "", action: "" });
});

test("phase names loading, empty, error and ready distinctly", () => {
  expect(phase({ failed: false, ready: false, count: 0 })).toBe("loading");
  expect(phase({ failed: false, ready: true, count: 0 })).toBe("empty");
  expect(phase({ failed: true, ready: true, count: 3 })).toBe("error");
  expect(phase({ failed: false, ready: true, count: 3 })).toBe("ready");
});

test("ages and the service stop path are safe and speak plainly", () => {
  expect(ageText(20)).toBe("now");
  expect(ageText(120)).toBe("2m");
  const src = readFileSync(new URL("../../shell/services/Ports.qml", import.meta.url), "utf8");
  expect(src).toContain('"--end"');
  expect(src).toContain('"--start"');
  expect(src).not.toContain("--end-unit");
  expect(src).not.toContain("SIGTERM");
  expect(src).not.toContain("SIGKILL");
});

test("CPU is a dash until there are two readings, then the machine's share", () => {
  const rows = parseRows(JSON.stringify([
    { port: 3000, host: "127.0.0.1", proc: "node", pid: 10, start: 5, cpu: null },
    { port: 3001, host: "127.0.0.1", proc: "node", pid: 11, start: 5, cpu: 6.4 },
  ]));
  expect(rows.map(r => r.cpu)).toEqual([-1, 6.4]);
  expect(rows.map(r => cpuText(r.cpu))).toEqual(["–", "6%"]);
});

test("a server's line never says the same name twice", () => {
  const [cider, tunnel] = parseRows(JSON.stringify([
    { port: 10767, host: "127.0.0.1", proc: "Cider", what: "Cider", project: "", parentApp: "Cider", pid: 10, start: 5, age: 7200 },
    { port: 39783, host: "127.0.0.1", proc: "cloudflared", project: "", agent: "T3 Code", parentApp: "T3 Code", pid: 11, start: 5, age: 30 },
  ]));
  expect([cider.title, cider.sub]).toEqual(["Cider", "2h"]);
  expect([tunnel.title, tunnel.sub]).toEqual(["cloudflared", "T3 Code · now"]);
});

test("well-known ports read as their service when the helper only knows the process", () => {
  const rows = parseRows(JSON.stringify([
    raw({ port: 5432, proc: "postgres", what: "postgres", project: "", agent: "", parentApp: "" }),
    raw({ port: 3000, proc: "node", what: "node", project: "", agent: "", parentApp: "" }),
    raw({ port: 5353, proc: "avahi-daemon", what: "", project: "", agent: "", parentApp: "", age: 30 }),
    raw({ port: 11434, proc: "ollama", what: "ollama", project: "", agent: "", parentApp: "" })
  ]));
  expect(rows.map(r => r.title)).toEqual(["Postgres", "Dev server", "mDNS", "Ollama"]);
  expect(rows[0].sub).toBe("2m");
  expect(rows[1].sub).toBe("node · 2m");
  expect(rows[2].sub).toBe("avahi-daemon · now");
});

test("what the helper recognised and the project name still win over the port's label", () => {
  const rows = parseRows(JSON.stringify([raw({ port: 5173, what: "vite dev", project: "" }), raw({ port: 5173 })]));
  expect(rows[0].title).toBe("vite dev");
  expect(rows[1].title).toBe("shop");
  expect(rows[1].sub).toBe("next dev · Codex · Kitty · 2m");
});

test("the label table covers the common dev and desktop ports and nothing else", () => {
  expect([5173, 3000, 6006, 5432, 6379, 11434, 8384, 631, 1716, 5353].map(portName))
    .toEqual(["Vite", "Dev server", "Storybook", "Postgres", "Redis", "Ollama", "Syncthing", "CUPS", "KDE Connect", "mDNS"]);
  expect(portName(8080)).toBe("");
  expect(portName(Number("toString"))).toBe("");
  expect(Object.keys(WELL_KNOWN).length).toBe(10);
});
