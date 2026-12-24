import type { APIRoute } from "astro";
import { loadDocs } from "../../lib/docs";
import { SITE } from "../../lib/schema";

export const GET: APIRoute = () => {
  const docs = loadDocs();
  const lines = [
    "# kuwai documentation",
    "",
    "> The manual of kuwai, a free Hyprland desktop for Arch Linux, one Markdown file per page.",
    "",
    `- All pages in one file: ${SITE}/docs/llms-full.txt`,
    `- Search index: ${SITE}/docs/search.json`,
    "",
    "## Pages",
    ...docs.map((d) => `- [${d.title}](${SITE}/docs/${d.slug}.md): ${d.about}`),
    "",
  ];
  return new Response(lines.join("\n"), {
    headers: { "Content-Type": "text/plain; charset=utf-8" },
  });
};
