import { expect, test } from "bun:test";
import { bodyOf, hints, keyRows, modeOf, searchesFiles, vaultField, vaultRows } from "../../shell/modules/island/launcherModes.mjs";

const login = (id, user, folder) => ({ id, name: "GitHub <猫>", user, folder });
const entry = login("one", "alex", "Work");
const ready = { status: "ready", entries: [entry, login("two", "other", "")] };

test("only literal pw plus a space opts in, and sharing overrides every state", () => {
    for (const q of ["", "pw", "PW github", " pw github", "pw\tgithub", "github", "f pw github", "/pw github"]) {
        expect(modeOf(q)).not.toBe("vault");
        expect(vaultRows(ready, q, false)).toEqual([]);
    }
    expect(modeOf("pw ")).toBe("vault");
    expect(bodyOf("pw github")).toBe("github");
    expect(searchesFiles("pw github")).toBe(false);
    for (const data of [ready, null, { status: "locked" }, { status: "missing" }]) {
        expect(vaultRows(data, "pw github", true)).toEqual([]);
        expect(vaultRows(data, "pw github")).toEqual([]);
    }
});

test("login rows match across fields and keep duplicate names distinct without retaining other fields", () => {
    expect(vaultRows(ready, "pw WORK git al", false)).toEqual([
        { kind: "vault", id: "one", name: "GitHub <猫>", sub: "alex · Work", mark: "key" },
    ]);
    const rows = keyRows(vaultRows(ready, "pw ", false));
    expect(rows.map(r => r.rowKey)).toEqual(["vault:one", "vault:two"]);
    expect(rows[1].sub).toBe("other");
    const odd = { status: "ready", entries: [{ ...entry, name: "A\nB", folder: "Home\tOffice" }] };
    expect(vaultRows(odd, "pw ", false)[0]).toMatchObject({ name: "A B", sub: "alex · Home Office" });
    const extra = { ...entry, uris: ["https://example.org"], notes: "excluded" };
    expect(vaultRows({ status: "ready", entries: [extra] }, "pw ", false)).toEqual(vaultRows(ready, "pw work", false));
});

test("unlock and setup each offer a single appropriate row", () => {
    const rows = status => vaultRows({ status }, "pw github", false);
    expect(rows("locked")).toMatchObject([{ kind: "vaultUnlock", name: "Unlock Bitwarden" }]);
    expect(rows("missing")).toMatchObject([{ kind: "tips", sub: expect.stringContaining("pacman -S rbw") }]);
    expect(rows("setup")).toMatchObject([{ kind: "tips", sub: expect.stringMatching(/rbw config set email .*rbw login/) }]);
});

test("shortcuts agree with the footer", () => {
    expect(vaultField()).toBe("password");
    expect(vaultField(false, true)).toBe("username");
    expect(vaultField(true)).toBe("totp");
    const footer = hints({ query: "pw ", row: { kind: "vault" } });
    expect(footer.map(([key]) => key)).toEqual(["↵", "Alt+↵", "Ctrl+↵"]);
    expect(footer[0][1].toLowerCase()).toBe(vaultField());
    expect(footer[1][1].toLowerCase()).toBe(vaultField(false, true));
    expect(footer[2][1]).toBe("Code");
});
