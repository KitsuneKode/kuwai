/** @param {unknown} item @returns {string} */
export function typeOf(item) {
    return item ? String(item).split("(")[0].replace(/_QMLTYPE_\d+$/, "") : "";
}

/** @param {boolean} active @param {any} item @param {boolean} inside @returns {{ active: boolean, item: string, inside: boolean, editing: boolean, chars: number }} */
export function describe(active, item, inside) {
    const editing = !!item && item.cursorPosition !== undefined;
    return {
        active: !!active,
        item: typeOf(item),
        inside: !!inside,
        editing,
        chars: editing && typeof item.text === "string" ? item.text.length : -1,
    };
}

/** @param {any} item @returns {boolean} */
export function onScreen(item) {
    if (!item || item.width <= 0 || item.height <= 0) return false;
    for (let p = item; p; p = p.parent) {
        if (!p.visible || p.opacity <= 0.01) return false;
        if (p === item || !p.clip) continue;
        const r = item.mapToItem(p, 0, 0);
        if (r.x + item.width <= 0 || r.y + item.height <= 0 || r.x >= p.width || r.y >= p.height) return false;
    }
    return true;
}

/** @param {any} item @returns {boolean} */
export function ringShown(item) {
    if (!item) return false;
    if (item.cursorVisible !== undefined) return !!item.activeFocus;
    /** @param {any} it @param {number} depth @returns {boolean} */
    const look = (it, depth) => {
        for (const c of it.children || []) {
            if (c.focusOf === item && c.shown === true && c.visible) return true;
            if (depth > 0 && look(c, depth - 1)) return true;
        }
        return false;
    };
    return look(item, 3) || (!!item.parent && look(item.parent, 5));
}

/** @param {any} item @param {unknown} name @returns {{ name: string, shown: boolean, ring: boolean }} */
export function focusFacts(item, name) {
    return { name: item ? String(name || "") : "", shown: onScreen(item), ring: ringShown(item) };
}
