export const tiers = {
  surfaceIn: [300, 27.7],
  surfaceOut: [560, 47.3],
  surfaceKeyIn: [560, 47.3],
  surfaceKeyOut: [900, 60],
} as const;
export type Tier = keyof typeof tiers;

export const still = () =>
  matchMedia("(prefers-reduced-motion: reduce)").matches || document.documentElement.hasAttribute("data-still");

export class Spring {
  value: number;
  target: number;
  velocity = 0;
  constructor(at: number) {
    this.value = this.target = at;
  }
  step(seconds: number, tier: Tier): boolean {
    if (still()) this.value = this.target;
    const [k, c] = tiers[tier];
    for (let left = Math.min(seconds, 0.12); left > 0; left -= 0.002) {
      const h = Math.min(left, 0.002);
      this.velocity += (-k * (this.value - this.target) - c * this.velocity) * h;
      this.value += this.velocity * h;
    }
    if (Math.abs(this.value - this.target) < 0.05 && Math.abs(this.velocity) < 1) {
      this.value = this.target;
      this.velocity = 0;
      return true;
    }
    return false;
  }
}
