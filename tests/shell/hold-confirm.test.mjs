import { expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { functions } from '../helpers/qml.mjs';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');
const hold = read('shell/modules/lock/HoldButton.qml');
const greeter = read('shell/modules/lock/GreeterView.qml');

test('a screen reader press asks to confirm instead of powering off', () => {
  const press = hold.match(/Accessible\.onPressAction: (.+)/)[1];
  expect(press).toBe('btn.askConfirm()');
  let fired = 0, asked = 0;
  const s = { keyboardHolding: true, fired() { fired++; }, confirmRequested() { asked++; } };
  s.btn = s;
  functions('shell/modules/lock/HoldButton.qml', ['askConfirm'], s);
  s.askConfirm();
  expect(fired).toBe(0);
  expect(asked).toBe(1);
  expect(s.keyboardHolding).toBe(false);
});

test('releasing after a completed hold never opens a second confirmation', () => {
  const s = { firedThisHold: true };
  s.btn = s;
  functions('shell/modules/lock/HoldButton.qml', ['releaseHold'], s);
  expect(s.releaseHold()).toBe(false);
  expect(s.firedThisHold).toBe(false);
  expect(s.releaseHold()).toBe(true);
});

test('a short tap or key press routes to confirmation, a hold still acts', () => {
  expect(hold).toMatch(/onTapped: if \(btn\.releaseHold\(\)\) btn\.askConfirm\(\)/);
  expect(hold).toMatch(/if \(btn\.releaseHold\(\)\) btn\.askConfirm\(\);/);
  expect(hold).toMatch(/onFinished: btn\.fireHeld\(\)/);
});

test('every greeter power button confirms through the dialog that focuses Cancel', () => {
  const buttons = greeter.match(/HoldButton \{[^\n]+\}/g);
  expect(buttons.length).toBe(3);
  for (const b of buttons) expect(b).toMatch(/onConfirmRequested: view\.confirmPower\(/);
  expect(greeter).toMatch(/ConfirmationDialog \{\s*id: powerConfirm/);
  const dialog = read('shell/components/ConfirmationDialog.qml');
  expect(dialog).toMatch(/onOpened: cancelBtn\.forceActiveFocus/);
});

test('confirming power does nothing while leaving and clears the pending action', () => {
  let opened = 0;
  const powerConfirm = { open() { opened++; } };
  const s = { lock: { leaving: true, farewell: '' }, pendingPower: '', powerConfirm };
  s.view = s;
  functions('shell/modules/lock/GreeterView.qml', ['confirmPower'], s);
  s.confirmPower({ label: 'Restart' }, 'reboot');
  expect(opened).toBe(0);
  s.lock.leaving = false;
  s.confirmPower({ label: 'Restart' }, 'reboot');
  expect(opened).toBe(1);
  expect(s.pendingPower).toBe('reboot');
  expect(powerConfirm.title).toBe('Restart now?');
  expect(powerConfirm.confirmLabel).toBe('Restart');
});

test('a click on the power row does not send focus back to the password field', () => {
  expect(greeter).toMatch(/!powerConfirm\.visible && !power\.contains\(/);
});

test('arming a note delete from the keyboard moves focus to Cancel', () => {
  const notes = read('shell/modules/notes/NotesPanel.qml');
  expect(notes).toMatch(/root\.confirming = true;\s*if \(keyed\) Qt\.callLater\(\(\) => cancelDelete\.forceActiveFocus/);
});

test('tray icons take Tab focus and open their menu from the keyboard', () => {
  const tray = read('shell/modules/island/TrayRow.qml');
  expect(tray).toContain("Pressable {");
  const button = read('shell/components/Pressable.qml');
  expect(button).toContain("activeFocusOnTab: enabled");
  expect(tray).toContain("handlePointer: false");
  expect(tray).toMatch(/Qt\.Key_Menu/);
  expect(tray).toMatch(/menu\.openByKeys\(\)/);
  expect(button).toMatch(/FocusRing/);
});

test('control tiles ignore key auto-repeat and report expansion', () => {
  const tile = read('shell/components/ui/ControlTile.qml');
  expect(tile).not.toMatch(/Keys\.on/);
  expect(tile).toMatch(/Accessible\.onPressAction: tile\.toggled\(\)/);
  expect(tile).toMatch(/Accessible\.expanded:/);
});

test("Power offers Cancel first to assistive actions and protects active installs", () => {
  const path = "shell/modules/island/PowerPanel.qml";
  const src = read(path);
  expect(src).toContain("Accessible.onPressAction: power.confirmAction(tile.index)");
  expect(src).toContain("Accessible.onPressAction: power.confirmAction(bootRow.at)");
  expect(src).not.toMatch(/Accessible\.onPressAction:.*power\.run/);
  let asked = 0, opened = 0, powerActions = 0;
  const scope = {
    current:0, limitAt: 2, holding:-1, actions:[{id:"lock"}, {id:"reboot", label:"Restart", bye:"reboot"}],
    confirm: {visible:false, open(){asked++;}}, isBoot:()=>false, holds:i=>i===1, letGo(){},
    Updates:{running:false,restartReview:false}, reviewUpdates(){opened++;},
    Island:{close(){}}, Settings:{closeAppsFirst:true}, Leaving:{start(){powerActions++;}}
  };
  functions(path, ["confirmAction","changesSession","run"], scope);
  scope.confirmAction(1);
  expect(asked).toBe(1);
  expect(powerActions).toBe(0);
  scope.Updates.running = true;
  scope.run(1, true);
  expect(opened).toBe(1);
  expect(powerActions).toBe(0);
  scope.Updates.running = false;
  scope.Updates.restartReview = true;
  scope.run(1);
  expect(asked).toBe(2);
  scope.run(1,true);
  expect(powerActions).toBe(1);
});
