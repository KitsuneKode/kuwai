import { defineConfig } from "astro/config";
import sitemap from "@astrojs/sitemap";

export default defineConfig({
  build: { inlineStylesheets: "always" },
  site: "https://kuwai.kitsunekode.in",
  output: "static",
  compressHTML: true,
  integrations: [sitemap()]
});
