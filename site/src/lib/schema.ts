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

export interface Video { file: string; poster: string; name: string; description: string; published: string }

export const FILM: Video = {
  file: "/media/film/kuwai.mp4",
  poster: "/media/film/kuwai.webp",
  name: "A day on kuwai, a Hyprland desktop for Arch Linux",
  description: "An agent asks and is answered from the notch, a picture goes to a phone, a private chat stays private while the screen is shared, and the sun sets. Recorded in a test desktop.",
  published: "2026-12-24T18:28:03+05:30",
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
  }];
}
