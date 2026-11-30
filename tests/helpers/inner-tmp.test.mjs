import { test, expect } from "bun:test";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

test("a temporary folder made by a test is inside the run's own", async () => {
  const dir = mkdtempSync(join(tmpdir(), "kuwai-inner-"));
  expect(tmpdir()).toContain("kuwai-bun-");
  const ready = process.env.KUWAI_INNER_READY;
  if (ready) {
    writeFileSync(ready, JSON.stringify({ scratch: dir, run: tmpdir() }));
    if (process.env.KUWAI_INNER_WAIT) await Bun.sleep(30000);
  }
}, 60000);
