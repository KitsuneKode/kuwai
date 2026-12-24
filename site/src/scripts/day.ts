import { altitude, gradient, lightness, tall } from "../lib/sky";
import { hours, type Scene } from "../lib/story";
import { all, clamp, pick, root } from "./dom";
import { Sky } from "./sky";
import { enter, hide, isOpen, contains } from "./island";
import { loop, Spring, still } from "./spring";

export type Look = "auto" | "light" | "dark";
type Part = { el: HTMLElement; name: Scene; hour: number; top: number; height: number };

const parts: Part[] = all("[data-scene]").map((el) => ({ el, name: el.dataset.scene as Scene, hour: hours[el.dataset.scene as Scene], top: 0, height: 1 }));
const part = (name: Scene) => parts.find((p) => p.name === name)!;
const clock = pick<HTMLTimeElement>("[data-clock]");
const sea = pick<HTMLCanvasElement>("[data-sea]");
export const sky = new Sky(sea);

const hour = new Spring(hours.ask, 0.002);
const dim = new Spring(0, 0.004);
let lifting = false;
let last = hours.ask as number;
let minute = "";
let at = "";
let look: Look = "auto";
let vh = innerHeight;
let top = 0;

const time = (h: number) => {
  const m = Math.round((((h % 24) + 24) % 24) * 60) % 1440;
  return `${String(Math.floor(m / 60)).padStart(2, "0")}:${String(m % 60).padStart(2, "0")}`;
};
const current = () => {
  const middle = top + vh / 2;
  return parts.find((p) => middle < p.top + p.height)?.name;
};

function measure() {
  vh = innerHeight;
  top = scrollY;
  for (const p of parts) {
    const r = p.el.getBoundingClientRect();
    p.top = r.top + top;
    p.height = r.height;
  }
}

function wanted(): number {
  const middle = top + vh / 2;
  const stops: [number, number][] = parts.flatMap((p) => [[p.top + p.height * 0.28, p.hour - 0.12], [p.top + p.height * 0.72, p.hour + 0.12]]);
  stops[0][1] = parts[0].hour;
  if (middle <= stops[0][0]) return stops[0][1];
  for (let i = 1; i < stops.length; i++) {
    const [y, h] = stops[i];
    if (middle > y) continue;
    const [y0, h0] = stops[i - 1];
    const t = clamp((middle - y0) / (y - y0));
    return h0 + (h - h0) * (i % 2 ? t : t * t * (3 - 2 * t));
  }
  return stops[stops.length - 1][1];
}

function paint(force = false) {
  const h = hour.value;
  const light = lightness(h, dim.value) > 0.46;
  if (light !== root.hasAttribute("data-noon")) root.toggleAttribute("data-noon", light);
  const scheme = look === "auto" ? (altitude(h) > 0 ? "light" : "dark") : look;
  if (root.dataset.scheme !== scheme) root.dataset.scheme = scheme;
  const words = time(h);
  const here = current();
  if (here && here !== at) {
    at = here;
    enter(here);
    if (isOpen() && !contains(document.activeElement)) hide();
  }
  if (words !== minute || force) {
    minute = words;
    clock.textContent = words;
    if (!sky.ok && here) part(here).el.style.setProperty(dim.value > 0.5 ? "--sky-dim" : "--sky", tall(h, dim.value));
    if (here === "screens") part("screens").el.style.setProperty("--sky-now", gradient(h, dim.value));
  }
  const bottom = parts[parts.length - 1];
  const ground = top > bottom.top + bottom.height;
  if (ground !== root.hasAttribute("data-ground")) root.toggleAttribute("data-ground", ground);
  sky.hidden = ground;
  sky.set({ hour: h, dim: dim.value }, Math.abs(h - last) * 1.6);
  last = h;
}

const run = loop((dt) => {
  top = scrollY;
  hour.target = wanted();
  const a = hour.step(dt, lifting ? "sun" : "slow");
  const b = dim.step(dt, "slow");
  paint();
  if (a) lifting = false;
  return a && b;
});

export function rise(to: number) {
  part("ask").hour = to;
  lifting = true;
  run();
}

export function setLook(to: Look, keep = true) {
  look = to;
  dim.target = to === "dark" ? 1 : 0;
  root.toggleAttribute("data-dim", to === "dark");
  for (const b of all("[data-look]")) {
    const on = b.dataset.look === to;
    b.setAttribute("aria-checked", String(on));
    b.tabIndex = on ? 0 : -1;
  }
  if (keep) try { localStorage.setItem("kuwai-look", to); } catch {}
  run();
}

export function startDay() {
  let saved: string | null = null;
  try { saved = localStorage.getItem("kuwai-look"); } catch {}
  setLook(saved === "light" || saved === "dark" || saved === "auto" ? saved : matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "auto", false);
  dim.jump(dim.target);
  measure();
  hour.jump(wanted());
  last = hour.value;
  paint(true);
  addEventListener("scroll", run, { passive: true });
  new ResizeObserver(() => {
    measure();
    sky.size();
    run();
  }).observe(pick(".home"));

  const wake = ["pointermove", "scroll", "touchstart", "keydown", "pointerdown"];
  const boot = () => {
    for (const w of wake) removeEventListener(w, boot);
    requestAnimationFrame(() => {
      if (!sky.start()) return;
      root.dataset.sky = "on";
      paint(true);
    });
  };
  for (const w of wake) addEventListener(w, boot, { passive: true });

  for (const group of all("[data-look-group]")) {
    group.addEventListener("click", (e) => {
      const to = (e.target as Element).closest<HTMLElement>("[data-look]")?.dataset.look as Look | undefined;
      if (to) setLook(to);
    });
    group.addEventListener("keydown", (e) => {
      const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
      if (!step) return;
      e.preventDefault();
      const list = all("[data-look]", group);
      const next = list[(list.indexOf(document.activeElement as HTMLElement) + step + list.length) % list.length];
      setLook(next.dataset.look as Look);
      next.focus();
    });
  }

  if (still()) run();
}
