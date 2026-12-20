pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

Singleton {
    id: vault
    readonly property bool blocked: Saver.sessionAway || Notifs.sharing
    property var owner: null
    readonly property bool copying: !!owner && !owner.ready
    signal copied()
    signal failed()

    onBlockedChanged: if (blocked) revoke()

    function revoke() {
        cancel();
        unlock.running = false;
    }

    function cancel() {
        const old = owner;
        owner = null;
        if (old) old.running = false;
    }

    function request(row, field) {
        if (blocked || !row || unlock.running || copying) return;
        if (row.kind === "vaultUnlock") {
            Island.close();
            if (!blocked) unlock.running = true;
        } else if (row.kind === "vault") {
            cancel();
            owner = selection.createObject(vault, { entry: row.id, field });
            if (owner) owner.running = true;
            else failed();
        }
    }

    Process {
        id: unlock
        command: [Paths.bin + "/kuwai-vault", "unlock"]
    }
    Component {
        id: selection
        Process {
            id: copy
            required property string entry
            required property string field
            property bool ready: false
            command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-vault", "copy", entry, field, "--ack"]
            stdout: SplitParser {
                onRead: line => {
                    if (line !== "ready" || vault.owner !== copy || vault.blocked) return;
                    copy.ready = true;
                    vault.copied();
                }
            }
            onExited: {
                if (vault.owner === copy) {
                    vault.owner = null;
                    if (!ready && !vault.blocked) vault.failed();
                }
                destroy();
            }
        }
    }
}
