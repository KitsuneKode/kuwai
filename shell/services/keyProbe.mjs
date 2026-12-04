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
