import type { APIRoute } from "astro";
import { loadDocs } from "../../lib/docs";

const SITE = "https://kuwai.kitsunekode.in";

export const GET: APIRoute = () => {
  const docs = loadDocs();
  const lines = [
    "# kuwai documentation",
    "",
    "> Complete human- and agent-readable manual for kuwai (Hyprland 0.57 Lua + Quickshell on Arch Linux).",
    "",
    `- Full corpus: ${SITE}/docs/llms-full.txt`,
    `- Search index: ${SITE}/docs/search.json`,
    "",
    "## Pages",
    ...docs.map((d) => `- [${d.title}](${SITE}/docs/${d.slug}.md): ${d.excerpt.slice(0, 120)}`),
    "",
  ];
  return new Response(lines.join("\n"), {
    headers: { "Content-Type": "text/plain; charset=utf-8" },
  });
};
