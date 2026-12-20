import { describe, expect, test } from "bun:test";
import * as ST from "../../shell/services/screentime.mjs";

describe("screentime helpers", () => {
    test("formats durations, hours, and weekdays", () => {
        expect(ST.formatDuration(0)).toBe("0m");
        expect(ST.formatDuration(35)).toBe("< 1m");
        expect(ST.formatDuration(900)).toBe("15m");
        expect(ST.formatDuration(3600)).toBe("1h");
        expect(ST.formatDuration(5460)).toBe("1h 31m");
        expect(ST.formatHour(0)).toBe("12a");
        expect(ST.formatHour(9)).toBe("9a");
        expect(ST.formatHour(12)).toBe("12p");
        expect(ST.formatHour(19)).toBe("7p");
        expect(ST.formatDayShort("2026-12-01")).toBe("Tue");
    });

    test("derives view states cleanly", () => {
        expect(ST.viewState({ failed: true, ready: false, paused: false, totalSeconds: 0, appCount: 0 })).toBe("error");
        expect(ST.viewState({ failed: false, ready: false, paused: false, totalSeconds: 0, appCount: 0 })).toBe("loading");
        expect(ST.viewState({ failed: false, ready: true, paused: true, totalSeconds: 0, appCount: 0 })).toBe("paused");
        expect(ST.viewState({ failed: false, ready: true, paused: false, totalSeconds: 0, appCount: 0 })).toBe("empty");
        expect(ST.viewState({ failed: false, ready: true, paused: true, totalSeconds: 1200, appCount: 2 })).toBe("ready");
    });

    test("parses day/week/app payloads with agent time, idle states, stacked bars, and limits", () => {
        const day = ST.parseDay({
            date: "2026-12-01",
            zone: "Asia/Kolkata",
            total_seconds: 7200,
            daily_average_seconds: 6400,
            states: { active: 7200, idle: 900, locked: 300, sleep: 0, paused: 0, agent: 2700 },
            switches: 28,
            pickups: 9,
            apps: [
                { key: "kitty", label: "Kitty", category: "development", seconds: 4200, limit_seconds: 3600, over_limit: true },
                { key: "zen", label: "Zen", category: "browsing", seconds: 3000, limit_seconds: 7200, over_limit: false },
            ],
            hours: [
                { hour: 9, seconds: 1800, agent_seconds: 900, by_category: { development: 1200, browsing: 600 } },
                { hour: 10, seconds: 3600, agent_seconds: 1800, by_category: { development: 2400, browsing: 1200 } },
                { hour: 11, seconds: 1800, agent_seconds: 0, by_category: { development: 600, browsing: 1200 } },
            ],
            gaps: [{ start_utc_us: 1, end_utc_us: 2, reason: "unobserved_sleep" }],
        });
        expect(day.totalSeconds).toBe(7200);
        expect(day.states.agent).toBe(2700);
        expect(day.pickups).toBe(9);

        const kpis = ST.kpiStats("day", day, ST.emptyWeek());
        expect(kpis.find(k => k.id === "agents").value).toBe("45m");
        expect(kpis.find(k => k.id === "away").value).toBe("20m");
        expect(kpis.find(k => k.id === "pickups").value).toBe("9");

        const chart = ST.chartBars("day", day, ST.emptyWeek(), { showAgents: true, categoryFilter: "" });
        expect(chart.hasAgents).toBe(true);
        expect(chart.avgRatio).toBeGreaterThan(0);
        expect(chart.bars[1].segments.length).toBe(2);
        expect(chart.bars[1].agentRatio).toBeGreaterThan(0);

        const filteredChart = ST.chartBars("day", day, ST.emptyWeek(), { showAgents: false, categoryFilter: "browsing" });
        expect(filteredChart.bars[1].seconds).toBe(1200);
        expect(filteredChart.bars[1].agentRatio).toBe(0);

        const rows = ST.appRows(day.apps, day.totalSeconds, "");
        expect(rows[0].overLimit).toBe(true);
        expect(rows[0].tone).toBe("orange");
        expect(rows[0].subText).toContain("Over 1h");
        expect(rows[1].subText).toContain("2h limit");
        expect(ST.gapSummary(day.gaps)).toBe("1 pause in tracking today");

        const app = ST.parseApp({
            key: "kitty",
            label: "Kitty",
            category: "development",
            limit_seconds: 3600,
            over_limit: true,
            today_seconds: 4200,
            week_seconds: 21600,
            daily_average_seconds: 3085,
            session_count: 3,
            today_sessions: [{ start_label: "09:10", end_label: "10:20", duration_s: 4200 }],
            hours: [{ hour: 9, seconds: 1800 }, { hour: 10, seconds: 2400 }],
            days: [{ date: "2026-11-30", seconds: 3000 }, { date: "2026-12-01", seconds: 4200 }],
        });
        expect(ST.limitPresetId(app.limitSeconds)).toBe("1h");
        const weekAppChart = ST.appChartBars("week", app);
        expect(weekAppChart.limitRatio).toBeGreaterThan(0);
        expect(weekAppChart.bars[1].overLimit).toBe(true);
    });

    test("formats focus insights, delta badges, agent providers, and day labels", () => {
        const day = ST.parseDay({
            date: "2026-12-01",
            zone: "Asia/Kolkata",
            total_seconds: 12000,
            daily_average_seconds: 15000,
            delta_vs_avg_pct: -20,
            states: { active: 12000, idle: 600, locked: 0, sleep: 0, paused: 0, agent: 3600 },
            agents: [
                { provider: "t3", label: "T3 Code", seconds: 2400 },
                { provider: "claude", label: "Claude", seconds: 1200 },
            ],
            focus: { score: 84, deep_blocks: 2, deep_seconds: 4200, longest_seconds: 2700, longest_app: "T3 Code", peak_hour: 14 },
            apps: [{ key: "kitty", label: "Kitty", category: "development", seconds: 12000 }],
            hours: [],
            gaps: [],
        });
        expect(ST.deltaBadge("day", day)).toEqual({ text: "−20% vs avg", tone: "green" });
        expect(ST.insightLine("day", day, ST.emptyWeek())).toBe("Longest focus 45m in T3 Code · 2 deep blocks · Peak 2p");
        expect(ST.agentChips("day", day, ST.emptyWeek())[0].text).toBe("T3 Code · 40m");
        expect(ST.kpiStats("day", day, ST.emptyWeek())[0].value).toBe("84%");
        expect(ST.formatDayLabel(0, "2026-12-01")).toBe("Today");
        expect(ST.formatDayLabel(-1, "2026-11-30")).toBe("Yesterday");
        expect(ST.formatDayLabel(-3, "2026-11-28")).toBe("Sat, Nov 28");
        expect(ST.isoDayDiff("2026-11-28", "2026-12-01")).toBe(-3);
    });

    test("week view respects backend per-day over_limit instead of comparing 7d sum to daily limit", () => {
        const week = ST.parseWeek({
            zone: "UTC",
            recorded_days: 2,
            total_seconds: 2400,
            daily_average_seconds: 1200,
            days: [
                { date: "2026-11-30", total_seconds: 1200 },
                { date: "2026-12-01", total_seconds: 1200 },
            ],
            apps: [
                { key: "chrome", label: "Chrome", category: "browsing", seconds: 2400, limit_seconds: 1800, over_limit: false },
            ],
        });
        expect(week.apps[0].overLimit).toBe(false);
        const rows = ST.appRows(week.apps, week.totalSeconds, "", true);
        expect(rows[0].overLimit).toBe(false);
        expect(rows[0].subText).not.toContain("Over");
    });

    test("judges attention: input, a watched video, a call; fullscreen alone is not attention", () => {
        const shown = [1, 4];
        const win = (cls, ws, fullscreen = 0) => ({ cls, workspaceId: ws, fullscreen });
        expect(ST.watchingClass({ playing: false, held: true, window: win("zen", 1, 1), shownWorkspaces: shown })).toBe("");
        expect(ST.watchingClass({ playing: true, held: true, window: win("zen", 1), shownWorkspaces: shown })).toBe("zen");
        expect(ST.watchingClass({ playing: true, held: false, window: win("zen", 1), shownWorkspaces: shown })).toBe("");
        expect(ST.watchingClass({ playing: true, held: false, window: win("zen", 4, 2), shownWorkspaces: shown })).toBe("zen");
        expect(ST.watchingClass({ playing: true, held: false, window: win("mpv", 4), shownWorkspaces: shown })).toBe("mpv");
        expect(ST.watchingClass({ playing: true, held: true, window: win("cider", 7), shownWorkspaces: shown })).toBe("");
        expect(ST.watchingClass({ playing: true, held: false, window: win("cider", 1), shownWorkspaces: shown })).toBe("");

        expect(ST.attention({ quietIdle: false })).toEqual({ idle: false, watching: "" });
        expect(ST.attention({ quietIdle: true })).toEqual({ idle: true, watching: "" });
        expect(ST.attention({ quietIdle: true, inCall: true })).toEqual({ idle: false, watching: "" });
        expect(ST.attention({ quietIdle: true, watching: "mpv" })).toEqual({ idle: true, watching: "mpv" });
        expect(ST.attention({ quietIdle: false, locked: true, watching: "mpv" })).toEqual({ idle: true, watching: "" });
        expect(ST.attention({ quietIdle: false, screensOff: true })).toEqual({ idle: true, watching: "" });
        expect(ST.attention({ quietIdle: false, saverShowing: true, watching: "zen" })).toEqual({ idle: true, watching: "" });
    });

    test("backdates only the quiet stretch, never a call that just ended", () => {
        expect(ST.backdateSeconds(1_000_000, 0, 0)).toBe(0);
        expect(ST.backdateSeconds(1_000_000, 700_000, 0)).toBe(300);
        expect(ST.backdateSeconds(1_000_000, 700_000, 999_000)).toBe(1);
        expect(ST.backdateSeconds(10_000_000, 1, 0)).toBe(3600);
    });

    test("a lock or saver during a call or a watched video never takes back what was counted", () => {
        const replay = events => {
            let quietSince = 0, heldUntil = 0, call = false, watching = "", locked = false, quiet = false;
            let idleSent = -1, watchSent = "", lockSent = -1;
            const sent = [];
            for (const [t, ev] of events) {
                const now = t * 1000;
                const was = call || watching !== "";
                if (ev === "quiet") quietSince = now - 10_000;
                if (ev === "call") call = true;
                if (ev === "hangup") call = false;
                if (ev === "play") watching = "mpv";
                if (ev === "stop") watching = "";
                if (ev === "grace") quiet = true;
                if (ev === "lock") locked = true;
                const counting = call || watching !== "";
                if (was && !counting) heldUntil = now;
                const want = ST.attention({ quietIdle: quiet, inCall: call, locked, watching });
                const wantIdle = want.idle ? 1 : 0;
                const wasIdle = idleSent === 1;
                if (wantIdle !== idleSent || (wantIdle && want.watching !== watchSent)) {
                    const fresh = wantIdle !== idleSent;
                    idleSent = wantIdle;
                    watchSent = want.watching;
                    if (wantIdle) sent.push(["idle", fresh ? ST.backdateSeconds(now, quietSince, heldUntil, counting && want.watching === "") : 0, want.watching]);
                    else sent.push(["active"]);
                }
                if ((locked ? 1 : 0) !== lockSent) {
                    lockSent = locked ? 1 : 0;
                    sent.push(locked ? ["lock", ST.lockBackdateSeconds(wasIdle, now, quietSince, heldUntil, counting)] : ["unlocked"]);
                }
            }
            return sent.slice(2);
        };
        const start = [[0, "start"]];
        expect(replay([...start, [20, "quiet"], [20, "call"], [300, "grace"], [2400, "lock"]]))
            .toEqual([["idle", 0, ""], ["lock", 0]]);
        expect(replay([...start, [20, "quiet"], [20, "call"], [300, "grace"], [1000, "hangup"], [1300, "lock"]]))
            .toEqual([["idle", 0, ""], ["lock", 0]]);
        expect(replay([...start, [1, "play"], [20, "quiet"], [300, "grace"], [3600, "lock"]]))
            .toEqual([["idle", 290, "mpv"], ["idle", 0, ""], ["lock", 0]]);
        expect(replay([...start, [1, "play"], [20, "quiet"], [100, "stop"], [300, "grace"]]))
            .toEqual([["idle", 200, ""]]);
        expect(replay([...start, [20, "quiet"], [300, "grace"], [400, "lock"]]))
            .toEqual([["idle", 290, ""], ["lock", 0]]);
        expect(replay([...start, [20, "quiet"], [200, "lock"]]))
            .toEqual([["idle", 190, ""], ["lock", 190]]);
    });

    test("week average names its basis and the work share is labelled for what it is", () => {
        const w = ST.parseWeek({ total_seconds: 4 * 3600, daily_average_seconds: 3600, recorded_days: 5, average_days: 4 });
        expect(ST.weekAverageText(w)).toBe("Daily average 1h over 4 days");
        expect(ST.weekAverageText(ST.parseWeek({ daily_average_seconds: 3600, recorded_days: 1 }))).toBe("Daily average 1h over 1 day");
        expect(ST.weekAverageText(ST.parseWeek({ daily_average_seconds: 3600, average_days: 7 }))).toBe("Daily average 1h");
        expect(ST.weekAverageText(ST.emptyWeek())).toBe("Last 7 days");
        expect(ST.kpiStats("day", ST.emptyDay(), ST.emptyWeek())[0].label).toBe("Work");
        expect(ST.RULE_TEXT).toContain("5 min");
    });
});

