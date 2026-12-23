import { all, clamp, pick, record, say } from "./dom";
import { now } from "./day";
import { tell } from "./island";
import { play } from "./sound";
import { loop, Spring } from "./spring";

type Zone = "left" | "right" | "top" | "top-left" | "top-right" | "bottom-left" | "bottom-right";
type Rect = { x: number; y: number; w: number; h: number };
const names: Record<Zone, string> = { left: "Left half", right: "Right half", top: "Maximised", "top-left": "Top left quarter", "top-right": "Top right quarter", "bottom-left": "Bottom left quarter", "bottom-right": "Bottom right quarter" };
const GAP = 12;
const MID = 14;

const stage = pick("[data-stage]");
const frame = pick("[data-frame]");
let front = 3;
let placed = 0;

function usable(): Rect {
  const r = stage.getBoundingClientRect();
  const y = Math.max(0, 40 - r.top);
  return { x: 0, y, w: r.width, h: Math.max(240, Math.min(r.height, innerHeight - r.top) - y) };
}

function zoneAt(x: number, y: number, u: Rect, edge: number): Zone | null {
  const band = Math.min(180, Math.floor(u.h * 0.18));
  const side = x <= u.x + edge ? "left" : x >= u.x + u.w - edge ? "right" : null;
  if (side) return y <= u.y + band ? `top-${side}` : y >= u.y + u.h - band ? `bottom-${side}` : side;
  return y <= u.y + edge ? "top" : null;
}

function rectOf(zone: Zone, u: Rect): Rect {
  if (zone === "top") return { x: u.x + GAP, y: u.y + GAP, w: u.w - GAP * 2, h: u.h - GAP * 2 };
  const w = Math.floor((u.w - GAP * 2 - MID) / 2);
  const x = zone.includes("left") ? u.x + GAP : u.x + GAP + MID + w;
  if (zone === "left" || zone === "right") return { x, y: u.y + GAP, w, h: u.h - GAP * 2 };
  const h = Math.floor((u.h - GAP * 2 - MID) / 2);
  return { x, y: zone.includes("top") ? u.y + GAP : u.y + GAP + MID + h, w, h };
}

const tick = (task: string) => pick(`[data-task="${task}"]`).classList.add("done");

