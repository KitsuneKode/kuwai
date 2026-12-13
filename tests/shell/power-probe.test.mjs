import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import * as PP from "../../shell/services/powerProbe.mjs";
import * as F from "../../shell/services/rowFilter.mjs";
import { functions } from "../helpers/qml.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

const live = {
  cpu: { packageW: 31.1, platformW: 62.9, pl1W: 70.0, pl2W: 162.0, pCores: 12, eCores: 4, pGhz: 1.85, eGhz: 3.1,
    undervolt: { CPU: -85.0, "CPU Cache": -75.0, GPU: -35.0 }, scheduler: "lavd", profile: "balanced", throttleCount: 0 },
  gpu: { present: true, status: "active", powerState: "D0", asleepPct: 61.4, connectors: ["DP-3"], holders: ["Hyprland", "Xwayland", "kitty", "t3code", "qs"],
    smi: { name: "NVIDIA GeForce RTX 4050 Laptop GPU", powerW: 4.64, vramUsedMb: 1264, vramTotalMb: 6141, clockMHz: 360, memClockMHz: 405, tempC: 53.9 } },
  battery: { present: true, capacity: 84, status: "Not charging", powerW: 0.0, healthPct: 94.7, cycles: 154, hoursRemaining: null, conservationMode: true },
  wakeups: [{ name: "xhci_hcd", perSec: 222.7 }, { name: "i915", perSec: 61 }, { name: "iwlwifi", perSec: 18.4 }, { name: "nvme0q1", perSec: 3 }],
};
const frame = (over = {}) => PP.parse(JSON.stringify({ ...live, ...over }));

describe("reading a frame", () => {
  test("a probe line becomes a checked frame", () => {
    const f = frame();
    expect(f.cpu.packageW).toBe(31.1);
    expect(f.gpu.holders).toEqual(["Hyprland", "Xwayland", "kitty", "t3code", "qs"]);
    expect(f.battery.conservationMode).toBe(true);
    expect(f.wakeups.length).toBe(4);
  });
  test("rubbish is refused, gaps become null, never NaN", () => {
    for (const bad of ["", "nope", "null", "[]", "{}", '{"gpu":{}}']) expect(PP.parse(bad)).toBeNull();
    const f = PP.parse('{"cpu":{"packageW":null,"undervolt":{"CPU":"x"}},"gpu":{"present":false},"wakeups":[{"name":"","perSec":3},{"name":"a","perSec":0}]}');
    expect(f.cpu.packageW).toBeNull();
    expect(f.cpu.undervolt).toEqual({});
    expect(f.gpu).toMatchObject({ present: false, holders: [], connectors: [], smi: null });
    expect(f.battery.present).toBe(false);
    expect(f.wakeups).toEqual([]);
  });
});

describe("CPU", () => {
  test("the undervolt reads by plane, in millivolts, with a real minus", () => {
    expect(PP.undervoltLine(frame().cpu.undervolt)).toBe("Core −85 · Cache −75 · iGPU −35 mV");
    expect(PP.undervoltLine({})).toBe("");
    expect(PP.undervoltLine({ CPU: 0 })).toBe("");
    expect(PP.cpuRows(frame().cpu, 0, "").find(r => r.label === "Configured offsets").value).toContain("−85");
    expect(PP.cpuRows(frame({ cpu: {} }).cpu, 0, "").some(r => /offset|stock/i.test(r.label + r.value))).toBe(false);
  });
  test("watts, limits and the share of the sustained limit", () => {
    const c = frame().cpu;
    expect([PP.watts(31.1), PP.watts(4.64), PP.watts(null), PP.watts(0)]).toEqual(["31 W", "4.6 W", "–", "0.0 W"]);
    expect(PP.limitsLine(c)).toBe("Sustained 70 W · burst 162 W");
    expect(PP.limitRatio(35, 70)).toBe(0.5);
    expect(PP.limitRatio(200, 70)).toBe(1);
    expect(PP.limitRatio(null, 70)).toBe(0);
    expect(PP.clocksLine(c)).toBe("12 P 1.85 GHz · 4 E 3.10 GHz");
    const hybrid = frame({ cpu: { ...live.cpu, cores: 10, threads: 16, pCores: 6, pThreads: 12 } }).cpu;
    expect(PP.cpuRows(hybrid, 0, "")[0].value).toBe("10 cores · 16 threads");
    expect(PP.clocksLine(hybrid)).toStartWith("6 P ");
  });
  test("scheduler, profile and throttling in plain words; only throttling turns amber", () => {
    expect([PP.schedulerName("lavd"), PP.schedulerName("scx_rusty"), PP.schedulerName("cfs"), PP.schedulerName("")]).toEqual(["scx_lavd", "scx_rusty", "EEVDF", "EEVDF"]);
    expect([PP.profileName("balanced"), PP.profileName("low-power"), PP.profileName("")]).toEqual(["Balanced", "Low power", ""]);
    expect([PP.throttleText(null), PP.throttleText(0), PP.throttleText(12)]).toEqual(["Not reported", "None recorded since boot", "Highest counter since boot: 12"]);
    const calm = PP.cpuRows(frame({ cpu: { throttleCount: 3 } }).cpu, 54, "");
    expect(calm.every(r => r.tone === "")).toBe(true);
    const hot = PP.cpuRows(frame({ cpu: { ...live.cpu, throttleCount: 3, throttleIncreased: true } }).cpu, 97, "hot");
    expect(hot.find(r => r.label === "Throttling").tone).toBe("warn");
    expect(hot.find(r => r.label === "Temperature")).toEqual({ label: "Temperature", value: "97°", tone: "bad" });
  });
});

