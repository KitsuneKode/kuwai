import { calc } from "./calc";
import { Spring, still, type Tier } from "./spring";

type Row = { title: string; kind: string; go: () => void };
type Note = { app: string; title: string; body: string };

const root = document.documentElement;
const pick = <T extends Element = HTMLElement>(q: string, from: ParentNode = document) => from.querySelector<T>(q)!;
const desk = pick("#desk");
const island = pick("#island");
const body = pick(".island-body");
const rest = pick(".rest");
const capsule = pick(".capsule");
const rim = pick<SVGPathElement>(".rim path");
const panels = [...body.querySelectorAll<HTMLElement>(".panel")];
const said = pick("#said");
const say = (text: string) => (said.textContent = text);

const REST = { w: 132, h: 34 };
const width = new Spring(REST.w);
const height = new Spring(REST.h);
let open: HTMLElement | null = null;
let hover = false;
let byKey = false;
let away = false;
let last = 0;
let raf = 0;
let cameFrom: HTMLElement | null = null;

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
  capsule.style.transform = `translateX(calc(-100% - ${width.value / 2 + (island.clientWidth < 400 ? 13 : 22)}px))`;
}

function frame(now: number) {
  const dt = last ? (now - last) / 1000 : 1 / 60;
  last = now;
  const tier: Tier = open || hover ? (byKey ? "surfaceKeyIn" : "surfaceIn") : byKey ? "surfaceKeyOut" : "surfaceOut";
  const a = width.step(dt, tier);
  const b = height.step(dt, tier);
  draw();
  raf = a && b ? 0 : requestAnimationFrame(frame);
  if (!raf) last = 0;
}

function aim() {
  const wide = away ? 196 : REST.w;
  width.target = open ? open.offsetWidth : hover ? wide + 28 : wide;
  height.target = open ? open.offsetHeight : hover ? 40 : REST.h;
  if (!raf) raf = requestAnimationFrame(frame);
}

function show(name: string, how: { key?: boolean; focus?: boolean } = {}) {
  const panel = panels.find((p) => p.dataset.panel === name)!;
  if (open === panel) return hide(how.key);
  byKey = !!how.key;
  if (!open) cameFrom = document.activeElement as HTMLElement;
  open = panel;
  for (const p of panels) {
    p.classList.toggle("on", p === panel);
    p.inert = p !== panel;
  }
  island.dataset.open = name;
  if (name === "launcher") {
    field.value = "";
    void index();
    list();
  }
  if (how.focus !== false) (name === "launcher" ? field : panel.querySelector<HTMLElement>("button:not(.x):not([hidden])") ?? panel.querySelector<HTMLElement>("button"))?.focus({ preventScroll: true });
  aim();
}

function hide(key = false) {
  if (!open) return;
  byKey = key;
  const held = open.contains(document.activeElement);
  open.classList.remove("on");
  open.inert = true;
  open = null;
  delete island.dataset.open;
  if (held) (cameFrom?.isConnected && cameFrom !== document.body ? cameFrom : rest).focus({ preventScroll: true });
  aim();
}

const ask = pick(".ask");
const then = pick("[data-then]");
const holdButton = pick<HTMLButtonElement>("[data-hold]");
const command = desk.dataset.command!;
let steps: number[] = [];
const later = (ms: number, act: () => void) => steps.push(window.setTimeout(act, ms));

function line(kind: string, text: string) {
  const p = document.createElement("p");
  p.className = kind;
  p.textContent = text;
  then.append(p);
}

function settle(answer: "asking" | "allowed" | "denied") {
  ask.dataset.ask = answer;
  capsule.dataset.state = answer;
  const words = { asking: "Needs you", allowed: "Working", denied: "Stopped" }[answer];
  pick("[data-chip]").textContent = words;
  pick("[data-tally]").textContent = answer === "asking" ? "1 needs you" : answer === "allowed" ? "1 working" : "";
  pick("[data-answered]").textContent = answer === "allowed" ? "Allowed" : answer === "denied" ? "Denied" : "";
  pick("span", capsule).textContent = words;
  capsule.setAttribute("aria-label", `Claude: ${words}. Open Agents`);
  if (open) aim();
}

