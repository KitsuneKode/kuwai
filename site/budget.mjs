import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { check } from "./check.mjs";

const dist = join(import.meta.dirname, "dist");
const LIMIT = { script: 60_000, home: 1_500_000 };
const size = (path) => (existsSync(join(dist, path)) ? statSync(join(dist, path)).size : fail(`${path} is missing`));
const all = (text, pattern) => [...new Set([...text.matchAll(pattern)].map((m) => m[1]))];
let failed = false;
function fail(why) {
  console.log(`::error::${why}`);
  failed = true;
  return 0;
}

const scripts = (existsSync(join(dist, "_astro")) ? readdirSync(join(dist, "_astro")) : []).filter((f) => f.endsWith(".js")).map((f) => `/_astro/${f}`);
const home = readFileSync(join(dist, "index.html"), "utf8");
const pages = readdirSync(dist, { recursive: true }).filter((f) => String(f).endsWith(".html")).map(String);
for (const page of pages) {
  const used = all(readFileSync(join(dist, page), "utf8"), /<script[^>]+src="(\/_astro\/[^"]+)"/g);
  if (page !== "index.html" && used.length) fail(`${page} loads ${used.join(", ")}. Only the home page's desk may load a script.`);
}
const js = scripts.reduce((sum, path) => sum + size(path), 0) + all(home, /<script type="module">([\s\S]*?)<\/script>/g).join("").length;
if (js > LIMIT.script) fail(`The desk's script is ${js} bytes. The limit is ${LIMIT.script}.`);

const sheets = all(home, /<link[^>]+rel="stylesheet"[^>]+href="(\/[^"]+)"/g);
const styles = sheets.map((path) => readFileSync(join(dist, path), "utf8")).join("") + all(home, /<style[^>]*>([\s\S]*?)<\/style>/g).join("");
const eager = all(home, /<img(?![^>]*loading="lazy")[^>]+src="(\/[^"]+)"/g);
const posters = all(home, /poster="(\/[^"]+)"/g);
const behind = all(styles, /url\(["']?(\/[^"')]+)["']?\)/g);
const first = [...new Set([...sheets, ...eager, ...posters, ...behind])];
const weight = Buffer.byteLength(home) + js + first.reduce((sum, path) => sum + size(path), 0);
if (weight > LIMIT.home) fail(`The home page can load ${weight} bytes before you scroll. The limit is ${LIMIT.home}.`);
for (const problem of check(dist)) fail(problem);
console.log(`script ${js} of ${LIMIT.script} bytes, first view at most ${weight} of ${LIMIT.home} bytes`);
process.exit(failed ? 1 : 0);
