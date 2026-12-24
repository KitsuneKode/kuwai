import { readFileSync } from "node:fs";
import { defineConfig } from "astro/config";
import sitemap from "@astrojs/sitemap";

const site = "https://kuwai.kitsunekode.in";
const dated = (url) => /"dateModified":"([^"]+)"/.exec(readFileSync(new URL(`./dist${new URL(url).pathname}index.html`, import.meta.url), "utf8"))?.[1];

export default defineConfig({
  build: { inlineStylesheets: "always" },
  site,
  output: "static",
  compressHTML: true,
  integrations: [
    sitemap({
      serialize(item) {
        const lastmod = dated(item.url);
        return lastmod ? { ...item, lastmod } : item;
      },
    }),
  ],
});
