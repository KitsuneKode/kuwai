import QtQuick
import qs.config

Pull {
    id: p
    required property Spring melt
    required property bool open
    required property real rest
    required property real full
    readonly property real curve: 0.78
    property real cut: 1
    readonly property real tall: rest + (whole - rest) * cut - at
    readonly property bool leaving: !open && cut < 1 && melt.value > 0.01
    readonly property bool loose: leaving || (open && melt.value > 0.01 && !melt.settled)
    signal closed()
    signal reopened()

    along: "y"
    whole: rest + (full - rest) * Math.pow(Math.max(0, Math.min(1, melt.value)), curve)
    room: Math.max(0, whole - rest)
    function pace() { return Theme.reduceMotion ? 0 : (full - rest) * curve * Math.pow(Math.max(0.05, Math.min(1, melt.value)), curve - 1); }
    onTaken: {
        carried -= melt.velocity * pace() * cut;
        if (!open) { reopened(); origin = whole - full; }
    }
    onWent: (way, speed) => {
        const share = Math.max(0.2, (tall - rest) / Math.max(1, whole - rest));
        if (pace() > 0) melt.velocity = -Math.max(0, speed) * 1000 / pace() / share;
        closed();
    }
    onOpenChanged: {
        const seen = tall, lifted = lift;
        if (open) {
            cut = 1;
            seat(whole - seen);
            seated = at - lifted;
            if (!held) home(0);
        } else {
            cut = Math.max(0, Math.min(1, (seen - rest) / Math.max(1, whole - rest)));
            drop();
            seated = -lifted;
        }
    }
    readonly property bool shut: !open && melt.value <= 0.01
    onShutChanged: if (shut) { cut = 1; seated = 0; }
    onMovedChanged: if (!moved && open) seated = 0
}