describe("screentime list and detail wording", () => {
    const row = (key, seconds) => ({ key, label: key, category: "development", seconds });

    test("caps the list and accounts for every app it leaves out", () => {
        const rows = Array.from({ length: 14 }, (_, i) => row("app" + i, 600 - i * 10));
        const view = ST.appListView(rows);
        expect(view.shown.length).toBe(ST.APP_LIST_LIMIT);
        expect(view.restCount).toBe(2);
        expect(view.restSeconds).toBe(480 + 470);
        expect(view.restText).toBe("2 more apps · 15m");
        expect(ST.appListView(rows.slice(0, 13)).restText).toBe("1 more app · 8m");
        expect(ST.appListView(rows.slice(0, 3)).restText).toBe("");
        expect(ST.appListView(null).shown).toEqual([]);
    });

    test("names the list for its range and filter", () => {
        expect(ST.appListTitle("day", "")).toBe("Most used");
        expect(ST.appListTitle("week", "")).toBe("Most used this week");
        expect(ST.appListTitle("day", "browsing")).toBe("Most used · Browsing");
    });

    test("an app's detail names the day it shows, not always today", () => {
        expect(ST.appDetailTitles("day", "Today")).toEqual({ kpi: "Today", chart: "Today by hour", sessions: "Sessions today" });
        expect(ST.appDetailTitles("day", "Yesterday")).toEqual({ kpi: "Yesterday", chart: "Yesterday by hour", sessions: "Sessions · Yesterday" });
        expect(ST.appDetailTitles("week", "Sat, Nov 28").chart).toBe("Last 7 days");
    });

    test("asks for a date only away from today", () => {
        const iso = offset => "iso" + offset;
        expect(ST.targetDate(0, "", iso)).toBe("");
        expect(ST.targetDate(-2, "", iso)).toBe("iso-2");
        expect(ST.targetDate(-2, "2026-11-28", iso)).toBe("2026-11-28");
    });

    test("the stats strip is read-only; agent time is toggled from the chart", () => {
        const kpis = ST.kpiStats("day", ST.emptyDay(), ST.emptyWeek());
        expect(kpis.every(k => k.interactive === false)).toBe(true);
    });
});

