import { all, pick } from "./dom";
import { loop, Spring, type Tier } from "./spring";

const island = pick("#island");
const body = pick(".island-body");
const rest = pick(".rest");
const agent = pick(".c-agent");
const find = pick(".c-find");
const install = pick(".c-install");
const rim = pick<SVGPathElement>(".rim path");
const word = pick("[data-word]");
const panels = all<HTMLElement>(".panel", body);

const REST = { w: innerWidth < 380 ? 104 : 132, h: 34 };
const width = new Spring(REST.w);
const height = new Spring(REST.h);
let open: HTMLElement | null = null;
let hover = false;
let byKey = false;
let told = 0;
let telling = 0;
let cameFrom: HTMLElement | null = null;
const openers: Record<string, () => void> = {};
const closers: Record<string, () => void> = {};

function outline(w: number, h: number): string {
  const t = Math.max(0, Math.min(1, (h - REST.h) / 24));
  const ear = 9 + 5 * t;
  const r = Math.min(14 + 16 * Math.max(0, Math.min(1, (h - REST.h) / 90)), h / 2);
  const c = island.clientWidth / 2;
  const a = c - w / 2;
  const b = c + w / 2;
  return `M${a - ear} 0A${ear} ${ear} 0 0 1 ${a} ${ear}V${h - r}A${r} ${r} 0 0 0 ${a + r} ${h}H${b - r}A${r} ${r} 0 0 0 ${b} ${h - r}V${ear}A${ear} ${ear} 0 0 1 ${b + ear} 0Z`;
}

function draw() {
  const d = outline(width.value, height.value);
  body.style.clipPath = `path("${d}")`;
  rim.setAttribute("d", d);
  const aside = width.value / 2 + (island.clientWidth < 400 ? 13 : 20);
  agent.style.transform = find.style.transform = `translateX(calc(-100% - ${aside}px))`;
  install.style.transform = `translateX(${aside}px)`;
}

const run = loop((dt) => {
  const big = open || hover;
  const tier: Tier = big ? (byKey ? "surfaceKeyIn" : "surfaceIn") : byKey ? "surfaceKeyOut" : told ? "surfaceIn" : "surfaceOut";
  const a = width.step(dt, tier);
  const b = height.step(dt, tier);
  draw();
  return a && b;
});

export function aim() {
  const wide = Math.max(REST.w, told);
  width.target = open ? open.offsetWidth : hover ? wide + 24 : wide;
  height.target = open ? open.offsetHeight : hover || told ? 40 : REST.h;
  rest.style.height = `${height.target > 40 ? 40 : height.target}px`;
  run();
}

export const isOpen = (name?: string) => (name ? open?.dataset.panel === name : !!open);
export const contains = (node: Node | null) => island.contains(node);
export const onOpen = (name: string, act: () => void) => (openers[name] = act);
export const onClose = (name: string, act: () => void) => (closers[name] = act);

export function show(name: string, how: { key?: boolean; focus?: boolean; toggle?: boolean } = {}) {
  const panel = panels.find((p) => p.dataset.panel === name)!;
  if (open === panel) return how.toggle === false ? undefined : hide(how.key);
  byKey = !!how.key;
  if (!open) cameFrom = document.activeElement as HTMLElement;
  else closers[open.dataset.panel!]?.();
  open = panel;
  for (const p of panels) {
    p.classList.toggle("on", p === panel);
    p.inert = p !== panel;
  }
  island.dataset.open = name;
  openers[name]?.();
  if (how.focus !== false) (panel.querySelector<HTMLElement>('input, button:not(.x):not([hidden]):not([disabled]):not([tabindex="-1"])') ?? panel.querySelector<HTMLElement>("button"))?.focus({ preventScroll: true });
  aim();
}

export function hide(key = false) {
  if (!open) return;
  byKey = key;
  const held = open.contains(document.activeElement);
  const name = open.dataset.panel!;
  open.classList.remove("on");
  open.inert = true;
  open = null;
  delete island.dataset.open;
  closers[name]?.();
  if (held) (cameFrom?.isConnected && cameFrom !== document.body ? cameFrom : rest).focus({ preventScroll: true });
  aim();
}

export function tell(text: string, tone = "blue", ms = 2200) {
  clearTimeout(telling);
  const dot = document.createElement("i");
  dot.style.setProperty("--tone", `var(--${tone})`);
  const words = document.createElement("span");
  words.textContent = text;
  word.replaceChildren(dot, words);
  told = Math.min(words.offsetWidth + 60, innerWidth - 120);
  island.dataset.told = "";
  byKey = false;
  aim();
  if (ms) telling = window.setTimeout(hush, ms);
}

export function hush() {
  clearTimeout(telling);
  told = 0;
  delete island.dataset.told;
  aim();
}

export type Offer = { state: string; words: string; short?: string; who: string; opens: string };
const offers: Record<string, Offer | null> = {};
let scene = "";

function dress() {
  const now = offers[scene];
  island.toggleAttribute("data-agent", !!now);
  island.toggleAttribute("data-away", scene !== "ask");
  if (now) {
    agent.dataset.state = now.state;
    agent.dataset.open = now.opens;
    agent.setAttribute("aria-label", `${now.who}: ${now.words}. Open Agents`);
    pick("span", agent).textContent = innerWidth < 500 ? (now.short ?? now.words) : now.words;
    for (const mark of all<HTMLImageElement>("[data-mark]", agent)) mark.hidden = mark.dataset.mark !== now.who;
  }
}

export function offer(from: string, what: Offer | null) {
  offers[from] = what;
  dress();
}

export function enter(name: string) {
  if (name === scene) return;
  scene = name;
  dress();
}

export const box = () => body.getBoundingClientRect();
export const reach = () => ({ w: width.value, h: height.value });

export function startIsland() {
  body.addEventListener("pointerenter", (e) => {
    if (e.pointerType !== "mouse") return;
    hover = true;
    byKey = false;
    aim();
  });
  body.addEventListener("pointerleave", () => {
    hover = false;
    aim();
  });
  for (const p of panels) p.inert = true;
  new ResizeObserver(() => {
    draw();
    aim();
  }).observe(island);
  draw();
}
