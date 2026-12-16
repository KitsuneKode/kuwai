import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { STATUS, file, canFallBack, phase } from "../../shell/services/media.mjs";
import { surface } from "../helpers/surfaces.mjs";

const theme = surface("shell/modules/island/ThemePanel.qml");
const comp = readFileSync(new URL("../../shell/components/ProgressiveImage.qml", import.meta.url), "utf8");

describe("progressive media: skeleton, fade in, one fallback, then an icon", () => {
    test("a pending thumbnail shows the skeleton and decodes nothing", () => {
        expect(phase({ pending: true, path: "/w.png" })).toBe("loading");
        expect(phase({ thumb: "/t.jpg", status: STATUS.Loading })).toBe("loading");
        expect(phase({ thumb: "/t.jpg", status: STATUS.Null })).toBe("loading");
    });

    test("a ready image is ready", () => {
        expect(phase({ thumb: "/t.jpg", status: STATUS.Ready })).toBe("ready");
    });

    test("a broken thumbnail falls back once to the picture itself", () => {
        const m = { thumb: "/t.jpg", path: "/w.png", status: STATUS.Error };
        expect(canFallBack(m)).toBe(true);
        expect(phase(m)).toBe("retry");
        expect(file(m)).toBe("/t.jpg");
        expect(file({ ...m, fullTried: true })).toBe("/w.png");
        expect(canFallBack({ ...m, fullTried: true })).toBe(false);
        expect(phase({ ...m, fullTried: true })).toBe("failed");
    });

    test("nothing to fall back to, or nothing at all: the fallback icon", () => {
        expect(phase({ thumb: "/t.jpg", status: STATUS.Error })).toBe("failed");
        expect(phase({ thumb: "/w.png", path: "/w.png", status: STATUS.Error })).toBe("failed");
        expect(phase({})).toBe("failed");
        expect(file({ path: "/w.png" })).toBe("/w.png");
    });

    test("the component wires the contract: icon on the pill, skeleton, fade on microMs, one retry", () => {
        expect(comp).toMatch(/color: Theme\.pill\n\s*visible: media\.fallback && media\.failed/);
        expect(comp).toMatch(/name: "image"/);
        expect(comp).toMatch(/duration: Theme\.microMs/);
        expect(comp).toMatch(/onStatusChanged: if \(status === Image\.Error && Media\.canFallBack\(media\.input\)\) media\.fullTried = true/);
    });

    test("the file to load never reads the image's own status, so loading it cannot loop back through input", () => {
        const line = comp.match(/readonly property string file: (.*)/)[1];
        expect(line).not.toContain("input");
        expect(line).not.toContain("status");
        expect(comp).toMatch(/source: media\.file !== "" && !media\.pending \? "file:\/\/" \+ media\.file : ""/);
    });

    test("Themes uses it for the cards and the large preview, and re-lists while thumbnails are pending", () => {
        expect((theme.match(/ProgressiveImage \{/g) || []).length).toBe(2);
        expect(theme).toMatch(/pending: !!card\.modelData\.thumbPending/);
        expect(theme).toMatch(/pending: !!preview\.it && !!preview\.it\.thumbPending/);
        expect(theme).toMatch(/if \(thumbsPending && thumbPolls < thumbPollLimit\) thumbPoll\.restart\(\);/);
        expect(theme).toMatch(/onTriggered: if \(picker\.visible && picker\.thumbsPending && !lister\.running\)/);
    });
});
