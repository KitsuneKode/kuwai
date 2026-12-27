import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { released, repo, version } from "./facts";
import { REPO } from "./install";

export const SITE = "https://kuwai.kitsunekode.in";
export const abs = (path: string) => new URL(path, SITE).toString();

export interface Crumb { name: string; path: string }

const author = { "@type": "Person", name: "KitsuneKode", url: "https://github.com/KitsuneKode" };

export const software = () => ({
  "@type": "SoftwareApplication",
  "@id": `${SITE}/#software`,
  name: "kuwai",
  description: "A free Hyprland desktop for Arch Linux, built with Quickshell. A notch at the top of the screen shows what needs you, and lets you answer coding agents from any window.",
  applicationCategory: "DesktopEnhancementApplication",
  operatingSystem: "Arch Linux",
  softwareRequirements: "Hyprland 0.57 or newer, systemd, Git, Python, GnuPG",
  softwareVersion: version,
  dateModified: released,
  license: "https://www.gnu.org/licenses/gpl-3.0.html",
  isAccessibleForFree: true,
  offers: { "@type": "Offer", price: 0, priceCurrency: "USD" },
  url: `${SITE}/`,
  downloadUrl: `${REPO}/releases`,
  releaseNotes: `${SITE}/changelog/`,
  softwareHelp: { "@type": "CreativeWork", url: `${SITE}/docs/` },
  screenshot: `${SITE}/og-image.jpg`,
  sameAs: REPO,
  author,
});

export const breadcrumbs = (crumbs: Crumb[]) => ({
  "@type": "BreadcrumbList",
  itemListElement: [{ name: "kuwai", path: "/" }, ...crumbs].map((c, i) => ({ "@type": "ListItem", position: i + 1, name: c.name, item: abs(c.path) })),
});

function seconds(file: string): number {
  const bytes = readFileSync(file);
  const at = bytes.indexOf("mvhd") + 4;
  if (at < 4) throw new Error(`${file} has no length`);
  const long = bytes[at] === 1;
  const scale = bytes.readUInt32BE(at + (long ? 20 : 12));
  return (long ? Number(bytes.readBigUInt64BE(at + 24)) : bytes.readUInt32BE(at + 16)) / scale;
}

export interface Video { file: string; poster: string; name: string; description: string; published: string; transcript?: string[] }

export const FILM: Video = {
  file: "/media/film/kuwai.mp4",
  poster: "/media/film/kuwai.webp",
  name: "A day on kuwai, a Hyprland desktop for Arch Linux",
  description: "A small fox greets your pointer at the notch. You answer your agent there, change every colour with one click, get your windows back after a restart, and put scattered windows in order with one shortcut. Recorded in a test desktop.",
  published: "2026-12-25T12:00:00+05:30",
  transcript: [
    "09:41. The pointer glides up to the notch and a small black fox drops out beside it. A click, and the notch opens. An agent wants to delete a build folder and build again. You hold the button to allow it. Answer from the notch.",
    "10:20. One click on Apply, and the picture, the windows and the code change colour together. One click. New colours.",
    "12:02. All windows are gone. A card offers your last session, and they return to their places. Restart. Everything comes back.",
    "16:21. You drag a picture to the notch and drop it on My phone. The phone shows it. The first time, kuwai asks if you trust the network; the film leaves that step out.",
    "17:11. A plan and a note about a surprise party in a chat app, side by side. You share your screen. Your screen moves aside, and the copy that others get comes in next to it. There, the chat app and the notch are black. What you see. What they see. This capture covers listed apps. Browser tabs and direct GPU recordings are outside the rule.",
    "17:45. The code lies half off the screen, and a page covers the rest of it. One shortcut puts them side by side. Windows everywhere? One shortcut.",
    "23:12. The screen locks: the moon over still water.",
    "09:41, the next morning. The fox opens nine tails, as it does when a long job is done. Then it watches your pointer. kuwai. Free, for Arch Linux. kuwai.kitsunekode.in",
  ],
};

export function video(v: Video) {
  const [file, poster] = [v.file, v.poster].map((path) => repo(join("site/public", path)));
  if (!v.published || !existsSync(file) || !existsSync(poster)) return [];
  return [{
    "@type": "VideoObject",
    "@id": `${abs(v.file)}#video`,
    name: v.name,
    description: v.description,
    thumbnailUrl: abs(v.poster),
    uploadDate: v.published,
    duration: `PT${Math.round(seconds(file))}S`,
    contentUrl: abs(v.file),
    creator: author,
    ...(v.transcript && { transcript: v.transcript.join(" ") }),
  }];
}
