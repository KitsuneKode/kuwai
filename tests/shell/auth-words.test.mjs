import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { functions } from "../helpers/qml.mjs";
import { WORDS, believed, isPrompt } from "../../shell/services/authWords.mjs";

const cmd = (...args) => args.join("\u0000") + "\u0000";
const prompt = cmd("/usr/bin/qs", "-p", "/usr/local/share/kuwai/shell-auth");

test("every phrase the prompt can write is one the island shows, and no other", () => {
  const src = readFileSync(new URL("../../shell-auth/shell.qml", import.meta.url), "utf8");
  const ids = [...src.slice(src.indexOf("function describe")).matchAll(/"(org\.(?:freedesktop|kuwai)\.[\w.-]+)":/g)].map(m => m[1]);
  expect(ids.length).toBeGreaterThan(5);
  const said = new Set();
  for (const message of ["upgrade install", "pacnew", "clean-cache", "undo=2:" + "a".repeat(64)].map(o => "Authentication is needed to run `/usr/local/lib/kuwai/kuwai-update-root " + o + "' as the super user").concat(["anything else"]))
    for (const id of [...ids, "org.example.unknown"])
      said.add(functions("shell-auth/shell.qml", ["describe"], { message }).describe(id));
  expect([...said].sort()).toEqual([...WORDS].sort());
});

const unit = "0::/user.slice/user-1000.slice/user@1000.service/session.slice/kuwai-auth.service\n";
const stable = "/home/me/.local/share/kuwai/shell-auth";

test("the prompt's own words from the prompt's own process", () => {
  expect(believed("Install updates", prompt, unit, stable)).toBe("Install updates");
  expect(believed("Install updates", cmd("/usr/bin/qs", "-p", stable + "/"), unit, stable)).toBe("Install updates");
});

test("words of a writer's own choosing never show", () => {
  expect(believed("Enter your password to keep your files", prompt, unit, stable)).toBe("");
  expect(believed("", prompt, unit, stable)).toBe("");
});

test("a copy of the prompt elsewhere, another qs, or another unit is not the prompt", () => {
  expect(isPrompt(cmd("/usr/bin/qs", "-p", "/tmp/x/shell-auth"), unit, stable)).toBe(false);
  expect(isPrompt(cmd("/home/me/bin/qs", "-p", "/usr/local/share/kuwai/shell-auth"), unit, stable)).toBe(false);
  expect(isPrompt(prompt, "0::/user.slice/user-1000.slice/user@1000.service/app.slice/evil.scope\n", stable)).toBe(false);
  expect(isPrompt(cmd("/usr/bin/qs", "-p", "/home/me/.local/share/kuwai/shell"), unit, stable)).toBe(false);
  expect(isPrompt(cmd("/usr/bin/python3", "fake.py", "-p", "/x/shell-auth"), unit, stable)).toBe(false);
  expect(isPrompt("", unit, stable)).toBe(false);
});

const foot = functions("shell-auth/components/AuthFoot.qml", ["programOf", "explain"], {});
const exec = cmd => foot.explain("org.freedesktop.policykit.exec", "Authentication is needed to run `" + cmd + "' as the super user");

test("the footer says what is allowed and by which program, never the raw id", () => {
  const src = readFileSync(new URL("../../shell-auth/shell.qml", import.meta.url), "utf8");
  const ids = [...src.slice(src.indexOf("function describe")).matchAll(/"(org\.(?:freedesktop|kuwai)\.[\w.-]+)":/g)].map(m => m[1]);
  for (const id of ids) {
    const said = foot.explain(id, "");
    expect(said).toMatch(/^(Lets|Runs) .+\.$/);
    expect(said).not.toContain(id);
    expect(said).not.toContain("do something only");
  }
  expect(foot.explain("com.1password.1Password.unlock", "")).toBe("Lets 1password do something only an administrator may.");
  expect(foot.explain("org.gnome.gparted", "")).toBe("Lets gparted do something only an administrator may.");
  expect(foot.explain("", "")).toBe("Something only an administrator may do.");
});

test("a command is named by its program, and by its whole path outside the system folders", () => {
  expect(exec("/usr/bin/pacman -Syu")).toStartWith("Runs pacman as the administrator.");
  expect(exec("/tmp/pacman -Syu")).toStartWith("Runs /tmp/pacman as the administrator.");
  expect(exec("/usr/local/lib/kuwai/kuwai-update-root upgrade")).toBe("Lets kuwai's updater change the software on this computer.");
  expect(exec("\u202eevil")).toStartWith("Runs a command as the administrator.");
});
