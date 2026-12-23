// @ts-check

import { isSource } from "./change.mjs";

export const REGISTRY_VERSION = 1;
export const DEFAULT_LIMIT = 50;
export const MAX_LIMIT = 200;
export const ITEM_CAP = 10;
export const UNTRUSTED_CAP = 120;

export const FORBIDDEN_SURFACES = Object.freeze(["lock", "shell-auth", "auth"]);

/**
 * @typedef {{ id: string, label: string }} PickerItem
 * @typedef {{
 *   ref?: string | (() => string),
 *   panel?: string | (() => string),
 *   group?: string | (() => string),
 *   surface?: string | (() => string),
 *   role?: string | (() => string),
 *   name?: string | (() => string),
 *   value?: any,
 *   enabled?: boolean | (() => boolean),
 *   actions?: string[] | (() => string[]),
 *   items?: PickerItem[] | (() => PickerItem[]),
 *   confirm?: string | (() => string),
 *   secret?: boolean | (() => boolean),
 *   hidden?: boolean | (() => boolean),
 *   untrusted?: boolean | (() => boolean),
 *   request?: ((value: any, reason: string, source: string) => boolean) | null,
 *   invokeAction?: ((action: string, args: any, source: string) => boolean) | null
 * }} ControlSpec
 * @typedef {{
 *   panel?: string,
 *   query?: string,
 *   limit?: number,
 *   from?: number,
 *   since?: string,
 *   format?: "compact" | "json",
 *   redactUntrusted?: boolean,
 *   locked?: boolean
 * }} SnapshotOptions
 */

/** @param {any} v @returns {any} */
function readVal(v) {
    return typeof v === "function" ? v() : v;
}

/** @param {string} s @returns {string} */
export function slugify(s) {
    return String(s || "")
        .toLowerCase()
        .replace(/[^a-z0-9]+/g, "-")
        .replace(/^-+|-+$/g, "")
        .slice(0, 48);
}

/** @param {string} surface @param {string} panel @returns {boolean} */
export function isForbiddenSurface(surface, panel) {
    const s = String(surface || "").toLowerCase().trim();
    const p = String(panel || "").toLowerCase().trim();
    for (let i = 0; i < FORBIDDEN_SURFACES.length; i++) {
        const bad = FORBIDDEN_SURFACES[i];
        if (s === bad || s.indexOf(bad + "/") === 0) return true;
        if (p === bad || p.indexOf(bad + "/") === 0) return true;
    }
    return false;
}

/**
 * @param {string} panel
 * @param {string} group
 * @param {string} name
 * @param {string} [explicitRef]
 * @returns {string}
 */
export function makeRef(panel, group, name, explicitRef) {
    const raw = String(explicitRef || "").trim();
    if (raw) {
        const cleaned = raw
            .split("/")
            .map(part => slugify(part))
            .filter(Boolean)
            .join("/");
        if (cleaned) return cleaned;
    }
    const parts = [slugify(panel), slugify(group), slugify(name)].filter(Boolean);
    return parts.join("/");
}

/**
 * @param {string} text
 * @param {boolean} [redact]
 * @returns {{ untrusted: true, text?: string, truncated?: boolean, withheld?: string }}
 */
export function wrapUntrusted(text, redact) {
    if (redact) return { untrusted: true, withheld: "privacy" };
    const s = String(text || "");
    return { untrusted: true, text: s.slice(0, UNTRUSTED_CAP), truncated: s.length > UNTRUSTED_CAP };
}

/** @param {string} str @returns {string} */
export function hashEtag(str) {
    let h1 = 0x811c9dc5;
    let h2 = 0x01000193;
    const s = String(str || "");
    for (let i = 0; i < s.length; i++) {
        const c = s.charCodeAt(i);
        h1 ^= c;
        h1 = Math.imul(h1, 0x01000193) >>> 0;
        h2 ^= (c + i) & 0xff;
        h2 = Math.imul(h2, 0x85ebca6b) >>> 0;
    }
    const p1 = ("00000000" + h1.toString(16)).slice(-8);
    const p2 = ("00000000" + h2.toString(16)).slice(-8);
    return "u1-" + p1 + p2;
}

