import { expect, test } from "bun:test";
import { button, ended, packages, read, startArgs, when } from "../../shell/services/updateUndo.mjs";

const token = "2:" + "a".repeat(64);
const good = { possible: true, token, at: 1, count: 2, packages: [{ name: "mesa", from: "2-1", to: "1-1" }], missing: [], notes: [] };

test("a review is shown only when it is whole", () => {
  expect(read(JSON.stringify(good)).review.count).toBe(2);
  for (const bad of ["", "null", "[]", "{}", JSON.stringify({ ...good, token: "x; id" }), JSON.stringify({ ...good, packages: [] })])
    expect(read(bad)).toMatchObject({ review: null, trouble: expect.stringContaining("couldn't be read") });
  expect(read(JSON.stringify({ possible: false, why: "There is no update to undo." })).trouble).toBe("There is no update to undo.");
});

test("the button says when something is downloaded, and the run gets the count and nothing else", () => {
  expect(startArgs("/x/kuwai-update", good)).toEqual(["/x/kuwai-update", "start", "--undo=" + token]);
  expect(button(good)).toBe("Undo update");
  const gone = { ...good, missing: ["mesa", "foo; id"] };
  expect(startArgs("/x/kuwai-update", gone).slice(2)).toEqual(["--undo=" + token, "--fetch=2"]);
  expect(button(gone)).toBe("Download 2 and undo");
});

test("dates and counts read like words", () => {
  const now = new Date(2026, 11, 24, 12).getTime();
  expect(when(new Date(2026, 11, 24, 1).getTime(), now)).toBe("Today");
  expect(when(new Date(2026, 11, 23, 23).getTime(), now)).toBe("Yesterday");
  expect(when(new Date(2026, 11, 2).getTime(), now)).toBe("2 Dec");
  expect(when(new Date(2025, 11, 24).getTime(), now)).toBe("24 Dec 2025");
  expect(packages(1)).toBe("1 package");
});

test("an undo that stopped never reads as an update", () => {
  expect([ended(true, false), ended(false, true), ended(false, false)]).toEqual(["Update undone", "Partly undone", "Undo stopped"]);
});
