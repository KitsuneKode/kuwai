// @ts-check

/**
 * @typedef {{ group: string, text: string }} NoteItem
 * @typedef {{ lead: string, detail: string, text: string }} SplitNote
 * @typedef {{ group: string, icon: string, tone: string, items: SplitNote[] }} NoteGroup
 */

/** @param {unknown} text @param {string} version @param {number} [max] @returns {NoteItem[]} */
export function notesFor(text, version, max = 8) {
  const lines = String(text || "").split("\n");
  const start = lines.findIndex(l => new RegExp("^## " + version.replace(/\./g, "\\.") + "(\\s|$)").test(l));
  if (start < 0) return [];
  /** @type {NoteItem[]} */
  const out = [];
  /** @type {NoteItem | null} */
  let cur = null;
  let group = "";
  /** @param {string} s @returns {string} */
  const plain = s => s.replace(/`([^`]*)`/g, "$1").replace(/\[([^\]]*)\]\([^)]*\)/g, "$1").replace(/\*\*([^*]*)\*\*/g, "$1").trim();
  for (let i = start + 1; i < lines.length; i++) {
    const l = lines[i];
    if (/^## /.test(l)) break;
    const h = l.match(/^### (.*)/);
    if (h) { group = plain(h[1]); cur = null; continue; }
    const b = l.match(/^- (.*)/);
    if (b) { cur = { group, text: plain(b[1]) }; out.push(cur); continue; }
    if (cur && /^\s{2,}\S/.test(l)) cur.text = plain(cur.text + " " + l.trim());
    else if (!l.trim()) cur = null;
  }
  if (out.length <= max) return out;
  const seen = new Map();
  return out.filter(n => {
    const count = (seen.get(n.group) || 0) + 1;
    seen.set(n.group, count);
    return count <= 2;
  }).slice(0, max);
}

/** @param {unknown} group @returns {string} */
export function iconForGroup(group) {
  const g = String(group || "").toLowerCase();
  if (/calling|\bcall\b/.test(g)) return "phone-call";
  if (/\bslow\b/.test(g)) return "gauge";
  if (/saved machine/.test(g)) return "floppy-disk";
  if (/^undo|going back/.test(g)) return "arrow-counter-clockwise";
  if (/notch|island/.test(g)) return "app-window";
  if (/motion|animat|movement/.test(g)) return "sparkle";
  if (/secur|privac|auth/.test(g)) return "shield-check";
  if (/computer/.test(g)) return "desktop-tower";
  if (/sharing|phone/.test(g)) return "device-mobile";
  if (/window|space/.test(g)) return "squares-four";
  if (/sleep|power|idle/.test(g)) return "moon";
  if (/sound|audio/.test(g)) return "speaker-high";
  if (/lock screen/.test(g)) return "lock";
  if (/warning/.test(g)) return "warning";
  if (/launcher|search/.test(g)) return "magnifying-glass";
  if (/install|update|software|package/.test(g)) return "package";
  if (/picture|wallpaper/.test(g)) return "image";
  if (/reply|mail/.test(g)) return "envelope-simple";
  if (/subtitle|film/.test(g)) return "subtitles";
  if (/keyboard/.test(g)) return "keyboard";
  if (/graphics|battery|charging/.test(g)) return "battery-high";
  if (/laptop/.test(g)) return "laptop";
  if (/pulling|drag/.test(g)) return "hand-grabbing";
  if (/faster|lighter|less memory/.test(g)) return "lightning";
  if (/polish|design|theme|look|ui/.test(g)) return "paint-brush";
  if (/welcome|start/.test(g)) return "hand-waving";
  if (/assistant/.test(g)) return "chat-circle-dots";
  if (/agent|voice|dictat/.test(g)) return "robot";
  return "list-bullets";
}

/** @param {unknown} group @returns {string} */
export function toneForGroup(group) {
  const g = String(group || "").toLowerCase();
  if (/secur|privac|auth/.test(g)) return "green";
  if (/install|update|software|package/.test(g)) return "blue";
  if (/polish|design|theme|look|ui/.test(g)) return "purple";
  if (/notch|island|motion|animat|welcome|agent|voice/.test(g)) return "accent";
  return "muted";
}

/** @param {unknown} text @returns {SplitNote} */
export function splitNote(text) {
  const full = String(text || "").trim();
  if (!full) return { lead: "", detail: "", text: "" };
  const colon = full.indexOf(": ");
  if (colon >= 10 && colon <= 64 && full.length - colon - 2 >= 16) {
    const lead = full.slice(0, colon).trim();
    const rest = full.slice(colon + 2).trim();
    const keepLower = /^(kuwai|hypr|pacman|git|bun|[a-z0-9]+[-_/])/.test(rest);
    const detail = keepLower ? rest : rest.charAt(0).toUpperCase() + rest.slice(1);
    return { lead, detail, text: full };
  }
  const dot = full.indexOf(". ");
  if (dot >= 12 && dot <= 88 && full.length - dot - 2 >= 16) {
    return { lead: full.slice(0, dot + 1).trim(), detail: full.slice(dot + 2).trim(), text: full };
  }
  return { lead: full, detail: "", text: full };
}

/** @param {(NoteItem | null | undefined)[] | null | undefined} notes @returns {NoteGroup[]} */
export function groupNotes(notes) {
  const list = Array.isArray(notes) ? notes : [];
  /** @type {Map<string, NoteGroup>} */
  const byName = new Map();
  /** @type {NoteGroup[]} */
  const out = [];
  for (const item of list) {
    if (!item || !String(item.text || "").trim()) continue;
    const group = String(item.group || "").trim() || "Highlights";
    let bucket = byName.get(group);
    if (!bucket) {
      bucket = { group, icon: iconForGroup(group), tone: toneForGroup(group), items: [] };
      byName.set(group, bucket);
      out.push(bucket);
    }
    bucket.items.push(splitNote(item.text));
  }
  return out;
}

/** @param {unknown} seen @param {unknown} version @returns {"" | "first" | "new"} */
export function due(seen, version) {
  if (!version) return "";
  if (!seen) return "first";
  /** @param {unknown} v @returns {number[]} */
  const p = v => String(v).split(".").map(n => parseInt(n, 10) || 0);
  const a = p(version), b = p(seen);
  for (let i = 0; i < Math.max(a.length, b.length); i++) if ((a[i] || 0) !== (b[i] || 0)) return (a[i] || 0) > (b[i] || 0) ? "new" : "";
  return "";
}
