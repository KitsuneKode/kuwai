import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import * as Privacy from "../../shell/services/notifPrivacy.mjs";

const root = new URL("../../shell/", import.meta.url);
const src = (p) => readFileSync(new URL(p, root), "utf8");
const prop = (s, name) => {
  const m = s.match(new RegExp("readonly property bool " + name + ": (.*)"));
  if (!m) throw new Error("no property " + name);
  return m[1].trim();
};
const judge = (expr, Notifs) => new Function("Notifs", "return " + expr)(Notifs);

describe("screen sharing hides meetings the way it hides notifications", () => {
  const notifs = prop(src("services/Notifs.qml"), "sharing");
  const meeting = prop(src("services/Meeting.qml"), "sharing");
  const states = [
    { shareKnown: false, dndMute: false },
    { shareKnown: false, dndMute: true },
    { shareKnown: true, dndMute: true },
    { shareKnown: true, dndMute: false },
  ];
  for (const s of states)
    test(JSON.stringify(s), () => {
      const n = judge(notifs.replace(/\b(shareKnown|dndMute)\b/g, "Notifs.$1"), s);
      expect(judge(meeting, s)).toBe(n);
    });
  test("an unconfirmed share state hides them", () => {
    expect(judge(meeting, { shareKnown: false, dndMute: false })).toBe(true);
  });
});

describe("a saved meeting's words stay off a shared screen", () => {
  const panel = src("modules/island/MeetingPanel.qml");
  test("notes", () => {
    expect(panel).toMatch(/text: Meeting\.sharing \? "Your notes are hidden while you share your screen\." : dv\.m \? dv\.m\.notes/);
  });
  test("summary text", () => {
    expect(panel).toMatch(/visible: !Meeting\.sharing && !!sc\.summary && sc\.summary\.text !== ""/);
    expect(panel).toContain("The summary is hidden while you share your screen.");
  });
  test("action items", () => {
    expect(panel).toMatch(/visible: !Meeting\.sharing && !!sc\.summary && sc\.summary\.actions\.length > 0/);
    expect(panel).toContain("model: sc.summary && !Meeting.sharing ? sc.summary.actions : []");
  });
});

describe("the share state is read where kuwai writes it", () => {
  test("services/SessionState.qml", () => {
    expect(src("services/SessionState.qml")).toContain('Paths.stateHome + "/kuwai/state"');
  });
  for (const f of ["services/Notifs.qml", "services/Island.qml"])
    test(f, () => {
      expect(src(f)).not.toContain('"/.local/state');
      expect(src(f)).toContain("SessionState.values");
    });
});

describe("the Today row names an event only as the privacy rules allow", () => {
  const row = src("modules/notifications/TodayRow.qml");
  const expr = row.match(/readonly property string named: (.*)/)[1];
  const named = (next, ctx) => new Function("next", "Privacy", "Notifs", "return " + expr)(next, Privacy, { privacyFor: () => ctx });
  const ctx = { sharing: false, place: "desktop", mode: "unlocked", privateSenders: "" };
  test("never reads the raw title", () => {
    expect(row).not.toMatch(/next\.title/);
  });
  test("an ordinary event is named", () => {
    expect(named({ title: "Standup" }, ctx)).toBe("Standup");
  });
  test("a private event, a share, or a sensitive title reads Busy", () => {
    expect(named({ title: "Doctor", private: true }, ctx)).toBe("Busy");
    expect(named({ title: "Standup" }, { ...ctx, sharing: true })).toBe("Busy");
    expect(named({ title: "Reset bank password" }, ctx)).toBe("Busy");
  });
});

import { functions } from "../helpers/qml.mjs";

test("losing a known share state hides previews until a new clear reading", () => {
  const scope = { SessionState: { values: { sharing: "0" } }, dndMute: false, shareKnown: false };
  const { syncShare } = functions("shell/services/Notifs.qml", ["syncShare"], scope);
  syncShare();
  expect(scope.shareKnown).toBe(true);
  for (const reading of [undefined, "", "?", "false"]) {
    scope.SessionState.values.sharing = reading;
    syncShare();
    expect(scope.shareKnown).toBe(false);
    scope.SessionState.values.sharing = "0";
    syncShare();
    expect(scope.shareKnown && !scope.dndMute).toBe(true);
  }
  expect(src("services/SessionState.qml")).toContain('onLoadFailed: root.snapshot = ""');
});

test("a delayed unmute cannot clear a newer share or an unknown state", () => {
  const code = src("services/NotifsIpc.qml").match(/function setDndMute\(on: bool\): void \{([\s\S]*?)\n        \}/)[1];
  const set = new Function("ipc", "SessionState", "on", code);
  for (const sharing of ["1", undefined, "0"]) {
    const ipc = { notifs: { dndMute: true, shareKnown: true } };
    set(ipc, { values: { sharing } }, false);
    expect(ipc.notifs.dndMute).toBe(sharing !== "0");
  }
});

test("a share through the portal is known by the name its picture stream really has", () => {
  const idle = src("services/Idle.qml");
  const sharing = nodes => new Function("PwState", "return " + prop(idle, "sharing"))({ nodes });
  expect(sharing([{ name: "xdg-desktop-portal-hyprland" }])).toBe(true);
  expect(sharing([{ name: "xdph-streaming-440653" }])).toBe(true);
  expect(sharing([null, {}, { name: "alsa_output.pci" }, { name: "python3.14" }])).toBe(false);
  const said = idle.match(/readonly property string shareSaid: (.*)/)[1];
  const say = (settled, on) => new Function("PwState", "sharing", "return " + said)({ settled }, on);
  expect([say(false, false), say(false, true), say(true, false), say(true, true)]).toEqual(["", "", "false", "true"]);
});
