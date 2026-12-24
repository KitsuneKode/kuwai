import { expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { check } from "./check.mjs";

const SITE = "https://kuwai.kitsunekode.in";
const graph = (...more) => JSON.stringify({ "@graph": [{ "@type": "WebPage", name: "A", url: `${SITE}/`, description: "B" }, ...more] });
const page = `<html><head><title>A desktop</title><meta name="description" content="A sentence that is long enough to say what this page is about."><link rel="canonical" href="${SITE}/"><meta property="og:image" content="${SITE}/og.png"><script type="application/ld+json">${graph()}</script></head><body><h1 id="top">Hello</h1><a href="/#top">Up</a><img src="/og.png" alt="" width="1" height="1"></body></html>`;

function problems(html, extra = {}) {
  const dist = mkdtempSync(join(tmpdir(), "site-check-"));
  const files = { "index.html": html, "og.png": "", "sitemap-0.xml": `<loc>${SITE}/</loc>`, ...extra };
  for (const [name, text] of Object.entries(files)) {
    mkdirSync(join(dist, name, ".."), { recursive: true });
    writeFileSync(join(dist, name), text);
  }
  const found = check(dist).join("\n");
  rmSync(dist, { recursive: true });
  return found;
}

test("a whole page has nothing to report", () => expect(problems(page)).toBe(""));

for (const [name, from, to, says] of [
  ["a missing title", "A desktop", "", "no title"],
  ["a missing description", /content="A sentence[^"]*"/, 'content=""', "no description"],
  ["a missing canonical", /<link rel="canonical"[^>]*>/, "", "canonical is"],
  ["a canonical of another page", `href="${SITE}/"`, `href="${SITE}/other/"`, "canonical is"],
  ["no h1", /<h1.*<\/h1>/, '<p id="top"></p>', "0 h1"],
  ["two h1", "<body>", "<body><h1>Again</h1>", "2 h1"],
  ["data that doesn't parse", '{"@graph"', '{"@graph', "doesn't parse"],
  ["a rating", graph(), graph({ "@type": "SoftwareApplication", aggregateRating: {} }), "a rating"],
  ["software without a price", graph(), graph({ "@type": "SoftwareApplication" }), "without offers"],
  ["a question list Google no longer shows", graph(), graph({ "@type": "FAQPage" }), "FAQPage"],
  ["breadcrumbs of one", graph(), graph({ "@type": "BreadcrumbList", itemListElement: [{ position: 1, name: "a", item: "b" }] }), "breadcrumbs"],
  ["a dead link", 'href="/#top"', 'href="/gone/"', "dead link to /gone/"],
  ["a dead link with the whole address", 'href="/#top"', `href="${SITE}/gone/"`, "dead link"],
  ["a dead anchor", 'href="/#top"', 'href="/#gone"', "isn't there"],
  ["a picture without alt text", ' alt=""', "", "without alt"],
  ["a picture without a size", ' width="1"', "", "without a size"],
]) test(`it finds ${name}`, () => {
  const broken = page.replace(from, to);
  expect(broken).not.toBe(page);
  expect(problems(broken)).toContain(says);
});

test("it finds a page the sitemap leaves out, and a film nobody described", () => {
  expect(problems(page, { "sitemap-0.xml": "" })).toContain("leaves out");
  expect(problems(page, { "media/film/kuwai.mp4": "" })).toContain("the film is there");
});
