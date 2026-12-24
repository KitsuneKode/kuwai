import { pick, root, say } from "./dom";
import { sky } from "./day";
import { hide, tell } from "./island";
import { toast, waiting } from "./notes";
import { play as sound } from "./sound";
import { still } from "./spring";

const board = pick("[data-game]");
const canvas = pick<HTMLCanvasElement>("canvas", board);
const score = pick("[data-score]");
const hint = pick("[data-hint]");
const over = pick("[data-over]");
const button = pick<HTMLButtonElement>("[data-play]");
type Ripple = { x: number; born: number; size: number };

let raf = 0;
let last = 0;
let clock = 0;
let hop = 0;
let span = 1.5;
let skips = 0;
let best = 0;
let state: "off" | "fly" | "sunk" = "off";
let struck = false;
let early = false;
let ripples: Ripple[] = [];
let sent = 0;
let before = 0;

const windowOf = () => Math.max(0.095, 0.2 - skips * 0.007);

function throwIt() {
  clock = hop = skips = sent = 0;
  span = 1.7;
  struck = early = false;
  ripples = [];
  before = waiting();
  state = "fly";
  over.hidden = true;
  score.textContent = "0";
  hint.classList.remove("gone");
  board.focus({ preventScroll: true });
  if (!raf) {
    last = 0;
    raf = requestAnimationFrame(frame);
  }
}

function bounce(near: number) {
  skips++;
  score.textContent = String(skips);
  hop = 0;
  struck = early = false;
  span = Math.max(0.56, 1.42 * 0.945 ** skips);
  ripples.push({ x: 0, born: clock, size: near < 0.045 ? 1.6 : 1 });
  sound("skip");
  if (skips === 2) hint.classList.add("gone");
}

function sink() {
  state = "sunk";
  best = Math.max(best, skips);
  for (const size of [1, 1.5, 2.1]) ripples.push({ x: 0, born: clock + (size - 1) * 0.22, size });
  sound("sink");
  hint.classList.add("gone");
  const waited = waiting() - before;
  setTimeout(() => {
    if (state !== "sunk") return;
    over.hidden = false;
    pick("[data-result]").textContent = skips === 1 ? "1 skip" : `${skips} skips`;
    pick("[data-waited]").textContent = waited ? `${waited === 1 ? "1 message" : `${waited} messages`} came in while you played. They waited.` : skips < best ? `Your best is ${best}.` : "";
    say(`The stone sank after ${skips} skips.`);
    pick<HTMLElement>("[data-retry]").focus();
  }, 900);
}

function tap() {
  if (state !== "fly") return;
  const to = span - hop;
  if (to < windowOf()) struck = true;
  else if (hop < windowOf() * 0.6 && skips) return;
  else early = true;
}

function frame(t: number) {
  const dt = last ? Math.min(0.05, (t - last) / 1000) : 1 / 60;
  last = t;
  clock += dt;
  if (state === "fly") {
    hop += dt;
    const past = hop - span;
    if (struck && past >= 0) bounce(Math.abs(past));
    else if (past >= 0 && early) sink();
    else if (past > windowOf() * 0.7) sink();
    if (clock > 2.4 && sent === 0) {
      sent = 1;
      toast({ app: "Messages", title: "Sam", body: "Photos from the lake are up" });
    } else if (clock > 6 && sent === 1) {
      sent = 2;
      toast({ app: "Calendar", title: "Dentist", body: "Tomorrow at 09:30" });
    }
  }
  draw();
  sky.stir(0.05);
  raf = state === "off" ? 0 : requestAnimationFrame(frame);
}

