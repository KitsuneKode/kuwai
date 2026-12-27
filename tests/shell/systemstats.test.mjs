import { describe, expect, test } from "bun:test";
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { spawnSync } from "node:child_process";
import * as S from "../../shell/services/systemstats.mjs";
import { functions } from "../helpers/qml.mjs";

const src = readFileSync(new URL("../../shell/services/SystemStats.qml", import.meta.url), "utf8");
const Stats = S;
const loop = S.SENSORS_SH + S.IO_SH + eval(/"sh", "-c", Stats\.SENSORS_SH \+ Stats\.IO_SH \+ (`[\s\S]*?`)\]/.exec(src)[1]);

function put(path, text) {
  mkdirSync(path.slice(0, path.lastIndexOf("/")), { recursive: true });
  writeFileSync(path, text);
}

function hwmon(root, n, name, files) {
  put(`${root}/hwmon${n}/name`, name + "\n");
  for (const [k, v] of Object.entries(files)) put(`${root}/hwmon${n}/${k}`, v + "\n");
}

function sensors(build) {
  const root = mkdtempSync(tmpdir() + "/hwmon-");
  build(root);
  const out = spawnSync("sh", ["-c", S.SENSORS_SH + 'echo "$cpu_in|$cpu_crit|$fan_dir|$gpu_in"'], { encoding: "utf8", env: { PATH: process.env.PATH, HWMON: root } }).stdout.trim();
  return out.split("|").map(s => s.replace(root, "@"));
}

describe("CPU share", () => {
  test("guest time is already in user time and is not counted twice", () => {
    const [idle, total] = S.cpuTimes([100, 0, 50, 800, 50, 0, 0, 0, 40, 10]);
    expect(idle).toBe(850);
    expect(total).toBe(1000);
  });
  test("the first reading has no share: a share since boot is not now", () => {
    expect(S.busyShare(undefined, [850, 1000])).toBeNull();
    expect(S.busyShare([850, 1000], [850, 1000])).toBeNull();
  });
  test("between two readings it is the busy part of the time that passed", () => {
    expect(S.busyShare([850, 1000], [900, 1200])).toBeCloseTo(0.75, 5);
    expect(S.busyShare([850, 1000], [1050, 1200])).toBe(0);
  });
});

describe("performance evidence", () => {
  test("uses measured shares, not historical throttles, missing limits or idle swap", () => {
    expect(S.performanceLine({ temp: 98, throttleCount: 40, swapUsed: 1e9 })).toBe("");
    expect(S.performanceLine({ temp: 96, limit: 100, cpu: 1 })).toContain("96°");
    expect(S.performanceLine({ memory: 0.93 })).toContain("93% of memory");
    expect(S.performanceLine({ gpu: 0.97 })).toContain("GPU 97%");
    expect(S.performanceLine({ cpu: 0.9 })).toContain("CPU 90%");
    expect(S.performanceLine({ busiest: 1 })).toBe("");
  });
  test("sparse CPU IDs keep their type and clock; the cached line expires across a gap", () => {
    const s = functions("shell/services/SystemStats.qml", ["commit", "coreKind", "ranges", "begin"], {
      Stats: S, prev: {}, prevIo: null, historyAt: 0, record() {}, gpuTemp: 0, gpuState: "", gpu: 0,
      gpuRead: false, gpuMemUsed: 0, gpuMemTotal: 0, gpuPower: 0, cpuTempCrit: 0, cpu: 0, compressedUsed: 0, compressedHeld: 0, memSpare: 0, ready: false,
      performanceLine: "", threadIds: [], coreMHz: [], pThreads: [], eThreads: [],
      cpuHistory: [], memHistory: [], tempHistory: [], netRxHistory: [], netTxHistory: [],
      diskReadHistory: [], diskWriteHistory: [], netRxRate: 0, netTxRate: 0, diskReadRate: 0, diskWriteRate: 0,
    });
    s.commit(["cpu 0 0 0 100", "cpu0 0 0 0 50", "cpu7 0 0 0 50"]);
    expect(s.performanceLine).toBe("");
    s.commit(["cpu 50 0 0 150", "cpu0 0 0 0 100", "cpu7 50 0 0 50", "performance 0-1", "efficiency 7", "freq 7 2300000"]);
    expect(s.threadIds).toEqual([0, 7]);
    expect(s.coreMHz[7]).toBe(2300);
    expect([s.coreKind(7), s.coreKind(3)]).toEqual(["Efficiency core", ""]);
    expect(s.performanceLine).toBe("Busiest thread 100% · CPU overall 50%");
    s.begin();
    expect(s.performanceLine).toBe("");
  });
});

