import { pick, root, say } from "./dom";
import { aim, isOpen } from "./island";
import { still } from "./spring";

export type Note = { app: string; title: string; body: string };
const toasts = pick("#toasts");
const list = pick("[data-notes]");
const notes: Note[] = [];
const dnd = pick("[data-dnd]");
export const waiting = () => notes.length;

function words(note: Note, into: HTMLElement) {
  const title = document.createElement("strong");
  title.textContent = note.title;
  const app = document.createElement("small");
  app.textContent = note.app;
  const text = document.createElement("p");
  text.textContent = note.body;
  into.append(title, app, text);
}

function cross(note: Note) {
  const x = document.createElement("button");
  x.className = "x";
  x.setAttribute("aria-label", `Dismiss ${note.title}`);
  return x;
}

function centre() {
  list.replaceChildren(
    ...notes.map((note) => {
      const li = document.createElement("li");
      words(note, li);
      const x = cross(note);
      x.addEventListener("click", (e) => {
        e.stopPropagation();
        notes.splice(notes.indexOf(note), 1);
        centre();
        (list.querySelector<HTMLElement>(".x") ?? pick<HTMLElement>(".p-notes header .x")).focus();
      });
      li.append(x);
      return li;
    }),
  );
  pick("[data-empty]").hidden = notes.length > 0;
  pick("[data-clear]").hidden = notes.length === 0;
  aim();
}

function stack() {
  const cards = ([...toasts.children] as HTMLElement[]).filter((c) => c.dataset.gone === undefined);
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

export function toast(note: Note) {
  notes.unshift(note);
  centre();
  if (dnd.getAttribute("aria-checked") === "true" || root.dataset.playing !== undefined || (innerWidth < 720 && (isOpen() || scrollY > 160))) return;
  say(`${note.title}: ${note.body}`);
  const li = document.createElement("li");
  li.className = "toast";
  words(note, li);
  const x = cross(note);
  li.append(x);
  let left = 6000;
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
  const y = scrollY;
  li.addEventListener("away", () => {
    if (Math.abs(scrollY - y) > 160 && li.dataset.gone === undefined) go();
  });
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

export function startNotes() {
  addEventListener("scroll", () => {
    if (innerWidth < 720 && toasts.childElementCount && !toasts.matches(":focus-within")) for (const card of toasts.children) card.dispatchEvent(new Event("away"));
  }, { passive: true });
  for (const e of ["pointerenter", "pointerleave", "focusin"]) toasts.addEventListener(e, stack);
  pick("[data-clear]").addEventListener("click", () => {
    notes.length = 0;
    centre();
    pick<HTMLElement>(".p-notes header .x").focus();
  });
  dnd.addEventListener("click", () => dnd.setAttribute("aria-checked", String(dnd.getAttribute("aria-checked") !== "true")));
  centre();
}
