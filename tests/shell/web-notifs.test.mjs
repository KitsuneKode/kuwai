import { expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";
import * as Web from "../../shell/services/notifWeb.mjs";
import { hidden } from "../../shell/services/notifPrivacy.mjs";
import { kindOf, rankOf, placeFor } from "../../shell/services/notifTriage.mjs";
import { olderTwins, repeats } from "../../shell/services/notifTidy.mjs";

const dir = new URL("../../shell/assets/brands/tiles/", import.meta.url).href;
const open = { actions: [{ identifier: "default", text: "Open" }] };
const mail = { hasInlineReply: true, actions: [...open.actions, { identifier: "archive", text: "Archive" }] };
const web = { app: "Gmail · Google Chrome", title: "Team", body: "Draft ready" };
const native = { ...web, app: "Gmail", groupKey: "gmail:a", url: "https://mail.google.com/mail/#inbox/a" };
const row = { ...web, time: 1000, notification: open, popup: true };

test("exact web origin headers get restart-safe service marks and keep browser privacy", async () => {
    for (const [host, site] of [["github.com", "GitHub"], ["mail.google.com", "Gmail"], ["linkedin.com", "LinkedIn"], ["www.linkedin.com", "LinkedIn"], ["x.com", "X"]]) {
        const icon = dir + site.toLowerCase() + ".svg";
        expect(await Bun.file(new URL(icon)).exists()).toBe(true);
        for (const app of ["Google Chrome", "Chromium", "Firefox", "Zen", "Zen Browser", "Ardia", "Brave"]) {
            const i = { app, body: "https://" + host + "\r\n\r\nHello" };
            Web.brand(i, dir);
            expect(i).toEqual({ app: site + " · " + app, body: "Hello", icon });
            expect(hidden(i, { place: "lock" })).toBe(true);
            expect(hidden(i, { privateSenders: app })).toBe(true);
            expect(Web.icon(i.app, dir)).toBe(icon);
        }
    }
    for (const host of ["linkedin.com.evil.test", "github.com/path", "github.com@other.test", "google.com", "sub.x.com"]) {
        const i = { app: "Google Chrome", body: host + "\n\nHello" };
        Web.brand(i, dir);
        expect(i.icon).toBeUndefined();
    }
    expect(Web.label(web.app)).toBe("Gmail · Chrome");
    const feed = { ...native, replyable: true, thread: "saved", icon: "old" };
    Web.brand(feed, dir);
    expect(feed).toEqual({ ...native, replyable: true, thread: "saved", icon: dir + "gmail.svg" });
});

test("only a short-lived exact copy can replace a live card", () => {
    const other = { ...web, app: "Gmail · Firefox" };
    for (const i of [web, other]) expect(Web.copyOf([row], i, open, 11000)).toBe(row);
    for (const t of [999, 11001]) expect(Web.copyOf([row], other, open, t)).toBeUndefined();
    for (const change of [{ app: "X · Firefox" }, { app: "Firefox" }, { body: "Draft ready!" }, { status: "new" }, { title: "team" }, { severity: "critical" }, { severity: "warning" }, { category: "call" }, { urgency: 2 }]) {
        expect(Web.copyOf([row], { ...other, ...change }, open, 1100)).toBeUndefined();
    }
    for (const change of [{ discard: true }, { fleeting: true }, { notification: null }, { severity: "critical" }]) {
        expect(Web.copyOf([{ ...row, ...change }], other, open, 1100)).toBeUndefined();
    }
    for (const body of ["", "Press to open…", "Your verification code is 123456", "Sign-in requested", "Security alert"]) {
        expect(Web.copyOf([{ ...row, body }], { ...other, body }, open, 1100)).toBeUndefined();
    }
    expect(Web.copyOf([row], other, mail, 1100)).toBeUndefined();
    expect(Web.copyOf([row], other, { hints: { category: "call.incoming" } }, 1100)).toBeUndefined();
});

test("retain the native action handle in either order, without a second toast, count or timeout", () => {
    let expiries = 0;
    const browser = { ...open, expire() { expiries++; } };
    const live = { ...row, notification: browser, count: 1, remaining: 1300,
        letGo() { this.notification.expire(); },
        apply(n, a) { Object.assign(this, a, { remaining: 5500 }); } };
    const api = functions("shell/services/NotifAdapters.qml", ["mergeWebCopy"], { Web, Date: { now: () => 2000 } });
    expect(api.mergeWebCopy([live], mail, native)).toBe(true);
    expect(api.mergeWebCopy([live], browser, web)).toBe(true);
    expect(expiries).toBe(2);
    expect(live.notification).toBe(mail);
    expect(live).toMatchObject({ ...native, remaining: 1300, count: 1, time: 1000, popup: true });
    expect(api.mergeWebCopy([live], { ...mail }, web)).toBe(false);
});

test("native threads and later events survive background history cleanup", () => {
    const old = { ...row, ...native, notification: mail, popup: false };
    expect(Web.copyOf([old], native, mail, 1001)).toBe(old);
    for (const change of [{ groupKey: "gmail:b" }, { url: "https://mail.google.com/b" }, { full: "More" }, { thread: "Updated" }]) {
        const fresh = { ...old, ...change, time: 1001 };
        expect(Web.copyOf([old], fresh, mail, 1001)).toBeUndefined();
        expect(repeats([old], fresh)).toEqual([]);
        expect(olderTwins([old, fresh])).toEqual([]);
    }
    expect(olderTwins([row, { ...row, time: 30000 }].map(i => ({ ...i, popup: false })))).toEqual([]);
});

test("only passive website headlines go quiet, with messages and existing delivery rules preserved", () => {
    const post = { app: "X · Google Chrome", title: "Alex liked your post", body: "Project launch" };
    const jobs = { app: "LinkedIn · Zen", title: "Jobs recommended for you" };
    expect(placeFor(post)).toBe("centre");
    expect(kindOf(jobs)).toBe("quiet");
    expect(kindOf({ ...post, severity: "critical" })).toBe("critical");
    expect(kindOf({ ...jobs, severity: "warning" })).toBe("warning");
    expect(kindOf({ ...jobs, replyable: true })).toBe("message");
    expect(placeFor({ ...jobs, body: "Security alert" })).toBe("side");
    expect(kindOf({ ...web, body: "Alex liked your post" })).toBe("news");
    expect(kindOf({ ...native, title: jobs.title })).toBe("news");
    for (const i of [{ ...jobs, title: "Alex sent you a message" }, { ...post, title: "Alex mentioned you" }, { app: "GitHub · Firefox", title: "Review requested" }]) {
        expect(rankOf(i)).toBe(2);
        expect(placeFor(i, { muted: true })).toBe("centre");
        expect(placeFor({ ...i, quiet: true })).toBe("centre");
    }
});

test("WhatsApp Web uses a per-chat group, retains browser actions and protects sharing", () => {
    const item = { app: "Google Chrome", title: "Family", body: "web.whatsapp.com\n\nHello", icon:"avatar" };
    Web.brand(item, dir);
    expect(item).toMatchObject({app:"WhatsApp · Google Chrome", body:"Hello", icon:"avatar", groupKey:"whatsapp:Google Chrome:Family"});
    expect(Web.priority(item)).toBe("message");
    expect(hidden(item, { sharing:true })).toBe(true);
    const other = { app: "Firefox", title:"Family", body:"web.whatsapp.com.example.org\n\nFake" };
    Web.brand(other, dir);
    expect(other.app).toBe("Firefox");
});
