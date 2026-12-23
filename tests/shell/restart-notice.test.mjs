import { describe, expect, test } from "bun:test";
import * as R from "../../shell/services/restartNotice.mjs";

describe("pending", () => {
  test("only for the boot that updated", () => {
    expect(R.pending({ boot: "a", why: ["systemd"] }, "a")).toEqual({ why: ["systemd"], kernel: false });
    expect(R.pending({ boot: "a", why: ["systemd"] }, "b")).toBeNull();
    expect(R.pending({ boot: "a", why: ["systemd"] }, "")).toBeNull();
    expect(R.pending(null, "a")).toBeNull();
  });
  test("nothing changed that needs a restart is nothing", () => {
    expect(R.pending({ boot: "a", why: [] }, "a")).toBeNull();
    expect(R.pending({ boot: "a", why: [3, "", null] }, "a")).toBeNull();
  });
  test("a removed kernel names the kernel first", () => {
    expect(R.pending({ boot: "a", why: ["Hyprland"], kernel: true }, "a").why).toEqual(["the kernel", "Hyprland"]);
    expect(R.pending({ boot: "a", kernel: true }, "a").why).toEqual(["the kernel"]);
  });
});

describe("words", () => {
  test("reasons read as a sentence", () => {
    const p = R.pending({ boot: "a", why: ["the kernel", "graphics drivers", "Quickshell"] }, "a");
    expect(R.reasons(p)).toBe("The kernel, graphics drivers and Quickshell changed. Open apps keep the old copy until you restart.");
    expect(R.summary(p)).toBe("The kernel and 2 more changed");
    expect(R.summary(R.pending({ boot: "a", why: ["glibc"] }, "a"))).toBe("glibc changed");
    expect(R.summary(R.pending({ boot: "a", why: ["graphics drivers"] }, "a"))).toBe("Graphics drivers changed");
    expect(R.reasons(null)).toBe("");
  });
});

describe("ask only when a restart would help", () => {
  test("a new update offers a choice, an unrelated completion stays quiet", () => {
    expect(R.outcome({ ok: true, restart: true, restartNew: true })).toBe("restart");
    expect(R.outcome({ ok: true, restart: true, restartNew: false })).toBe("");
    expect(R.outcome({ ok: true, restartWhy: ["graphics drivers"] })).toBe("restart");
    expect(R.outcome({ ok: true, restartWhy: ["Quickshell", "Hyprland"] })).toBe("session");
    expect(R.pending({ boot: "a", why: ["Quickshell"] }, "a")).toBeNull();
  });
  test("incomplete jobs and boot warnings never offer an immediate restart", () => {
    for (const state of [{ok:false}, {ok:true, partial:true}, {ok:true, unknown:true}])
      expect(R.outcome({ ...state, restart: true })).toBe("");
    expect(R.outcome({ ok: true, restart: true, warnings: "the initramfs may not have built" })).toBe("review");
    expect(R.outcome({ ok: false, restartReview: true })).toBe("review");
    const saved = { boot: "a", review: true };
    expect(R.reasons(R.pending(saved, "a"))).toContain("before restarting");
    expect(R.pending(saved, "b")).toBeNull();
  });
});

test("service notices distinguish newly failed, pre-existing and unmeasurable units", () => {
    const prior = R.serviceNotice({failedUnits:["web.service"],newFailedUnits:[]});
    expect(prior.review).toBe(false);
    expect(prior.title).toContain("before");
    expect(R.serviceNotice({failedUnits:["x.service"]}).review).toBe(true);
    expect(R.serviceNotice({serviceCheckUnavailable:true}).review).toBe(true);
    expect(R.serviceNotice({failedUnits:["web.service"],newFailedUnits:["web.service"]}).detail).toContain("after");
    const kernel = R.serviceNotice({failedUnits:["proton.VPN.service"],newFailedUnits:[],missingHeaderUnits:["proton.VPN.service"]});
    expect(kernel.review).toBe(true);
    expect(kernel.detail).toContain("kernel headers");
    expect(R.serviceNotice({failedUnits:["vpn.service"],missingHeaderUnits:["vpn.service"],restartReview:true}).detail).not.toContain("Restart when ready");
    expect(R.serviceNotice(null).title).toBe("");
});

describe("stale running apps notice", () => {
  test("names one or more apps with one restart button and hides restarted ones", () => {
    expect(R.staleAppsNotice([])).toBeNull();
    const one = R.staleAppsNotice([{ name: "Firefox", appId: "firefox", pids: [10] }]);
    expect(one).toEqual({
      title: "Firefox needs a restart",
      detail: "Still running with files replaced by this update.",
      action: "Restart Firefox",
      apps: [{ name: "Firefox", appId: "firefox", pids: [10] }]
    });
    expect(R.staleAppsNotice([{ name: "Firefox", appId: "firefox", pids: [10] }], ["firefox"])).toBeNull();

    const two = R.staleAppsNotice([
      { name: "Firefox", appId: "firefox", pids: [10] },
      { name: "Discord", appId: "discord", pids: [20] }
    ]);
    expect(two?.title).toBe("Firefox and Discord need a restart");
    expect(two?.action).toBe("Restart apps");

    const three = R.staleAppsNotice([
      { name: "Firefox", appId: "firefox", pids: [10] },
      { name: "Discord", appId: "discord", pids: [20] },
      { name: "Obsidian", appId: "obsidian", pids: [30] }
    ]);
    expect(three?.title).toBe("Firefox and 2 more apps need a restart");
    expect(three?.detail).toBe("Firefox · Discord · Obsidian");
    expect(three?.action).toBe("Restart apps");
  });
});
