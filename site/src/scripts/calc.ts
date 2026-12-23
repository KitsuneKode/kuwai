export function calc(text: string): number | null {
  const tokens = text.replace(/\s|,/g, "").match(/\d+\.?\d*|\.\d+|[-+*/%^()]|./g) ?? [];
  let at = 0;
  const next = () => tokens[at];
  const atom = (): number => {
    const t = tokens[at++];
    if (t === "(") {
      const v = sum();
      if (tokens[at++] !== ")") throw 0;
      return v;
    }
    if (t === "-") return -power();
    if (t === undefined || !/^[\d.]/.test(t)) throw 0;
    return Number(t);
  };
  const power = (): number => {
    const base = atom();
    if (next() !== "^") return base;
    at++;
    return base ** power();
  };
  const product = (): number => {
    let v = power();
    for (let op = next(); op === "*" || op === "/" || op === "%"; op = next()) {
      at++;
      const b = power();
      v = op === "*" ? v * b : op === "/" ? v / b : v % b;
    }
    return v;
  };
  const sum = (): number => {
    let v = product();
    for (let op = next(); op === "+" || op === "-"; op = next()) {
      at++;
      const b = product();
      v = op === "+" ? v + b : v - b;
    }
    return v;
  };
  try {
    const v = sum();
    return at === tokens.length && Number.isFinite(v) ? Number(v.toPrecision(12)) : null;
  } catch {
    return null;
  }
}
