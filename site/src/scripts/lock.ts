import { all, diary, pick, root } from "./dom";
import { sky, time } from "./day";
import { play } from "./sound";
import { still } from "./spring";

const lock = pick("#lock");
const list = pick("[data-did]");
const pill = pick("[data-unlock]");
const save = pick("[data-save]");
let typed = 0;
let seen = false;

function told() {
  if (!diary.length) return;
  list.replaceChildren(
    ...[...diary].sort((a, b) => a.hour - b.hour).slice(-5).map((did) => {
      const li = document.createElement("li");
      const words = document.createElement("span");
      words.textContent = did.words;
      const at = document.createElement("time");
      at.textContent = time(did.hour);
      li.append(words, at);
      return li;
    }),
  );
}

function type(n: number) {
  typed = n;
  pill.toggleAttribute("data-typed", n > 0);
  all("[data-dots] i").forEach((dot, i) => dot.classList.toggle("on", i < n));
  if (n >= 5) unlock();
}

function unlock() {
  play("open");
  lock.dataset.unlocked = "";
  pick("#install").scrollIntoView({ behavior: still() ? "auto" : "smooth" });
  setTimeout(() => {
    delete lock.dataset.unlocked;
    type(0);
  }, 1500);
}

function picture() {
  const W = 1200;
  const H = 1500;
  const out = document.createElement("canvas");
  out.width = W;
  out.height = H;
  const c = out.getContext("2d")!;
  sky.draw();
  const from = sky.canvas;
  const s = Math.max(W / from.width, H / from.height);
  const w = from.width * s;
  c.drawImage(from, W - w * 0.86 > 0 ? 0 : Math.max(W - w, -(w * 0.74 - W / 2)), 0, w, from.height * s);
  c.fillStyle = "#fff";
  c.textAlign = "center";
  c.font = "500 44px Geist, sans-serif";
  c.fillText("My day on kuwai", W / 2, 210);
  c.font = "600 300px Geist, sans-serif";
  c.fillText(time(), W / 2, 480);
  const rows = [...diary].sort((a, b) => a.hour - b.hour).slice(-5);
  rows.forEach((did, i) => {
    const y = 600 + i * 112;
    c.fillStyle = "rgba(24, 24, 27, 0.78)";
    c.beginPath();
    c.roundRect(170, y, W - 340, 92, 28);
    c.fill();
    c.font = "500 32px Geist, sans-serif";
    c.fillStyle = "#fff";
    c.textAlign = "left";
    c.fillText(did.words, 206, y + 57);
    c.textAlign = "right";
    c.fillStyle = "rgba(255, 255, 255, 0.72)";
    c.fillText(time(did.hour), W - 206, y + 57);
  });
  c.textAlign = "center";
  c.fillStyle = "#fff";
  c.font = "500 34px Geist, sans-serif";
  c.fillText("kuwai.kitsunekode.in", W / 2, H - 90);
  out.toBlob(async (blob) => {
    if (!blob) return;
    const file = new File([blob], "my-day-on-kuwai.png", { type: "image/png" });
    if (matchMedia("(pointer: coarse)").matches && navigator.canShare?.({ files: [file] })) {
      try {
        await navigator.share({ files: [file], url: "https://kuwai.kitsunekode.in" });
      } catch {}
      return;
    }
    const a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = file.name;
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 4000);
  }, "image/png");
}

export function startLock() {
  document.addEventListener("kuwai:did", told);
  new IntersectionObserver(([entry]) => {
    seen = entry.isIntersecting;
    save.hidden = !sky.ok || !diary.length;
    if (!seen) type(0);
  }, { threshold: 0.6 }).observe(lock);
  pill.addEventListener("click", (e) => {
    e.stopPropagation();
    unlock();
  });
  save.addEventListener("click", picture);
  addEventListener("keydown", (e) => {
    if (!seen || root.dataset.playing !== undefined || e.ctrlKey || e.metaKey || e.altKey || (e.target as Element).matches?.("input, textarea")) return;
    if (e.key === "Backspace") return type(Math.max(0, typed - 1));
    if (e.key === "Escape") return type(0);
    if (e.key === "Enter" && typed) {
      e.preventDefault();
      return unlock();
    }
    if (e.key.length === 1 && e.key !== " " && !e.repeat) {
      e.preventDefault();
      type(typed + 1);
    }
  });
}
