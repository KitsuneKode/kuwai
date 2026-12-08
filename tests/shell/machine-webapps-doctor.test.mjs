import { describe, expect, test } from "bun:test";
import { doctorReport, hostOf, stripAnsi, webAppName, webAppUrl, webApps } from "../../shell/services/machine.mjs";

const SAMPLE = [
    "kuwai doctor · session checks (kuwai + Hyprland + shell)",
    "Config",
    "  \x1b[32m✓\x1b[0m the running Hyprland's config has no errors",
    "  \x1b[31m✗\x1b[0m live config errors:",
    "      hyprland.lua:12: unknown keyword",
    "Notifications",
    "  \x1b[33m•\x1b[0m notification server: dunst (pid 42) — kuwai shell is not owning the bus",
    "      → kuwai restart while logged in to hand notifications to the shell",
    "  \x1b[31m✗\x1b[0m missing /home/test/kuwai/bin/kuwai-notify",
    "  ✓ kuwai-check passed",
    "  ! stack: less than 10 % of swap is free",
    "  \x1b[32m✓\x1b[0m the running Hyprland's config has no errors",
    "Session: fix notifications/shell above, then kuwai doctor again",
].join("\n");

describe("health check report", () => {
    test("strips colour codes and control characters", () => {
        expect(stripAnsi("\x1b[1;31mred\x1b[0m\r \x07bell")).toBe("red bell");
        expect(stripAnsi("\x1b]8;;https://x\x1b\\link\x1b]8;;\x1b\\")).toBe("link");
        expect(stripAnsi(null)).toBe("");
    });

    test("counts passes, issues and notes once each", () => {
        const r = doctorReport(SAMPLE);
        expect(r.passed).toBe(2);
        expect(r.issues).toBe(2);
        expect(r.warnings).toBe(2);
        expect(r.summary).toBe("2 passed · 2 issues · 2 notes");
        expect(r.items.every(i => !/\x1b|\[3\dm/.test(i.text))).toBe(true);
    });

    test("keeps the fix and detail lines with their finding, never a path", () => {
        const r = doctorReport(SAMPLE);
        const dunst = r.items.find(i => i.text.startsWith("notification server"));
        expect(dunst?.fix).toBe("kuwai restart while logged in to hand notifications to the shell");
        const live = r.items.find(i => i.text === "live config errors:");
        expect(live?.more).toEqual(["hyprland.lua:12: unknown keyword"]);
        const missing = r.items.find(i => i.text.startsWith("missing"));
        expect(missing?.text).toBe("missing kuwai-notify");
    });

    test("an empty run has no summary", () => {
        expect(doctorReport("")).toEqual({ passed: 0, warnings: 0, issues: 0, items: [], summary: "" });
        expect(doctorReport("  ✓ one\n").summary).toBe("1 passed · 0 issues");
    });
});

describe("web apps", () => {
    test("accepts only web addresses, adding https when none is typed", () => {
        expect(webAppUrl("https://linear.app/inbox")).toBe("https://linear.app/inbox");
        expect(webAppUrl("  music.youtube.com ")).toBe("https://music.youtube.com");
        expect(webAppUrl("localhost:3000")).toBe("https://localhost:3000");
        expect(webAppUrl("http://example.com")).toBe("http://example.com");
        expect(webAppUrl("javascript:alert(1)")).toBe("");
        expect(webAppUrl("mailto:a@b.c")).toBe("");
        expect(webAppUrl("file:///etc/passwd")).toBe("");
        expect(webAppUrl("https://example.com/$(id)")).toBe("");
        expect(webAppUrl("https://example.com\nExec=sh")).toBe("");
        expect(webAppUrl("https://")).toBe("");
        expect(webAppUrl("")).toBe("");
    });

    test("names need a letter or digit and fit the launcher id", () => {
        expect(webAppName("  Linear   App ")).toBe("Linear App");
        expect(webAppName("!!!")).toBe("");
        expect(webAppName("x".repeat(65))).toBe("");
    });

    test("hosts read without www or a login", () => {
        expect(hostOf("https://www.figma.com/files")).toBe("figma.com");
        expect(hostOf("https://user:pw@Example.org:8080/x")).toBe("example.org");
        expect(hostOf("javascript:alert(1)")).toBe("");
    });

    test("the helper's list becomes rows, sorted, with unsafe links dropped", () => {
        const rows = webApps([
            { name: "Zulip", url: "https://chat.zulip.org", desktop_id: "kuwai-webapp-zulip", slug: "zulip", icon: "web-browser" },
            { name: "Bad", url: "javascript:alert(1)", desktop_id: "kuwai-webapp-bad", slug: "bad", icon: "" },
            { name: "", url: "https://linear.app", slug: "linear" },
            { url: "https://nope.example" },
            null,
        ]);
        expect(rows.map(r => r.name)).toEqual(["Bad", "linear", "Zulip"]);
        expect(rows[0].url).toBe("");
        expect(rows[1].id).toBe("kuwai-webapp-linear");
        expect(rows[2].host).toBe("chat.zulip.org");
        expect(webApps("nope")).toEqual([]);
    });
});
