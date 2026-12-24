// @ts-check

/** @param {string} line @returns {string[]} */
export function nmFields(line) {
  /** @type {string[]} */
  const out = [];
  let cur = "";
  for (let i = 0; i < line.length; i++) {
    const c = line[i];
    if (c === "\\" && i + 1 < line.length) { cur += line[++i]; continue; }
    if (c === ":") { out.push(cur); cur = ""; continue; }
    cur += c;
  }
  out.push(cur);
  return out;
}

/** @param {unknown} text @returns {{ name: string, uuid: string, kind: "WireGuard" | "VPN", active: boolean }[]} */
export function vpns(text) {
  return String(text || "").split("\n").filter(l => l.trim()).map(nmFields)
    .filter(f => f.length >= 4 && (f[2] === "vpn" || f[2] === "wireguard"))
    .map(f => ({ name: f[0], uuid: f[1], kind: f[2] === "wireguard" ? "WireGuard" : "VPN", active: f[3] === "yes" }));
}

/** @param {unknown} text @returns {{ name: string, state: string, default: boolean }[]} */
export function printers(text) {
  /** @type {{ name: string, state: string }[]} */
  const list = [];
  let def = "";
  for (const l of String(text || "").split("\n")) {
    const p = l.match(/^printer (\S+) (?:is (idle|printing)|disabled)/);
    if (p) list.push({ name: p[1], state: p[2] || "disabled" });
    const d = l.match(/^system default destination: (\S+)/);
    if (d) def = d[1];
  }
  return list.map(p => Object.assign(p, { default: p.name === def }));
}

/** @param {unknown} text @returns {{ id: string, printer: string, user: string, bytes: number }[]} */
export function jobs(text) {
  return String(text || "").split("\n")
    .map(l => l.match(/^(\S+-\d+)\s+(\S+)\s+(\d+)/))
    .filter(/** @type {(m: RegExpMatchArray | null) => m is RegExpMatchArray} */ (m => !!m))
    .map(m => ({ id: m[1], printer: m[1].replace(/-\d+$/, ""), user: m[2], bytes: Number(m[3]) }));
}

/** @param {unknown} text @returns {{ network: string, state: string }} */
export function iwdStation(text) {
  const t = String(text || "");
  const net = t.match(/Connected network\s+(.+?)\s*$/m);
  const state = t.match(/^\s*State\s+(\S+)/m);
  return { network: net ? net[1] : "", state: state ? state[1] : "" };
}

/** @typedef {"full" | "limited" | "portal" | "none"} Reach */

/** @type {Record<Reach, { glyph: string, label: string, tone: "green" | "orange" | "red", ms: number }>} */
const NEWS = {
  full: { glyph: "wifi-high", label: "Back online", tone: "green", ms: 2200 },
  limited: { glyph: "wifi-slash", label: "Connected, no internet", tone: "orange", ms: 4000 },
  portal: { glyph: "wifi-high", label: "Wi-Fi needs a sign-in", tone: "orange", ms: 4000 },
  none: { glyph: "wifi-slash", label: "Offline", tone: "red", ms: 4000 },
};

/** @param {Reach} was @param {Reach} now */
export function news(was, now) { return was === now ? null : NEWS[now]; }

/** @param {Reach} reach */
export function trouble(reach) { return reach === "limited" ? "no internet" : reach === "portal" ? "needs a sign-in" : ""; }

/** @param {string} reach @param {boolean} auto @returns {{ title: string, detail: string } | null} */
export function cutOff(reach, auto) {
  const detail = auto ? "Checks again by itself when you’re back online" : "Check again when you’re back online";
  if (reach === "none") return { title: "You’re offline", detail };
  if (reach === "limited") return { title: "No internet on this network", detail };
  return reach === "portal" ? { title: "Wi-Fi needs a sign-in", detail } : null;
}

/** @param {string} reach @param {string} time @returns {string} */
export function agedLine(reach, time) {
  const off = cutOff(reach, true);
  return off ? off.title + " · from " + time : "From " + time;
}
