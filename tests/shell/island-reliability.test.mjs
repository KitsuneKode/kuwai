import { expect, test } from 'bun:test';
import { functions } from '../helpers/qml.mjs';
import { readFileSync } from 'node:fs';
import { surface } from "../helpers/surfaces.mjs";

test('minimized windows return to the workspace of the clicked island', () => {
  const calls = [];
  let closed = 0;
  const s = functions('shell/modules/island/IslandSplit.qml', ['bringBack'], {
    bar: { screenWs: { id: 12 } },
    Island: { closeSpecial() { closed++; } },
    Hyprland: { focusedWorkspace: { id: 2 }, dispatch(value) { calls.push(value); } },
  });
  s.bringBack({address:'abc123'});
  expect(closed).toBe(1);
  expect(Number(calls[0].match(/workspace\s*=\s*(\d+)/)[1])).toBe(12);
});

test('already prefixed window addresses are not prefixed twice', () => {
  const calls = [];
  const s = functions('shell/modules/island/IslandSplit.qml', ['bringBack'], {
    bar: {screenWs:{id:1}}, Island: {closeSpecial(){}}, Hyprland: {focusedWorkspace:{id:1},dispatch(v){calls.push(v);}},
  });
  s.bringBack({address:'0xabc123'});
  expect(calls.join()).not.toContain('0x0x');
});

test('invalid window addresses never dispatch and invalid workspace data uses a safe fallback', () => {
  const calls = [];
  const s = functions('shell/modules/island/IslandSplit.qml', ['bringBack'], {
    bar:{screenWs:{id:'broken'}}, Island:{closeSpecial(){}}, Hyprland:{focusedWorkspace:{id:7},dispatch(v){calls.push(v);}},
  });
  s.bringBack({address:"x'});error('bad')"});
  expect(calls).toHaveLength(0);
  s.bringBack({address:'abc'});
  expect(calls[0]).toContain('workspace = 7');
});

test('rotated monitor hot bands use logical rotated width', () => {
  const s = functions('shell/services/Pointer.qml', ['inHotBand'], {
    hotBand:140, Hyprland:{monitors:{values:[{lastIpcObject:{x:0,y:0,width:1920,height:1080,scale:1,transform:1}}]}},
  });
  expect(s.inHotBand(1500,20)).toBe(false);
  expect(s.inHotBand(1000,20)).toBe(true);
});

function wantsProximity(values = {}) {
  expect(surface("shell/modules/island/IslandBar.qml")).toContain("readonly property alias wantsProximity: proximity.wantsProximity");
  const source = readFileSync(new URL('../../shell/modules/island/IslandProximity.qml', import.meta.url), 'utf8');
  const all = {showBar:true,screenFullscreen:false,hovered:false,tucked:false,near:false,
    Settings:{islandProximity:true,islandRest:'minimal'},restRow:{compact:true},
    Saver:{showing:false,locked:false,screensOff:false},...values};
  const {near, Settings, Saver, ...win} = all;
  const scope = {near, Settings, Saver, win};
  const available = source.match(/readonly property bool proximityAvailable: (.+)/);
  if (available) scope.proximityAvailable = new Function('s','with(s){return '+available[1]+'}')(scope);
  return new Function('s','with(s){return '+source.match(/readonly property bool wantsProximity: (.+)/)[1]+'}')(scope);
}

test('hidden and fullscreen surfaces do not keep proximity sampling alive', () => {
  for (const key of ['showing','locked','screensOff']) {
    expect(wantsProximity({Saver:{showing:false,locked:false,screensOff:false,[key]:true}})).toBe(false);
  }
  expect(wantsProximity({screenFullscreen:true})).toBe(false);
  expect(wantsProximity({showBar:false})).toBe(false);
  expect(wantsProximity()).toBe(true);
});

test('auto proximity keeps tracking the exit after its compact row expands', () => {
  expect(wantsProximity({Settings:{islandProximity:true,islandRest:'auto'},restRow:{compact:false},near:true})).toBe(true);
});

test('pointer subscriptions are idempotent across initialization and rapid visibility changes', () => {
  let held = 0;
  const s = functions('shell/modules/island/IslandProximity.qml', ['syncPointerRequest'], {
    pointerReady:false, wantsProximity:true, proximitySubscribed:false,
    Pointer:{want(){held++;},unwant(){held--; if(held<0) throw new Error('unbalanced');}},
  });
  s.syncPointerRequest();
  expect(held).toBe(0);
  s.pointerReady = true;
  for(let i=0;i<100;i++) {
    s.wantsProximity = true;
    s.syncPointerRequest(); s.syncPointerRequest();
    expect(held).toBe(1);
    s.wantsProximity = false;
    s.syncPointerRequest(); s.syncPointerRequest();
    expect(held).toBe(0);
  }
});

function pointerSample(value, now = 1200) {
  const source = readFileSync(new URL('../../shell/services/Pointer.qml', import.meta.url), 'utf8');
  const body = source.match(/onRead: data => \{([\s\S]*?)\n            \}/)[1];
  const root = {x:100,y:20,t:1000,vx:0,vy:0,speed:0,hot:false,inHotBand(){return true;}};
  const sock = {connected:true};
  new Function('root','sock','data','Date',body)(root,sock,'{' + value,{now:()=>now});
  return root;
}

test('malformed pointer coordinates cannot overwrite the last valid sample', () => {
  for (const value of ['"x":"bad","y":12', '"x":null,"y":12', '"x":1e309,"y":12']) {
    expect(pointerSample(value)).toMatchObject({x:100,y:20,t:1000,speed:0});
  }
});

test('clock rollback or duplicate sample times do not manufacture huge velocities', () => {
  expect(pointerSample('"x":200,"y":30', 1000).speed).toBe(0);
  expect(pointerSample('"x":200,"y":30', 900).speed).toBe(0);
});

test('stationary sampling backs off inside the freshness window and resets on motion or edge entry', () => {
  const path = 'shell/services/Pointer.qml';
  const source = readFileSync(new URL('../../' + path, import.meta.url), 'utf8');
  const interval = new Function('root', 'return ' + source.match(/interval: (.*)/)[1]);
  const body = source.match(/onRead: data => \{([\s\S]*?)\n            \}/)[1];
  const sample = new Function('root','sock','data','Date',body);
  const root = pointerSample('"x":100,"y":20');
  const sock = { connected: false };
  for (let i = 0; i < 10; ++i)
    sample(root, sock, '{"x":100,"y":20', { now: () => root.t + interval(root) });
  expect(interval(root)).toBeGreaterThan(80);
  expect(interval(root)).toBeLessThan(250);
  sample(root, sock, '{"x":101,"y":20', { now: () => root.t + interval(root) });
  expect(interval(root)).toBe(80);
  const s = functions(path, ['sampleNow'], { wanted: 1, stillSamples: 8, sock });
  s.sampleNow();
  expect(s.stillSamples).toBe(0);
  expect(sock.connected).toBe(true);
});
