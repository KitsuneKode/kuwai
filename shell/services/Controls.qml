pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "controlsRegistry.mjs" as Registry

Singleton {
    id: root

    readonly property var _reg: Registry.defaultRegistry
    property int revision: 0

    Component.onCompleted: {
        Registry.setPanelProvider(() => (Island && Island.panel ? String(Island.panel) : ""));
        Registry.onRegistryChange(() => { root.revision += 1; });
    }

    function register(item, spec) {
        return Registry.registerControl(item, spec);
    }

    function unregister(handle) {
        return Registry.unregisterControl(handle);
    }

    function snapshot(opts) {
        if (Saver.sessionAway || Saver.locked) {
            const wantJson = opts && opts.format === "json";
            return wantJson
                ? { v: Registry.REGISTRY_VERSION, locked: true, etag: "locked", total: 0, controls: [] }
                : { v: Registry.REGISTRY_VERSION, locked: true, etag: "locked", total: 0, text: "" };
        }
        return root._reg.snapshot(opts || {});
    }

    function query(opts) {
        return root.snapshot(opts || {});
    }

    function invoke(refOrName, action, args, source, opts) {
        if (Saver.sessionAway || Saver.locked) return { ok: false, code: "privacy_locked", error: "Not while the screen is locked" };
        return root._reg.invoke(refOrName, action, args, source, opts);
    }

    function prepare(steps) {
        return root._reg.prepare(steps);
    }

    function act(steps, source, opts) {
        return root._reg.act(steps, source, Object.assign({}, opts, {
            blocked: () => Saver.locked || Saver.sessionAway || Island.authShowing || Notifs.sharing
        }));
    }

    IpcHandler {
        target: "ui"
        function snapshot(optionsJson: string): string {
            let opts = {};
            if (optionsJson) {
                try { opts = JSON.parse(optionsJson); } catch (e) { opts = {}; }
            }
            return JSON.stringify(root.snapshot(opts));
        }
        function query(optionsJson: string): string {
            let opts = {};
            if (optionsJson) {
                try { opts = JSON.parse(optionsJson); } catch (e) { opts = {}; }
            }
            return JSON.stringify(root.query(opts));
        }
    }
}