describe("Intel GPU busy", () => {
  test("is the time it spent awake, from its sleep counter", () => {
    expect(S.rc6Busy({ rc6: 1000, at: 0 }, { rc6: 1500, at: 2000 })).toBeCloseTo(0.75, 5);
    expect(S.rc6Busy({ rc6: 1000, at: 0 }, { rc6: 3000, at: 2000 })).toBe(0);
  });
  test("needs two readings and a counter", () => {
    expect(S.rc6Busy(null, { rc6: 1, at: 1 })).toBeNull();
    expect(S.rc6Busy({ rc6: -1, at: 0 }, { rc6: -1, at: 2000 })).toBeNull();
  });
});

describe("temperature", () => {
  test("warm from ten under the chip's limit, hot from five", () => {
    expect(S.tempTone(86, 100)).toBe("");
    expect(S.tempTone(90, 100)).toBe("warm");
    expect(S.tempTone(95, 100)).toBe("hot");
    expect(S.tempTone(80, 85)).toBe("hot");
  });
  test("no limit or an odd one reads against 100 °C; no reading has no colour", () => {
    expect(S.tempTone(91, 0)).toBe("warm");
    expect(S.tempTone(91, 250)).toBe("warm");
    expect(S.tempTone(0, 100)).toBe("");
  });
  test("the package sensor is read before a laptop controller's lagging one", () => {
    const [cpu, crit, fans, gpu] = sensors(r => {
      hwmon(r, 1, "legion_hwmon", { temp1_input: 74000, temp1_label: "CPU Temperature", temp2_input: 57000, temp2_label: "GPU Temperature", fan1_input: 2600 });
      hwmon(r, 2, "coretemp", { temp1_input: 86000, temp1_label: "Package id 0", temp1_crit: 100000, temp2_input: 81000, temp2_label: "Core 0" });
    });
    expect(cpu).toBe("@/hwmon2/temp1_input");
    expect(crit).toBe("100000");
    expect(fans).toBe("@/hwmon1");
    expect(gpu).toBe("@/hwmon1/temp2_input");
  });
  test("an AMD chip's die reading is preferred to its offset control reading", () => {
    const [cpu] = sensors(r => hwmon(r, 0, "k10temp", { temp1_input: 70000, temp1_label: "Tctl", temp2_input: 60000, temp2_label: "Tdie" }));
    expect(cpu).toBe("@/hwmon0/temp2_input");
  });
  test("a laptop controller is still read when it is the only one", () => {
    const [cpu, crit, fans] = sensors(r => hwmon(r, 3, "legion_hwmon", { temp1_input: 74000, temp1_label: "CPU Temperature", fan1_input: 2600 }));
    expect(cpu).toBe("@/hwmon3/temp1_input");
    expect(crit).toBe("");
    expect(fans).toBe("@/hwmon3");
  });
  test("no sensor at all leaves every path empty", () => {
    expect(sensors(() => {})).toEqual(["", "", "", ""]);
  });
});

