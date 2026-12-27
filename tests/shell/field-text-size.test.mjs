import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { Glob } from "bun";

test("what is typed in a field grows with Text size, as its placeholder does", () => {
  const small = [];
  for (const path of new Glob("shell/{components,modules}/**/*.qml").scanSync(".")) {
    if (path.includes("/assistant/")) continue;
    const src = readFileSync(path, "utf8");
    for (const m of src.match(/\b(TextInput|LineInput|TextEdit|TextField) \{[\s\S]*?font\.pixelSize: [^\n;]+/g) || []) {
      const size = m.slice(m.lastIndexOf("font.pixelSize:") + 15).trim();
      if (!/Theme\.sp\(|textScale|effectivePx|px\b/.test(size)) small.push(path + ": " + size);
    }
  }
  expect(small).toEqual([]);
});
