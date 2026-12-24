import { expect, test } from "bun:test";
import { CALL_MS, callLine, callerName, offers, ringing, ringLeft } from "../../shell/services/calls.mjs";
import { gameInterrupt } from "../../shell/services/gamePolicy.mjs";
import { kindOf, placeFor, rankOf } from "../../shell/services/notifTriage.mjs";

const of = (app, title, body, more = {}) => ringing({ app, title, body, ...more });

test("each app's own words for a call are a call, with who it is", () => {
    const cases = [
        ["Signal", "Ada", "Incoming voice call", "Ada", "voice", "Signal"],
        ["Signal", "Climbing", "Ben is calling you, Ada, and 2 others", "Ben", "", "Signal"],
        ["ZapZap", "Ada", "Incoming video call", "Ada", "video", "ZapZap"],
        ["Discord", "Ada", "Incoming Call...", "Ada", "", "Discord"],
        ["Telegram", "Ada", "is calling you...", "Ada", "", "Telegram"],
        ["Slack", "Ada is inviting you to a huddle", "", "Ada", "huddle", "Slack"],
        ["Microsoft Teams", "Ada Lovelace", "is calling you", "Ada Lovelace", "", "Microsoft Teams"],
        ["Teams for Linux", "Incoming call", "Ada Lovelace", "Ada Lovelace", "", "Teams for Linux"],
        ["KDE Connect", "Pixel 8", "Incoming call from Mum", "Mum", "voice", "Pixel 8"],
        ["GSConnect", "Mum", "Incoming call", "Mum", "voice", "GSConnect"],
        ["Signal", "Ada", "Eingehender Videoanruf", "Ada", "video", "Signal"],
        ["Signal", "Ada", "Appel vocal entrant", "Ada", "voice", "Signal"],
    ];
    for (const [app, title, body, name, how, via] of cases) {
        const c = of(app, title, body);
        expect([app, body || title, c && c.name, c && c.how, c && c.via]).toEqual([app, body || title, name, how, via]);
    }
});

test("an app that marks a call is believed, whoever it is", () => {
    expect(of("Linphone", "Ada", "sip:ada@example.com", { category: "call.incoming" }).name).toBe("Ada");
    expect(of("Linphone", "Linphone", "", { category: "call" }).name).toBe("");
    expect(callerName(of("Linphone", "Linphone", "", { category: "call" }), false)).toBe("Incoming call");
});

test("a missed call, a call that goes on, and talk about calls are not a call", () => {
    for (const [app, title, body] of [
        ["KDE Connect", "Pixel 8", "Missed call from Mum"], ["GSConnect", "Mum", "Ongoing call"], ["Signal", "Ada", "Missed voice call"],
        ["Signal", "Ada", "I had an incoming call from the bank yesterday"], ["Signal", "Ada", "My mum is calling"], ["Slack", "Ada", "started a huddle"],
        ["Firefox", "Ada", "Incoming voice call"], ["Mail", "Incoming call", "Ada"], ["Signal", "", ""],
    ]) expect([body, of(app, title, body)]).toEqual([body, null]);
    expect(of("Signal", "Ada", "Incoming voice call", { category: "call.ended" })).toBe(null);
    expect(ringing(null)).toBe(null);
});

test("a name that came with the text stays hidden with the text", () => {
    expect(callerName(of("KDE Connect", "Pixel 8", "Incoming call from Mum"), true)).toBe("Incoming call");
    expect(callerName(of("Signal", "Ada", "Incoming voice call"), true)).toBe("Ada");
    expect(callLine(of("KDE Connect", "Pixel 8", "Incoming call from Mum"))).toBe("Voice call · Pixel 8");
});

test("answer and decline are found by their words, the rest is kept", () => {
    const o = offers([{ id: "default", text: "Open" }, { id: "2", text: "Decline" }, { id: "1", text: "Answer with video" }, { id: "3", text: "Mute Call" }]);
    expect([o.answer.id, o.decline.id, o.more.map(a => a.id)]).toEqual(["1", "2", ["3"]]);
    expect(offers([{ id: "0", text: "Mute Call" }])).toEqual({ answer: null, decline: null, more: [{ id: "0", text: "Mute Call" }] });
    expect(offers(null)).toEqual({ answer: null, decline: null, more: [] });
});

test("a call follows Do Not Disturb, games and sharing, also when its app calls it critical", () => {
    const call = { app: "Signal", title: "Ada", category: "call.incoming", urgency: 2, severity: "critical" };
    expect(kindOf(call)).toBe("call");
    expect(rankOf(call)).toBe(1);
    expect(placeFor(call, { bar: "island", muted: true })).toBe("centre");
    expect(placeFor(call, { bar: "island" })).toBe("notch");
    expect(gameInterrupt(call, [], true)).toBe(false);
    expect(gameInterrupt(call, [], false)).toBe(true);
});

test("a call that never ends leaves after two minutes", () => {
    expect(ringLeft(0, 0)).toBe(CALL_MS);
    expect(ringLeft(0, 100000)).toBe(20000);
    expect(ringLeft(0, 900000)).toBe(5000);
});