function allow() {
  if (ask.dataset.ask !== "asking") return;
  settle("allowed");
  line("ok", "Allowed");
  line("run", command);
  say("Allowed. The pretend build is running.");
  if (open && holdButton.matches(":focus")) pick<HTMLElement>(".x", open).focus({ preventScroll: true });
  later(900, () => {
    line("say", "Built. This page has its new headline.");
    desk.dataset.built = "";
    pick(".was").setAttribute("aria-hidden", "true");
    pick(".now").removeAttribute("aria-hidden");
    capsule.dataset.state = "done";
    pick("span", capsule).textContent = "Done";
    pick("[data-chip]").textContent = "Done";
    pick("[data-tally]").textContent = "";
    say("Built. The headline now reads: You said yes. Then it ran.");
  });
  later(1700, () => open?.dataset.panel === "agents" && hide());
  later(2500, () => toast({ app: "Messages", title: "Alex", body: "Pushed the fix for the date test. Can you look before lunch?" }));
  later(3300, () => toast({ app: "Calendar", title: "Release sync", body: "In 10 minutes" }));
}

function deny() {
  if (ask.dataset.ask !== "asking") return;
  settle("denied");
  line("no", "Denied");
  line("say", "Nothing ran. I’ll leave the headline as it was.");
  say("Denied. Nothing ran, and the headline stays.");
  if (open) pick<HTMLElement>(".x", open).focus({ preventScroll: true });
  later(1500, () => open?.dataset.panel === "agents" && hide());
}

function again() {
  steps.forEach(clearTimeout);
  steps = [];
  then.replaceChildren();
  delete desk.dataset.built;
  pick(".now").setAttribute("aria-hidden", "true");
  pick(".was").removeAttribute("aria-hidden");
  settle("asking");
  say("Claude needs you: it wants to run a command.");
}

let holding = 0;
function press() {
  if (holding || ask.dataset.ask !== "asking") return;
  holdButton.classList.add("held");
  holding = window.setTimeout(() => {
    release();
    allow();
  }, 800);
}
function release() {
  clearTimeout(holding);
  holding = 0;
  holdButton.classList.remove("held");
}
let pressedByHand = false;
holdButton.addEventListener("pointerdown", (e) => {
  if (e.button) return;
  pressedByHand = true;
  holdButton.setPointerCapture(e.pointerId);
  press();
});
for (const end of ["pointerup", "pointercancel", "blur"]) holdButton.addEventListener(end, release);
holdButton.addEventListener("contextmenu", (e) => e.preventDefault());
holdButton.addEventListener("keydown", (e) => {
  if (e.key !== "Enter" && e.key !== " ") return;
  e.preventDefault();
  if (!e.repeat) press();
});
holdButton.addEventListener("keyup", release);
holdButton.addEventListener("click", () => {
  if (!pressedByHand) allow();
  pressedByHand = false;
});
pick("[data-deny]").addEventListener("click", deny);

const field = pick<HTMLInputElement>(".field input");
const rows = pick("#rows");
let shown: Row[] = [];
let chosen = 0;
let manual: Row[] | null = null;
const visit = (href: string) => () => {
  hide();
  location.href = href;
};
const places: Row[] = [
  { title: "Install kuwai", kind: "This page", go: visit("#install") },
  { title: "Your first ten minutes", kind: "Manual", go: visit("/docs/first-ten-minutes/") },
  { title: "Every shortcut", kind: "Manual", go: visit("/docs/keybindings/") },
  { title: "Change the wallpaper", kind: "Do it here", go: () => wallpaper() },
  { title: "Remove kuwai", kind: "This page", go: visit("#remove") },
];

async function index() {
  if (manual) return;
  manual = [];
  try {
    const got = (await (await fetch("/palette.json")).json()) as [string, string, string][];
    manual = got.map(([title, kind, href]) => ({ title, kind, go: visit(href) }));
    list();
  } catch {
    manual = null;
  }
}

function matches(words: string[], row: Row) {
  const text = `${row.title} ${row.kind}`.toLowerCase();
  return words.every((w) => text.includes(w));
}

