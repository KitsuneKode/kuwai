import { afterAll } from "bun:test";
import { mkdtempSync, readdirSync, readFileSync, readlinkSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const PREFIX = "kuwai-bun-";
const OWNER = ".kuwai-owner";

/**
 * @param {number} pid
 * @returns {string}
 */
function startTicks(pid) {
  try {
    return readFileSync(`/proc/${pid}/stat`, "utf8").split(")").pop().trim().split(/\s+/)[19] || "";
  } catch {
    return "";
  }
}

/** @returns {string} */
function pidSpace() {
  try {
    return readlinkSync("/proc/self/ns/pid");
  } catch {
    return "?";
  }
}

/**
 * @param {string} folder
 * @returns {boolean}
 */
function claimedByTheLiving(folder) {
  try {
    const [pid, ticks, space] = readFileSync(join(folder, OWNER), "utf8").trim().split(/\s+/);
    if (space && space !== pidSpace()) throw new Error("its owner can't be seen from here");
    return startTicks(Number(pid)) === ticks;
  } catch {
    return Date.now() - statSync(folder).mtimeMs < 6 * 3600 * 1000;
  }
}

const base = tmpdir();
for (const name of readdirSync(base)) {
  if (!name.startsWith(PREFIX)) continue;
  const folder = join(base, name);
  try {
    if (!claimedByTheLiving(folder)) rmSync(folder, { recursive: true, force: true });
  } catch {}
}

const run = mkdtempSync(join(base, PREFIX));
writeFileSync(join(run, OWNER), `${process.pid} ${startTicks(process.pid)} ${pidSpace()}\n`);
process.env.TMPDIR = run;
const end = () => {
  try {
    rmSync(run, { recursive: true, force: true });
  } catch {}
};
process.on("exit", end);
afterAll(end);
for (const [sig, code] of [["SIGTERM", 143], ["SIGINT", 130], ["SIGHUP", 129]]) {
  process.on(sig, () => {
    end();
    process.exit(code);
  });
}