/** @param {any} raw @returns {string} */
function compactScalar(raw) {
    if (typeof raw === "boolean" || typeof raw === "number") return String(raw);
    if (typeof raw === "string") return JSON.stringify(raw.slice(0, UNTRUSTED_CAP));
    return JSON.stringify(raw);
}

/** @param {any} entry @returns {string} */
export function formatCompactLine(entry) {
    const parts = [entry.ref, "[" + entry.role + "]"];
    if (entry.name && typeof entry.name === "object" && entry.name.untrusted) {
        parts.push(entry.name.withheld ? "untrusted(withheld)" : "untrusted(" + JSON.stringify(entry.name.text) + ")");
    } else {
        parts.push(JSON.stringify(String(entry.name || "")));
    }
    if (entry.secret) {
        parts.push("=***");
    } else if (entry.value !== undefined && entry.value !== null && entry.value !== "") {
        if (typeof entry.value === "object" && entry.value.untrusted) {
            parts.push(entry.value.withheld ? "=untrusted(withheld)" : "=untrusted(" + JSON.stringify(entry.value.text) + ")");
        } else {
            parts.push("=" + compactScalar(entry.value));
        }
    }
    if (Array.isArray(entry.items) && entry.items.length > 0) {
        const labels = entry.items.map((/** @type {any} */ it) => String(it.label || it.id || ""));
        if (entry.itemsMore > 0) labels.push("+" + entry.itemsMore + " more");
        parts.push("{" + labels.join(",") + "}");
    }
    if (Array.isArray(entry.actions) && entry.actions.length > 0) {
        parts.push("(" + entry.actions.join(",") + ")");
    }
    if (entry.enabled === false) parts.push("disabled");
    if (entry.secret) parts.push("secret");
    if (entry.confirm) parts.push("confirm:" + JSON.stringify(entry.confirm));
    return parts.join(" ");
}

/**
 * @param {any} items
 * @returns {{ list: PickerItem[], more: number }}
 */
function normalizeItems(items) {
    if (!Array.isArray(items) || items.length === 0) return { list: [], more: 0 };
    const out = [];
    const cap = Math.min(items.length, ITEM_CAP);
    for (let i = 0; i < cap; i++) {
        const it = items[i];
        if (typeof it === "string") {
            out.push({ id: it, label: it });
        } else if (it && typeof it === "object") {
            const id = String(it.id !== undefined ? it.id : (it.label || ""));
            const label = String(it.label !== undefined ? it.label : id);
            out.push({ id: id, label: label });
        }
    }
    return { list: out, more: items.length > ITEM_CAP ? items.length - ITEM_CAP : 0 };
}

