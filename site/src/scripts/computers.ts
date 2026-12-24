import { pick, say } from "./dom";
import { hush, tell } from "./island";

const ALL = 240;
const pair = pick("[data-pair]");
const there = pick("[data-there]");
const here = pick("[data-here]");
const meter = pick("[data-meter]");
const told = pick("[data-heard]");
const wire = pick<HTMLButtonElement>("[data-wire]");
let passed = 118;
let up = true;
let beat = 0;
let back = 0;

const words = () => (passed < ALL ? `${passed} of ${ALL} passed` : `All ${ALL} passed`);

function show() {
  there.textContent = words();
  meter.style.transform = `scaleX(${passed / ALL})`;
  if (up) here.textContent = words();
}

function step() {
  passed = Math.min(ALL, passed + 1 + (passed % 3));
  show();
  if (passed < ALL) return;
  clearInterval(beat);
  beat = 0;
  if (up) tell("bun test · studio", "green", 3200);
}

function lines(...texts: string[]) {
  told.replaceChildren(...texts.map((text) => {
    const p = document.createElement("p");
    p.textContent = text;
    return p;
  }));
}

function drop() {
  clearTimeout(back);
  up = false;
  pair.dataset.lost = "";
  wire.textContent = "Bring it back";
  lines("The connection to studio dropped. What was running there keeps running.", "Reconnecting. Press Ctrl+C to stop.");
  tell("studio · Reconnecting", "orange", 0);
  say("The connection to studio dropped. What was running there keeps running.");
}

function join() {
  delete pair.dataset.lost;
  wire.textContent = "Cut the Wi-Fi";
  back = window.setTimeout(() => {
    up = true;
    lines();
    show();
    hush();
    say(`Back on studio. ${words()}.`);
  }, 600);
}

export function startComputers() {
  wire.addEventListener("click", () => (pair.dataset.lost === undefined ? drop() : join()));
  new IntersectionObserver(([entry]) => {
    clearInterval(beat);
    beat = entry.isIntersecting && passed < ALL ? window.setInterval(step, 420) : 0;
    if (entry.isIntersecting) {
      if (!up) tell("studio · Reconnecting", "orange", 0);
    } else if (!up) hush();
  }, { threshold: 0.2 }).observe(pair);
  show();
}
