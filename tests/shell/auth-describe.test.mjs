import { expect, test } from "bun:test";
import { clean, describe, details, keyboard, quote, status } from "../../shell-auth/components/request.mjs";

const exec = "org.freedesktop.policykit.exec";
const service = "org.freedesktop.systemd1.manage-units";
const cases = [
  ["packagekit.package-install", "install software", "Install"],
  ["packagekit.package-remove", "remove software", "Remove"],
  ["packagekit.system-update", "update this computer", "Update"],
  ["udisks2.filesystem-mount", "mount a drive", "Mount"],
  ["udisks2.filesystem-mount-system", "mount a system drive", "Mount"],
  ["udisks2.encrypted-unlock", "unlock an encrypted drive", "Unlock"],
  ["udisks2.encrypted-unlock-system", "unlock an encrypted drive", "Unlock"],
  ["udisks2.modify-device", "change a drive", "Continue"],
  ["NetworkManager.settings.modify.system", "change network settings for everyone", "Allow"],
  ["NetworkManager.network-control", "control network connections", "Allow"],
  ["login1.reboot-multiple-sessions", "restart while others are signed in", "Restart"],
  ["login1.power-off-multiple-sessions", "shut down while others are signed in", "Shut down"],
  ["systemd1.manage-units", "manage a system service", "Continue"],
  ["systemd1.manage-unit-files", "change which services start automatically", "Allow"],
  ["systemd1.reload-daemon", "reload system services", "Reload"],
  ["timedate1.set-time", "change the date and time", "Allow"],
  ["timedate1.set-timezone", "change the time zone", "Allow"],
  ["timedate1.set-ntp", "change automatic time settings", "Allow"],
  ["hostname1.set-hostname", "rename this computer", "Allow"],
  ["hostname1.set-static-hostname", "rename this computer", "Allow"],
  ["hostname1.set-pretty-hostname", "rename this computer", "Allow"]
];

for (const [id, what, verb] of cases) test(id, () => {
  const card = describe("org.freedesktop." + id);
  expect(card.title).toBe(what[0].toUpperCase() + what.slice(1));
  expect(card.verb).toBe(verb);
  expect(card.risk).toBe("");
});

const update = args => "Authentication is needed to run " + String.fromCharCode(96) + "/usr/local/lib/kuwai/kuwai-update-root " + args + "' as the super user";

test("only a complete updater command with known tokens qualifies", () => {
  for (const [args, title] of [
    ["upgrade=3:" + "a".repeat(64) + " hold=linux", "Install updates"],
    ["pacnew", "Replace system settings"], ["clean-cache=2", "Clear cached packages"],
    ["undo=2:" + "a".repeat(64), "Undo the last update"],
    ["install=example", "Install software"], ["remove=example", "Remove software"]
  ]) expect(describe(exec, update(args)).title).toBe(title);
  for (const message of ["", "Software Update", update("upgrade").replace("/usr/local", "/tmp"),
     update("upgrade …"), update("upgrade;"), update("upgrade bogus=1"), update("repo=x") + "!", update("hold=x")]) {
    expect(describe(exec, message).title).toBe("Run a command as administrator");
    expect(describe(exec, message).risk).toContain("anything");
  }
  for (const id of ["", "constructor", "__proto__", "org.kuwai.update.fake"])
    expect(describe(id, update("upgrade")).title).toBe("Administrator access");
  expect(describe(service, "restart Bluetooth").title).toBe("Manage a system service");
});

test("trusting a source warns about its signing key without naming an initiator", () => {
  const args = "repo=example server=https://mirror.example/$repo/$arch key=" + "A".repeat(40);
  const message = update(args);
  for (const card of [describe(exec, message), describe("org.kuwai.update.repo")]) {
    expect(card.title).toBe("Trust a new software source and its signing key");
    expect(card.risk).toContain("harmful software");
  }
  expect(details(exec, message)).toContain(args);
});

test("details preserve command paths and escape deceptive characters", () => {
  const message = "Authentication is needed to run " + String.fromCharCode(96) + "/tmp/x/pacman -Syu' as the super user";
  const report = details(exec, message);
  expect(report).toStartWith("System message\n" + quote(message));
  expect(report).toEndWith(quote(exec));
  expect(details(exec, "")).toContain("No system message");
  for (const raw of ["a b", '"', "\n", "\\n", "\u202e", "а", "<img>"]) {
    expect(JSON.parse(quote(raw))).toBe(raw);
    expect(quote(raw)).toMatch(/^[ -~]+$/);
  }
  expect(clean("a\n\u2069\0\u061c\u202eb")).toBe("a b");
});

test("a 9 MB message and huge policy are cut before quoting or matching", () => {
  const huge = "\u202e".repeat(3000000);
  const report = details(huge, "/usr/bin/true " + huge);
  expect(report).toContain("/usr/bin/true");
  expect(report.length).toBeLessThan(16000);
  expect(report).toContain("[shortened]");
  expect(describe(exec, update("upgrade " + huge)).update).toBeFalse();
});

test("keyboard cues use the main keyboard and omit a single layout", () => {
  const main = {main:true, layout:"us,", active_keymap:"English (US)", capsLock:true};
  expect(keyboard({keyboards:[{layout:"us,de"}, main]})).toEqual({caps:true, layout:""});
  expect(keyboard({keyboards:[{...main,layout:"us,de"}]}).layout).toBe("English (US)");
});

test("warn about cancellation only for the final two tries, keep lockout visible", () => {
  for (const left of [-1, 0, 3, 5]) expect(status(false,false,false,left)).toBe("");
  for (const left of [1, 2]) {
    expect(status(false,false,false,left)).toContain("Cancel uses one try");
    expect(status(false,false,true,left)).toContain("Wrong password");
    expect(status(false,false,true,left)).toContain("Cancel uses one try");
  }
  expect(status(false,false,true,1)).toContain("Last try");
  expect(status(false,false,true,-1)).toBe("Wrong password");
  expect(status(true,false,true,1)).toContain("Checking");
  expect(status(false,true,true,1)).toBe("Approved");
  expect(status(false,false,true,0,true)).toContain("locked");
  expect(status(true,false,true,0,false,65)).toContain("1:05");
});
