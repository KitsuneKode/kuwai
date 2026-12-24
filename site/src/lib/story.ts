import { gradient, lightness } from "./sky";

export const CATEGORY = "kuwai · A Hyprland desktop for Arch Linux";
export const BEFORE = "Still running, or waiting for you?";
export const AFTER = "You said yes. The headline changed.";
export const REFUSED = "You said no. The headline stays.";
export const COMMAND = "rm -rf dist && bun run build";

export const hours = { ask: 6.17, jump: 9.5, phone: 13.05, share: 14.75, screens: 17.25, game: 21.2, proof: 23.4, before: 30.05, install: 31.85, next: 32.5, sponsor: 33.1 } as const;
export type Scene = keyof typeof hours;

export function ground(scene: Scene): string {
  const h = hours[scene];
  return `--sky:${gradient(h, 0)};--sky-dim:${gradient(h, 1)}`;
}

export const bright = (scene: Scene) => lightness(hours[scene], 0) > 0.45;
