import type { APIRoute } from "astro";
import { loadDocs } from "../../lib/docs";

export const GET: APIRoute = () => {
  const docs = loadDocs().map((d) => ({
    slug: d.slug,
    title: d.title,
    section: d.section,
    headings: d.headings.map((h) => h.text),
    excerpt: d.excerpt,
  }));
  return new Response(JSON.stringify(docs), {
    headers: { "Content-Type": "application/json; charset=utf-8" },
  });
};
