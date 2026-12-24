import { calc } from "./calc";
import { pick, root } from "./dom";
import { aim, hide, isOpen, onOpen, show } from "./island";
import { setLook } from "./day";

type Row = { title: string; kind: string; go: () => void };
const field = pick<HTMLInputElement>(".field input");
const rows = pick("#rows");
let shown: Row[] = [];
let chosen = 0;
let manual: Row[] | null = null;
const visit = (href: string) => () => {
  hide();
  root.classList.add("all");
  location.href = href;
};
const places: Row[] = [
  { title: "Install kuwai", kind: "This page", go: visit("#install") },
  { title: "Will this break my setup?", kind: "This page", go: visit("#setup") },
  { title: "Your first ten minutes", kind: "Manual", go: visit("/docs/first-ten-minutes/") },
  { title: "Notifications", kind: "Open", go: () => show("notes") },
  { title: "Turn light or dark", kind: "Do it here", go: () => setLook(root.dataset.scheme === "light" ? "dark" : "light") },
];

async function index() {
  if (manual) return;
  manual = [];
  try {
    const got = (await (await fetch("/palette.json")).json()) as [string, string, string][];
    manual = got.map(([title, kind, href]) => ({ title, kind, go: visit(href) }));
    list();
  } catch {
    manual = null;
  }
}

function list() {
  const q = field.value.trim().toLowerCase();
  if (q.startsWith("=")) {
    const v = calc(q.slice(1));
    const words = v === null ? "…" : v.toLocaleString("en-GB", { maximumFractionDigits: 10 });
    shown = [{ title: words, kind: `${q.slice(1).replace(/\*/g, "×").replace(/\//g, "÷")} =`, go: () => navigator.clipboard?.writeText(words) }];
  } else if (q) {
    const words = q.split(/\s+/);
    const found = [...places, ...(manual ?? [])].filter((r) => words.every((w) => `${r.title} ${r.kind}`.toLowerCase().includes(w)));
    found.sort((a, b) => Number(b.title.toLowerCase().startsWith(q)) - Number(a.title.toLowerCase().startsWith(q)));
    shown = found.slice(0, 6);
  } else shown = places;
  rows.classList.toggle("sum", q.startsWith("="));
  rows.replaceChildren(
    ...(shown.length ? shown : [{ title: "No page has those words", kind: "", go: () => {} }]).map((row, i) => {
      const li = document.createElement("li");
      li.id = `row-${i}`;
      li.role = "option";
      const title = document.createElement("span");
      title.textContent = row.title;
      const kind = document.createElement("small");
      kind.textContent = row.kind;
      li.append(title, kind);
      li.addEventListener("pointermove", () => choose(i));
      li.addEventListener("click", (e) => {
        e.stopPropagation();
        row.go();
      });
      return li;
    }),
  );
  choose(0);
  if (isOpen()) aim();
}

function choose(i: number) {
  chosen = i;
  [...rows.children].forEach((li, n) => li.setAttribute("aria-selected", String(n === i)));
  field.setAttribute("aria-activedescendant", `row-${i}`);
}

export function startLauncher() {
  onOpen("launcher", () => {
    field.value = "";
    void index();
    list();
  });
  field.addEventListener("input", list);
  field.addEventListener("keydown", (e) => {
    const step = { ArrowDown: 1, ArrowUp: -1 }[e.key];
    if (step && shown.length) choose((chosen + step + shown.length) % shown.length);
    else if (e.key === "Enter") shown[chosen]?.go();
    else return;
    e.preventDefault();
  });
}
