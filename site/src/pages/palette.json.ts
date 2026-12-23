import type { APIRoute } from "astro";
import { loadDocs } from "../lib/docs";

export const GET: APIRoute = () => {
  const rows = loadDocs().flatMap((page) => [
    [page.title, "Manual", `/docs/${page.slug}/`],
    ...page.headings.filter((h) => h.depth === 2).map((h) => [h.text, page.title, `/docs/${page.slug}/#${h.id}`]),
  ]);
  return new Response(JSON.stringify(rows), { headers: { "Content-Type": "application/json; charset=utf-8" } });
};
