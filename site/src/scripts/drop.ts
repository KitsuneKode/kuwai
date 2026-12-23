import { all, pick, record, say } from "./dom";
import { now } from "./day";
import { hide, hush, isOpen, onClose, reach, show, tell } from "./island";
import { play } from "./sound";
import { loop, Spring, still } from "./spring";

const phone = pick("[data-phone]");
const landed = pick("[data-landed-thumb]");
let chosen: HTMLElement | null = null;
let getting = 0;

function arrive(file: HTMLElement) {
  delete phone.dataset.got;
  landed.className = pick(".thumb", file).className;
  pick("[data-landed-name]").textContent = file.dataset.file!;
  clearTimeout(getting);
  getting = window.setTimeout(() => {
    phone.dataset.got = "";
    phone.setAttribute("aria-label", `A phone. ${file.dataset.file} has arrived and is saved`);
    tell("On your phone", "green");
    say(`${file.dataset.file} is on your phone.`);
    play("sent");
  }, still() ? 0 : 620);
}

function send(file: HTMLElement, target: string) {
  const name = file.dataset.file!;
  if (target === "phone") {
    if (isOpen("drop")) hide();
    tell("Sending to your phone", "blue", 0);
    arrive(file);
    record("phone", now(), `You sent ${name} to your phone`);
  } else if (target === "keep") {
    if (isOpen("drop")) hide();
    tell("Kept in the island", "green");
    say(`${name} is kept in the island.`);
    play("yes");
    record("kept", now(), `You kept ${name} in the island`);
  } else show("code");
}

function file(el: HTMLElement) {
  let ghost: HTMLElement | null = null;
  let start = { x: 0, y: 0 };
  let off = { x: 0, y: 0 };
  let lit: HTMLElement | null = null;
  let dragged = false;
  let leaving = false;
  const x = new Spring(0, 0.3);
  const y = new Spring(0, 0.3);
  const size = new Spring(1, 0.01);
  const put = () => ghost && (ghost.style.transform = `translate3d(${x.value}px, ${y.value}px, 0) scale(${size.value})`);
  const run = loop((dt) => {
    const done = [x.step(dt, leaving ? "surfaceIn" : "drag"), y.step(dt, leaving ? "surfaceIn" : "drag"), size.step(dt, "surfaceIn")].every(Boolean);
    put();
    if (done && leaving) {
      ghost?.remove();
      ghost = null;
      leaving = false;
      el.removeAttribute("data-away");
    }
    return done;
  });

  el.addEventListener("pointerdown", (e) => {
    if (e.button || leaving) return;
    start = { x: e.clientX, y: e.clientY };
    dragged = false;
    el.setPointerCapture(e.pointerId);
  });
  el.addEventListener("pointermove", (e) => {
    if (!el.hasPointerCapture(e.pointerId)) return;
    if (!ghost) {
      if (Math.hypot(e.clientX - start.x, e.clientY - start.y) < 6) return;
      const thumb = pick(".thumb", el);
      const r = thumb.getBoundingClientRect();
      off = { x: start.x - r.left, y: start.y - r.top };
      if (r.width < 90) off = { x: 52, y: 60 };
      ghost = document.createElement("div");
      ghost.className = "ghost";
      ghost.append(thumb.cloneNode());
      document.body.append(ghost);
      x.jump(r.left);
      y.jump(r.top);
      size.jump(1);
      size.target = 1.06;
      dragged = true;
      el.dataset.away = "";
      play("lift");
      tell("Drop it here", "blue", 0);
    }
    x.target = e.clientX - off.x;
    y.target = e.clientY - off.y;
    const away = Math.abs(e.clientX - innerWidth / 2);
    const island = reach();
    if (!isOpen("drop") && e.clientY < 120 && away < Math.max(150, island.w / 2 + 40)) show("drop", { focus: false });
    else if (isOpen("drop") && (e.clientY > island.h + 130 || away > island.w / 2 + 130)) hide();
    const under = isOpen("drop") ? document.elementsFromPoint(e.clientX, e.clientY).find((n) => n.closest("[data-target]"))?.closest<HTMLElement>("[data-target]") ?? null : null;
    if (under !== lit) {
      lit?.classList.remove("lit");
      lit = under;
      lit?.classList.add("lit");
      size.target = lit ? 0.72 : 1.06;
    }
    run();
  });
  const end = () => {
    if (!ghost || leaving) return;
    leaving = true;
    const target = lit;
    lit?.classList.remove("lit");
    lit = null;
    if (target) {
      const r = target.getBoundingClientRect();
      x.target = r.left + r.width / 2 - 52;
      y.target = r.top + 10;
      size.target = 0;
      hush();
      send(el, target.dataset.target!);
    } else {
      const r = pick(".thumb", el).getBoundingClientRect();
      x.target = r.left;
      y.target = r.top;
      size.target = r.width / 104;
      if (isOpen("drop")) hide();
      hush();
    }
    run();
  };
  for (const kind of ["pointerup", "pointercancel", "lostpointercapture"]) el.addEventListener(kind, end);
  el.addEventListener("click", (e) => {
    e.stopPropagation();
    if (dragged) {
      dragged = false;
      return;
    }
    chosen = el;
    pick("[data-file-name]").textContent = el.dataset.file!;
    show("drop", { key: e.detail === 0 });
  });
  el.addEventListener("dragstart", (e) => e.preventDefault());
  el.addEventListener("pointerdown", () => {
    chosen = el;
    pick("[data-file-name]").textContent = el.dataset.file!;
  });
}

export function startDrop() {
  for (const el of all("[data-file]")) file(el);
  for (const b of all("[data-target]")) b.addEventListener("click", (e) => {
    e.stopPropagation();
    if (chosen) send(chosen, b.dataset.target!);
  });
  onClose("drop", () => all(".targets .lit").forEach((b) => b.classList.remove("lit")));
}
