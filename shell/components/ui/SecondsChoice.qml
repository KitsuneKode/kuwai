// A duration setting as a choice: the values people pick, and Never (0).
//
//   SecondsChoice { key: "idleLockAc"; values: [180, 300, 900, 0] }
import QtQuick
import qs.config
import qs.components
import "../../services/idleLadder.mjs" as Ladder

Segmented {
    property string key
    property var values: [60, 120, 300, 600, 0]
    options: {
        const chosen = Settings[key];
        const times = chosen > 0 && !values.includes(chosen)
            ? values.concat(chosen).sort((a, b) => (a || Infinity) - (b || Infinity)) : values;
        return times.map(v => ({ id: String(v), label: v === 0 ? "Never" : Ladder.afterText(v) }));
    }
    current: String(Settings[key])
    onPicked: id => Settings.set(key, Number(id))
}