export function createRegistry() {
    /** @type {Array<{ handle: string, spec: ControlSpec }>} */
    const records = [];
    let seq = 0;

    /** @param {ControlSpec} spec @returns {string | null} */
    function register(spec) {
        if (!spec || typeof spec !== "object") return null;
        const surface = String(readVal(spec.surface) || "");
        const panel = String(readVal(spec.panel) || "");
        if (isForbiddenSurface(surface, panel)) return null;
        seq += 1;
        const handle = "ctl-" + seq;
        records.push({ handle: handle, spec: spec });
        return handle;
    }

    /** @param {string} handle @returns {boolean} */
    function unregister(handle) {
        if (!handle) return false;
        for (let i = 0; i < records.length; i++) {
            if (records[i].handle === handle) {
                records.splice(i, 1);
                return true;
            }
        }
        return false;
    }

    /** @returns {number} */
    function count() {
        return records.length;
    }

    function clear() {
        records.length = 0;
    }

    /**
     * @param {boolean} [redactUntrusted]
     * @returns {Array<{ handle: string, spec: ControlSpec, publicEntry: any, rawName: string, rawPanel: string, rawGroup: string, secret: boolean, confirm: string, enabled: boolean, actions: string[], ref: string }>}
     */
    function materialize(redactUntrusted) {
        const out = [];
        /** @type {Record<string, number>} */
        const seenRefs = Object.create(null);
        for (let i = 0; i < records.length; i++) {
            const rec = records[i];
            const sp = rec.spec;
            const surface = String(readVal(sp.surface) || "");
            const panel = String(readVal(sp.panel) || "").trim();
            if (isForbiddenSurface(surface, panel)) continue;
            if (readVal(sp.hidden) === true) continue;
            const rawName = String(readVal(sp.name) || "").trim();
            if (!rawName) continue;
            const group = String(readVal(sp.group) || "").trim();
            const explicitRef = String(readVal(sp.ref) || "").trim();
            let ref = makeRef(panel, group, rawName, explicitRef);
            if (!ref || isForbiddenSurface(ref, panel)) continue;
            if (seenRefs[ref]) {
                seenRefs[ref] += 1;
                ref = ref + "--" + seenRefs[ref];
            } else {
                seenRefs[ref] = 1;
            }
            const role = String(readVal(sp.role) || "control").trim();
            const enabled = readVal(sp.enabled) !== false;
            const secret = readVal(sp.secret) === true;
            const untrusted = readVal(sp.untrusted) === true;
            const confirm = String(readVal(sp.confirm) || "").trim();
            const rawActions = readVal(sp.actions);
            const actions = Array.isArray(rawActions) ? rawActions.map(a => String(a)).filter(Boolean) : [];
            const itemPack = normalizeItems(readVal(sp.items));
            const rawValue = secret ? undefined : readVal(sp.value);
            const pubName = untrusted ? wrapUntrusted(rawName, !!redactUntrusted) : rawName;
            const pubValue = secret
                ? undefined
                : (untrusted && typeof rawValue === "string" ? wrapUntrusted(rawValue, !!redactUntrusted) : rawValue);

            /** @type {any} */
            const entry = {
                ref: ref,
                panel: panel,
                role: role,
                name: pubName,
                enabled: enabled,
                actions: actions,
                confirm: confirm,
                secret: secret,
            };
            if (!secret && pubValue !== undefined) entry.value = pubValue;
            if (itemPack.list.length > 0) {
                entry.items = itemPack.list;
                if (itemPack.more > 0) entry.itemsMore = itemPack.more;
            }
            out.push({
                handle: rec.handle,
                spec: sp,
                publicEntry: entry,
                rawName: rawName,
                rawPanel: panel,
                rawGroup: group,
                secret: secret,
                confirm: confirm,
                enabled: enabled,
                actions: actions,
                ref: ref,
            });
        }
        return out;
    }

    /**
     * @param {any} row
     * @param {string} needle
     * @returns {boolean}
     */
    function matchesQuery(row, needle) {
        if (!needle) return true;
        if (row.ref.toLowerCase().indexOf(needle) >= 0) return true;
        if (row.rawName.toLowerCase().indexOf(needle) >= 0) return true;
        if (row.publicEntry.role.toLowerCase().indexOf(needle) >= 0) return true;
        if (row.rawPanel.toLowerCase().indexOf(needle) >= 0) return true;
        if (row.rawGroup.toLowerCase().indexOf(needle) >= 0) return true;
        const its = row.publicEntry.items;
        if (Array.isArray(its)) {
            for (let i = 0; i < its.length; i++) {
                if (String(its[i].label || "").toLowerCase().indexOf(needle) >= 0) return true;
                if (String(its[i].id || "").toLowerCase().indexOf(needle) >= 0) return true;
            }
        }
        return false;
    }

    /**
     * @param {SnapshotOptions} [opts]
     * @returns {any}
     */
    function snapshot(opts) {
        const o = opts || {};
        const format = o.format === "json" ? "json" : "compact";
        if (o.locked) {
            return format === "json"
                ? { v: REGISTRY_VERSION, locked: true, etag: "locked", total: 0, controls: [] }
                : { v: REGISTRY_VERSION, locked: true, etag: "locked", total: 0, text: "" };
        }
        const wantPanel = String(o.panel || "").trim().toLowerCase();
        const needle = String(o.query || "").trim().toLowerCase();
        const from = Math.max(0, Math.floor(Number(o.from) || 0));
        const rawLimit = o.limit !== undefined ? Math.floor(Number(o.limit)) : DEFAULT_LIMIT;
        const limit = Math.max(1, Math.min(MAX_LIMIT, rawLimit || DEFAULT_LIMIT));
        const since = String(o.since || "").trim();

        const all = materialize(!!o.redactUntrusted);
        const filtered = [];
        for (let i = 0; i < all.length; i++) {
            const row = all[i];
            if (wantPanel && row.rawPanel.toLowerCase() !== wantPanel) continue;
            if (!matchesQuery(row, needle)) continue;
            filtered.push(row.publicEntry);
        }

        const total = filtered.length;
        const slice = filtered.slice(from, from + limit);
        const more = Math.max(0, total - (from + slice.length));
        const etag = hashEtag(JSON.stringify({ total: total, from: from, more: more, items: slice }));

        if (since && since === etag) {
            return { v: REGISTRY_VERSION, unchanged: true, etag: etag };
        }

        if (format === "json") {
            /** @type {any} */
            const res = { v: REGISTRY_VERSION, etag: etag, total: total, controls: slice };
            if (more > 0) res.more = more;
            if (wantPanel) res.panel = wantPanel;
            return res;
        }

        const lines = [];
        for (let i = 0; i < slice.length; i++) lines.push(formatCompactLine(slice[i]));
        /** @type {any} */
        const compactRes = { v: REGISTRY_VERSION, etag: etag, total: total, text: lines.join("\n") };
        if (more > 0) compactRes.more = more;
        if (wantPanel) compactRes.panel = wantPanel;
        return compactRes;
    }

    /**
     * @param {SnapshotOptions} [opts]
     * @returns {any}
     */
    function query(opts) {
        return snapshot(opts);
    }

    /**
     * @param {string} refOrName
     * @param {string} [panel]
     * @returns {any}
     */
    function resolve(refOrName, panel) {
        const target = String(refOrName || "").trim();
        if (!target) return { ok: false, code: "not_found", error: "Control reference is empty" };
        const wantPanel = String(panel || "").trim().toLowerCase();
        const rows = materialize(false).filter(r => !wantPanel || r.rawPanel.toLowerCase() === wantPanel);

        for (let i = 0; i < rows.length; i++) {
            if (rows[i].ref === target) return { ok: true, row: rows[i] };
        }
        const lower = target.toLowerCase();
        const byName = [];
        for (let i = 0; i < rows.length; i++) {
            if (rows[i].rawName.toLowerCase() === lower) byName.push(rows[i]);
        }
        if (byName.length === 1) return { ok: true, row: byName[0] };
        if (byName.length > 1) {
            return {
                ok: false,
                code: "ambiguous",
                error: "Multiple controls match \"" + target + "\"; use an exact ref",
                matches: byName.map(r => r.ref),
            };
        }
        return { ok: false, code: "not_found", error: "Control not found: " + target };
    }

    /**
     * @param {string} refOrName
     * @param {string} [action]
     * @param {any} [args]
     * @param {string} [source]
     * @param {{ panel?: string, approved?: boolean, expected?: string, locked?: boolean }} [opts]
     * @returns {any}
     */
    function invoke(refOrName, action, args, source, opts) {
        const o = opts || {};
        if (o.locked) return { ok: false, code: "privacy_locked", error: "Not while the screen is locked" };
        const found = resolve(refOrName, o.panel);
        if (!found.ok) return found;
        const row = found.row;
        if (o.expected && identity(row) !== o.expected) return { ok: false, code: "changed" };
        if (!row.enabled) {
            return { ok: false, code: "disabled", ref: row.ref, error: "Control is disabled" };
        }
        if ((row.confirm || source !== "person") && o.approved !== true) {
            return {
                ok: false,
                code: "needs_confirmation",
                ref: row.ref,
                confirm: row.confirm || "Allow this change?",
                error: "Needs a person: " + (row.confirm || row.rawName),
            };
        }
        const act = String(action || (row.actions[0] || "press"));
        if (row.actions.length > 0 && row.actions.indexOf(act) < 0) {
            return {
                ok: false,
                code: "unsupported_action",
                ref: row.ref,
                actions: row.actions,
                error: "Unsupported action \"" + act + "\"",
            };
        }
        const src = isSource(source) ? source : "agent";
        let ok = false;
        if (typeof row.spec.invokeAction === "function") {
            ok = row.spec.invokeAction(act, args, src) !== false;
        } else if (typeof row.spec.request === "function") {
            const val = args && typeof args === "object" && args.value !== undefined ? args.value : args;
            ok = row.spec.request(val, "program", src) !== false;
        } else {
            return { ok: false, code: "not_invokable", ref: row.ref, error: "Control cannot be invoked" };
        }
        if (!ok) {
            return { ok: false, code: "cancelled", ref: row.ref, error: "Change was refused" };
        }
        return { ok: true, ref: row.ref, action: act, source: src };
    }

    /** @param {any} row */
    function identity(row) {
        return JSON.stringify([row.handle, row.ref, row.rawPanel, row.rawName, row.confirm, row.secret, row.actions]);
    }

    function approvalText(value = "") {
        return value.replace(/[\x00-\x1f\x7f-\x9f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]/g,
            ch => "\\u" + ch.charCodeAt(0).toString(16).padStart(4, "0"));
    }

    /** @param {any[]} steps */
    function prepare(steps) {
        if (!Array.isArray(steps) || !steps.length || steps.length > 12) return { ok: false, error: "bad_args" };
        const targets = [];
        for (const step of steps) {
            if (!step || typeof step.ref !== "string" || !step.ref.trim() || step.ref.length > 128
                || typeof step.action !== "string" || !/^[a-z][a-z0-9_-]{0,31}$/.test(step.action)
                || (step.panel !== undefined && typeof step.panel !== "string")
                || (step.args !== undefined && (!step.args || typeof step.args !== "object" || Array.isArray(step.args)))
                || (step.action === "set" && step.value === undefined && !(step.args && step.args.value !== undefined))
                || (step.value !== undefined && step.args !== undefined)) return { ok: false, error: "bad_args" };
            const found = resolve(step.ref, step.panel);
            if (!found.ok) return { ok: false, error: found.code };
            const row = found.row;
            if (!row.enabled) return { ok: false, error: "disabled" };
            if (row.actions.indexOf(step.action) < 0) return { ok: false, error: "unsupported_action" };
            const input = step.value !== undefined ? step.value : step.args;
            let summary = step.action;
            if (input !== undefined) {
                if (row.secret) summary += " ••••";
                else if (step.action === "set" && typeof input === "boolean") summary = input ? "Turn on" : "Turn off";
                else summary += " " + JSON.stringify(input);
            }
            targets.push({
                identity: identity(row), target: approvalText(row.rawName), ref: row.ref,
                confirmText: approvalText(row.confirm), summary: approvalText(summary),
            });
        }
        return { ok: true, targets };
    }

    /** @param {any[]} steps @param {string} source @param {{approved?:boolean, targets?:any[], blocked?:()=>boolean}} [opts] @returns {any} */
    function act(steps, source, opts = {}) {
        const plan = prepare(steps);
        if (!plan.ok) return plan;
        const targets = opts.targets || plan.targets || [];
        const confirm = targets.map(t => t.confirmText).filter(Boolean).join("\n");
        if (opts.approved !== true && (source !== "person" || confirm))
            return { ok: false, error: "needs_confirmation", confirm: confirm || "Allow these changes?" };
        if (opts.targets && JSON.stringify(targets) !== JSON.stringify(plan.targets))
            return { ok: false, error: "changed" };
        const before = new Map(materialize().filter(r => !r.secret).map(r => [r.handle, JSON.stringify(r.publicEntry.value)]));
        const results = [];
        let error = "";
        for (let i = 0; i < steps.length; i++) {
            const step = steps[i];
            if (opts.blocked && opts.blocked()) { error = "locked"; break; }
            const args = step.value !== undefined ? { value: step.value } : step.args;
            try {
                const result = invoke(step.ref, step.action, args, source, {
                    panel: step.panel, approved: opts.approved, expected: targets[i].identity,
                });
                if (!result.ok) { error = result.code; break; }
                results.push({ ref: result.ref, action: result.action });
            } catch (e) {
                error = "act_failed";
                break;
            }
        }
        const locked = opts.blocked && opts.blocked();
        const changed = locked ? [] : materialize().filter(r => !r.secret && before.has(r.handle)
            && before.get(r.handle) !== JSON.stringify(r.publicEntry.value))
            .map(r => ({ ref: r.ref, value: r.publicEntry.value }));
        const delta = { ok: !error, done: results.length, results, etag: locked ? "locked" : snapshot().etag, changed };
        return error ? Object.assign(delta, { error }) : delta;
    }

    return {
        prepare,
        act,
        register,
        unregister,
        count,
        clear,
        snapshot,
        query,
        resolve,
        invoke,
    };
}

