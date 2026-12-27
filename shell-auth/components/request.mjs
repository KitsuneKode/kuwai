const actions = {
    "org.kuwai.update.upgrade": ["change installed software", "Continue"],
    "org.kuwai.update.pacnew": ["replace system settings", "Replace"],
    "org.kuwai.update.repo": ["trust a new software source", "Allow"],
    "org.kuwai.update.cache": ["clear cached packages", "Clear"],
    "org.kuwai.update.undo": ["undo the last update", "Undo"],
    "org.freedesktop.packagekit.package-install": ["install software", "Install"],
    "org.freedesktop.packagekit.package-remove": ["remove software", "Remove"],
    "org.freedesktop.packagekit.system-update": ["update this computer", "Update"],
    "org.freedesktop.udisks2.filesystem-mount": ["mount a drive", "Mount"],
    "org.freedesktop.udisks2.filesystem-mount-system": ["mount a system drive", "Mount"],
    "org.freedesktop.udisks2.encrypted-unlock": ["unlock an encrypted drive", "Unlock"],
    "org.freedesktop.udisks2.encrypted-unlock-system": ["unlock an encrypted drive", "Unlock"],
    "org.freedesktop.udisks2.modify-device": ["change a drive", "Continue"],
    "org.freedesktop.NetworkManager.settings.modify.system": ["change network settings for everyone", "Allow"],
    "org.freedesktop.NetworkManager.network-control": ["control network connections", "Allow"],
    "org.freedesktop.login1.reboot-multiple-sessions": ["restart while others are signed in", "Restart"],
    "org.freedesktop.login1.power-off-multiple-sessions": ["shut down while others are signed in", "Shut down"],
    "org.freedesktop.systemd1.manage-units": ["manage a system service", "Continue"],
    "org.freedesktop.systemd1.manage-unit-files": ["change which services start automatically", "Allow"],
    "org.freedesktop.systemd1.reload-daemon": ["reload system services", "Reload"],
    "org.freedesktop.timedate1.set-time": ["change the date and time", "Allow"],
    "org.freedesktop.timedate1.set-timezone": ["change the time zone", "Allow"],
    "org.freedesktop.timedate1.set-ntp": ["change automatic time settings", "Allow"],
    "org.freedesktop.hostname1.set-hostname": ["rename this computer", "Allow"],
    "org.freedesktop.hostname1.set-static-hostname": ["rename this computer", "Allow"],
    "org.freedesktop.hostname1.set-pretty-hostname": ["rename this computer", "Allow"]
};
const programs = {
    "/usr/bin/kitty": ["Kitty", "256x256/apps/kitty.png"],
    "/usr/bin/konsole": ["Konsole", "scalable/apps/konsole.svg"],
    "/usr/bin/alacritty": ["Alacritty", "scalable/apps/Alacritty.svg"],
    "/usr/bin/nautilus": ["Files", "scalable/apps/org.gnome.Nautilus.svg"],
    "/usr/bin/dolphin": ["Dolphin", "scalable/apps/org.kde.dolphin.svg"]
};
const services = {
    bluetooth: "Bluetooth", NetworkManager: "network connections", cups: "printing",
    sshd: "remote login", firewalld: "the firewall", "systemd-timesyncd": "time syncing"
};

function own(table, key) {
    return Object.prototype.hasOwnProperty.call(table, key) ? table[key] : null;
}

export function clean(text) {
    return String(text || "").replace(/[\x00-\x1f\x7f-\x9f\u00ad\u061c\u200b-\u200f\u2028-\u202e\u2060-\u206f\ufeff]/g, " ").replace(/\s+/g, " ").trim();
}

export function quote(value) {
    return JSON.stringify(String(value)).replace(/[^\x20-\x7e]/g, ch => "\\u" + ch.charCodeAt(0).toString(16).padStart(4, "0"));
}

