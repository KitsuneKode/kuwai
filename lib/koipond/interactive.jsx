const nativeRaf = window.requestAnimationFrame.bind(window);
const nativeCancelRaf = window.cancelAnimationFrame.bind(window);
window.__koiInit = { fps: 60, dpr: 1, fish: 10, rain: 0.25 };
require("./wallpaper/web/main");

(() => {
  const stepMs = 1000 / 60;
  let paused = false;
  let targetFps = 60;
  let lastDraw = 0;
  let simT = 0;
  let nextId = 1;
  const active = new Map();
  const held = [];

  if (document.documentElement) document.documentElement.style.background = "#062a33";
  if (document.body) document.body.style.background = "#062a33";

  const origSet = window.koi && window.koi.set ? window.koi.set.bind(window.koi) : null;
  if (window.koi) {
    window.koi.set = (s) => {
      const wasPaused = paused;
      if (typeof s.paused === "boolean") paused = s.paused;
      if (typeof s.fps === "number" && s.fps > 0) targetFps = s.fps;
      if (origSet) origSet({ ...s, paused: false, fps: 1000 });
      if (wasPaused && !paused) {
        lastDraw = 0;
        simT = 0;
        const queued = held.splice(0);
        for (const cb of queued) window.requestAnimationFrame(cb);
      }
    };
  }

  window.requestAnimationFrame = (cb) => {
    if (paused) {
      held.push(cb);
      return 0;
    }
    const id = nextId++;
    const step = (t) => {
      if (!active.has(id)) return;
      if (paused) {
        active.delete(id);
        held.push(cb);
        return;
      }
      const minGap = targetFps >= 60 ? stepMs - 4.0 : 1000 / targetFps - 2.0;
      if (lastDraw > 0 && t - lastDraw < minGap) {
        active.set(id, nativeRaf(step));
        return;
      }
      active.delete(id);
      const wallDt = lastDraw > 0 ? t - lastDraw : stepMs;
      lastDraw = t;
      if (simT === 0 || wallDt > 80 || Math.abs(t - simT) > 80) {
        simT = t;
      } else if (wallDt >= 11 && wallDt <= 24) {
        simT += stepMs + 0.02;
      } else {
        const steps = Math.max(1, Math.min(4, Math.round(wallDt / stepMs)));
        simT += steps * stepMs + 0.02;
      }
      window.__frames = (window.__frames || 0) + 1;
      cb(simT);
    };
    active.set(id, nativeRaf(step));
    return id;
  };

  window.cancelAnimationFrame = (id) => {
    const raw = active.get(id);
    if (raw !== undefined) {
      active.delete(id);
      nativeCancelRaf(raw);
    } else {
      nativeCancelRaf(id);
    }
  };
})();