function list() {
  const q = field.value.trim().toLowerCase();
  if (q.startsWith("=")) {
    const v = calc(q.slice(1));
    const words = v === null ? "…" : v.toLocaleString("en-GB", { maximumFractionDigits: 10 });
    shown = [{ title: words, kind: `${q.slice(1).replace(/\*/g, "×").replace(/\//g, "÷")} =`, go: () => navigator.clipboard?.writeText(words) }];
  } else if (q) {
    const words = q.split(/\s+/);
    const all = [...places, ...(manual ?? [])].filter((r) => matches(words, r));
    all.sort((a, b) => Number(b.title.toLowerCase().startsWith(q)) - Number(a.title.toLowerCase().startsWith(q)));
    shown = all.slice(0, 6);
  } else shown = places;
  chosen = 0;
  rows.classList.toggle("sum", q.startsWith("="));
  rows.replaceChildren(
    ...(shown.length ? shown : [{ title: "No page has those words", kind: "", go: () => {} }]).map((row, i) => {
      const li = document.createElement("li");
      li.id = `row-${i}`;
      li.role = "option";
      const title = document.createElement("span");
      title.textContent = row.title;
      const kind = document.createElement("small");
      kind.textContent = row.kind;
      li.append(title, kind);
      li.addEventListener("pointermove", () => choose(i));
      li.addEventListener("click", () => row.go());
      return li;
    }),
  );
  choose(0);
  if (open) aim();
}

function choose(i: number) {
  chosen = i;
  [...rows.children].forEach((li, n) => li.setAttribute("aria-selected", String(n === i)));
  field.setAttribute("aria-activedescendant", `row-${i}`);
}
field.addEventListener("input", list);
field.addEventListener("keydown", (e) => {
  const step = { ArrowDown: 1, ArrowUp: -1 }[e.key];
  if (step && shown.length) choose((chosen + step + shown.length) % shown.length);
  else if (e.key === "Enter") shown[chosen]?.go();
  else return;
  e.preventDefault();
});

const toasts = pick("#toasts");
const notesList = pick("[data-notes]");
const notes: Note[] = [];
const dnd = pick("[data-dnd]");

function noteWords(note: Note, into: HTMLElement) {
  const title = document.createElement("strong");
  title.textContent = note.title;
  const text = document.createElement("p");
  text.textContent = note.body;
  const app = document.createElement("small");
  app.textContent = note.app;
  into.append(title, app, text);
}

function centre() {
  notesList.replaceChildren(
    ...notes.map((note) => {
      const li = document.createElement("li");
      noteWords(note, li);
      const x = document.createElement("button");
      x.className = "x";
      x.setAttribute("aria-label", `Dismiss ${note.title}`);
      x.addEventListener("click", () => {
        notes.splice(notes.indexOf(note), 1);
        centre();
        (notesList.querySelector<HTMLElement>(".x") ?? pick<HTMLElement>(".p-notes header .x")).focus();
      });
      li.append(x);
      return li;
    }),
  );
  pick("[data-empty]").hidden = notes.length > 0;
  pick("[data-clear]").hidden = notes.length === 0;
  if (open) aim();
}

function stack() {
  const cards = ([...toasts.children] as HTMLElement[]).filter((c) => !c.dataset.gone);
  const front = cards[0]?.offsetHeight ?? 0;
  let above = 0;
  cards.forEach((card, i) => {
    card.style.setProperty("--n", String(i));
    card.style.setProperty("--fan", `${above}px`);
    card.style.setProperty("--front", `${front}px`);
    card.dataset.behind = i ? "" : "front";
    above += card.offsetHeight + 14;
  });
  toasts.style.height = `${toasts.matches(":hover, :focus-within") ? above : front}px`;
}

function toast(note: Note) {
  notes.unshift(note);
  centre();
  if (dnd.getAttribute("aria-checked") === "true") return;
  say(`${note.title}: ${note.body}`);
  const li = document.createElement("li");
  li.className = "toast";
  noteWords(note, li);
  const x = document.createElement("button");
  x.className = "x";
  x.setAttribute("aria-label", `Dismiss ${note.title}`);
  li.append(x);
  let left = 7000;
  let since = 0;
  let timer = 0;
  const go = (over = 0) => {
    clearTimeout(timer);
    li.dataset.gone = "";
    li.style.setProperty("--dx", over ? "120%" : "0px");
    stack();
    setTimeout(() => li.remove(), still() ? 0 : 400);
  };
  const run = () => {
    since = performance.now();
    timer = window.setTimeout(go, left);
  };
  const wait = () => {
    clearTimeout(timer);
    left = Math.max(1200, left - (performance.now() - since));
  };
  x.addEventListener("click", () => go());
  toasts.addEventListener("pointerenter", wait);
  toasts.addEventListener("pointerleave", run);
  let from = 0;
  let at = 0;
  li.addEventListener("pointerdown", (e) => {
    if ((e.target as Element).closest(".x")) return;
    from = e.clientX;
    at = e.timeStamp;
    li.setPointerCapture(e.pointerId);
    li.dataset.drag = "";
  });
  li.addEventListener("pointermove", (e) => {
    if (li.dataset.drag === undefined) return;
    const d = e.clientX - from;
    li.style.setProperty("--dx", `${d > 0 ? d : d / (1.5 + Math.abs(d) / 20)}px`);
  });
  const drop = (e: PointerEvent) => {
    if (li.dataset.drag === undefined) return;
    delete li.dataset.drag;
    const d = e.clientX - from;
    if (d > 45 || (d > 8 && d / (e.timeStamp - at) > 0.11)) go(d);
    else li.style.setProperty("--dx", "0px");
  };
  li.addEventListener("pointerup", drop);
  li.addEventListener("pointercancel", drop);
  toasts.prepend(li);
  stack();
  li.getBoundingClientRect();
  li.dataset.in = "";
  run();
}
toasts.addEventListener("pointerenter", stack);
toasts.addEventListener("pointerleave", stack);
toasts.addEventListener("focusin", stack);