describe("NVIDIA", () => {
  test("a usable line is read", () => {
    expect(S.nvidiaLine("33, 1200, 6144, 28.5, 72")).toEqual({ util: 0.33, used: 1200, total: 6144, watts: 28.5, temp: 72 });
    expect(S.nvidiaLine(" 5, 10, 6144, [N/A], 40")).toEqual({ util: 0.05, used: 10, total: 6144, watts: 0, temp: 40 });
  });
  test("a driver that does not answer is no reading, not 0 %", () => {
    expect(S.nvidiaLine("")).toBeNull();
    expect(S.nvidiaLine("Failed to initialize NVML: Driver/library version mismatch")).toBeNull();
    expect(S.nvidiaLine("NVIDIA-SMI has failed because it couldn't communicate with the NVIDIA driver")).toBeNull();
  });
  test("the sampler says nothing for the GPU when nvidia-smi fails, and never wakes a sleeping one", () => {
    const root = mkdtempSync(tmpdir() + "/nv-");
    put(`${root}/nvidia/0000:01:00.0/power/runtime_status`, "active\n");
    put(`${root}/bin/nvidia-smi`, `#!/bin/sh\necho "$1 $2" >> "${root}/calls"\necho 'Failed to initialize NVML: Driver/library version mismatch'\nexit 18\n`);
    chmodSync(`${root}/bin/nvidia-smi`, 0o755);
    const run = () => spawnSync("sh", ["-c", loop.replaceAll("/sys/bus/pci/drivers/nvidia", `${root}/nvidia`).replaceAll("/sys/block", `${root}/block`)
      .replaceAll("/proc/driver/nvidia", `${root}/proc`).replaceAll("/sys/class/drm", `${root}/drm`).replace("sleep $pause", "exit 0")],
      { encoding: "utf8", env: { PATH: `${root}/bin:${process.env.PATH}`, HWMON: `${root}/hwmon` } }).stdout;
    const out = run();
    expect(out).toContain("gpustate active");
    expect(out.split("\n")).toContain("gpu ");
    expect(S.nvidiaLine(out.split("\n").find(l => l.startsWith("gpu ")).slice(4))).toBeNull();
    const dev = `${root}/nvidia/0000:01:00.0`;
    put(`${dev}/power_state`, "D3cold\n");
    expect(run()).not.toMatch(/^gpu /m);
    put(`${dev}/power_state`, "D0\n");
    put(`${dev}/power/control`, "auto\n");
    put(`${root}/proc/gpus/0000:01:00.0/power`, "Runtime D3 status: Enabled\nVideo Memory:       Off\n");
    const cooling = run();
    expect(cooling).toContain("gpustate cooling");
    expect(cooling).not.toMatch(/^gpu /m);
    put(`${dev}/power_state`, "D3hot\n");
    expect(run()).toContain("gpustate suspended");
    put(`${dev}/power/runtime_status`, "suspended\n");
    expect(run()).not.toMatch(/^gpu /m);
    expect(readFileSync(`${root}/calls`, "utf8")).toBe("-i 0000:01:00.0\n");
  });
});

describe("compressed swap", () => {
  test("zram's store and zswap's pool are memory in use, with what they hold", () => {
    expect(S.compressed([{ stored: 10e9, used: 4e9 }], 1000000, 3000000)).toEqual({ used: 4e9 + 1024e6, held: 10e9 + 3072e6 });
    expect(S.compressed([], 0, 0)).toEqual({ used: 0, held: 0 });
  });
  test("the sampler reads each zram device's original and used sizes", () => {
    const root = mkdtempSync(tmpdir() + "/zr-");
    put(`${root}/block/zram0/mm_stat`, "10729603072 4900000000 5044871168 0 5100000000 0 0 0 0\n");
    const out = spawnSync("sh", ["-c", loop.replaceAll("/sys/block", `${root}/block`).replaceAll("/sys/bus/pci/drivers/nvidia", `${root}/none`)
      .replaceAll("/sys/class/drm", `${root}/drm`).replace("sleep $pause", "exit 0")], { encoding: "utf8", env: { PATH: process.env.PATH, HWMON: `${root}/hwmon` } }).stdout;
    expect(out.split("\n")).toContain("zram 10729603072 5044871168");
  });
});

describe("history", () => {
  test("pushHistory appends and keeps only the newest max samples", () => {
    let h = [];
    for (let i = 0; i < 50; i++) h = S.pushHistory(h, i);
    expect(h.length).toBe(S.HISTORY_MAX);
    expect(h[0]).toBe(5);
    expect(h[h.length - 1]).toBe(49);
    expect(S.pushHistory([1, 2, 3], 4, 3)).toEqual([2, 3, 4]);
  });

  test("pushHistory never changes the array it was given and skips what is not a number", () => {
    const a = [1, 2];
    expect(S.pushHistory(a, 3)).toEqual([1, 2, 3]);
    expect(a).toEqual([1, 2]);
    expect(S.pushHistory(a, NaN)).toEqual([1, 2]);
    expect(S.pushHistory(null, 7)).toEqual([7]);
  });
});

