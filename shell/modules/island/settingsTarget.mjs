export function foundRow(rows, label, key, group) {
    if (label === "" && key === "") return null;
    const inGroup = x => group === "" || x.group === group;
    const tiers = key !== "" ? [x => x.row.key === key && inGroup(x), x => x.row.key === key, x => x.row.label === label && inGroup(x)]
        : [x => x.row.label === label && inGroup(x)];
    for (const tier of tiers) {
        const found = rows.find(tier);
        if (found) return found.row;
    }
    return null;
}
function gateOf(entries, key) {
    const e = entries.find(x => x.key === key);
    return e && e.requires && e.requires.length ? e.requires[0] : "";
}

export function visibleTarget(rows, label, key, group, entries) {
    const hit = foundRow(rows, label, key, group);
    if (!hit || hit.visible) return hit;
    const gate = foundRow(rows, "", gateOf(entries, key), "");
    return gate && gate.visible ? gate : null;
}
