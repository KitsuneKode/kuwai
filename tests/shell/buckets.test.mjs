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