describe("GPU", () => {
  test("asleep or awake, with only what was measured", () => {
    expect(PP.gpuState(frame().gpu)).toBe("Awake · 4.6 W");
    expect(PP.gpuState(frame({ gpu: { ...live.gpu, status: "suspended", powerState: "D3cold", smi: null } }).gpu)).toBe("Asleep · D3cold · 0 W");
    expect(PP.gpuState(frame({ gpu: { ...live.gpu, status: "suspended", powerState: "D3hot", smi: null } }).gpu)).toBe("Asleep · D3hot");
    expect(PP.gpuState(frame({ gpu: { ...live.gpu, smi: null } }).gpu)).toBe("Awake");
    expect(PP.gpuState(frame({ gpu: { present: false } }).gpu)).toBe("No discrete GPU");
  });
  test("why it's awake names the screen on its port and who holds it, never 'no clients' while held", () => {
    expect(PP.whyAwake(frame().gpu)).toEqual(["DP-3 on its port", "Held open by Hyprland, Xwayland, kitty, t3code +1"]);
    expect(PP.whyAwake(frame({ gpu: { ...live.gpu, connectors: [] , holders: ["qs"] } }).gpu)).toEqual(["Held open by qs"]);
    expect(PP.whyAwake(frame({ gpu: { ...live.gpu, status: "suspended" } }).gpu)).toEqual([]);
    const rows = PP.gpuRows(frame().gpu, false);
    expect(rows.map(r => r.label)).toEqual(["Display", "Held open by", "Asleep", "VRAM", "Clocks", "Temperature"]);
    expect(rows.slice(0, 2).map(r => r.value)).toEqual(["DP-3 on its port", "Hyprland, Xwayland, kitty, t3code +1"]);
    expect(PP.gpuRows(frame({ gpu: { ...live.gpu, connectors: [], holders: [] } }).gpu, false)[0]).toEqual({ label: "Why it's awake", value: "Not reported", tone: "" });
    expect(PP.gpuRows(frame({ gpu: { ...live.gpu, status: "suspended" } }).gpu, true)[0]).toEqual({ label: "Why it sleeps", value: "Nothing is using it", tone: "" });
    expect(rows.find(r => r.label === "VRAM").value).toBe("1.3 GB of 6.4 GB");
    expect(rows.find(r => r.label === "Clocks").value).toBe("Core 360 · memory 405 MHz");
    expect(PP.gpuRows(frame().gpu, true).slice(0, 2).map(r => r.tone)).toEqual(["warn", "warn"]);
    expect(PP.gpuRows(frame().gpu, false)[0].tone).toBe("");
  });
});

