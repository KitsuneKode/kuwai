import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { buildPaletteV1, parsePaletteV1, PALETTE_CONTRACT_VERSION } from "../../shell/services/paletteContract.mjs";

const FIXTURE = resolve(import.meta.dir, "../../contracts/fixtures/palette.v1.json");

describe("palette.v1 contract", () => {
    test("golden fixture parses cleanly", () => {
        const raw = readFileSync(FIXTURE, "utf8");
        const parsed = parsePaletteV1(raw);
        expect(parsed.ok).toBe(true);
        expect(parsed.data.v).toBe(PALETTE_CONTRACT_VERSION);
        expect(parsed.data.theme).toBe("Tokyo Night");
        expect(parsed.data.mode).toBe("dark");
        expect(parsed.data.colors.accent).toBe("#7aa2f7");
        expect(parsed.data.radii.r3).toBe(16);
        expect(parsed.data.fonts.sans).toBe("Geist");
    });

    test("buildPaletteV1 clamps text scale and normalizes fields", () => {
        const doc = buildPaletteV1({
            theme: "Rose Pine",
            mode: "light",
            highContrast: true,
            reduceMotion: true,
            textScale: 3.5,
            colors: { accent: "#eb6f92", bg: "#faf4ed" },
            radii: { r1: 8, r2: 12, r3: 16, r4: 22 },
            spacing: { s1: 4, s2: 8, s3: 12, s4: 16, s5: 24 },
            fonts: { sans: "Geist", mono: "Geist Mono" },
            updatedAtMs: 12345.9
        });
        expect(doc.v).toBe(1);
        expect(doc.mode).toBe("light");
        expect(doc.text_scale).toBe(2);
        expect(doc.updated_at_ms).toBe(12345);
        expect(parsePaletteV1(JSON.stringify(doc)).ok).toBe(true);
    });

    test("fault injection rejects empty, truncated, wrong version, and missing fields", () => {
        expect(parsePaletteV1("").reason).toBe("empty");
        expect(parsePaletteV1("{broken").reason).toBe("invalid-json");
        expect(parsePaletteV1("[]").reason).toBe("not-object");
        expect(parsePaletteV1(JSON.stringify({ v: 2 })).reason).toBe("unsupported-version");
        expect(parsePaletteV1(JSON.stringify({ v: 1, theme: "x", mode: "neon" })).reason).toBe("bad-fields");
        expect(parsePaletteV1(JSON.stringify({ v: 1, theme: "x", mode: "dark", colors: {} })).reason).toBe("bad-fields");
    });
});
