import { expect, test } from "bun:test";
import { clean, describe, details, quote, status } from "../../shell-auth/components/request.mjs";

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
  expect(card.title).toBe("An unknown app wants to " + what);
  expect(card.verb).toBe(verb);
  expect(card.risk).toBe("");
});

test("the message, icon and path alone cannot supply an identity", () => {
  const fake = { message: "Software Update", icon: "kuwai", program: "/usr/local/lib/kuwai/kuwai-update-root", user: "root" };
  for (const id of ["", "constructor", "__proto__", "org.kuwai.update.evil", exec, ...["upgrade","pacnew","repo","undo","cache"].map(x => "org.kuwai.update." + x)]) {
    const card = describe(id, fake);
    expect(card.title).toStartWith("An unknown app wants to ");
    expect(card.icon).toBe("");
    expect(card.update).toBeFalse();
  }
  expect(describe(exec, fake).risk).toContain("anything");
  expect(describe(exec, {user:"guest"}).risk).toBe("");
  expect(describe(exec).risk).toStartWith("If run as root");
  expect(describe(exec).title).toEndWith("run a command as administrator");
  expect(describe(exec, {user:"guest"}).title).toEndWith("run a command as another user");
});

test("verified updater operations and firewall scope", () => {
  for (const [operation, verb] of Object.entries({ install:"Install", add:"Install", deps:"Install", remove:"Remove", upgrade:"Install", multiple:"Continue", undo:"Undo", pacnew:"Replace", repo:"Allow", "clean-cache":"Clear" })) {
    const card = describe(exec, {operation, count:4, user:"root"});
    expect(card.title).toStartWith("Software Update wants to ");
    expect(card.verb).toBe(verb);
    expect(card.risk).toBe("");
  }
  expect(describe(exec, {operation:"install", count:1}).title).toEndWith("install 1 package");
  expect(describe(exec, {operation:"install", count:4}).title).toEndWith("install 4 packages");
  expect(describe(exec, {firewall:"allow"}).verb).toBe("Allow");
  expect(describe(exec, {firewall:"remove"}).verb).toBe("Remove");
});

test("terminal and service names use fixed mappings and narrow verbs", () => {
  for (const verb of ["restart","stop","start","reload"]) {
    const card = describe(service, {verb, unit:"bluetooth.service", terminal:"/usr/bin/kitty"});
    expect(card.title).toBe("A terminal wants to " + verb + " Bluetooth");
    expect(card.icon).toEndWith("kitty.png");
  }
  for (const unit of ["NetworkManager","cups","sshd","firewalld","systemd-timesyncd"]) {
    expect(describe(service, {verb:"start", unit}).title).not.toContain(unit);
  }
  for (const unit of ["evil\n", "a\u202eb", "a".repeat(120), "bad name"]) {
    expect(describe(service, {verb:"restart", unit}).verb).toBe("Continue");
  }
  expect(describe(service, {verb:"install",unit:"bluetooth.service"}).verb).toBe("Continue");
});

test("details are reversible, separate arguments, label lossy sources and put policy last", () => {
  const argv = ["a b", "", '"', "\n", "\\n", "\u202e", "а", "a", "x".repeat(5000), "<img>"];
  const report = details(exec, {argv,exe:"/usr/bin/zsh",pid:1,parent:"/usr/bin/kitty",user:"root"}, "");
  for (const arg of argv) {
    expect(report).toContain(quote(arg));
    expect(JSON.parse(quote(arg))).toBe(arg);
    expect(quote(arg)).toMatch(/^[ -~]+$/);
  }
  expect(report).toEndWith(quote(exec));
  expect(details(exec, {command_line:"aa bb"}, "x")).toContain("boundaries unknown");
  expect(details(exec, {}, "abc\n\u202e".repeat(500))).toContain("[shortened]");
  expect(clean("a\n\u2069\0\u061c\u202eb")).toBe("a b");
});

test("the first attempt is quiet and feedback has a single owner", () => {
  const note = (...args) => status(...args);
  expect(note(false,false,false,3)).toBe("");
  expect(note(false,false,false,1)).toContain("Last try");
  expect(note(false,false,true,2)).toContain("2 tries left");
  expect(note(false,false,true,1)).toContain("Last try");
  expect(note(false,false,true,-1)).toBe("Wrong password");
  expect(note(true,false,true,1)).toContain("Checking");
  expect(note(false,true,true,1)).toBe("Approved");
  expect(note(false,false,true,0,true)).toContain("locked");
  expect(note(false,false,true,0,false,65)).toContain("1:05");
});

test("a program found by name keeps the message that says which file runs", () => {
  const message = "Authentication is needed to run `/tmp/x/pacman -Syu' as the super user";
  expect(details(exec, {argv:["pkexec","pacman","-Syu"], program:"pacman"}, message)).toContain("/tmp/x/pacman");
  expect(details(exec, {argv:["pkexec"]}, message)).toContain("/tmp/x/pacman");
  expect(details(exec, {argv:["pkexec","/usr/bin/pacman"], program:"/usr/bin/pacman"}, message)).not.toContain("/tmp/x/pacman");
});

test("a huge command line is cut and says so", () => {
  const one = details(exec, {argv:["pkexec","/usr/bin/true", ...Array(15).fill("\udcff".repeat(100000))]}, "");
  expect(one.length).toBeLessThan(20000);
  expect(one).toContain('"/usr/bin/true"');
  expect(one).toContain("15 of 17 arguments not fully shown");
  const many = details(exec, {argv:Array(90000).fill("a")}, "");
  expect(many.length).toBeLessThan(20000);
  expect(many).toContain("[shortened");
  expect(details(exec, {command_line:"a".repeat(900000)}, "").length).toBeLessThan(20000);
});
