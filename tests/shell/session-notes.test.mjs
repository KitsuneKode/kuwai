import { describe, expect, test } from "bun:test";
import { said } from "../../shell/services/sessionNotes.mjs";

describe("what the session says, in the notch", () => {
    test("a short one is a note, its second half the value", () => {
        expect(said("kuwai:say:info,screencast,3000,Sharing your screen — notifications muted")).toEqual(
            { kind: "note", tone: "info", glyph: "screencast", ms: 3000, label: "Sharing your screen", value: "Notifications muted" });
        expect(said("kuwai:say:info,minus-square,1200,Nothing minimized")).toMatchObject({ kind: "note", label: "Nothing minimized", value: "" });
    });
    test("an error, and anything too long to read in passing, is a card", () => {
        expect(said("kuwai:say:error,,4000,Couldn’t save")).toMatchObject({ kind: "card", glyph: "warning", tone: "error" });
        expect(said("kuwai:say:info,graphics-card,9000,NVIDIA is still drawing the laptop screen. Log out and back in to switch to integrated graphics.")).toMatchObject(
            { kind: "card", label: "NVIDIA is still drawing the laptop screen", value: "Log out and back in to switch to integrated graphics." });
    });
    test("a hint stands until it's cleared", () => {
        expect(said("kuwai:hint:Resize — arrows or wheel · Esc done")).toMatchObject({ kind: "hint", label: "Resize", value: "Arrows or wheel · Esc done" });
        expect(said("kuwai:hint:")).toMatchObject({ kind: "hint", label: "" });
    });
    test("anything else isn't ours", () => {
        for (const t of ["", "kuwai:snap:", "kuwai:say:", "kuwai:say:loud,,1,x", "kuwai-game:{}"]) expect(said(t)).toBeNull();
    });
});
