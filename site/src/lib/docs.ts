import { readdirSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import path from "node:path";
import { createMarkdownProcessor } from "@astrojs/markdown-remark";
import GithubSlugger from "github-slugger";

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
  excerpt: string;
  headings: DocHeading[];
}

const MANUAL_DIR = fileURLToPath(new URL("../../../docs/manual", import.meta.url));

const META: Record<string, { section: string; order: number; title?: string }> = {
  install: { section: "Start here", order: 1 },
  "first-ten-minutes": { section: "Start here", order: 2 },
  agents: { section: "Start here", order: 3 },
  keybindings: { section: "Start here", order: 4 },
  "getting-around": { section: "Start here", order: 5 },
  sharing: { section: "When you need to", order: 9 },
  "second-monitor": { section: "When you need to", order: 10 },
  "something-broke": { section: "When you need to", order: 11 },
  "update-or-go-back": { section: "When you need to", order: 12 },
  computers: { section: "When you need to", order: 14 },
  uninstall: { section: "When you need to", order: 13 },
  island: { section: "Every part in full", order: 20 },
  notifications: { section: "Every part in full", order: 21 },
  assistant: { section: "Every part in full", order: 22 },
  looks: { section: "Every part in full", order: 23 },
  display: { section: "Every part in full", order: 24 },
  games: { section: "Every part in full", order: 25 },
  audio: { section: "Every part in full", order: 26 },
  "keyboard-lighting": { section: "Every part in full", order: 27 },
  settings: { section: "Every part in full", order: 28 },
  updates: { section: "Every part in full", order: 29 },
  doctor: { section: "Every part in full", order: 30 },
  boot: { section: "Every part in full", order: 31 },
  "system-tune": { section: "Every part in full", order: 32 },
  security: { section: "Every part in full", order: 33 },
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
    let title = META[slug]?.title || slug;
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
    const plain = markdown
      .replace(/```[\s\S]*?```/g, " ")
      .replace(/^#+\s+.+$/gm, " ")
      .replace(/\[([^\]]+)\]\([^)]+\)/g, "$1")
      .replace(/[*_`>|]/g, " ")
      .replace(/\s+/g, " ")
      .trim();
    const meta = META[slug] || { section: "Reference", order: 99 };
    return {
      slug,
      title,
      section: meta.section,
      order: meta.order,
      markdown,
      excerpt: plain.slice(0, 180),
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
