import { createRequire } from "node:module";
const [base = "http://127.0.0.1:4321", out = "public"] = process.argv.slice(2);
const { chromium } = createRequire(process.env.PLAYWRIGHT ?? import.meta.url)("playwright-core");
const browser = await chromium.launch({ executablePath: process.env.CHROMIUM, args: ["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"] });
const page = await browser.newPage({ viewport: { width: 1200, height: 630 }, colorScheme: "light" });
const look = `
  .desk-bar, .hero .actions, .demo-line, .c-find, .c-install, .toasts, .say .actions, .say .small { display: none !important; }
  .island { zoom: 1.7; } .scene { min-height: 630px !important; padding: 64px 64px 52px !important; }
  .hero h1, .say h2 { font-size: 104px !important; max-width: 11.5ch !important; } .hero-lead, .say p { font-size: 30px !important; max-width: 30ch !important; }
  .category { font-size: 26px !important; } .win-term { display: none !important; } .s-ask { grid-template-columns: 1fr !important; }`;
const cards = {
  "og-image": { scene: "desk", css: ".hero-lead { display: none; }" },
  "og-changelog": { scene: "computers", title: "kuwai 0.4.0", text: "Lose the Wi-Fi and keep your place on your other computer. Share your screen without your messages.", css: ".s-computers { grid-template-columns: 1.05fr .95fr !important; align-items: center !important; } .say .small, .tether .btn { display: none !important; } .say h2 { max-width: none !important; font-size: 92px !important; } .say p { max-width: 24ch !important; } .tether { zoom: 1.25; } .w-here .term { min-height: 5em !important; }" },
  "og-install": { scene: "install", title: "See what would change first.", text: "Install kuwai one step at a time, with a way back after each.", css: ".s-install { grid-template-columns: 1fr !important; } .w-install { display: none !important; } .say { max-width: none !important; } .say p { max-width: 44ch !important; }" },
  "og-free": { scene: "sponsor", title: "Why is it free?", text: "So you can fix the one thing about your desktop that bothers you every morning.", css: ".s-sponsor { grid-template-columns: 1fr !important; } .w-coffee { display: none !important; } .say { max-width: none !important; } .say h2 { max-width: none !important; } .say p { max-width: 40ch !important; }" },
};
for (const [name, card] of Object.entries(cards)) {
  await page.goto(`${base}/?sky`, { waitUntil: "load" });
  await page.addStyleTag({ content: look + (card.css ?? "") });
  await page.evaluate(({ scene, title, text }) => {
    const el = document.getElementById(scene);
    if (title) el.querySelector("h2").textContent = title;
    if (text) {
      const [first, ...rest] = el.querySelectorAll(".say p");
      first.textContent = text;
      for (const p of rest) p.remove();
    }
    scrollTo({ top: el.getBoundingClientRect().top + scrollY, behavior: "instant" });
  }, card);
  await page.mouse.move(600, 500);
  await page.waitForTimeout(2600);
  if (card.open) await page.evaluate((name) => { const b = document.querySelector(".rest"); b.dataset.open = name; b.click(); document.activeElement.blur(); }, card.open);
  await page.waitForTimeout(1200);
  await page.screenshot({ path: `${out}/${name}.png` });
}
await browser.close();