function draw() {
  const scale = Math.min(devicePixelRatio, 2);
  const W = innerWidth;
  const H = innerHeight;
  if (canvas.width !== Math.round(W * scale) || canvas.height !== Math.round(H * scale)) {
    canvas.width = Math.round(W * scale);
    canvas.height = Math.round(H * scale);
  }
  const c = canvas.getContext("2d")!;
  c.setTransform(scale, 0, 0, scale, 0, 0);
  c.clearRect(0, 0, W, H);
  const x = W * 0.42;
  const y = H * 0.84;
  const speed = Math.max(260, W * 0.36);
  const r = Math.max(13, Math.min(W, H) * 0.022);
  ripples = ripples.filter((p) => clock - p.born < 2.6);
  c.lineCap = "round";
  for (const p of ripples) {
    const age = clock - p.born;
    if (age < 0) continue;
    const px = x - (state === "sunk" ? 0 : age * speed);
    for (let i = 0; i < 3; i++) {
      const wide = (age * 74 - i * 20) * p.size;
      if (wide <= 0) continue;
      c.strokeStyle = `rgba(214, 226, 245, ${0.75 * (1 - age / 2.6) ** 2 * (1 - i * 0.25)})`;
      c.lineWidth = 2 - i * 0.4;
      c.beginPath();
      c.ellipse(px, y, wide, wide * 0.24, 0, 0, 7);
      c.stroke();
    }
  }
  if (state !== "fly") return;
  const u = Math.min(1, hop / span);
  const lift = Math.min(H * 0.42, 340 * span) * 0.8 * 4 * u * (1 - u);
  const near = 1 - (span - hop) / span;
  if (skips < 5) {
    const ring = r * 1.5 + (span - hop) * 120;
    c.strokeStyle = `rgba(255, 255, 255, ${0.15 + 0.75 * Math.max(0, near) ** 3})`;
    c.lineWidth = 2;
    c.beginPath();
    c.ellipse(x, y, Math.max(r, ring), Math.max(r, ring) * 0.24, 0, 0, 7);
    c.stroke();
  }
  c.fillStyle = `rgba(2, 4, 10, ${0.5 - lift / H})`;
  c.beginPath();
  c.ellipse(x, y + 3, r * (1.3 - lift / H), r * 0.28, 0, 0, 7);
  c.fill();
  c.save();
  c.translate(x, y - lift - r * 0.3);
  c.rotate(-0.12 + (u - 0.5) * 0.35);
  const face = c.createLinearGradient(0, -r * 0.5, 0, r * 0.5);
  face.addColorStop(0, "#dfe6f2");
  face.addColorStop(0.35, "#7c879b");
  face.addColorStop(1, "#262d3b");
  c.fillStyle = face;
  c.beginPath();
  c.ellipse(0, 0, r * 1.35, r * 0.48, 0, 0, 7);
  c.fill();
  c.restore();
}

function leave() {
  if (state === "off") return;
  state = "off";
  board.hidden = true;
  delete root.dataset.playing;
  button.focus({ preventScroll: true });
  const waited = waiting() - before;
  if (waited > 0) setTimeout(() => tell(waited === 1 ? "1 message waited" : `${waited} messages waited`, "blue", 3200), 500);
}

export const playing = () => state !== "off";

export function startStone() {
  board.tabIndex = -1;
  button.addEventListener("click", (e) => {
    e.stopPropagation();
    hide();
    board.parentElement!.scrollIntoView({ block: "start", behavior: still() ? "instant" : "smooth" });
    root.dataset.playing = "";
    board.hidden = false;
    throwIt();
  });
  board.addEventListener("pointerdown", (e) => {
    if ((e.target as Element).closest("button")) return;
    e.preventDefault();
    tap();
  });
  board.addEventListener("wheel", (e) => e.preventDefault(), { passive: false });
  board.addEventListener("touchmove", (e) => e.preventDefault(), { passive: false });
  pick("[data-retry]").addEventListener("click", throwIt);
  for (const b of board.querySelectorAll("[data-quit]")) b.addEventListener("click", leave);
  addEventListener("keydown", (e) => {
    if (state === "off") return;
    if (e.key === "Escape") leave();
    else if (state === "fly" && !e.repeat && (e.key === " " || e.key === "Enter")) tap();
    else if (e.key === "Tab" || state === "sunk") return;
    e.preventDefault();
    e.stopImmediatePropagation();
  }, true);
}
