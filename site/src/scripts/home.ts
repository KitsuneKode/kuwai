import { again, startAgent } from "./agent";
import { pick, record, say } from "./dom";
import { now, startDay } from "./day";
import { startDrop } from "./drop";
import { contains, hide, isOpen, leave, show, startIsland, tell } from "./island";
import { startLauncher } from "./launcher";
import { startLock } from "./lock";
import { startNotes } from "./notes";
import { startScreens } from "./screens";
import { startWindows } from "./snap";
import { soundOn } from "./sound";
import { playing, startStone } from "./stone";

startIsland();
startNotes();
startLauncher();
startDay((scheme) => {
  tell(scheme === "light" ? "Light, until sunset" : "Dark, until sunrise", scheme === "light" ? "orange" : "purple");
  say(scheme === "light" ? "The page is light." : "The page is dark.");
  record("sun", now(), scheme === "light" ? "You held the sun up" : "You pulled the sun down");
});
startWindows();
startDrop();
startScreens();
startStone();
startLock();
startAgent();

const compare = pick("[data-compare]");
const range = pick<HTMLInputElement>("input", compare);
let shared = false;
range.addEventListener("input", () => {
  compare.style.setProperty("--cut", `${range.value}%`);
  range.setAttribute("aria-valuetext", `Your own view covers ${range.value} percent`);
  if (shared) return;
  shared = true;
  tell("Sharing. Messages held", "red", 3200);
  record("share", now(), "You shared a screen and kept a secret");
});

const desk = pick("#desk");
new IntersectionObserver(([entry]) => {
  leave(!entry.isIntersecting);
  if (!entry.isIntersecting && isOpen("agents") && !contains(document.activeElement)) hide();
}, { rootMargin: "-45% 0px 0px" }).observe(desk);

pick("[data-again]").addEventListener("click", (e) => {
  e.stopPropagation();
  again();
  hide();
  scrollTo({ top: 0 });
  setTimeout(() => show("agents", { focus: false }), 500);
});
const sound = pick("[data-sound]");
sound.addEventListener("click", () => {
  const on = sound.getAttribute("aria-checked") !== "true";
  sound.setAttribute("aria-checked", String(on));
  soundOn(on);
});

document.addEventListener("click", (e) => {
  const target = e.target as Element;
  const from = target.closest<HTMLElement>("[data-open], [data-close]");
  if (from?.dataset.open) show(from.dataset.open, { key: e.detail === 0 });
  else if (from) hide(e.detail === 0);
  else if (isOpen() && !contains(target)) hide();
});

const keys: Record<string, string> = { a: "launcher", g: "agents", n: "notes", c: "controls" };
document.addEventListener("keydown", (e) => {
  if (playing()) return;
  if (e.key === "Escape") return hide(true);
  if (e.key.toLowerCase() === "k" && (e.ctrlKey || e.metaKey) && !e.altKey && !e.shiftKey) {
    e.preventDefault();
    return show("launcher", { key: true });
  }
  if (e.ctrlKey || e.metaKey || e.altKey || (e.target as Element).matches("input, textarea")) return;
  const here = desk.contains(document.activeElement) || contains(document.activeElement);
  const panel = keys[e.key.toLowerCase()];
  if (here && panel) {
    e.preventDefault();
    show(panel, { key: true });
  }
});
desk.tabIndex = -1;
