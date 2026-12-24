import { fleet } from "../lib/fleet";
import { all, pick, say } from "./dom";
import { aim, hide, isOpen, offer } from "./island";
import { raise } from "./snap";
import { play } from "./sound";
import { still } from "./spring";

const button = pick<HTMLButtonElement>("[data-jump]");
const rows = pick("[data-fleet]");
type State = "working" | "waiting" | "done" | "denied";
const words: Record<State, string> = { working: "Working", waiting: "Needs you", done: "Done", denied: "Stopped" };
const state: Record<string, State> = { docs: "waiting", api: "working", tests: "working" };
const order = fleet.map((f) => f.id);
let here = false;
let next = 0;

const win = (id: string) => pick(`[data-win="${id}"]`);
const waiting = () => order.find((id) => state[id] === "waiting");

function p(kind: string, text: string, strong = "") {
  const el = document.createElement("p");
  el.className = kind;
  if (kind === "wants") el.append(document.createElement("i"));
  el.firstElementChild?.classList.add("gem");
  el.append(text);
  if (strong) {
    const span = document.createElement("span");
    span.textContent = strong;
    el.append(span);
  }
  return el;
}

function draw() {
  const now = waiting();
  offer("jump", now ? { state: "asking", words: `${now} needs you`, short: now, who: win(now).dataset.who!, opens: "fleet" } : null);
  button.disabled = !now;
  button.textContent = now ? "Go to the one that asked" : "Nobody needs you";
  const sorted = [...order].sort((a, b) => Number(state[b] === "waiting") - Number(state[a] === "waiting"));
  rows.replaceChildren(
    ...sorted.map((id) => {
      const li = document.createElement("li");
      const b = document.createElement("button");
      b.type = "button";
      b.dataset.state = state[id];
      const mark = document.createElement("img");
      mark.src = pick<HTMLImageElement>(`[data-mark="${win(id).dataset.who}"]`).src;
      mark.width = mark.height = 26;
      mark.alt = "";
      const name = document.createElement("b");
      name.textContent = id;
      const who = document.createElement("small");
      who.textContent = win(id).dataset.who!;
      const chip = document.createElement("i");
      chip.textContent = words[state[id]];
      b.append(mark, name, who, chip);
      b.addEventListener("click", (e) => {
        e.stopPropagation();
        go(id, e.detail === 0);
      });
      li.append(b);
      return li;
    }),
  );
  if (isOpen("fleet")) aim();
}

function go(id: string, key = false) {
  const el = win(id);
  if (isOpen()) hide(key);
  raise(el);
  play("snap");
  if (!still()) el.animate([{ scale: ".965" }, { scale: "1" }], { duration: 320, easing: "cubic-bezier(.22, 1, .36, 1)" });
  el.scrollIntoView({ block: "nearest" });
  const answer = el.querySelector<HTMLElement>("[data-answer]");
  (answer ?? pick<HTMLElement>("[data-grip]", el)).focus({ preventScroll: true });
  say(state[id] === "waiting" ? `${id}. ${all(".term > p", el).map((l) => l.textContent).join(". ")}. Wants to run ${el.dataset.wants}` : id);
}

function ask(id: string) {
  const el = win(id);
  state[id] = "waiting";
  const row = document.createElement("div");
  row.className = "yn";
  for (const [answer, label] of [["denied", "Deny"], ["working", "Allow"]] as [State, string][]) {
    const b = document.createElement("button");
    b.type = "button";
    b.dataset.answer = "";
    b.textContent = label;
    b.addEventListener("click", () => reply(id, answer));
    row.append(b);
  }
  pick("[data-lines]", el).replaceChildren(p("wants", "Wants to run ", el.dataset.wants), row);
  draw();
}

function reply(id: string, answer: State) {
  const el = win(id);
  const yes = answer === "working";
  state[id] = yes ? "done" : "denied";
  play(yes ? "yes" : "no");
  pick("[data-lines]", el).replaceChildren(p("wants", "Wants to run ", el.dataset.wants), p(yes ? "ok" : "no", yes ? "Allowed. Done." : "Denied. Nothing ran."));
  pick("[data-grip]", el).focus({ preventScroll: true });
  say(yes ? "Allowed" : "Denied. Nothing ran.");
  draw();
  next = window.setTimeout(more, 1800);
}

function more() {
  if (!here) return;
  const id = order.find((i) => state[i] === "working");
  if (id) ask(id);
}

export function startJump() {
  ask("docs");
  button.addEventListener("click", (e) => {
    e.stopPropagation();
    const id = waiting();
    if (id) go(id, e.detail === 0);
  });
  new IntersectionObserver(([entry]) => {
    here = entry.isIntersecting;
    clearTimeout(next);
    if (here && !waiting()) next = window.setTimeout(more, 1200);
  }, { threshold: 0.4 }).observe(pick("#jump"));
}
