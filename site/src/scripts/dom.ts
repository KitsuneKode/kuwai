export const pick = <T extends Element = HTMLElement>(q: string, from: ParentNode = document) => from.querySelector<T>(q)!;
export const all = <T extends Element = HTMLElement>(q: string, from: ParentNode = document) => [...from.querySelectorAll<T>(q)];
export const root = document.documentElement;
export const clamp = (n: number, low = 0, high = 1) => Math.min(high, Math.max(low, n));
const said = pick("#said");
export const say = (text: string) => (said.textContent = text);

export type Did = { key: string; hour: number; words: string };
export const diary: Did[] = [];
export function record(key: string, hour: number, words: string) {
  const was = diary.find((d) => d.key === key);
  if (was) Object.assign(was, { hour, words });
  else diary.push({ key, hour, words });
  document.dispatchEvent(new Event("kuwai:did"));
}
