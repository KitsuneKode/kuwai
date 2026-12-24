export type RGB = readonly [number, number, number];

export const SUNRISE = 6.4;
export const SUNSET = 18.7;
export const HORIZON = 0.3;

export const palette = {
  nightTop: [0.012, 0.018, 0.036], nightMid: [0.026, 0.04, 0.074], nightLow: [0.075, 0.105, 0.16],
  duskTop: [0.075, 0.1, 0.19], duskMid: [0.3, 0.255, 0.35], duskLow: [0.86, 0.5, 0.33],
  dayTop: [0.58, 0.73, 0.83], dayMid: [0.74, 0.84, 0.895], dayLow: [0.915, 0.945, 0.94],
  nightSea: [0.01, 0.016, 0.03], duskSea: [0.085, 0.09, 0.155], daySea: [0.42, 0.59, 0.67],
  dim: [0.2, 0.235, 0.3],
} satisfies Record<string, RGB>;

export function altitude(hour: number): number {
  const h = ((hour % 24) + 24) % 24;
  if (h >= SUNRISE && h <= SUNSET) return Math.sin((Math.PI * (h - SUNRISE)) / (SUNSET - SUNRISE));
  const past = h > SUNSET ? h - SUNSET : h + 24 - SUNSET;
  return -Math.sin((Math.PI * past) / (24 - SUNSET + SUNRISE));
}

export function sunX(hour: number): number {
  const h = ((hour % 24) + 24) % 24;
  const t = Math.min(1.1, Math.max(0, (h - SUNRISE) / (SUNSET - SUNRISE)));
  return 0.52 + 0.27 * t ** 1.4;
}

const clamp = (n: number) => Math.min(1, Math.max(0, n));
const smooth = (a: number, b: number, n: number) => {
  const t = clamp((n - a) / (b - a));
  return t * t * (3 - 2 * t);
};
const mix = (a: RGB, b: RGB, t: number): RGB => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];
const column = (e: number, low: RGB, mid: RGB, top: RGB) => mix(mix(low, mid, smooth(0, 0.3, e)), top, smooth(0.18, 0.95, e));

export function skyAt(e: number, alt: number, dim: number): RGB {
  const p = palette;
  let c = mix(column(e, p.duskLow, p.duskMid, p.duskTop), column(e, p.nightLow, p.nightMid, p.nightTop), smooth(0.02, -0.36, alt));
  c = mix(c, column(e, p.dayLow, p.dayMid, p.dayTop), smooth(0.02, 0.4, alt));
  const d = dim * smooth(0.02, 0.4, alt);
  return mix(c, [c[0] * p.dim[0], c[1] * p.dim[1], c[2] * p.dim[2]], d);
}

function seaAt(d: number, alt: number, dim: number): RGB {
  const p = palette;
  let deep = mix(p.duskSea, p.nightSea, smooth(0.02, -0.36, alt));
  deep = mix(deep, p.daySea, smooth(0.02, 0.4, alt));
  const k = dim * smooth(0.02, 0.4, alt);
  deep = mix(deep, [deep[0] * p.dim[0], deep[1] * p.dim[1], deep[2] * p.dim[2]], k);
  return mix(skyAt(d * 0.8 + 0.04, alt, dim), deep, 0.4 + 0.3 * d);
}

const css = (c: RGB) => `rgb(${c.map((n) => Math.round(clamp(n) * 255)).join(" ")})`;

export function gradient(hour: number, dim: number, horizon = HORIZON, unit = "%"): string {
  const alt = altitude(hour);
  const stops: string[] = [];
  const sky = (1 - horizon) * 100;
  for (const e of [1, 0.8, 0.6, 0.45, 0.32, 0.22, 0.13, 0.06, 0]) stops.push(`${css(skyAt(e, alt, dim))} ${(sky * (1 - e)).toFixed(1)}${unit}`);
  for (const d of [0, 0.15, 0.4, 0.7, 1]) stops.push(`${css(seaAt(d, alt, dim))} ${(sky + horizon * 100 * d).toFixed(1)}${unit}`);
  return `linear-gradient(${stops.join(",")})`;
}

export const tall = (hour: number, dim: number) => gradient(hour, dim, HORIZON, "lvh");

export function lightness(hour: number, dim: number): number {
  const c = skyAt(0.6, altitude(hour), dim);
  return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
}
