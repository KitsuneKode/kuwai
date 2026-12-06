import type { APIRoute } from "astro";
import { loadDocs } from "../../lib/docs";

export const GET: APIRoute = () => {
  const docs = loadDocs();
  const body = docs
    .map((d) => `<!-- /docs/${d.slug}.md -->\n${d.markdown.trim()}\n`)
    .join("\n---\n\n");
  return new Response(body, {
    headers: { "Content-Type": "text/markdown; charset=utf-8" },
  });
};
