import { clamp, pick, record, say } from "./dom";
import { now } from "./day";
import { hide, isOpen, show, tell } from "./island";
import { play } from "./sound";
import { loop, Spring } from "./spring";

type Side = "off" | "left" | "right" | "same";
const desk = pick("[data-desktop]");
const ext = pick("[data-ext]");
const slots = { left: pick(".slot.left"), right: pick(".slot.right") };
const ring = pick<SVGCircleElement>("[data-ring]");
const x = new Spring(0);
const y = new Spring(0);
const words: Record<Side, string> = { off: "", left: "On the left", right: "On the right", same: "Same picture" };
let at: Side = "off";
let left = 0;
let tick = 0;

const run = loop((dt) => {
  const done = [x.step(dt, grab ? "drag" : "surfaceIn"), y.step(dt, grab ? "drag" : "surfaceIn")].every(Boolean);
  ext.style.transform = `translate3d(${x.value}px, ${y.value}px, 0)`;
  return done;
});
let grab: { x: number; y: number; ox: number; oy: number; moved: boolean; id: number } | null = null;

function placeOf(side: Side) {
  if (side === "off") return { x: 0, y: 0 };
  const slot = slots[side === "left" ? "left" : "right"];
  return { x: slot.offsetLeft - ext.offsetLeft, y: slot.offsetTop - ext.offsetTop };
}

function aimAt(side: Side) {
  const p = placeOf(side);
  x.target = p.x;
  y.target = p.y;
  run();
}

function stop() {
  clearInterval(tick);
  tick = 0;
}

function back(why: string) {
  stop();
  at = "off";
  desk.dataset.at = "off";
  aimAt("off");
  if (isOpen("keep")) hide();
  tell(why, "orange");
  say(why);
  play("back");
}

function count() {
  pick("[data-left]").textContent = String(left);
  ring.style.strokeDashoffset = String(100 - (left / 16) * 100);
}

function dock(side: Side, key = false) {
  stop();
  at = side;
  desk.dataset.at = side;
  aimAt(side);
  play("snap");
  left = 16;
  count();
  say(`${words[side]}. Keep this? It goes back in 16 seconds.`);
  show("keep", { focus: key, key, toggle: false });
  tick = window.setInterval(() => {
    left--;
    count();
    if (left <= 0) {
      record("screens", now(), "You let a second screen go back by itself");
      back("Back as it was");
    }
  }, 1000);
}

export function startScreens() {
  ext.addEventListener("pointerdown", (e) => {
    if (e.button) return;
    grab = { x: e.clientX, y: e.clientY, ox: x.value, oy: y.value, moved: false, id: e.pointerId };
    ext.setPointerCapture(e.pointerId);
  });
  ext.addEventListener("pointermove", (e) => {
    if (!grab) return;
    const dx = e.clientX - grab.x;
    const dy = e.clientY - grab.y;
    if (!grab.moved && Math.hypot(dx, dy) < 6) return;
    if (!grab.moved) {
      grab.moved = true;
      stop();
      if (isOpen("keep")) hide();
      desk.dataset.dragging = "";
      desk.dataset.at = "off";
      play("lift");
    }
    x.target = grab.ox + dx;
    y.target = grab.oy + dy;
    const side = nearest();
    slots.left.classList.toggle("lit", side === "left");
    slots.right.classList.toggle("lit", side === "right");
    run();
  });
  const nearest = (): "left" | "right" | null => {
    const r = desk.getBoundingClientRect();
    const e = ext.getBoundingClientRect();
    const middle = (e.left + e.width / 2 - r.left) / r.width;
    if (e.bottom < r.top - 40) return null;
    if (y.target < placeOf("left").y - r.height * 0.55 && at === "off" && Math.abs(x.target) < 24) return null;
    return clamp(middle) < 0.5 ? "left" : "right";
  };
  const drop = () => {
    if (!grab) return;
    const moved = grab.moved;
    grab = null;
    delete desk.dataset.dragging;
    slots.left.classList.remove("lit");
    slots.right.classList.remove("lit");
    if (!moved) return;
    const side = nearest();
    if (side) dock(side);
    else back("Unplugged");
  };
  for (const end of ["pointerup", "pointercancel", "lostpointercapture"]) ext.addEventListener(end, drop);
  let slid = false;
  ext.addEventListener("pointermove", () => (slid = !!grab?.moved || slid));
  ext.addEventListener("click", (e) => {
    e.stopPropagation();
    if (!slid) show("place", { key: e.detail === 0 });
    slid = false;
  });
  ext.addEventListener("keydown", (e) => {
    const side = { ArrowLeft: "left", ArrowRight: "right" }[e.key] as Side | undefined;
    if (!side) return;
    e.preventDefault();
    dock(side);
  });
  for (const b of document.querySelectorAll<HTMLElement>("[data-place]")) b.addEventListener("click", (e) => {
    e.stopPropagation();
    dock(b.dataset.place as Side, e.detail === 0);
  });
  pick("[data-keep]").addEventListener("click", (e) => {
    e.stopPropagation();
    stop();
    hide(e.detail === 0);
    tell("Kept, for next time too", "green");
    say("Kept. kuwai remembers it for the next time you plug this screen in.");
    play("yes");
    record("screens", now(), `You put a second screen ${at === "same" ? "on the same picture" : words[at].toLowerCase()}`);
  });
  new ResizeObserver(() => {
    const p = placeOf(at);
    x.jump(p.x);
    y.jump(p.y);
    run();
  }).observe(desk);
}