export const defaultRegistry = createRegistry();

/** @type {(() => string) | null} */
let panelProvider = null;
/** @type {Array<() => void>} */
const changeListeners = [];

/** @param {(() => string) | null} fn */
export function setPanelProvider(fn) {
    panelProvider = typeof fn === "function" ? fn : null;
}

/** @param {() => void} fn */
export function onRegistryChange(fn) {
    if (typeof fn === "function" && changeListeners.indexOf(fn) < 0) changeListeners.push(fn);
}

function notifyRegistryChange() {
    for (let i = 0; i < changeListeners.length; i++) {
        try { changeListeners[i](); } catch (e) {}
    }
}

/**
 * @param {any} item
 * @returns {{ panel: string, group: string, surface: string }}
 */
export function inferContext(item) {
    let panel = "";
    let group = "";
    let surface = "";
    for (let p = item, k = 0; p && k < 14; p = p.parent, k++) {
        if (!surface && typeof p.agentSurface === "string" && p.agentSurface) surface = p.agentSurface;
        if (p.isLockSurface === true || ((p.agentSurface || p.agentPanel || p.panelId) && (isForbiddenSurface(p.agentSurface, p.agentPanel) || isForbiddenSurface("", p.panelId)))) surface = "lock";
        if (!panel && typeof p.agentPanel === "string" && p.agentPanel) panel = p.agentPanel;
        if (!panel && typeof p.panelId === "string" && p.panelId) panel = p.panelId;
        if (!group && typeof p.agentGroup === "string" && p.agentGroup) group = p.agentGroup;
        if (!group && typeof p.groupTitle === "string" && p.groupTitle) group = p.groupTitle;
    }
    if (!panel && panelProvider) {
        try { panel = String(panelProvider() || ""); } catch (e) {}
    }
    return { panel: panel, group: group, surface: surface };
}

