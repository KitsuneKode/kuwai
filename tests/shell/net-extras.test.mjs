import { test, expect } from 'bun:test';
import { vpns, printers, jobs, iwdStation, nmFields, news, cutOff, agedLine, trouble } from '../../shell/services/netExtras.mjs';

test('VPN and WireGuard connections, with escaped colons', () => {
  const out = vpns('Home Wi\\:Fi:aaa:802-11-wireless:yes\nWork:bbb:vpn:no\nwg0:ccc:wireguard:yes\n');
  expect(out).toEqual([{ name: 'Work', uuid: 'bbb', kind: 'VPN', active: false }, { name: 'wg0', uuid: 'ccc', kind: 'WireGuard', active: true }]);
  expect(nmFields('a\\:b:c')).toEqual(['a:b', 'c']);
});
test('printers, the default, and queued jobs', () => {
  const p = printers('printer Office is idle.  enabled since x\nprinter Label disabled since y -\nsystem default destination: Office\n');
  expect(p).toEqual([{ name: 'Office', state: 'idle', default: true }, { name: 'Label', state: 'disabled', default: false }]);
  expect(jobs('Office-12   ada   20480   Wed 26 Nov\n')).toEqual([{ id: 'Office-12', printer: 'Office', user: 'ada', bytes: 20480 }]);
});
test('iwd station', () => {
  expect(iwdStation('  State      connected\n  Connected network     Home 5G   \n')).toEqual({ network: 'Home 5G', state: 'connected' });
});
test('a network with no internet, or a sign-in page, is never "Back online"', () => {
  expect(news('none', 'limited').label).toBe('Connected, no internet');
  expect(news('none', 'portal').label).toBe('Wi-Fi needs a sign-in');
  expect(news('portal', 'full').label).toBe('Back online');
  expect(news('full', 'none').label).toBe('Offline');
  expect(news('limited', 'limited')).toBe(null);
  expect([trouble('full'), trouble('limited'), trouble('portal')]).toEqual(['', 'no internet', 'needs a sign-in']);
});

import { functions } from "../helpers/qml.mjs";

test("a missing network service cannot announce a second outage or premature recovery", () => {
  const events = [];
  const state = { NetworkConnectivity: { Unknown: -1, Full: 1, Limited: 2, Portal: 3 },
    Networking: { connectivity: -1 }, onlineKnown: false, reach: "full", armed: true, Net: { news },
    Theme: {}, Updates: { backOnline() { events.push("check"); } }, show(event) { events.push(event.label); } };
  const service = functions("shell/services/Moments.qml", ["netSeen"], state);
  for (const c of [-1, 1, 0, -1, 0, 0, 1, 1]) {
    state.Networking.connectivity = c;
    service.netSeen();
  }
  expect(events).toEqual(["Offline", "Back online", "check"]);
});

test("a check that can't reach anything blames the network, and says when it runs again", () => {
  expect(cutOff("full", true)).toBe(null);
  expect(cutOff("none", true)).toEqual({ title: "You’re offline", detail: "Checks again by itself when you’re back online" });
  expect(cutOff("none", false).detail).toBe("Check again when you’re back online");
  expect(cutOff("portal", true).title).toBe("Wi-Fi needs a sign-in");
});
test("back online, only a check that was waiting runs again", () => {
  const ran = [];
  const s = functions("shell/services/Updates.qml", ["backOnline"], { retries: 3, retry: { running: true, stop() { this.running = false; } }, check() { ran.push("check"); } });
  s.backOnline(); s.backOnline();
  expect([ran, s.retries]).toEqual([["check"], 0]);
});

test("old weather says when it is from, and that you are offline when you are", () => {
  expect([agedLine("full", "14:20"), agedLine("none", "14:20"), agedLine("limited", "14:20")])
    .toEqual(["From 14:20", "You’re offline · from 14:20", "No internet on this network · from 14:20"]);
});
