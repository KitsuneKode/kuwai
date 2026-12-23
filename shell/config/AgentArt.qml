pragma Singleton

import QtQuick
import Quickshell
import "agentRegistry.mjs" as R

Singleton {
    id: art
    readonly property string dir: Qt.resolvedUrl("../assets/brands")
    readonly property string tiles: dir + "/tiles/"
    readonly property string t3: dir + "/t3.svg"
    function markFile(name) { return name === "kittymux" ? name : R.iconOf(name); }
    function vendor(file) { return file ? dir + "/" + file + ".svg" : ""; }
    function mark(name) { return vendor(markFile(name)); }
    function tile(name) { const f = markFile(name); return f ? tiles + f + ".svg" : ""; }
    function tileOf(src) {
        const m = /\/assets\/brands\/([\w-]+)\.svg$/.exec(String(src || ""));
        return m ? tile(m[1]) || src : src || "";
    }
    function ink(name) { return Theme.brandTint[R.agentId(name)] || ""; }
}
