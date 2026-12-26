import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { surface } from "../helpers/surfaces.mjs";

const read = rel => readFileSync(resolve(import.meta.dir, "../..", rel), "utf8");

describe("utility panel UX & consistency polish", () => {
    test("Bluetooth rows toggle unless busy and Forget uses device label", () => {
        const bt = read("shell/modules/notifications/BluetoothDevices.qml");
        expect(bt).toContain('title: bt.forgetTarget ? "Forget " + bt.label(bt.forgetTarget) + "?" : ""');
        expect(bt).toContain("onClicked: bt.act(row.dev)");
        expect(bt).toContain("Accessible.onPressAction: bt.act(row.dev)");
        expect(bt).toContain("if (!d || busy(d)) return;");
        expect(read("shell/modules/notifications/DisplayView.qml")).toContain("if (id !== Outputs.inUse) Outputs.play(id)");
        expect(read("shell/modules/notifications/DisplayView.qml")).toContain("id: outputSwitch");
        expect(read("shell/modules/notifications/DisplayView.qml")).toContain('Notifs.centerTab = "sound"');
        expect(bt).toContain('tip: "Disconnect"');
    });

    test("NetworkView handles parse/exit failure, elides SSID, and names Tailscale disconnect clearly", () => {
        const nv = read("shell/modules/island/NetworkView.qml");
        expect(nv).toContain("property bool failed: false");
        expect(nv).toContain("onExited: code => { if (code !== 0 && !nv.info) nv.failed = true; }");
        expect(nv).toContain('text: "Check again"');
        expect(nv).toContain("Disconnect Tailscale");
        expect(nv).not.toContain('"Tailscale on"');
        expect(nv).toContain("elide: Text.ElideRight");
    });

    test("Wifi Join button has press feedback, DisplayView maps raw helper errors, and Media art enables hover", () => {
        const wifi = read("shell/modules/notifications/WifiList.qml");
        expect(wifi).toContain("scale: joinArea.pressed ? Theme.pressScale : 1");
        const disp = read("shell/modules/notifications/DisplayView.qml");
        expect(disp).toContain("doesn't take brightness from a computer. Use its own buttons.");
        const media = read("shell/modules/island/MediaPanel.qml");
        expect(media).toMatch(/id: artArea[\s\S]{0,160}hoverEnabled: true/);
    });

    test("Clipboard, Launcher, Sound, and Assistant prevent footer overlap and blank empty search states", () => {
        const clip = read("shell/modules/clipboard/ClipboardShelf.qml");
        expect(clip).toContain('width: Math.min(implicitWidth, Theme.sp(220)); elide: Text.ElideRight; text: panel.shots ? "Annotate"');
        const launch = surface("shell/modules/island/LauncherPanel.qml");
        expect(launch).toContain("LauncherFooter {");
        const footer = read("shell/modules/island/launcher/LauncherFooter.qml");
        expect(footer).toContain("footer.width - trailing.width - Theme.s3");
        expect(footer).toContain("visible: end <= keys.room");
        expect(footer).toContain("!footer.host.todoMode");
        const sound = read("shell/modules/notifications/SoundView.qml");
        expect(sound).toContain("No matching audio devices");
        const asst = read("shell/modules/assistant/AssistantOverlay.qml");
        expect(asst).toContain("No matching apps");
        expect(asst).not.toContain("width: 380");
    });
});
