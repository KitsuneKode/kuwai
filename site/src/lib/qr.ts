import raw from "./qr.txt?raw";

const rows = raw.trimEnd().split("\n");
const quiet = 2;
let path = "";
rows.forEach((row, y) => {
  for (const run of row.matchAll(/#+/g)) path += `M${run.index! + quiet} ${y + quiet}h${run[0].length}v1h-${run[0].length}z`;
});

export const qr = { path, box: `0 0 ${rows[0].length + quiet * 2} ${rows.length + quiet * 2}` };
