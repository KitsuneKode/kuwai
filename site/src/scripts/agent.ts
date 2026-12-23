import { pick, record, root, say } from "./dom";
import { now, rise } from "./day";
import { aim, hide, isOpen, show, tell } from "./island";
import { hold as hum, play } from "./sound";
import { toast } from "./notes";
import { COMMAND, hours } from "../lib/story";

const ask = pick(".ask");
const capsule = pick(".c-agent");
const then = pick("[data-then]");
const button = pick<HTMLButtonElement>("[data-hold]");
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
  if (isOpen()) aim();
}

function allow() {
  if (ask.dataset.ask !== "asking") return;
  settle("allowed");
  play("yes");
  line("ok", "Allowed");
  line("run", COMMAND);
  say("Allowed. The pretend build is running.");
  record("agent", now(), "You let one command run");
  if (isOpen() && button.matches(":focus")) pick<HTMLElement>(".p-agents .x").focus({ preventScroll: true });
  later(700, () => {
    line("say", "Built. Good morning.");
    root.dataset.built = "";
    rise(7.75);
    pick(".was").setAttribute("aria-hidden", "true");
    pick(".now").removeAttribute("aria-hidden");
    capsule.dataset.state = "done";
    pick("span", capsule).textContent = "Done";
    pick("[data-chip]").textContent = "Done";
    pick("[data-tally]").textContent = "";
    say("Built. The headline now reads: You said yes. Then it ran. The sun comes up.");
  });
  later(1300, () => isOpen("agents") && hide());
  later(4200, () => toast({ app: "Messages", title: "Alex", body: "Pushed the fix for the date test. Can you look before lunch?" }));
}

function deny() {
  if (ask.dataset.ask !== "asking") return;
  settle("denied");
  play("no");
  line("no", "Denied");
  line("say", "Nothing ran. I’ll leave the headline as it was.");
  say("Denied. Nothing ran, and the headline stays.");
  record("agent", now(), "You stopped one command");
  if (isOpen()) pick<HTMLElement>(".p-agents .x").focus({ preventScroll: true });
  later(1500, () => isOpen("agents") && hide());
}

export function again() {
  steps.forEach(clearTimeout);
  steps = [];
  then.replaceChildren();
  delete root.dataset.built;
  rise(hours.ask);
  pick(".now").setAttribute("aria-hidden", "true");
  pick(".was").removeAttribute("aria-hidden");
  settle("asking");
  say("Claude needs you: it wants to run a command.");
}

let holding = 0;
function press() {
  if (holding || ask.dataset.ask !== "asking") return;
  button.classList.add("held");
  hum(true);
  holding = window.setTimeout(() => {
    release();
    allow();
  }, 800);
}
function release() {
  if (holding) hum(false);
  clearTimeout(holding);
  holding = 0;
  button.classList.remove("held");
}

export function startAgent() {
  let byHand = false;
  let down = 0;
  button.addEventListener("pointerdown", (e) => {
    if (e.button) return;
    byHand = true;
    down = e.timeStamp;
    button.setPointerCapture(e.pointerId);
    press();
  });
  button.addEventListener("pointerup", (e) => {
    if (holding && e.timeStamp - down < 400) tell("Hold it a little longer", "orange", 1600);
  });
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
  pick("[data-deny]").addEventListener("click", deny);
  if (!location.hash) later(700, () => !isOpen() && scrollY < 200 && show("agents", { focus: false }));
}
