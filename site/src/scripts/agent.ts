import { all, pick, say } from "./dom";
import { rise } from "./day";
import { aim, hide, isOpen, offer, show, tell } from "./island";
import { hold as hum, play } from "./sound";
import { toast } from "./notes";
import { AFTER, COMMAND, hours, REFUSED } from "../lib/story";

const card = pick(".ask");
const button = pick<HTMLButtonElement>("[data-hold]");
const then = pick("[data-then]");
const hero = pick("#desk");
let about = hero;
let steps: number[] = [];
const later = (ms: number, act: () => void) => steps.push(window.setTimeout(act, ms));
type Answer = "asking" | "allowed" | "done" | "denied";
const chips: Record<Answer, string> = { asking: "Needs you", allowed: "Working", done: "Done", denied: "Stopped" };

function line(kind: string, text: string) {
  if (about !== hero) return;
  const p = document.createElement("p");
  p.className = kind;
  p.textContent = text;
  then.append(p);
}

function settle(answer: Answer) {
  card.dataset.ask = answer;
  const words = chips[answer];
  pick("[data-chip]").textContent = words;
  pick("[data-tally]").textContent = answer === "asking" ? "1 needs you" : answer === "allowed" ? "1 working" : "";
  pick("[data-answered]").textContent = answer === "denied" ? "Denied" : answer === "asking" ? "" : "Allowed";
  offer(about === hero ? "ask" : "proof", { state: answer, words, who: "claude", opens: "agents" });
  if (about === hero) hero.classList.toggle("desk-answered", answer === "done" || answer === "denied");
  if (isOpen("agents")) aim();
}

function headline(changed: boolean) {
  const was = pick(".was", about);
  const is = pick(".now", about);
  about.style.setProperty("--extra", String(is.offsetHeight - was.offsetHeight));
  about.toggleAttribute("data-built", changed);
  (changed ? was : is).setAttribute("aria-hidden", "true");
  (changed ? is : was).removeAttribute("aria-hidden");
}

const verdict = (text: string) => {
  const place = about.querySelector("[data-verdict]");
  if (place) place.textContent = text;
};

function allow() {
  if (card.dataset.ask !== "asking") return;
  const here = about;
  settle("allowed");
  play("yes");
  line("ok", "Allowed");
  line("run", COMMAND);
  if (isOpen() && button.matches(":focus")) pick<HTMLElement>(".p-agents .x").focus({ preventScroll: true });
  later(700, () => {
    line("talk", "Built.");
    headline(true);
    settle("done");
    verdict(AFTER);
    say(here === hero ? AFTER : `The headline now reads: ${pick(".now", here).textContent}`);
    if (here === hero) rise(7.75);
  });
  later(1300, () => isOpen("agents") && hide());
  if (here === hero) later(4600, () => toast({ app: "Messages", title: "Alex", body: "Morning! Coffee before the call?" }));
}

function deny() {
  if (card.dataset.ask !== "asking") return;
  settle("denied");
  play("no");
  line("no", "Denied");
  line("talk", REFUSED);
  verdict(REFUSED);
  say(REFUSED);
  if (isOpen()) pick<HTMLElement>(".p-agents .x").focus({ preventScroll: true });
  later(1500, () => isOpen("agents") && hide());
}

function again(where: HTMLElement) {
  steps.forEach(clearTimeout);
  steps = [];
  about = where;
  headline(false);
  verdict("");
  if (where === hero) {
    then.replaceChildren();
    rise(hours.ask);
  }
  settle("asking");
  say("Claude needs you. It wants to change this headline.");
}

let holding = 0;
let since = 0;
function press() {
  if (holding || card.dataset.ask !== "asking") return;
  button.classList.add("held");
  hum(true);
  since = performance.now();
  holding = window.setTimeout(() => {
    release();
    allow();
  }, 800);
}
function release() {
  const full = holding && performance.now() - since >= 790;
  if (holding) hum(false);
  clearTimeout(holding);
  holding = 0;
  button.classList.remove("held");
  if (full) allow();
}

export function startAgent() {
  let byHand = false;
  let down = 0;
  const label = pick("span", button);
  const short = () => {
    label.textContent = "Keep holding";
    setTimeout(() => (label.textContent = "Hold to allow"), 1400);
  };
  button.addEventListener("pointerdown", (e) => {
    if (e.button) return;
    byHand = true;
    down = e.timeStamp;
    button.setPointerCapture(e.pointerId);
    press();
  });
  button.addEventListener("pointerup", (e) => holding && e.timeStamp - down < 700 && short());
  button.addEventListener("keyup", () => holding && short());
  for (const end of ["pointerup", "pointercancel", "blur", "keyup"]) button.addEventListener(end, release);
  button.addEventListener("contextmenu", (e) => e.preventDefault());
  button.addEventListener("keydown", (e) => {
    if (e.key !== "Enter" && e.key !== " ") return;
    e.preventDefault();
    if (!e.repeat) press();
  });
  button.addEventListener("click", () => {
    if (!byHand) allow();
    byHand = false;
  });
  document.addEventListener("click", (e) => {
    const chip = (e.target as Element).closest<HTMLElement>(".c-agent");
    if (chip?.dataset.state === "asking" && about !== hero && !pick("#island").hasAttribute("data-away")) again(hero);
  }, true);
  pick("[data-deny]").addEventListener("click", deny);
  pick("[data-again]").addEventListener("click", (e) => {
    e.stopPropagation();
    hide();
    scrollTo({ top: 0 });
    again(hero);
    tell("Needs you", "orange");
  });
  for (const b of all("[data-again-here]")) b.addEventListener("click", (e) => {
    e.stopPropagation();
    again(b.closest<HTMLElement>("[data-asks]")!);
    show("agents", { toggle: false, focus: (e as MouseEvent).detail === 0 });
  });
  settle("asking");
}