export function describe(id, f = {}) {
    const app = own(programs, f.app);
    const terminal = own(programs, f.terminal);
    let name = app ? app[0] : terminal ? "A terminal" : "An unknown app";
    let icon = app || terminal ? "file:///usr/share/icons/hicolor/" + (app || terminal)[1] : "";
    let pair = own(actions, id) || ["use administrator access", "Continue"];
    let risk = "";
    if (id === "org.freedesktop.policykit.exec") {
        pair = f.user && f.user !== "root" ? ["run a command as another user", "Continue"]
            : ["run a command as administrator", "Continue"];
        if (f.user === "root") risk = "It can change anything on this computer.";
        else if (!f.user) risk = "If run as root, it can change anything on this computer.";
    }
    if (id === "org.freedesktop.systemd1.manage-units" && ["stop", "start", "restart", "reload"].includes(f.verb)) {
        const unit = String(f.unit || "").replace(/\.service$/, "");
        const service = own(services, unit) || (/^[a-zA-Z0-9_@-]{1,22}$/.test(unit) ? "“" + unit + "”" : "");
        if (service) pair = [f.verb + " " + service, f.verb[0].toUpperCase() + f.verb.slice(1)];
    }
    if (f.firewall === "allow" || f.firewall === "remove") {
        const allow = f.firewall === "allow";
        return { title: allow ? "Firewall: let local devices reach LocalSend" : "Firewall: remove LocalSend access", verb: allow ? "Allow" : "Remove", risk: "", icon: "" };
    }
    if (f.operation) {
        name = "Software Update";
        icon = "";
        risk = "";
        const amount = f.count + (f.count === 1 ? " package" : " packages");
        pair = own({
            "clean-cache": ["clear cached packages", "Clear"], undo: ["undo the last update", "Undo"],
            repo: ["trust a new software source", "Allow"], pacnew: ["replace system settings", "Replace"],
            install: ["install " + amount, "Install"], add: ["install " + amount, "Install"],
            remove: ["remove " + amount, "Remove"], deps: ["install " + amount, "Install"],
            upgrade: ["install updates", "Install"], multiple: ["change installed software", "Continue"]
        }, f.operation) || pair;
    }
    return { title: name + " wants to " + pair[0], verb: pair[1], risk, icon, update: !!f.operation };
}

function command(args) {
    let line = "";
    for (const [i, arg] of args.entries()) {
        const next = (i ? " " : "") + quote(String(arg).slice(0, 8192));
        if (line.length + next.length > 16384 || String(arg).length > 8192)
            return line + " … [shortened, " + (args.length - i) + " of " + args.length + " arguments not fully shown]";
        line += next;
    }
    return line;
}

export function details(id, f, message) {
    const rows = [];
    if (f.argv && f.argv.length) rows.push("Command · one quoted string per argument\n" + command(f.argv));
    else if (f.command_line) rows.push("Reported command · argument boundaries unknown\n" + command([f.command_line]));
    else rows.push("Command unavailable");
    if (f.program) rows.push("Program   " + quote(f.program));
    rows.push("Asked by  " + (f.exe ? quote(f.exe) : "Unknown") + (f.pid ? " (PID " + f.pid + ")" : ""));
    rows.push("From      " + (f.parent ? quote(f.parent) : "Unknown"));
    if (f.caller) rows.push("Via       pkexec (PID " + f.caller + ")");
    if (f.unit) rows.push("Service   " + quote(f.unit));
    if (f.verb) rows.push("Action    " + quote(f.verb));
    rows.push("Run as    " + (f.user ? quote(f.user) : "Not specified"));
    if (message && (!f.argv || !String(f.program || "").startsWith("/"))) {
        const line = clean(message.slice(0, 512));
        if (line) rows.push("App message (unverified)\n" + quote(line) + (message.length > 512 ? " … [shortened]" : ""));
    }
    rows.push("Policy    " + quote(id));
    return rows.join("\n");
}

export function status(busy, done, wrong, left, locked, seconds, notice) {
    if (done) return "Approved";
    if (busy) return "Checking password…";
    if (locked) return "Account locked. Ask an administrator to unlock it.";
    if (seconds > 0) return "Too many tries. Try again in " + Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0") + ".";
    if (left === 1) return wrong ? "Wrong password · Last try before lockout" : "Last try before lockout · Canceling may count";
    if (wrong) return "Wrong password" + (left > 1 ? " · " + left + " tries left" : "");
    return clean(notice);
}
