import { expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { surface } from "../helpers/surfaces.mjs";

const bar = surface("shell/modules/island/IslandBar.qml");

test("a panel's title and status stop before the section tabs, cut with … instead of running under them", () => {
  expect(bar).toMatch(/id: secRow\n\s*visible: win\.sectioned\n\s*anchors \{ right: panelCloseBtn\.left/);
  expect(bar).toMatch(/id: headRow\n\s*readonly property real room: Math\.max\(0, \(stripPower\.visible \? stripPower\.x : secRow\.x\) - Theme\.s3 - x\)/);
  const head = bar.slice(bar.indexOf('id: headRow'), bar.indexOf('id: headRow') + 1800);
  expect(head).toMatch(/id: headTitle[\s\S]*?width: Math\.min\(implicitWidth, headRow\.room\)[\s\S]*?elide: Text\.ElideRight/);
  expect(head).toMatch(/readonly property real room: headRow\.room - headTitle\.width - headRow\.spacing[\s\S]*?width: Math\.min\(implicitWidth, room\)[\s\S]*?elide: Text\.ElideRight/);
});
