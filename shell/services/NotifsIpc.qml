import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: ipc

    required property var notifs

    IpcHandler {
        target: "notifs"

        function toggleDnd(): bool {
            ipc.notifs.toggleUserDnd();
            return ipc.notifs.dnd;
        }
        function setDnd(on: bool): void {
            ipc.notifs.dnd = on;
        }
        function setDndMute(on: bool): void {
            if (!on && SessionState.values.sharing !== "0") return;
            ipc.notifs.dndMute = on;
            ipc.notifs.shareKnown = true;
        }
        function isDnd(): bool {
            return ipc.notifs.muted;
        }
        function removeMatching(app: string, title: string): int {
            const hits = ipc.notifs.items.filter(i => i.app === app && i.title === title);
            for (const i of hits) {
                if (i.popup) ipc.notifs.dismiss(i);
                else ipc.notifs.remove(i);
            }
            return hits.length;
        }
        function count(): int {
            return ipc.notifs.items.length;
        }
        function dismissPopups(): void {
            ipc.notifs.sendOff(ipc.notifs.popups);
        }
        function clear(): void {
            ipc.notifs.clearAll();
        }
        function undo(): int {
            return ipc.notifs.undoClear();
        }
        function openLatest(): void { ipc.notifs.activateLatest(); }
        function showLast(): void {
            const last = ipc.notifs.items.find(i => !i.popup);
            if (last) {
                last.remaining = last.expireMs || 5000;
                last.popup = true;
            }
        }
        function recent(): string {
            if (ipc.notifs.sharing || Saver.locked) return "null";
            const rows = ipc.notifs.items.slice(0, 20);
            return JSON.stringify(rows.map(i => ({ app: String(i.app || ""), title: ipc.notifs.bodyRedacted(i) ? "a private message" : String(i.title || ""), unread: !ipc.notifs.isRead(i) })));
        }
        function waybar(): string {
            const n = ipc.notifs.unread;
            const alt = (ipc.notifs.muted ? "dnd" : "") + (ipc.notifs.muted && n ? "-" : "") + (n ? "notification" : (ipc.notifs.muted ? "" : "none"));
            const recent = ipc.notifs.items.slice(0, 8).map(i => ` ${i.app}: ${i.title}`).join("\n");
            const why = ipc.notifs.dnd ? (ipc.notifs.dndMute ? " (focus + sharing)" : " (focus)") : (ipc.notifs.dndMute ? " (sharing)" : "");
            return JSON.stringify({
                text: n ? String(n) : "",
                alt: alt,
                class: alt,
                tooltip: "󰎟 Notifications" + (ipc.notifs.muted ? " (do not disturb)" + why : "")
                       + `\n${n} unread · ${ipc.notifs.items.length} total`
                       + "\n󰳽 click: open · right: do not disturb · middle: clear"
                       + (recent ? "\n\n" + recent : "")
            });
        }
    }

    IpcHandler {
        target: "center"

        function toggle(tab: string, via: string): void {
            ipc.notifs.toggleCenter(tab, via);
        }
        function open(tab: string, via: string): void {
            if (tab === "agents") { Island.open("agents", "", via || "key"); return; }
            ipc.notifs.centerTab = ["sound", "controls"].includes(tab) ? tab : "notifications";
            ipc.notifs.setCenter(true, via);
        }
        function close(): void {
            ipc.notifs.setCenter(false);
        }
    }
}
