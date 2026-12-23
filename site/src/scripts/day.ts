import { altitude, gradient, HORIZON, lightness, SUNRISE, SUNSET, sunX } from "../lib/sky";
import { hours, type Scene } from "../lib/story";
import { all, clamp, pick, root } from "./dom";
import { Sky } from "./sky";
import { loop, Spring, still, type Tier } from "./spring";

export type Look = "auto" | "light" | "dark";
type Part = { el: HTMLElement; name: Scene; hour: number; top: number; height: number };

const parts: Part[] = all("[data-scene]").map((el) => ({ el, name: el.dataset.scene as Scene, hour: hours[el.dataset.scene as Scene], top: 0, height: 1 }));
const part = (name: Scene) => parts.find((p) => p.name === name)!;
const clock = pick<HTMLTimeElement>("[data-clock]");
const sea = pick<HTMLCanvasElement>("[data-sea]");
const sunButton = pick("[data-sun]");
export const sky = new Sky(sea);

const hour = new Spring(hours.ask, 0.002);
const dim = new Spring(0, 0.004);
const pullX = new Spring(0, 0.0008);
const pullY = new Spring(0, 0.0008);
let lifting = false;
let dragging = false;
let last = hours.ask as number;
let minute = "";
let look: Look = "auto";
let vh = innerHeight;

export const now = () => hour.value;
export const time = (h = hour.value) => {
  const m = Math.round((((h % 24) + 24) % 24) * 60) % 1440;
  return `${String(Math.floor(m / 60)).padStart(2, "0")}:${String(m % 60).padStart(2, "0")}`;
};
export const current = () => {
  const middle = scrollY + vh / 2;
  return parts.find((p) => middle < p.top + p.height)?.name;
};

function measure() {
  vh = innerHeight;
  for (const p of parts) {
    const r = p.el.getBoundingClientRect();
    p.top = r.top + scrollY;
    p.height = r.height;
  }
}

function wanted(): number {
  const middle = scrollY + vh / 2;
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

function sunPlace() {
  const h = hour.value;
  return { x: sunX(h) + pullX.value, e: altitude(h) * 0.72 + pullY.value };
}

function paint(force = false) {
  const h = hour.value;
  const light = lightness(h, dim.value) > 0.46;
  if (light !== root.hasAttribute("data-noon")) root.toggleAttribute("data-noon", light);
  const scheme = look === "auto" ? (altitude(h) > 0 ? "light" : "dark") : look;
  if (root.dataset.scheme !== scheme) root.dataset.scheme = scheme;
  const words = time();
  const here = current();
  if (words !== minute || force) {
    minute = words;
    clock.textContent = words;
    if (!sky.ok && here) part(here).el.style.setProperty(dim.value > 0.5 ? "--sky-dim" : "--sky", gradient(h, dim.value));
    if (here === "screens") part("screens").el.style.setProperty("--sky-now", gradient(h, dim.value));
  }
  const bottom = parts[parts.length - 1];
  const ground = scrollY > bottom.top + bottom.height;
  if (ground !== root.hasAttribute("data-ground")) root.toggleAttribute("data-ground", ground);
  sky.hidden = ground;
  const sunny = here === "light" || dragging;
  const sun = sunPlace();
  if (sunny) {
    const r = part("light").el.getBoundingClientRect();
    const high = sky.ok ? sea.clientHeight : r.height;
    const y = (1 - (HORIZON + (1 - HORIZON) * sun.e)) * high - (sky.ok ? r.top : 0);
    sunButton.style.transform = `translate(${sun.x * innerWidth}px, ${y}px)`;
    sunButton.setAttribute("aria-valuenow", h.toFixed(1));
    sunButton.setAttribute("aria-valuetext", `${words}, ${scheme}`);
  }
  sky.set({ hour: h, dim: dim.value, sun: pullX.value || pullY.value ? sun : undefined }, Math.abs(h - last) * 1.6);
  last = h;
}

const run = loop((dt) => {
  if (!dragging) hour.target = wanted();
  const tier: Tier = lifting ? "sun" : dragging ? "drag" : "slow";
  const a = hour.step(dt, tier);
  const b = dim.step(dt, "slow");
  const c = dragging ? true : pullX.step(dt, "slow");
  const d = dragging ? true : pullY.step(dt, "slow");
  paint();
  if (a) lifting = false;
  return a && b && c && d;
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

function hourFor(alt: number): number {
  const a = Math.asin(clamp(alt, -1, 1)) / Math.PI;
  return clamp(a >= 0 ? SUNSET - a * (SUNSET - SUNRISE) : SUNSET - a * (24 - SUNSET + SUNRISE), 14.6, 22);
}

function setSun(to: number) {
  part("light").hour = to;
  if (look !== "auto") setLook("auto");
  run();
}

export function startDay(onTurn: (scheme: string) => void) {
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

  let offX = 0;
  let offY = 0;
  const follow = (e: PointerEvent) => {
    const high = sky.ok ? sea.clientHeight : part("light").height;
    const from = sky.ok ? 0 : part("light").el.getBoundingClientRect().top;
    const x = (e.clientX - offX) / innerWidth;
    const up = (1 - (e.clientY - offY - from) / high - HORIZON) / (1 - HORIZON);
    const h = hourFor(up / 0.72);
    hour.jump(h);
    part("light").hour = h;
    pullX.jump(x - sunX(h));
    pullY.jump(up - altitude(h) * 0.72);
    run();
  };
  sunButton.addEventListener("pointerdown", (e) => {
    if (e.button) return;
    const r = sunButton.getBoundingClientRect();
    offX = e.clientX - r.left - r.width / 2;
    offY = e.clientY - r.top - r.height / 2;
    dragging = true;
    if (look !== "auto") setLook("auto");
    sunButton.setPointerCapture(e.pointerId);
    follow(e);
  });
  sunButton.addEventListener("pointermove", (e) => dragging && follow(e));
  const drop = () => {
    if (!dragging) return;
    dragging = false;
    onTurn(root.dataset.scheme!);
    run();
  };
  for (const end of ["pointerup", "pointercancel", "lostpointercapture"]) sunButton.addEventListener(end, drop);
  sunButton.addEventListener("keydown", (e) => {
    const step = { ArrowUp: -0.25, ArrowLeft: -0.25, ArrowDown: 0.25, ArrowRight: 0.25, PageUp: -1, PageDown: 1, Home: -9, End: 9 }[e.key];
    if (!step) return;
    e.preventDefault();
    setSun(clamp(part("light").hour + step, 14.6, 22));
    onTurn(altitude(part("light").hour) > 0 ? "light" : "dark");
  });
  if (still()) run();
}