describe("Battery", () => {
  test("its state in the words for it: held, draining, charging", () => {
    expect(PP.batteryState(frame().battery)).toEqual({ mode: "held", title: "Held at 80%", detail: "Plugged in, not charging past 80%" });
    expect(PP.batteryState(frame({ battery: { ...live.battery, status: "Discharging", powerW: 12.3, hoursRemaining: 3.17 } }).battery))
      .toEqual({ mode: "draining", title: "On battery · 12 W", detail: "3 h 10 min left at this draw" });
    expect(PP.batteryState(frame({ battery: { ...live.battery, status: "Charging", powerW: 45, hoursRemaining: 0.75 } }).battery))
      .toEqual({ mode: "charging", title: "Charging · 45 W", detail: "45 min to full" });
    expect(PP.batteryState(frame({ battery: { ...live.battery, conservationMode: false } }).battery).mode).toBe("idle");
    expect(PP.batteryState(frame({ battery: { present: false } }).battery).mode).toBe("none");
  });
  test("health, cycles and the loudest wakeups", () => {
    const f = frame();
    expect(PP.healthLine(f.battery)).toBe("94.7% of design · 154 cycles");
    expect(PP.wakeupsLine(f.wakeups)).toBe("xhci_hcd 223/s · i915 61/s · iwlwifi 18/s");
    const rows = PP.batteryRows(f.battery, f.wakeups);
    expect(rows.map(r => r.label)).toEqual(["Health", "Draw", "Top wakeups"]);
    expect(PP.batteryRows(frame({ battery: { ...live.battery, healthPct: 71 } }).battery, [])[0].tone).toBe("warn");
  });
  test("the savings line names only what was read, never an estimated watt", () => {
    expect(PP.savings(frame())).toBe("80% limit active · Offsets configured, not verified");
    expect(PP.savings(frame({ gpu: { ...live.gpu, status: "suspended" } }))).toBe("dGPU asleep · 80% limit active · Offsets configured, not verified");
    expect(PP.savings(frame({ cpu: { ...live.cpu, undervolt: {} }, battery: { ...live.battery, conservationMode: false } }))).toBe("");
    expect(PP.savings(null)).toBe("");
    expect(PP.savings(frame())).not.toMatch(/\d+(\.\d+)? ?W/);
  });
});

describe("the detail views", () => {
  test("1, 2, 3 jump to the views this machine has", () => {
    const all = PP.kinds({ gpu: true, battery: true });
    expect(all).toEqual(["cpu", "gpu", "battery"]);
    expect([PP.kindAt(all, 1), PP.kindAt(all, 3), PP.kindAt(all, 4)]).toEqual(["cpu", "battery", ""]);
    const desk = PP.kinds({ gpu: false, battery: false });
    expect([PP.kindAt(desk, 1), PP.kindAt(desk, 2)]).toEqual(["cpu", ""]);
    expect(PP.teaser("cpu")).toBe("Watts, undervolt and clocks");
  });
});

describe("the service", () => {
  function service() {
    const s = functions("shell/services/PowerProbe.qml", ["watch", "unwatch", "forget", "sync", "retry", "take", "show", "clear"], {
      PP, JSON, watchers: 0, staged: false, failed: false, crashes: 0, frame: null,
      stream: { running: false },
    });
    return s;
  }
  test("the probe runs only while something watches, and nothing is kept after", () => {
    const s = service();
    s.watch(); s.sync();
    expect(s.stream.running).toBe(true);
    s.take(JSON.stringify(live));
    expect(s.frame.cpu.packageW).toBe(31.1);
    s.watch(); s.unwatch(); s.sync();
    expect(s.stream.running).toBe(true);
    s.unwatch(); s.sync();
    expect([s.stream.running, s.frame]).toEqual([false, null]);
  });
  test("a staged frame never starts the probe", () => {
    const s = service();
    s.show(live);
    s.watch(); s.sync();
    expect(s.stream.running).toBe(false);
    expect(s.frame.gpu.status).toBe("active");
    s.clear();
    expect([s.staged, s.frame, s.stream.running]).toEqual([false, null, true]);
  });
  test("it starts under pdeathsig, and every view that shows it watches it", () => {
    const src = read("shell/services/PowerProbe.qml");
    expect(src).toContain('command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-power-probe", "--stream"]');
    for (const f of ["shell/modules/island/TelemetryDetailView.qml", "shell/modules/island/GpuView.qml"]) {
      const v = read(f);
      expect(v).toContain("PowerProbe.watch()");
      expect(v).toContain("PowerProbe.unwatch()");
    }
    expect(read("shell/modules/island/SystemPanel.qml")).not.toContain("PowerProbe.watch()");
  });
  test("the GPU monitor says who holds the card instead of 'no active clients'", () => {
    const g = read("shell/modules/island/GpuView.qml");
    expect(g).not.toContain("No active compute or graphics clients reported.");
    expect(g).toContain("PP.whyAwake(");
  });
  test("the tsconfig checks the new modules", () => {
    const ts = read("tsconfig.check.json");
    expect(ts).toContain('"shell/services/powerProbe.mjs"');
    expect(ts).toContain('"shell/services/rowFilter.mjs"');
  });
});

