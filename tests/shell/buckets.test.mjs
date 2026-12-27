import { expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";

const path = "shell/modules/island/BucketsPanel.qml";

test("Copy links reads the whole bucket without granting access and only copies a current result", () => {
  const jobs = [], copies = [];
  const panel = functions(path, ["copyLinks", "copyPrompt"], {
    key: "inbox", view: "permission", page: { names: {}, start: 60 }, busy: false, hidden: false, fixture: null,
    Buckets: { submit: (job, finish) => jobs.push({ job, finish }) },
    Clipboard: { run: (args, body) => copies.push({ args, body }) },
    back() { this.view = ""; },
  });
  panel.panel = panel;
  panel.copyLinks();
  expect(jobs[0].job).toEqual({ op: "copy", key: "inbox" });
  panel.hidden = true;
  jobs.shift().finish({ body: "private", count: 1 });
  panel.hidden = false;
  panel.copyLinks();
  jobs.shift().finish({ count: 0 });
  expect(copies).toHaveLength(0);
  panel.copyLinks();
  jobs.shift().finish({ count: 100, omitted: 3, body: "list" });
  expect(panel.message).toContain("3 left out");
  expect(copies).toEqual([{ args: ["copy-text", "-"], body: "list" }]);
  panel.copyPrompt();
  expect(copies[1].body).toContain("bucket inbox");
  expect(copies[1].body).not.toContain("lease");
  expect(jobs).toHaveLength(0);
});

test("preview catch-up runs two at a time and ignores late completions after close", () => {
  const jobs = [];
  const panel = functions(path, ["startPreviews", "nextPreview", "stopPreviews"], {
    key: "inbox", hidden: false, busy: false, page: {}, batch: null, activePreviews: {},
    Island: { panel: "buckets" },
    Buckets: { submit: (job, finish) => {
      const worker = { job, finish, running: true };
      jobs.push(worker);
      return worker;
    } },
    load() {},
  });
  panel.panel = panel;
  panel.startPreviews(["a", "b", "c", "d"]);
  expect(jobs.map(w => w.job.id)).toEqual(["a", "b"]);
  jobs[0].finish({});
  expect(jobs.map(w => w.job.id)).toEqual(["a", "b", "c"]);
  panel.Island.panel = "";
  panel.stopPreviews();
  expect(jobs.slice(1).every(w => !w.running)).toBe(true);
  jobs[1].finish({});
  jobs[2].finish({});
  panel.startPreviews(["e"]);
  expect(jobs).toHaveLength(3);
  expect(panel.activePreviews).toEqual({});
});

test("reader focuses Open link or Copy and Ctrl+C copies the displayed item", () => {
  const calls = [];
  const panel = functions(path, ["readItem", "navigate", "copyReading", "focusReading"], {
    key: "inbox", hidden: false, fixture: null, reader: { contentY: 90 }, browsing: false,
    Qt: { Key_C: 67, Key_Down: 40, Key_Up: 38, ControlModifier: 1, TabFocusReason: 1 },
    Theme: { rowMin: 46, sp: n => n },
    Buckets: { submit: (job, finish) => finish({ body: "Saved", url: job.id }) },
    Clipboard: { run: (args, body) => calls.push(body) },
    openLink: { forceActiveFocus: () => calls.push("open") },
    copyItem: { forceActiveFocus: () => calls.push("copy") },
    Links: { safeLink: url => url.startsWith("https://") },
  });
  panel.panel = panel;
  panel.readItem({ id: "https://example.org" });
  expect(panel.reader.contentY).toBe(0);
  expect(panel.readUrl).toBe("https://example.org");
  const key = { key: 67, modifiers: 1 };
  panel.navigate(key);
  expect(key.accepted).toBe(true);
  Object.assign(panel.reader, { height: 60, contentHeight: 100 });
  expect(panel.navigate({ key: 40 })).toBe(true);
  expect(panel.reader.contentY).toBe(40);
  expect(panel.navigate({ key: 40 })).toBe(false);
  panel.navigate({ key: 38 });
  expect(panel.reader.contentY).toBe(0);
  panel.readItem({ id: "file:///private" });
  expect(panel.readUrl).toBe("");
  expect(calls).toEqual(["open", "Saved", "copy"]);
});

test("Enter right after typing opens the match, never the row that was there before", () => {
  const jobs = [], opened = [];
  const panel = functions(path, ["load", "navigate", "activate"], {
    key: "inbox", hidden: false, fixture: null, browsing: true, view: "", busy: false, request: 0, message: "",
    shown: "", entering: false, page: { start: 0, rows: [{ url: "https://old.test" }] },
    search: { text: "dunes", typing: true }, filter: { stop() {} }, list: { currentIndex: 0, count: 1 },
    get selected() { return this.page.rows[this.list.currentIndex]; },
    Qt: { Key_Return: 13, Key_Enter: 14, ControlModifier: 1 },
    Buckets: { submit: (job, finish) => jobs.push({ job, finish }) },
    Links: { safeLink: () => true }, Apps: { open: url => opened.push(url) },
  });
  panel.panel = panel;
  const enter = () => panel.navigate({ key: 13, modifiers: 0 });
  enter();
  expect(opened).toEqual([]);
  expect(jobs[0].job.query).toBe("dunes");
  jobs[0].finish({ key: "inbox", start: 0, rows: [{ url: "https://dunes.test" }] });
  expect(opened).toEqual(["https://dunes.test"]);
  enter();
  expect(opened).toHaveLength(2);
  panel.search.text = "nothing";
  enter();
  jobs[1].finish({ key: "inbox", start: 0, rows: [] });
  expect(opened).toHaveLength(2);
});

test("turning previews off empties what is still waiting", () => {
  const jobs = [];
  const service = functions("shell/services/Buckets.qml", ["next"], {
    fetching: "", queue: ["a", "b", "c"], submit: (job, finish) => jobs.push({ job, finish }), changed() {},
  });
  service.next();
  jobs[0].finish({});
  expect(jobs).toHaveLength(2);
  jobs[1].finish({ off: true });
  expect(jobs).toHaveLength(2);
  expect(service.queue).toEqual([]);
});


test("phone receipts use the restricted save path and ignore stale responses", () => {
  const jobs = [];
  const phone = functions("shell/services/PhoneTransfer.qml", ["receivedText", "saveBucket"], {
    detail: {}, receipt: null, Buckets: { submit: (job, finish) => jobs.push({ job, finish }) },
  });
  phone.receivedText({ text: "one" });
  phone.receivedText({ text: "two" });
  expect(jobs[0].job.op).toBe("receive");
  jobs[0].finish({ ids: { a: 1 } });
  expect(phone.detail.bucket).toBeFalsy();
  jobs[1].finish({ label: "Text not saved" });
  expect(phone.detail.bucket.label).toBe("Text not saved");
});


test("numbered move respects the visible order, stale searches and repeated keys", () => {
  const moves = [];
  const panel = functions(path, ["navigate", "places"], {
    Qt: { Key_1: 49, Key_9: 57, ControlModifier: 1 }, browsing: true, view: "", key: "second",
    page: { names: { first: "One", second: "Two", third: "Three" } }, search: { text: "" },
    selected: { id: "a" }, shown: "", move: (row, to) => moves.push([row.id, to]),
  });
  const press = (key, isAutoRepeat = false) => panel.navigate({ key, modifiers: 1, isAutoRepeat });
  press(51);
  press(51, true);
  press(50);
  press(57);
  panel.search.text = "pending";
  press(49);
  expect(moves).toEqual([["a", "third"]]);
  expect(panel.places(panel.selected).map(i => i.shortcut)).toEqual(["1", "3"]);
});