/**
 * @param {any} item
 * @param {ControlSpec} spec
 * @returns {string}
 */
export function registerControl(item, spec) {
    if (!spec || typeof spec !== "object") return "";
    const ctx = inferContext(item);
    if (isForbiddenSurface(ctx.surface, ctx.panel)) return "";
    /** @type {ControlSpec} */
    const merged = {
        ref: spec.ref !== undefined ? spec.ref : () => (item && item.agentRef ? String(item.agentRef) : ""),
        panel: spec.panel !== undefined ? spec.panel : () => {
            const live = inferContext(item);
            return live.panel || ctx.panel;
        },
        group: spec.group !== undefined ? spec.group : () => {
            const live = inferContext(item);
            return live.group || ctx.group;
        },
        surface: spec.surface !== undefined ? spec.surface : () => {
            const live = inferContext(item);
            return live.surface || ctx.surface;
        },
        role: spec.role || "control",
        name: spec.name,
        value: spec.value,
        enabled: spec.enabled,
        actions: spec.actions,
        items: spec.items,
        confirm: spec.confirm !== undefined ? spec.confirm : () => (item && item.agentConfirm ? String(item.agentConfirm) : ""),
        secret: spec.secret !== undefined ? spec.secret : () => !!(item && item.agentSecret),
        hidden: spec.hidden !== undefined ? spec.hidden : () => !!(item && (item.agentHidden || item.visible === false)),
        untrusted: spec.untrusted !== undefined ? spec.untrusted : () => !!(item && item.agentUntrusted),
        request: spec.request || null,
        invokeAction: spec.invokeAction || null,
    };
    const h = defaultRegistry.register(merged);
    if (h) notifyRegistryChange();
    return h || "";
}

/**
 * @param {string} handle
 * @returns {boolean}
 */
export function unregisterControl(handle) {
    if (!handle) return false;
    const ok = defaultRegistry.unregister(handle);
    if (ok) notifyRegistryChange();
    return ok;
}