describe("curve scales", () => {
  test("steppedCeiling sits a quarter above the peak on the ladder", () => {
    expect(S.steppedCeiling([4, 2, 3])).toBe(5);
    expect(S.steppedCeiling([9])).toBe(15);
    expect(S.steppedCeiling([33])).toBe(50);
    expect(S.steppedCeiling([70])).toBe(100);
    expect(S.steppedCeiling([100])).toBe(100);
    expect(S.steppedCeiling([])).toBe(5);
  });

  test("steppedCeiling holds still while the line moves within a step", () => {
    expect(new Set([[3], [3.5], [2.1], [4]].map(s => S.steppedCeiling(s))).size).toBe(1);
  });

  test("rateCeiling rounds up to a nice number and never under 1 kB/s", () => {
    expect(S.rateCeiling([])).toBe(1000);
    expect(S.rateCeiling([10])).toBe(1000);
    expect(S.rateCeiling([1500])).toBe(2000);
    expect(S.rateCeiling([1900])).toBe(2500);
    expect(S.rateCeiling([3e6])).toBe(5e6);
    expect(S.rateCeiling([9e6])).toBe(2e7);
  });

  test("tempWindow hugs the series and spans at least ten degrees", () => {
    expect(S.tempWindow([50, 56])).toEqual([48, 58]);
    expect(S.tempWindow([40, 80])).toEqual([40, 80]);
    expect(S.tempWindow([3])).toEqual([0, 10]);
    expect(S.tempWindow([])).toEqual([0, 10]);
    expect(S.tempWindow([0, 61, 61])).toEqual([56, 66]);
  });
});

describe("rates", () => {
  test("rateDelta is per second and never negative", () => {
    expect(S.rateDelta(1000, 5000, 2)).toBe(2000);
    expect(S.rateDelta(5000, 1000, 2)).toBe(0);
    expect(S.rateDelta(null, 1000, 2)).toBe(0);
    expect(S.rateDelta(undefined, 1000, 2)).toBe(0);
    expect(S.rateDelta(1000, 5000, 0)).toBe(0);
    expect(S.rateDelta(1000, 5000, -1)).toBe(0);
    expect(S.rateDelta(1000, NaN, 2)).toBe(0);
  });

  test("formatRate reads like the rest of kuwai's sizes", () => {
    expect(S.formatRate(0)).toBe("0 B/s");
    expect(S.formatRate(-5)).toBe("0 B/s");
    expect(S.formatRate(NaN)).toBe("0 B/s");
    expect(S.formatRate(512)).toBe("512 B/s");
    expect(S.formatRate(1500)).toBe("1.5 kB/s");
    expect(S.formatRate(14000)).toBe("14 kB/s");
    expect(S.formatRate(999600)).toBe("1 MB/s");
    expect(S.formatRate(12.4e6)).toBe("12.4 MB/s");
    expect(S.formatRate(150e6)).toBe("150 MB/s");
    expect(S.formatRate(1.2e9)).toBe("1.2 GB/s");
  });
});

describe("hover", () => {
  test("sampleAt finds the nearest sample, newest at the right edge", () => {
    expect(S.sampleAt(0, 100, 5)).toBe(0);
    expect(S.sampleAt(100, 100, 5)).toBe(4);
    expect(S.sampleAt(49, 100, 5)).toBe(2);
    expect(S.sampleAt(-10, 100, 5)).toBe(0);
    expect(S.sampleAt(500, 100, 5)).toBe(4);
    expect(S.sampleAt(50, 100, 0)).toBe(-1);
    expect(S.sampleAt(50, 0, 5)).toBe(-1);
    expect(S.sampleAt(50, 100, 1)).toBe(0);
  });

  test("sampleAt with fewer samples than places fills from the right", () => {
    expect(S.sampleAt(100, 100, 3, 45)).toBe(2);
    expect(S.sampleAt(0, 100, 3, 45)).toBe(0);
    expect(S.sampleAt(100 * 43 / 44, 100, 3, 45)).toBe(1);
  });

  test("agoText says how long ago a sample was", () => {
    expect(S.agoText(0)).toBe("now");
    expect(S.agoText(6)).toBe("12 s ago");
    expect(S.agoText(35)).toBe("1m 10s ago");
    expect(S.agoText(60)).toBe("2m ago");
    expect(S.agoText(3, 1)).toBe("3 s ago");
  });
});

