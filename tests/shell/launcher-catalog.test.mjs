import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { buildCatalogSections, catalogVerb, parseCatalog } from "../../shell/services/launcherCatalog.mjs";
import { commitOf, rowKeyOf, verbOf } from "../../shell/modules/island/launcherModes.mjs";

const shippedText = readFileSync(join(import.meta.dir, "../../shell/config/launcherCatalog.json"), "utf8");

describe("launcher catalog", () => {
    test("shipped catalog parses cleanly and covers day-one tools", () => {
        const items = parseCatalog(shippedText, false);
        const ids = new Set(items.map(i => i.id));
        for (const id of [
            "install-firefox", "install-zed", "install-neovim", "install-steam",
            "install-docker", "install-rustup", "install-opencode", "install-claude-code",
            "setup-guided", "setup-feeds", "update-software", "update-kuwai"
        ]) {
            expect(ids.has(id)).toBe(true);
        }
    });

    test("hides rows that cannot work on this machine and ticks rows already done", () => {
        const items = parseCatalog(shippedText, false);
        const state = {
            platform: "arch",
            pacman: true,
            flatpak: false,
            aur: false,
            multilib: false,
            release: false,
            pkgs: ["firefox", "docker"],
            flatpaks: [],
            bins: {},
            flags: { feeds: true, greeter: false, tuning: false, updateHelper: false }
        };
        const sections = buildCatalogSections(items, [], state, "");

        expect(sections.Install.some(r => r.id === "install-steam")).toBe(false);
        expect(sections.Install.some(r => r.id === "install-claude-code")).toBe(false);
        expect(sections["Set up"].some(r => r.id === "setup-login-screen")).toBe(false);

        const ff = sections.Install.find(r => r.id === "install-firefox");
        expect(ff?.checked).toBe(true);
        expect(ff?.sub.startsWith("Installed")).toBe(true);
        expect(commitOf(ff)).toBe("none");
        expect(verbOf(ff)).toBe("Installed");

        const zed = sections.Install.find(r => r.id === "install-zed");
        expect(zed?.checked).toBe(false);
        expect(commitOf(zed)).toBe("tap");
        expect(verbOf(zed)).toBe("Install");

        const feeds = sections["Set up"].find(r => r.id === "setup-feeds");
        expect(feeds?.checked).toBe(true);

        const remFf = sections.Remove.find(r => r.id === "remove-firefox");
        expect(remFf).toBeDefined();
        expect(remFf?.destructive).toBe(true);
        expect(commitOf(remFf)).toBe("hold");
        expect(verbOf(remFf)).toBe("Remove");
        expect(sections.Remove.some(r => r.id === "remove-zed")).toBe(false);
    });

    test("search filters across group, name, sub and keywords", () => {
        const items = parseCatalog(shippedText, false);
        const state = { pacman: true, multilib: true, aur: true, release: true, pkgs: ["firefox"], bins: {}, flags: {} };
        const steam = buildCatalogSections(items, [], state, "steam");
        expect(steam.Install.map(r => r.id)).toEqual(["install-steam"]);

        const remove = buildCatalogSections(items, [], state, "remove firefox");
        expect(remove.Remove.map(r => r.id)).toEqual(["remove-firefox"]);
        expect(remove.Install.length).toBe(0);
    });

    test("owner file can add safe non-root rows and root or shell-pasting rows are rejected", () => {
        const userJson = JSON.stringify({
            items: [
                {
                    id: "my-rust-update",
                    group: "Update",
                    name: "Update Rust toolchain",
                    sub: "rustup update",
                    when: { bin: "rustup" },
                    action: { type: "run", argv: ["rustup", "update"] }
                },
                {
                    id: "my-flatpak",
                    group: "Install",
                    name: "Install Obsidian",
                    when: { flatpak: true },
                    done: { flatpak: "md.obsidian.Obsidian" },
                    action: { type: "flatpak-add", ref: "flathub:md.obsidian.Obsidian" }
                },
                {
                    id: "bad-sudo",
                    group: "Set up",
                    name: "Run sudo",
                    action: { type: "run", argv: ["sudo", "echo", "hi"] }
                },
                {
                    id: "bad-pkexec",
                    group: "Set up",
                    name: "Run pkexec",
                    action: { type: "run", argv: ["/usr/bin/pkexec", "true"] }
                },
                {
                    id: "bad-root-flag",
                    group: "Set up",
                    name: "Flagged root",
                    root: true,
                    action: { type: "run", argv: ["echo", "ok"] }
                },
                {
                    id: "bad-shell",
                    group: "Set up",
                    name: "Shell paste",
                    action: { type: "run", argv: ["sh", "-c", "echo hi"] }
                },
                {
                    id: "bad-kuwai-root",
                    group: "Set up",
                    name: "Root kuwai subcommand",
                    action: { type: "kuwai", args: ["greeter", "install"] }
                },
                {
                    id: "bad-pkg-root",
                    group: "Install",
                    name: "Root pacman from user file",
                    action: { type: "pkg-add", pkg: "ripgrep" }
                },
                {
                    id: "bad-system-flatpak",
                    group: "Install",
                    name: "System flatpak from user file",
                    action: { type: "flatpak-add", ref: "system:flathub:md.obsidian.Obsidian" }
                },
                {
                    id: "bad-url",
                    group: "Set up",
                    name: "Unsafe scheme",
                    action: { type: "url", url: "file:///etc/passwd" }
                }
            ]
        });
        const userItems = parseCatalog(userJson, true);
        expect(userItems.map(i => i.id)).toEqual(["my-rust-update", "my-flatpak"]);
        expect(userItems[1].action.ref).toBe("user:flathub:md.obsidian.Obsidian");

        const sections = buildCatalogSections([], userItems, { flatpak: true, bins: { rustup: true } }, "");
        expect(sections.Update.map(r => r.id)).toEqual(["my-rust-update"]);
        expect(sections.Install.map(r => r.id)).toEqual(["my-flatpak"]);
        expect(rowKeyOf(sections.Update[0])).toBe("catalog:my-rust-update");
        expect(catalogVerb(sections.Update[0])).toBe("Update");
    });
});