describe("the row filter", () => {
  test("every word must match some field, in any case and order", () => {
    expect(F.matches(["Zen", "zen-bin"], "ZEN")).toBe(true);
    expect(F.matches(["next dev", "marketplace", "3000"], "market 300")).toBe(true);
    expect(F.matches(["next dev"], "vite")).toBe(false);
    expect(F.matches(["anything"], "   ")).toBe(true);
  });
  test("apps match by name, command and id, never by the scope or a reverse-domain prefix", () => {
    const t3 = { label: "T3 Code", main: "t3code", id: "com.t3tools.T3Code", unit: "app-com.t3tools.T3Code-4102.scope" };
    const zen = { label: "Zen", main: "zen-bin", id: "zen-browser", unit: "app-Hyprland-zen-4101.scope" };
    const rows = { t3, zen };
    expect(F.pick(["t3", "zen"], rows, "scope", F.activityFields)).toEqual([]);
    expect(F.pick(["t3", "zen"], rows, "com", F.activityFields)).toEqual([]);
    expect(F.pick(["t3", "zen"], rows, "browser", F.activityFields)).toEqual(["zen"]);
    expect(F.pick(["t3", "zen"], rows, "t3", F.activityFields)).toEqual(["t3"]);
  });
  test("ports match by number, host, project and the program", () => {
    const rows = {
      a: { title: "marketplace", proc: "node", what: "next dev", project: "marketplace", port: 3000, host: "127.0.0.1" },
      b: { title: "portfolio", proc: "bun", what: "vite dev", project: "portfolio", port: 5173, host: "192.168.1.20" },
    };
    expect(F.pick(["a", "b"], rows, ":5173", F.portFields)).toEqual(["b"]);
    expect(F.pick(["a", "b"], rows, "192.168", F.portFields)).toEqual(["b"]);
    expect(F.pick(["a", "b"], rows, "node", F.portFields)).toEqual(["a"]);
    expect(F.pick(["a", "b"], rows, "", F.portFields)).toEqual(["a", "b"]);
  });
  test("a printable key starts it; / and Ctrl+F open it; modifiers and whitespace don't", () => {
    const k = (text, o = {}) => F.starts({ text, ctrl: false, alt: false, meta: false, f: false, ...o });
    expect([k("z"), k("Z"), k("3"), k(":")]).toEqual(["type", "type", "type", "type"]);
    expect([k("/"), k("", { ctrl: true, f: true })]).toEqual(["open", "open"]);
    expect([k(" "), k(""), k("\t"), k("\u007f"), k("a", { ctrl: true }), k("a", { alt: true }), k("a", { meta: true })]).toEqual(["", "", "", "", "", "", ""]);
  });
  test("the count says how many of how many while filtering", () => {
    expect(F.countText(3, 41, "zen", "app", "apps")).toBe("3 of 41");
    expect(F.countText(41, 41, "", "app", "apps")).toBe("41 apps");
    expect(F.countText(1, 1, "", "port", "ports")).toBe("1 port");
  });
  test("both lists filter in place in the header row and reset when they close", () => {
    for (const [file, svc] of [["ActivityView.qml", "Activity"], ["PortsView.qml", "Ports"]]) {
      const v = read("shell/modules/island/" + file);
      expect(v).toContain("Ui.SearchField {");
      expect(v).toContain("height: parent.height");
      expect(v).toContain(svc + '.setFilter("")');
      expect(v).toContain("F.starts(");
      expect(v).toContain("text: " + svc + ".countText");
    }
  });
});
