import { gradient, lightness } from "./sky";

export const BEFORE = "One island for everything that needs you";
export const AFTER = "You said yes. Then it ran.";
export const COMMAND = "rm -rf dist && bun run build";

export const hours = { ask: 6.17, windows: 10, phone: 12.5, share: 14.75, screens: 16.75, light: 18, game: 21.2, lock: 23.5, install: 31.4 } as const;
export type Scene = keyof typeof hours;

export function ground(scene: Scene): string {
  const h = hours[scene];
  return `--sky:${gradient(h, 0)};--sky-dim:${gradient(h, 1)}`;
}

export const bright = (scene: Scene) => lightness(hours[scene], 0) > 0.45;