test("every recorded category remains selectable and proportional, even below two percent", () => {
    const apps = ST.CATEGORY_OPTIONS.map(({id}, i) => ({ key:id, category:id, seconds:i ? 1 : 993 }));
    const chips = ST.categoryChips(apps, 1000);
    expect(chips.length).toBe(apps.length);
    expect(chips.reduce((sum,c) => sum + c.ratio, 0)).toBeCloseTo(1, 5);
    expect(chips.at(-1).ratio).toBeCloseTo(0.001, 5);
    expect(ST.categoryChips([...apps].reverse(), 1000)).toEqual(chips);
    for (const c of chips) expect(ST.appRows(apps, 1000, c.id)).toHaveLength(1);
});

test("successive pages reach every app and the day badge distinguishes a partial day", () => {
    const apps = Array.from({length:27}, (_,i) => ({seconds:30-i, key:String(i)}));
    expect(ST.appListView(apps, ST.APP_LIST_LIMIT * 2).restCount).toBe(3);
    expect(ST.appListView(apps, ST.APP_LIST_LIMIT * 3).shown).toEqual(apps);
    const day = ST.parseDay({delta_vs_avg_pct:24, delta_basis:"same_time"});
    expect(ST.deltaBadge("day",day).text).toBe("+24% vs avg by now");
});
