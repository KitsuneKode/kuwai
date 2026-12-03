export function blankCode(source) {
    let out = "";
    let i = 0;
    const blank = s => s.replace(/[^\n]/g, " ");
    while (i < source.length) {
        const c = source[i];
        const two = source.slice(i, i + 2);
        let end = -1;
        if (two === "//") {
            end = source.indexOf("\n", i);
            if (end < 0) end = source.length;
        } else if (two === "/*") {
            end = source.indexOf("*/", i + 2);
            end = end < 0 ? source.length : end + 2;
        } else if (c === '"' || c === "'" || c === "`") {
            end = i + 1;
            while (end < source.length && source[end] !== c && (c === "`" || source[end] !== "\n"))
                end += source[end] === "\\" ? 2 : 1;
            end = Math.min(end + 1, source.length);
        } else if (c === "/" && /[(,=:[!&|?{};]\s*$|^\s*$/.test(out.slice(out.lastIndexOf("\n") + 1))) {
            let inClass = false;
            end = i + 1;
            while (end < source.length && source[end] !== "\n" && (inClass || source[end] !== "/")) {
                if (source[end] === "[") inClass = true;
                else if (source[end] === "]") inClass = false;
                end += source[end] === "\\" ? 2 : 1;
            }
            end = Math.min(end + 1, source.length);
        }
        if (end < 0) {
            out += c;
            i++;
        } else {
            out += blank(source.slice(i, end));
            i = end;
        }
    }
    return out;
}
