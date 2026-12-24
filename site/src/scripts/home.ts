import { startAgent } from "./agent";
import { all, pick, root } from "./dom";
import { startDay } from "./day";
import { startDrop } from "./drop";
import { contains, hide, isOpen, show, startIsland } from "./island";
import { startJump } from "./jump";
import { startLauncher } from "./launcher";
import { startFilm } from "./film";
import { startComputers } from "./computers";
import { startNotes } from "./notes";
import { startScreens } from "./screens";
import { startWindows } from "./snap";
import { soundOn } from "./sound";
import { playing, startStone } from "./stone";

function near(where: string, act: () => void) {
  const eye = new IntersectionObserver(([entry]) => {
    if (!entry.isIntersecting) return;
    eye.disconnect();
    act();
  }, { rootMargin: "60% 0px" });
  eye.observe(pick(where));
}

startIsland();
startNotes();
startLauncher();
startAgent();
startDay();
near("#jump", () => {
  startWindows();
  startJump();
});
startDrop();
near("#screens", startScreens);
near("#computers", startComputers);
startStone();
startFilm();

const compare = pick("[data-compare]");
pick<HTMLInputElement>("input", compare).addEventListener("input", (e) => {
  compare.style.setProperty("--cut", `${(e.target as HTMLInputElement).value}%`);
});

for (const b of all<HTMLButtonElement>("[data-share]")) {
  const url = b.dataset.share!;
  const label = b.textContent;
  b.hidden = !navigator.share && !navigator.clipboard;
  b.addEventListener("click", async () => {
    try {
      if (matchMedia("(pointer: coarse)").matches && navigator.share) return await navigator.share({ title: document.title, url });
      await navigator.clipboard.writeText(url);
      b.textContent = "Link copied";
      setTimeout(() => (b.textContent = label), 2200);
    } catch {}
  });
}

const sound = pick("[data-sound]");
sound.addEventListener("click", () => {
  const on = sound.getAttribute("aria-checked") !== "true";
  sound.setAttribute("aria-checked", String(on));
  soundOn(on);
});

document.addEventListener("click", (e) => {
  if ((e.target as Element).closest("a[href^='#']")) root.classList.add("all");
}, true);

document.addEventListener("click", (e) => {
  const target = e.target as Element;
  const from = target.closest<HTMLElement>("button[data-open], [data-close]");
  if (from?.dataset.open) show(from.dataset.open, { key: e.detail === 0 });
  else if (from) hide(e.detail === 0);
  else if (isOpen() && !contains(target)) hide();
});

const desk = pick("#desk");
desk.tabIndex = -1;
const keys: Record<string, string> = { a: "launcher", g: "agents", n: "notes", c: "controls" };
document.addEventListener("keydown", (e) => {
  if (playing()) return;
  if (e.key === "Escape") return hide(true);
  if (e.key.toLowerCase() === "k" && (e.ctrlKey || e.metaKey) && !e.altKey && !e.shiftKey) {
    e.preventDefault();
    return show("launcher", { key: true });
  }
  if (e.ctrlKey || e.metaKey || e.altKey || (e.target as Element).matches("input, textarea")) return;
  const panel = keys[e.key.toLowerCase()];
  if (panel && (desk.contains(document.activeElement) || contains(document.activeElement))) {
    e.preventDefault();
    show(panel, { key: true });
  }
});
