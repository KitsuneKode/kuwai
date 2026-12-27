import { readdirSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import path from "node:path";
import { createMarkdownProcessor } from "@astrojs/markdown-remark";
import GithubSlugger from "github-slugger";
import { released, upcoming, version } from "./facts";

export interface DocHeading {
  depth: number;
  text: string;
  id: string;
}

export interface DocPage {
  slug: string;
  title: string;
  section: string;
  order: number;
  markdown: string;
  head: string;
  about: string;
  headings: DocHeading[];
}

const MANUAL_DIR = fileURLToPath(new URL("../../../docs/manual", import.meta.url));

const META: Record<string, { section: string; order: number; about: string; head?: string }> = {
  install: { section: "Start here", order: 1, about: "Install kuwai on Arch Linux with Hyprland 0.57 or newer: preview what it changes, check the signature, install it beside the desktop you have, and remove it." },
  "first-ten-minutes": { section: "Start here", order: 2, about: "You’ve logged in to kuwai for the first time. What the black shape at the top is, and which keys to press first." },
  agents: { section: "Start here", order: 3, about: "Connect Claude Code, Codex and 14 other coding agents to kuwai, see which one needs you, and allow or deny a command from any window." },
  keybindings: { section: "Start here", order: 4, head: "Keyboard shortcuts", about: "Every kuwai keyboard shortcut for Hyprland: windows, workspaces, the launcher, capture and panels, and how to change them." },
  "getting-around": { section: "Start here", order: 5, head: "Move between windows and workspaces", about: "Every way to move between windows, workspaces, screens and panels in kuwai, with the keyboard, the mouse or a touchpad." },
  sharing: { section: "When you need to", order: 9, about: "Send a file, a picture or some text from Linux to your phone or someone nearby over your own Wi-Fi, with LocalSend or just a browser." },
  buckets: { section: "When you need to", order: 9.5, about: "Collect links, notes and pictures and choose which ones an agent can read." },
  "second-monitor": { section: "When you need to", order: 10, about: "Plug in a second monitor on Hyprland with kuwai: choose its side, change its scale, and let a bad setting undo itself after 16 seconds." },
  "something-broke": { section: "When you need to", order: 11, about: "The island is gone, the screen is black or something else is wrong with kuwai. Where to start, and the command that finds most problems." },
  "update-or-go-back": { section: "When you need to", order: 12, about: "Update Arch Linux and kuwai separately, and go back when an update doesn’t suit you: undo it, roll back a release, or restore a saved machine." },
  computers: { section: "When you need to", order: 14, head: "Your other computers over SSH", about: "Open your SSH computers in a terminal that comes back after a dropped connection, hear when a long command ends there, and send files to them." },
  uninstall: { section: "When you need to", order: 13, about: "Remove kuwai and put back the files and services it replaced. See what would happen first, and what stays on your computer." },
  island: { section: "Every part in full", order: 20, head: "The island in full", about: "Everything kuwai’s island can show and do: capsules, gestures, usage limits, music, privacy dots, timers, USB drives and hidden apps." },
  notifications: { section: "Every part in full", order: 21, head: "Notifications and Do Not Disturb", about: "Where notifications appear in kuwai, how to reply or dismiss them, what stays private, and how Do Not Disturb and the GitHub and Gmail feeds work." },
  assistant: { section: "Every part in full", order: 22, head: "Local assistant with Ollama", about: "kuwai’s optional assistant talks to models on your own Ollama server. It is off until you turn it on. What it can read, and its limits." },
  looks: { section: "Every part in full", order: 23, head: "Themes, wallpapers and screensavers", about: "Change kuwai’s theme, wallpaper, lock screen and screensaver, switch between light and dark, and let your terminal, editor and apps follow." },
  display: { section: "Every part in full", order: 24, about: "Choose a display preset in kuwai, turn on HDR or 10-bit colour, load a calibration profile and set Night Shift on Hyprland." },
  games: { section: "Every part in full", order: 25, head: "Play games", about: "What kuwai does while a game is in front: the island leaves that screen, ordinary notifications wait, and Super+G opens a small game bar." },
  audio: { section: "Every part in full", order: 26, about: "Switch sound outputs, set the volume of each app, find a DAC that disappeared and give your devices names, with PipeWire in kuwai." },
  "keyboard-lighting": { section: "Every part in full", order: 27, about: "LED colours that match each kuwai theme, for an RGB keyboard you set by hand. kuwai doesn’t control the keyboard itself." },
  settings: { section: "Every part in full", order: 28, head: "Settings and settings.json", about: "Every section of kuwai’s Settings and what it configures, how to change one from a terminal, and where the choices are kept." },
  updates: { section: "Every part in full", order: 29, about: "How kuwai updates Arch, AUR and Flatpak packages, shows what changed in each AUR recipe before it builds, and updates itself from signed releases." },
  doctor: { section: "Every part in full", order: 30, about: "What kuwai doctor checks on your Hyprland desktop, and how to fix missing notifications, broken shortcuts and trouble reaching GitHub." },
  hardware: { section: "Every part in full", order: 34, head: "Your hardware on Arch Linux", about: "Which laptops, graphics cards, Wi-Fi chips and docks kuwai knows problems of, what helps with each, and how to take a change back." },
  boot: { section: "Every part in full", order: 31, head: "Boot splash with Plymouth", about: "Install kuwai’s optional Plymouth boot splash on Arch Linux: what it needs, what it changes in the initramfs, and how to undo it." },
  "system-tune": { section: "Every part in full", order: 32, head: "System tuning for a hybrid laptop", about: "Optional boot, sleep, memory and power settings for an Intel and NVIDIA laptop on Arch Linux, with the reason for each and a way back." },
  security: { section: "Every part in full", order: 33, about: "What kuwai can see, what it keeps, what runs as root, and which windows stay black while you share your screen. No telemetry, no account." },
};

const REPO_BLOB = "https://github.com/KitsuneKode/kuwai/blob/main/";

function manualHref(href: string): string {
  if (/^(?:[a-z]+:|\/|#)/i.test(href)) return href;
  const [target, frag] = href.split("#", 2);
  const anchor = frag ? `#${frag}` : "";
  const sibling = target.replace(/^\.\//, "");
  if (/^[^/]+\.md$/.test(sibling) && sibling !== "README.md") {
    return `/docs/${sibling.replace(/\.md$/, "")}/${anchor}`;
  }
  const repoPath = path.posix.normalize(path.posix.join("docs/manual", target));
  if (repoPath.startsWith("..")) return href;
  return `${REPO_BLOB}${repoPath}${anchor}`;
}

const engine = createMarkdownProcessor({ syntaxHighlight: false, smartypants: false, gfm: true });

export async function renderMarkdown(md: string): Promise<string> {
  const { code } = await (await engine).render(md);
  return code
    .replace(/<a href="([^"]+)"/g, (_, href: string) => {
      const to = manualHref(href);
      return `<a href="${to}"${to.startsWith("http") ? ' rel="noopener"' : ""}`;
    })
    .replace(/<table>/g, '<div class="doc-table-wrap" tabindex="0" role="region" aria-label="Table"><table>')
    .replace(/<\/table>/g, "</table></div>")
    .replace(/<pre>/g, '<pre tabindex="0">');
}

export function loadDocs(): DocPage[] {
  const files = readdirSync(MANUAL_DIR).filter((f) => f.endsWith(".md") && f !== "README.md");
  const pages: DocPage[] = files.map((file) => {
    const slug = file.replace(/\.md$/, "");
    const markdown = readFileSync(path.join(MANUAL_DIR, file), "utf8");
    const headings: DocHeading[] = [];
    let title = slug;
    const slugger = new GithubSlugger();
    for (const line of markdown.replace(/^```[\s\S]*?^```/gm, "").split("\n")) {
      const m = /^(#{1,3})\s+(.+)$/.exec(line.trim());
      if (!m) continue;
      const depth = m[1]!.length;
      const text = m[2]!.replace(/`/g, "").replace(/\[([^\]]+)\]\([^)]+\)/g, "$1").trim();
      const id = slugger.slug(text);
      if (depth === 1 && title === slug) title = text;
      else if (depth >= 2) headings.push({ depth, text, id });
    }
    const meta = META[slug];
    if (!meta) throw new Error(`docs/manual/${file} has no section and description in site/src/lib/docs.ts`);
    return {
      slug,
      title,
      section: meta.section,
      order: meta.order,
      markdown,
      head: meta.head ?? title,
      about: meta.about,
      headings,
    };
  });
  pages.sort((a, b) => a.order - b.order || a.slug.localeCompare(b.slug));
  return pages;
}

export function groupDocs(pages: DocPage[]): Array<{ section: string; items: DocPage[] }> {
  const map = new Map<string, DocPage[]>();
  for (const p of pages) {
    const list = map.get(p.section) || [];
    list.push(p);
    map.set(p.section, list);
  }
  return [...map.entries()].map(([section, items]) => ({ section, items }));
}

export const edition = upcoming.length
  ? `> This describes the version after ${version} (${released}). New or changed since ${version}, and not released yet: ${upcoming.join("; ")}.\n\n`
  : `> This describes kuwai ${version} (${released}).\n\n`;