describe("network and disk counters", () => {
  const run = (netdev, diskstats) => {
    const root = mkdtempSync(tmpdir() + "/io-");
    put(`${root}/net`, netdev);
    put(`${root}/disk`, diskstats);
    return spawnSync("sh", ["-c", S.IO_SH + "io"], { encoding: "utf8", env: { PATH: process.env.PATH, NETDEV: `${root}/net`, DISKSTATS: `${root}/disk` } }).stdout.trim().split("\n");
  };

  test("net sums real interfaces, not loopback, container links or bridges", () => {
    const head = "Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n";
    const line = (n, rx, tx) => `${n}: ${rx} 1 0 0 0 0 0 0 ${tx} 1 0 0 0 0 0 0\n`;
    const out = run(head + line("    lo", 999, 999) + line("wlan0", 100, 10) + line("enp8s0", 50, 5) + line("tailscale0", 7, 3)
      + line("veth12ab", 1000, 1000) + line("docker0", 1000, 1000) + line("br-1234", 1000, 1000) + line("virbr0", 1000, 1000)
      + "eth1:12345678901 1 0 0 0 0 0 0 2 1 0 0 0 0 0 0\n", "");
    expect(out[0]).toBe("net 12345679058 20");
  });

  test("disk sums whole disks only, in sectors", () => {
    const d = (name, rd, wr) => `   0 0 ${name} 1 0 ${rd} 0 1 0 ${wr} 0 0 0 0\n`;
    const out = run("", d("nvme0n1", 100, 10) + d("nvme0n1p1", 90, 9) + d("sda", 20, 2) + d("sda1", 20, 2) + d("mmcblk0", 3, 1)
      + d("mmcblk0p1", 3, 1) + d("vda", 4, 4) + d("dm-0", 500, 500) + d("zram0", 500, 500) + d("loop0", 500, 500));
    expect(out[1]).toBe("disk 127 17");
  });

  test("missing files still say zero", () => {
    const out = spawnSync("sh", ["-c", S.IO_SH + "io"], { encoding: "utf8", env: { PATH: process.env.PATH, NETDEV: "/nonexistent/a", DISKSTATS: "/nonexistent/b" } }).stdout.trim();
    expect(out).toBe("net 0 0\ndisk 0 0");
  });

  test("the System loop reports both every frame", () => {
    expect(src).toMatch(/echo "load \$a \$b \$c"\n\s+io\n/);
  });
});

describe("the full monitor", () => {
  const pick = (have, home) => {
    const root = mkdtempSync(tmpdir() + "/mon-");
    mkdirSync(`${root}/bin`, { recursive: true });
    for (const name of have) {
      const p = name.startsWith("/") ? root + name : `${root}/bin/${name}`;
      put(p, `#!/bin/sh\necho ${name.split("/").pop()} "$@"\n`);
      chmodSync(p, 0o755);
    }
    const script = S.MONITOR_SH.replaceAll("/var/lib/flatpak", `${root}/var/lib/flatpak`);
    const env = { PATH: `${root}/bin:/usr/bin:/bin`, HOME: home || `${root}/home` };
    const r = spawnSync("sh", ["-c", script.replaceAll("command -v ", `PATH=${root}/bin command -v `)], { encoding: "utf8", env });
    return r.status === 0 ? r.stdout.trim() : "";
  };

  test("Mission Center first, then its Flatpak, then btop in kitty, then a desktop monitor, then top", () => {
    expect(pick(["missioncenter", "kitty", "btop"])).toBe("missioncenter");
    expect(pick(["/var/lib/flatpak/exports/bin/io.missioncenter.MissionCenter", "kitty", "btop"])).toBe("io.missioncenter.MissionCenter");
    expect(pick(["kitty", "btop", "gnome-system-monitor"])).toBe("kitty --class kuwai-monitor -e btop");
    expect(pick(["btop", "gnome-system-monitor"])).toBe("gnome-system-monitor");
    expect(pick(["kitty"])).toBe("kitty --class kuwai-monitor -e top");
    expect(pick([])).toBe("");
  });
});

