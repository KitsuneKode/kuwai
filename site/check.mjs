import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

const SITE = "https://kuwai.kitsunekode.in";
const REQUIRED = {
  WebSite: ["name", "url"],
  WebPage: ["name", "url", "description"],
  SoftwareApplication: ["name", "offers", "operatingSystem", "applicationCategory", "softwareVersion"],
  BreadcrumbList: ["itemListElement"],
  VideoObject: ["name", "description", "thumbnailUrl", "uploadDate", "contentUrl", "duration"],
};
const plain = (text) => text.replace(/<[^>]+>/g, "").replace(/&#38;|&amp;/g, "&").replace(/&#39;/g, "'").replace(/\s+/g, " ").trim();
const all = (text, pattern) => [...text.matchAll(pattern)].map((m) => m[1]);
const one = (text, pattern) => pattern.exec(text)?.[1] ?? "";

export function check(dist) {
  const problems = [];
  const files = readdirSync(dist, { recursive: true }).map(String).filter((f) => f.endsWith(".html")).sort();
  const html = new Map(files.map((f) => [f, readFileSync(join(dist, f), "utf8")]));
  const ids = new Map([...html].map(([f, text]) => [f, new Set(all(text, /\sid="([^"]+)"/g))]));
  const seen = { title: new Map(), description: new Map() };
  const indexed = [];
  const served = (url) => {
    const path = decodeURIComponent(url.split(/[?#]/)[0]);
    const file = path.endsWith("/") ? `${path}index.html` : path;
    return existsSync(join(dist, file)) ? file.slice(1) : null;
  };

  for (const [file, text] of html) {
    const say = (why) => problems.push(`${file}: ${why}`);
    const open = !/<meta name="robots" content="noindex/.test(text);
    const url = `${SITE}/${file.replace(/index\.html$/, "")}`;
    const title = plain(one(text, /<title>([\s\S]*?)<\/title>/));
    const description = plain(one(text, /<meta name="description" content="([^"]*)"/));
    const h1 = all(text, /<h1[^>]*>([\s\S]*?)<\/h1>/g).map(plain);

    if (!title) say("no title");
    if (!description) say("no description");
    if (h1.length !== 1 || !h1[0]) say(`${h1.length} h1 headings with text, expected one`);
    if (open) {
      indexed.push(url);
      if (title.length > 70) say(`the title is ${title.length} letters, more than 70`);
      if (description.length < 50 || description.length > 170) say(`the description is ${description.length} letters, expected 50 to 170`);
      for (const [what, value] of [["title", title], ["description", description]]) {
        if (seen[what].has(value)) say(`the same ${what} as ${seen[what].get(value)}`);
        seen[what].set(value, file);
      }
      const canonical = one(text, /<link rel="canonical" href="([^"]*)"/);
      if (canonical !== url) say(`canonical is "${canonical}", expected ${url}`);
      const picture = one(text, /<meta property="og:image" content="([^"]*)"/);
      if (!picture.startsWith(SITE) || !served(picture.slice(SITE.length))) say(`the sharing picture "${picture}" is missing`);
      data(text, say);
    }

    for (const tag of text.match(/<img\b[^>]*>/g) ?? []) {
      if (!/\salt[\s=>]/.test(tag)) say(`a picture without alt text: ${tag.slice(0, 90)}`);
      if (!/\swidth=/.test(tag) || !/\sheight=/.test(tag)) say(`a picture without a size: ${tag.slice(0, 90)}`);
    }
    for (const link of new Set(all(text, /<(?:a|link|img|video|source)\b[^>]*?\s(?:href|src|poster)="([^"]+)"/g))) {
      const local = link.startsWith(SITE) ? link.slice(SITE.length) || "/" : link;
      if (!/^(\/(?!\/)|#)/.test(local)) continue;
      const target = local.startsWith("#") ? file : served(local);
      const anchor = decodeURIComponent(local.split("#")[1] ?? "");
      if (!target) say(`a dead link to ${link}`);
      else if (anchor && ids.has(target) && !ids.get(target).has(anchor)) say(`a link to a part that isn't there: ${link}`);
    }
  }

  const maps = readdirSync(dist).filter((f) => /^sitemap-\d+\.xml$/.test(f)).map((f) => readFileSync(join(dist, f), "utf8")).join("");
  const listed = new Set(all(maps, /<loc>([^<]+)<\/loc>/g));
  for (const url of indexed) if (!listed.delete(url)) problems.push(`the sitemap leaves out ${url}`);
  for (const url of listed) problems.push(`the sitemap lists ${url}, which isn't an open page`);
  if (existsSync(join(dist, "media/film/kuwai.mp4")) && !html.get("index.html")?.includes('"VideoObject"')) problems.push("the film is there, but the home page doesn't describe it. Give FILM in src/lib/schema.ts the day it was published, and check its poster");
  return problems;
}

function data(text, say) {
  const blocks = all(text, /<script type="application\/ld\+json">([\s\S]*?)<\/script>/g);
  if (blocks.length !== 1) return say(`${blocks.length} blocks of structured data, expected one`);
  let graph;
  try {
    graph = JSON.parse(blocks[0])["@graph"];
  } catch (error) {
    return say(`structured data that doesn't parse: ${error.message}`);
  }
  if (!Array.isArray(graph) || !graph.some((thing) => thing["@type"] === "WebPage")) return say("structured data without the page itself");
  for (const thing of graph) {
    const required = REQUIRED[thing["@type"]];
    if (!required) say(`structured data of a kind the check doesn't know: ${thing["@type"]}`);
    for (const name of required ?? []) if (thing[name] === undefined || thing[name] === "") say(`${thing["@type"]} without ${name}`);
    if (thing.aggregateRating || thing.review) say("a rating. Nobody has rated kuwai on this site");
    if (thing["@type"] === "BreadcrumbList" && (thing.itemListElement.length < 2 || thing.itemListElement.some((c, i) => c.position !== i + 1 || !c.name || !c.item))) say("breadcrumbs with a gap");
  }
}

if (import.meta.main) {
  const problems = check(join(import.meta.dirname, "dist"));
  for (const problem of problems) console.log(`::error::${problem}`);
  console.log(problems.length ? `${problems.length} problems` : "every page can be found, read and followed");
  process.exit(problems.length ? 1 : 0);
}
