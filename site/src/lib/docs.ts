import { readdirSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import path from "node:path";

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
  install: { section: "Getting started", order: 1 },
  "getting-around": { section: "Getting started", order: 2 },
  keybindings: { section: "Getting started", order: 3 },
  island: { section: "Core surfaces", order: 10 },
  notifications: { section: "Core surfaces", order: 11 },
  assistant: { section: "Core surfaces", order: 12 },
  looks: { section: "Appearance & hardware", order: 20 },
  display: { section: "Appearance & hardware", order: 21 },
  audio: { section: "Appearance & hardware", order: 22 },
  "keyboard-lighting": { section: "Appearance & hardware", order: 23 },
  settings: { section: "System & security", order: 30 },
  updates: { section: "System & security", order: 31 },
  doctor: { section: "System & security", order: 32 },
  boot: { section: "System & security", order: 33 },
  "system-tune": { section: "System & security", order: 34 },
  security: { section: "System & security", order: 35 },
};

export function slugify(text: string): string {
  return text
    .toLowerCase()
    .replace(/[`*_~[\]()]/g, "")
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");
}

function escapeHtml(s: string): string {
  return s
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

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

function inlineMd(raw: string): string {
  let s = escapeHtml(raw);
  s = s.replace(/`([^`]+)`/g, "<code>$1</code>");
  s = s.replace(/\[([^\]]+)\]\(([^)]+)\)/g, (_, label: string, href: string) => {
    const cleanHref = manualHref(href);
    const ext = /^https?:\/\//.test(cleanHref) ? ' target="_blank" rel="noopener noreferrer"' : "";
    return `<a href="${cleanHref}"${ext}>${label}</a>`;
  });
  s = s.replace(/\*\*([^*]+)\*\*/g, "<strong>$1</strong>");
  s = s.replace(/(^|[^*])\*([^*]+)\*/g, "$1<em>$2</em>");
  return s;
}

export function renderMarkdown(md: string): string {
  const lines = md.replace(/\r\n/g, "\n").split("\n");
  const out: string[] = [];
  let inCode = false;
  let codeLang = "";
  let codeLines: string[] = [];
  let listTag: "ul" | "ol" | null = null;
  let inTable = false;
  let tableRows: string[][] = [];

  const flushList = () => {
    if (listTag) {
      out.push(`</${listTag}>`);
      listTag = null;
    }
  };
  const flushTable = () => {
    if (!inTable || tableRows.length === 0) return;
    const head = tableRows[0]!;
    const body = tableRows.slice(2);
    out.push('<div class="doc-table-wrap" tabindex="0"><table><thead><tr>');
    for (const c of head) out.push(`<th>${inlineMd(c)}</th>`);
    out.push("</tr></thead><tbody>");
    for (const r of body) {
      out.push("<tr>");
      for (const c of r) out.push(`<td>${inlineMd(c)}</td>`);
      out.push("</tr>");
    }
    out.push("</tbody></table></div>");
    inTable = false;
    tableRows = [];
  };

  for (const line of lines) {
    if (line.startsWith("```")) {
      flushList();
      flushTable();
      if (!inCode) {
        inCode = true;
        codeLang = line.slice(3).trim();
        codeLines = [];
      } else {
        out.push(`<pre><code class="lang-${escapeHtml(codeLang || "text")}">${escapeHtml(codeLines.join("\n"))}</code></pre>`);
        inCode = false;
        codeLang = "";
      }
      continue;
    }
    if (inCode) {
      codeLines.push(line);
      continue;
    }
    const trim = line.trim();
    if (trim === "") {
      flushList();
      flushTable();
      continue;
    }
    if (trim.startsWith("|") && trim.endsWith("|")) {
      flushList();
      inTable = true;
      tableRows.push(trim.slice(1, -1).split("|").map((c) => c.trim()));
      continue;
    }
    flushTable();
    const hm = /^(#{1,4})\s+(.+)$/.exec(trim);
    if (hm) {
      flushList();
      const depth = hm[1]!.length;
      const text = hm[2]!.trim();
      const id = slugify(text);
      out.push(`<h${depth} id="${id}">${inlineMd(text)}</h${depth}>`);
      continue;
    }
    if (/^[-*]\s+/.test(trim)) {
      if (listTag !== "ul") {
        flushList();
        out.push("<ul>");
        listTag = "ul";
      }
      out.push(`<li>${inlineMd(trim.replace(/^[-*]\s+/, ""))}</li>`);
      continue;
    }
    if (/^\d+\.\s+/.test(trim)) {
      if (listTag !== "ol") {
        flushList();
        out.push("<ol>");
        listTag = "ol";
      }
      out.push(`<li>${inlineMd(trim.replace(/^\d+\.\s+/, ""))}</li>`);
      continue;
    }
    flushList();
    if (trim.startsWith("> ")) {
      out.push(`<blockquote><p>${inlineMd(trim.slice(2))}</p></blockquote>`);
    } else {
      out.push(`<p>${inlineMd(trim)}</p>`);
    }
  }
  flushList();
  flushTable();
  return out.join("\n");
}

export function loadDocs(): DocPage[] {
  const files = readdirSync(MANUAL_DIR).filter((f) => f.endsWith(".md") && f !== "README.md");
  const pages: DocPage[] = files.map((file) => {
    const slug = file.replace(/\.md$/, "");
    const markdown = readFileSync(path.join(MANUAL_DIR, file), "utf8");
    const headings: DocHeading[] = [];
    let title = META[slug]?.title || slug;
    for (const line of markdown.split("\n")) {
      const m = /^(#{1,3})\s+(.+)$/.exec(line.trim());
      if (!m) continue;
      const depth = m[1]!.length;
      const text = m[2]!.replace(/`/g, "").trim();
      if (depth === 1 && title === slug) title = text;
      else if (depth >= 2) headings.push({ depth, text, id: slugify(text) });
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
