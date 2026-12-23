export const tiers = {
  surfaceIn: [300, 27.7],
  surfaceOut: [560, 47.3],
  surfaceKeyIn: [560, 47.3],
  surfaceKeyOut: [900, 60],
  slow: [90, 17],
  sun: [26, 9.4],
  drag: [1400, 74],
} as const;
export type Tier = keyof typeof tiers;

const calm = matchMedia("(prefers-reduced-motion: reduce)");
export const still = () => calm.matches || document.documentElement.hasAttribute("data-still");

export class Spring {
  value: number;
  target: number;
  velocity = 0;
  constructor(at: number, readonly rest = 0.05) {
    this.value = this.target = at;
  }
  jump(to: number) {
    this.value = this.target = to;
    this.velocity = 0;
  }
  step(seconds: number, tier: Tier): boolean {
    if (still()) this.value = this.target;
    const [k, c] = tiers[tier];
    for (let left = Math.min(seconds, 0.12); left > 0; left -= 0.002) {
      const h = Math.min(left, 0.002);
      this.velocity += (-k * (this.value - this.target) - c * this.velocity) * h;
      this.value += this.velocity * h;
    }
    if (Math.abs(this.value - this.target) < this.rest && Math.abs(this.velocity) < this.rest * 20) {
      this.value = this.target;
      this.velocity = 0;
      return true;
    }
    return false;
  }
}

export function loop(step: (seconds: number) => boolean): () => void {
  let raf = 0;
  let last = 0;
  const frame = (now: number) => {
    const dt = last ? (now - last) / 1000 : 1 / 60;
    last = now;
    raf = step(dt) ? 0 : requestAnimationFrame(frame);
    if (!raf) last = 0;
  };
  return () => {
    if (!raf) raf = requestAnimationFrame(frame);
  };
}
