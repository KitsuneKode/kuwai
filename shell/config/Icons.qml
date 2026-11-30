pragma Singleton

import QtQuick
import Quickshell
import "icons.mjs" as IconMap

Singleton {
    id: root
    FontLoader { source: Qt.resolvedUrl("../assets/phosphor/Phosphor.ttf") }
    FontLoader { source: Qt.resolvedUrl("../assets/phosphor/Phosphor-Duotone.ttf") }
    FontLoader { source: Qt.resolvedUrl("../assets/phosphor/Phosphor-Bold.ttf") }
    FontLoader { source: Qt.resolvedUrl("../assets/phosphor/Phosphor-Fill.ttf") }
    function glyph(name, key) { return IconMap.glyph(name, key || "r"); }
    function phosphorForNerd(cp) { return IconMap.phosphorForNerd(cp); }
    function nerdGlyph(cp, key) { return IconMap.nerdGlyph(cp, key || "r"); }
}
