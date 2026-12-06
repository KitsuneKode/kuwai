import type { APIRoute } from "astro";
import { loadDocs } from "../../lib/docs";

export function getStaticPaths() {
  return loadDocs().map((doc) => ({ params: { slug: doc.slug }, props: { markdown: doc.markdown } }));
}

export const GET: APIRoute = ({ props }) =>
  new Response(String(props.markdown || ""), {
    headers: { "Content-Type": "text/markdown; charset=utf-8" },
  });
