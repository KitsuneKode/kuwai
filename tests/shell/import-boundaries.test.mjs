import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";

const shell = join(import.meta.dir, "../../shell");
const js = new Bun.Transpiler({ loader: "js" });
const layers = ["config", "services", "components", "modules"];

function imports(file, source) {
    const targets = [];
    if (file.endsWith(".js") || file.endsWith(".mjs")) {
        const script = source.replace(/^\s*\.(?:pragma|import)\b.*$/gm, "");
        for (const entry of js.scanImports(script)) targets.push(join(dirname(file), entry.path));
        if (file.endsWith(".mjs")) return targets;
    }
    for (const [, uri, path] of source.matchAll(/^\s*\.?import\s+(?:qs\.([\w.]+)|["']([^"']+)["'])/gm))
        targets.push(uri ? uri.replaceAll(".", "/") : join(dirname(file), path));
    return targets;
}

function violations(file, source) {
    const owner = file.split("/")[0];
    return [...new Set(imports(file, source))].filter(target => {
        const layer = target.split("/")[0];
        if (owner === "components" && layer === "services") return !/\.m?js$/.test(target);
        return !layers.includes(layer) || layers.indexOf(layer) > layers.indexOf(owner);
    }).map(target => file + " -> " + target);
}

test("shell imports flow towards config, with only pure service scripts in controls", () => {
    const edges = [];
    for (const file of new Bun.Glob("{config,services,components,modules}/**/*.{qml,js,mjs}").scanSync(shell)) {
        if (file.endsWith(".test.mjs")) continue;
        edges.push(...violations(file, readFileSync(join(shell, file), "utf8")));
    }
    expect(edges.sort()).toEqual([
        "services/DictationLive.qml -> modules/voxtype/voxRing.mjs",
        "services/LockDepth.qml -> modules/lock/lockDepth.mjs",
        "services/Moth.qml -> components/moth.mjs",
        "services/Notes.qml -> modules/notes/notes.mjs",
        "services/dictationLive.mjs -> modules/voxtype/voxRing.mjs",
    ]);
});

test("namespace, relative, nested and re-exported dependencies count", () => {
    expect(violations("config/A.qml", "import qs.services as S")).toHaveLength(1);
    expect(violations("services/a.js", '.import "../modules/panel.js" as P')).toHaveLength(1);
    expect(violations("services/a.js", 'import "../components/a.js"')).toHaveLength(1);
    expect(violations("services/ai/a.mjs", 'export { a } from "../../components/a.mjs"')).toHaveLength(1);
    expect(violations("components/A.qml", 'import qs.services\nimport "../services/keynav.mjs" as Nav')).toEqual(["components/A.qml -> services"]);
});
