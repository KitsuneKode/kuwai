import { expect, test } from "bun:test";
import { outputOf, said } from "../../shell/services/snapPreview.mjs";

test("where a dragged window will land, as Hyprland says it", () => {
    expect(said("kuwai:snap:left,10,50,945,1020")).toEqual({ zone: "left", x: 10, y: 50, width: 945, height: 1020 });
    expect(said("kuwai:snap:bottom-right,-955,565.5,945,505")).toMatchObject({ zone: "bottom-right", x: -955, y: 565.5 });
    expect(said("kuwai:snap:")).toBeNull();
    for (const other of ["", "kuwai:overview:x", "kuwai:snap:left", "kuwai:snap:middle,1,2,3,4", "kuwai:snap:left,a,2,3,4"]) expect(said(other)).toBeUndefined();
});

test("the preview is drawn on the screen it is on", () => {
    const outputs = [{ name: "A", x: 0, y: 0, width: 1920, height: 1080 }, { name: "B", x: -1920, y: 0, width: 1920, height: 1080 }];
    expect(outputOf(said("kuwai:snap:right,-955,50,945,1020") || null, outputs)?.name).toBe("B");
    expect(outputOf(said("kuwai:snap:left,10,50,945,1020") || null, outputs)?.name).toBe("A");
    expect(outputOf(said("kuwai:snap:left,5000,50,945,1020") || null, outputs)).toBeNull();
    expect(outputOf(null, outputs)).toBeNull();
});