function win(el: HTMLElement) {
  const grip = pick("[data-grip]", el);
  const home = getComputedStyle(el);
  const share = (n: string) => Number(home.getPropertyValue(n));
  const own = { x: share("--x"), y: share("--y"), w: share("--w"), h: share("--h") };
  const s = { x: new Spring(0), y: new Spring(0), w: new Spring(0), h: new Spring(0) };
  let zone: Zone | null = null;
  let size = { w: 0, h: 0 };
  let grab: { x: number; y: number; fx: number; fy: number; moved: boolean } | null = null;
  let over: Zone | null = null;
  let at = { x: 0, y: 0 };

  const put = () => {
    el.style.transform = `translate3d(${s.x.value}px, ${s.y.value}px, 0)`;
    el.style.width = `${s.w.value}px`;
    el.style.height = `${s.h.value}px`;
  };
  const hang = () => {
    s.x.jump(at.x - grab!.fx * s.w.value);
    s.y.jump(at.y - grab!.fy);
  };
  const run = loop((dt) => {
    const w = s.w.step(dt, "surfaceIn");
    const h = s.h.step(dt, "surfaceIn");
    let still = true;
    if (grab) hang();
    else still = [s.x.step(dt, "surfaceIn"), s.y.step(dt, "surfaceIn")].every(Boolean);
    put();
    return w && h && still;
  });
  const go = (r: Partial<Rect>) => {
    for (const k of ["x", "y", "w", "h"] as const) if (r[k] !== undefined) s[k].target = r[k];
    run();
  };
  const raise = () => {
    for (const other of all(".flying", stage)) other.removeAttribute("data-front");
    el.dataset.front = "";
    el.style.zIndex = String(++front);
  };
  const lay = (jump: boolean) => {
    const W = stage.clientWidth;
    const H = stage.clientHeight;
    size = { w: own.w * W, h: own.h * H };
    const r = zone ? rectOf(zone, usable()) : { x: own.x * W, y: own.y * H, ...size };
    if (jump) for (const k of ["x", "y", "w", "h"] as const) s[k].jump(r[k]);
    else go(r);
    put();
  };
  const land = (to: Zone | null) => {
    if (to) {
      const u = usable();
      zone = to;
      go(rectOf(to, u));
      play("snap");
      tell(names[to]);
      say(`${el.dataset.win}: ${names[to]}`);
      tick(to === "top" ? "full" : to.includes("-") ? "quarter" : "half");
      placed++;
      record("windows", now(), placed === 1 ? "You put a window where you wanted it" : `You put windows where you wanted them, ${placed} times`);
    } else {
      own.x = s.x.value / stage.clientWidth;
      own.y = s.y.value / stage.clientHeight;
    }
  };
  const free = (x?: number, y?: number) => {
    if (!zone) return;
    zone = null;
    go({ ...size, x: x ?? own.x * stage.clientWidth, y: y ?? own.y * stage.clientHeight });
    tick("own");
  };
  const preview = (to: Zone | null) => {
    if (to === over) return;
    const first = !over;
    over = to;
    frame.classList.toggle("on", !!to);
    if (!to) return;
    const r = rectOf(to, usable());
    const set = (q: Rect, ms: number) => {
      frame.style.transition = `opacity 140ms, transform ${ms}ms var(--ease-out), width ${ms}ms var(--ease-out), height ${ms}ms var(--ease-out)`;
      frame.style.transform = `translate(${q.x}px, ${q.y}px)`;
      frame.style.width = `${q.w}px`;
      frame.style.height = `${q.h}px`;
    };
    if (first) {
      set({ x: s.x.value, y: s.y.value, w: s.w.value, h: s.h.value }, 0);
      frame.getBoundingClientRect();
    }
    set(r, 220);
    frame.style.zIndex = String(front - 1);
  };

  el.addEventListener("pointerdown", raise);
  grip.addEventListener("focus", raise);
  grip.addEventListener("pointerdown", (e) => {
    if (e.button) return;
    const r = stage.getBoundingClientRect();
    at = { x: e.clientX - r.left, y: e.clientY - r.top };
    grab = { x: at.x, y: at.y, fx: clamp((at.x - s.x.value) / s.w.value), fy: at.y - s.y.value, moved: false };
    grip.setPointerCapture(e.pointerId);
    el.dataset.held = "";
    play("lift");
    run();
  });
  grip.addEventListener("pointermove", (e) => {
    if (!grab) return;
    const r = stage.getBoundingClientRect();
    at = { x: e.clientX - r.left, y: e.clientY - r.top };
    if (!grab.moved && Math.hypot(at.x - grab.x, at.y - grab.y) > 16) {
      grab.moved = true;
      if (zone) {
        zone = null;
        s.w.target = size.w;
        s.h.target = size.h;
        tick("own");
      }
    }
    if (grab.moved) preview(zoneAt(at.x, at.y, usable(), e.pointerType === "touch" ? 30 : 14));
    run();
  });
  const drop = () => {
    if (!grab) return;
    const to = grab.moved ? over : null;
    const moved = grab.moved;
    hang();
    grab = null;
    delete el.dataset.held;
    preview(null);
    if (to) land(to);
    else if (moved) {
      s.x.target = clamp(s.x.value, 60 - s.w.target, stage.clientWidth - 60);
      s.y.target = clamp(s.y.value, 0, stage.clientHeight - 40);
      own.x = s.x.target / stage.clientWidth;
      own.y = s.y.target / stage.clientHeight;
      run();
    } else if (zone) go(rectOf(zone, usable()));
  };
  for (const end of ["pointerup", "pointercancel", "lostpointercapture"]) grip.addEventListener(end, drop);
  grip.addEventListener("keydown", (e) => {
    const side = zone?.includes("left") ? "left" : zone?.includes("right") ? "right" : null;
    let to: Zone | null | undefined;
    if (e.key === "ArrowLeft") to = "left";
    else if (e.key === "ArrowRight") to = "right";
    else if (e.key === "ArrowUp") to = side && !zone!.startsWith("top") ? (zone!.startsWith("bottom") ? side : `top-${side}`) : "top";
    else if (e.key === "ArrowDown") to = side && !zone!.startsWith("bottom") ? (zone!.startsWith("top") ? side : `bottom-${side}`) : null;
    if (to === undefined) return;
    e.preventDefault();
    if (to) land(to);
    else if (zone) {
      free();
      tell("Its own size again");
      say(`${el.dataset.win}: its own size again`);
    }
  });
  return lay;
}

export function startWindows() {
  const wins = all(".flying", stage).map(win);
  stage.dataset.live = "";
  for (const lay of wins) lay(true);
  let w = stage.clientWidth;
  new ResizeObserver(() => {
    if (stage.clientWidth === w) return;
    w = stage.clientWidth;
    for (const lay of wins) lay(true);
  }).observe(stage);
}
