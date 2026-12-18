import { expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";
import { hidden } from "../../shell/services/notifPrivacy.mjs";
import { grouped } from "../../shell/services/notifGroups.mjs";
import * as Web from "../../shell/services/notifWeb.mjs";

const tileDir = new URL("../../shell/assets/brands/tiles/", import.meta.url).href;
const xTile = new URL("../../shell/assets/brands/tiles/x.svg", import.meta.url).href;
const api = functions("shell/services/NotifAdapters.qml", ["brandWebNotification", "iconForApp"], { Web, tileDir });
const chrome = { app: "Google Chrome", title: "Reply", icon: "chrome", body: "x.com\n\nHello", time: 0 };

test("Chrome X notifications use the local mark, keep the browser attribution and retain actions", async () => {
    expect(await Bun.file(new URL(xTile)).exists()).toBe(true);
    for (const label of ["x.com\n\n", "https://x.com\r\n\r\n"]) {
        const item = { ...chrome, body: label + "Hello", actions: ["default"], icon: "image://qsimage/123" };
        api.brandWebNotification(item);
        expect(item).toEqual({ ...chrome, app: "X · Google Chrome", actions: ["default"], body: "Hello", icon: xTile });
        expect(hidden(item, { place: "lock", mode: "lock" })).toBe(true);
        expect(hidden(item, { sharing: true })).toBe(true);
        expect(hidden(item, { privateSenders: "Google Chrome" })).toBe(true);
        expect(api.iconForApp(item.app)).toBe(xTile);
        expect(grouped([item, chrome], () => true)).toHaveLength(2);
    }
    expect(api.iconForApp("chrome-x.com__notifications-Profile_2")).toBe(xTile);
});

test("other origins, links in ordinary posts and non-browser messages keep their own icons", () => {
    for (const body of ["Example x.com\n\nHi", "notx.com\n\nHi", "x.com.example.org\n\nHi", "x.com@evil.test\n\nHi", "x.com\nHi", "example.com\n\nx.com\n\nHi", "https://x.com/user", ""]) {
        const item = { ...chrome, body };
        api.brandWebNotification(item);
        expect(item).toEqual({ ...chrome, body });
    }
    const msg = { ...chrome, app: "WhatsApp" };
    api.brandWebNotification(msg);
    expect(msg).toEqual({ ...chrome, app: "WhatsApp" });
});

test("history restores the current path without repeatedly stripping message content", () => {
    const item = { ...chrome, body: "x.com\n\nx.com\n\nHello" };
    api.brandWebNotification(item);
    item.icon = "file:///old-install/x.svg";
    api.brandWebNotification(item);
    expect(item.icon).toBe(xTile);
    expect(item.body).toBe(chrome.body);
});
