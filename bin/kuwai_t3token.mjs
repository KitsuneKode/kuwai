// @ts-check
// @ts-ignore
import { readFileSync, lstatSync } from "node:fs";
// @ts-ignore
import { execFileSync } from "node:child_process";
// @ts-ignore
import { join } from "node:path";

/** @type {{ env: Record<string, string | undefined>, getuid: () => number }} */
const proc = /** @type {{ process: { env: Record<string, string | undefined>, getuid: () => number } }} */ (/** @type {unknown} */ (globalThis)).process;

const KINDS = {
  read: { env: "KUWAI_T3_TOKEN", key: "t3-token", file: "t3-token" },
  operate: { env: "KUWAI_T3_OPERATE_TOKEN", key: "t3-operate-token", file: "t3-operate-token" },
};

/** @param {string} path @returns {string} */
export function privateText(path) {
  try {
    const st = lstatSync(path);
    if (!st.isFile() || st.uid !== proc.getuid() || (st.mode & 0o077)) return "";
    return String(readFileSync(path, "utf8")).trim();
  } catch { return ""; }
}

/** @param {string} key @returns {string} */
function keyring(key) {
  try {
    return String(execFileSync("secret-tool", ["lookup", "service", "kuwai", "key", key], {
      encoding: "utf8", timeout: 1500, stdio: ["ignore", "pipe", "ignore"],
    })).trim();
  } catch { return ""; }
}

/** @param {"read" | "operate"} [kind] @returns {string} */
export function t3Token(kind = "read") {
  const k = KINDS[kind];
  const state = proc.env.XDG_STATE_HOME || join(proc.env.HOME || "", ".local/state");
  const own = (proc.env[k.env] || "").trim() || keyring(k.key) || privateText(join(state, "kuwai", k.file));
  if (own || kind === "read") return own;
  return t3Token("read");
}