describe("memory Linux keeps ready", () => {
  test("a reading brings the reserve and the caches together", () => {
    const s = functions("shell/services/SystemStats.qml", ["commit", "coreKind", "ranges"], {
      Stats: S, prev: {}, record() {}, mem: 0, memTotal: 0, memUsed: 0, compressedUsed: 0, compressedHeld: 0, memSpare: 0, ready: false, performanceLine: "",
      threadIds: [], coreMHz: [], pThreads: [], eThreads: [], gpuState: "", gpu: 0, cpuTempCrit: 0, cpu: 0,
    });
    s.commit(["MemTotal: 9000 kB", "MemAvailable: 5000 kB", "reserve 1000 500", "Active(file): 60 kB", "Inactive(file): 140 kB", "KReclaimable: 100 kB"]);
    expect(s.memSpare).toBe(1150 * 1024);
    expect(s.memUsed).toBe(4000 * 1024);
    s.commit(["reserve 500 100"]);
    expect(s.memSpare).toBe(500 * 1024);
    s.commit([]);
    expect(s.memSpare).toBe(0);
  });
  const run = zones => {
    const file = mkdtempSync(tmpdir() + "/zones-") + "/zoneinfo";
    writeFileSync(file, zones);
    return spawnSync("sh", ["-c", "page=" + page + "\n" + S.RESERVE_SH.replace("/proc/zoneinfo", file).replace("/proc/meminfo", "/dev/null")], { encoding: "utf8" }).stdout.trim();
  };
  const zone = (name, low, high, managed, protection) => `Node 0, zone ${name}\n  pages free     9\n        boost    0\n        min      1\n        low      ${low}\n        high     ${high}\n        managed  ${managed}\n        protection: (${protection})\n  pagesets\n    cpu: 0\n              count:    7\n              high:     999\n`;
  const page = Number(spawnSync("getconf", ["PAGESIZE"], { encoding: "utf8" }).stdout) / 1024;
  test("every zone gives its high mark and its largest protection, never more than it has", () => {
    const text = zone("DMA32", 20, 30, 1000, "0, 0, 400, 400") + zone("Normal", 200, 300, 90000, "0, 0, 0, 0") + zone("Movable", 5, 50, 40, "0, 0, 0, 0") + zone("Device", 0, 0, 0, "0, 0, 0, 0");
    expect(run(text)).toBe(`reserve ${(430 + 300 + 40 + 3 * 7) * page} ${225 * page}`);
  });
  test("only actual per-CPU pages count, once per CPU, on each reading", () => {
    const z = zone("Normal", 20, 30, 1000, "0, 0");
    expect(run(z + "   cpu: 1\n    count: 11\n    high_min: 10\n    high_max: 400\n")).toBe(`reserve ${48 * page} ${20 * page}`);
    expect(run(z.replace("count:    7", "count:    0"))).toBe(`reserve ${30 * page} ${20 * page}`);
    expect(loop.indexOf("/proc/zoneinfo")).toBeGreaterThan(loop.lastIndexOf("while :; do"));
  });
  test("a missing zone file still delivers the memory counters", () => {
    const root = mkdtempSync(tmpdir() + "/meminfo-");
    const info = "MemTotal: 9000 kB\nMemAvailable: 5000 kB\nActive(file): 100 kB\nInactive(file): 200 kB\nZswapped: 300 kB";
    writeFileSync(root + "/meminfo", info + "\nAnonPages: 50 kB\n");
    const out = spawnSync("sh", ["-c", "page=" + page + "\n" + S.RESERVE_SH.replaceAll("/proc/", root + "/")], { encoding: "utf8" });
    expect(out.stdout.trim()).toBe(info);
  });
  test("a kernel without the file gives nothing to subtract", () => {
    expect(S.heldBack(0, 0, 5e6, 5e5)).toBe(0);
    expect(S.heldBack(NaN, undefined, NaN, NaN)).toBe(0);
  });
  test("half the file cache counts, up to the low mark", () => {
    expect(S.heldBack(1000, 500, 200, 100)).toBe((1000 + 100 + 50) * 1024);
    expect(S.heldBack(1000, 500, 9000, 9000)).toBe(2000 * 1024);
  });
});