const walls = [
  ["milky-way", "Milky Way over Rocky Mountain"],
  ["aurora", "Aurora over Glacier"],
];
let wall = 0;
function wallpaper() {
  wall = (wall + 1) % walls.length;
  const [file, name] = walls[wall];
  const next = pick(".wall-next");
  const now = pick(".wall:not(.wall-next)");
  const picture = new Image();
  picture.onload = () => {
    next.style.backgroundImage = `url(${picture.src})`;
    next.dataset.ring = "";
    const done = () => {
      now.style.backgroundImage = next.style.backgroundImage;
      delete next.dataset.ring;
    };
    if (still()) done();
    else next.addEventListener("animationend", done, { once: true });
  };
  picture.src = `/media/desk/${file}.webp`;
  pick("[data-wall-name]").textContent = name;
  say(`Wallpaper: ${name}`);
}

pick("[data-wallpaper]").addEventListener("click", wallpaper);
pick("[data-again]").addEventListener("click", () => {
  again();
  show("agents");
});
pick("[data-clear]").addEventListener("click", () => {
  notes.length = 0;
  centre();
  pick<HTMLElement>(".p-notes header .x").focus();
});
dnd.addEventListener("click", () => {
  const on = dnd.getAttribute("aria-checked") !== "true";
  dnd.setAttribute("aria-checked", String(on));
});

document.addEventListener("click", (e) => {
  const from = (e.target as Element).closest<HTMLElement>("[data-open], [data-close]");
  if (from?.dataset.open) show(from.dataset.open, { key: e.detail === 0 });
  else if (from) hide(e.detail === 0);
  else if (open && !island.contains(e.target as Node)) hide();
});

const deskKeys: Record<string, string> = { a: "launcher", g: "agents", n: "notes", c: "controls" };
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape") return hide(true);
  if (e.key.toLowerCase() === "k" && (e.ctrlKey || e.metaKey) && !e.altKey && !e.shiftKey) {
    e.preventDefault();
    return show("launcher", { key: true });
  }
  if (e.ctrlKey || e.metaKey || e.altKey || (e.target as Element).matches("input, textarea")) return;
  const here = desk.contains(document.activeElement) || island.contains(document.activeElement);
  const panel = deskKeys[e.key.toLowerCase()];
  if (here && panel) {
    e.preventDefault();
    show(panel, { key: true });
  }
});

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

const clock = pick("[data-clock]");
function tick() {
  const now = new Date();
  clock.textContent = now.toLocaleTimeString("en-GB", { hour: "2-digit", minute: "2-digit" });
  setTimeout(tick, 60000 - (now.getSeconds() * 1000 + now.getMilliseconds()));
}

new IntersectionObserver(([entry]) => {
  away = !entry.isIntersecting;
  island.toggleAttribute("data-away", away);
  if (away && open?.dataset.panel === "agents" && !open.contains(document.activeElement)) hide();
  aim();
}, { rootMargin: "-80px 0px 0px" }).observe(desk);
new ResizeObserver(() => {
  draw();
  aim();
}).observe(island);

desk.tabIndex = -1;
for (const p of panels) p.inert = true;
tick();
centre();
draw();
root.dataset.desk = "on";
if (!location.hash) later(600, () => !open && scrollY < 200 && show("agents", { focus: false }));
