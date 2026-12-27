const actions = {
    "org.freedesktop.policykit.exec": ["Run a command as administrator", "Continue", "This command could change anything on this computer."],
    "org.kuwai.update.upgrade": ["Install updates", "Install"],
    "org.kuwai.update.pacnew": ["Replace system settings", "Replace"],
    "org.kuwai.update.repo": ["Trust a new software source and its signing key", "Trust", "This key could authorize harmful software."],
    "org.kuwai.update.cache": ["Clear cached packages", "Clear"],
    "org.kuwai.update.undo": ["Undo the last update", "Undo"],
    "org.freedesktop.packagekit.package-install": ["Install software", "Install"],
    "org.freedesktop.packagekit.package-remove": ["Remove software", "Remove"],
    "org.freedesktop.packagekit.system-update": ["Update this computer", "Update"],
    "org.freedesktop.udisks2.filesystem-mount": ["Mount a drive", "Mount"],
    "org.freedesktop.udisks2.filesystem-mount-system": ["Mount a system drive", "Mount"],
    "org.freedesktop.udisks2.encrypted-unlock": ["Unlock an encrypted drive", "Unlock"],
    "org.freedesktop.udisks2.encrypted-unlock-system": ["Unlock an encrypted drive", "Unlock"],
    "org.freedesktop.udisks2.modify-device": ["Change a drive", "Continue"],
    "org.freedesktop.NetworkManager.settings.modify.system": ["Change network settings for everyone", "Allow"],
    "org.freedesktop.NetworkManager.network-control": ["Control network connections", "Allow"],
    "org.freedesktop.login1.reboot-multiple-sessions": ["Restart while others are signed in", "Restart"],
    "org.freedesktop.login1.power-off-multiple-sessions": ["Shut down while others are signed in", "Shut down"],
    "org.freedesktop.systemd1.manage-units": ["Manage a system service", "Continue"],
    "org.freedesktop.systemd1.manage-unit-files": ["Change which services start automatically", "Allow"],
    "org.freedesktop.systemd1.reload-daemon": ["Reload system services", "Reload"],
    "org.freedesktop.timedate1.set-time": ["Change the date and time", "Allow"],
    "org.freedesktop.timedate1.set-timezone": ["Change the time zone", "Allow"],
    "org.freedesktop.timedate1.set-ntp": ["Change automatic time settings", "Allow"],
    "org.freedesktop.hostname1.set-hostname": ["Rename this computer", "Allow"],
    "org.freedesktop.hostname1.set-static-hostname": ["Rename this computer", "Allow"],
    "org.freedesktop.hostname1.set-pretty-hostname": ["Rename this computer", "Allow"]
};

export function action(id, message) {
    if (id !== "org.freedesktop.policykit.exec" || !message || message.length > 2048) return id;
    const m = /^Authentication is needed to run `\/usr\/local\/lib\/kuwai\/kuwai-update-root ((?:[^\s'`";|&<>\\]+(?:\s+[^\s'`";|&<>\\]+)*))' as the super user$/.exec(message);
    if (!m) return id;
    const tokens = m[1].trim().split(/\s+/);
    const okToken = tok => /^(?:upgrade(?:=\d{1,4}:[0-9a-f]{64})?|steady=\d{4}\/\d{2}\/\d{2}|(?:hold|security|deps|install|aurdeps|add|remove)(?:=[a-z0-9@._+,-]+)?|repo=[a-z0-9][a-z0-9_-]{0,39}|server=https:\/\/[A-Za-z0-9.-]+(?::[0-9]{1,5})?(?:\/(?:[A-Za-z0-9._~%+-]|\$repo|\$arch)*)*|key=[0-9A-F]{40}|clean-cache(?:=[0-5])?|pacnew|undo=\d{1,4}:[0-9a-f]{64}|fetch=\d{1,4})$/.test(tok);
    if (!tokens.length || !tokens.every(okToken)) return id;
    const kinds = tokens.map(tok => tok.split("=")[0]);
    if (kinds.includes("repo")) return "org.kuwai.update.repo";
    if (kinds.some(k => ["server", "key"].includes(k))) return id;
    if (kinds.includes("undo")) return "org.kuwai.update.undo";
    if (kinds.includes("pacnew")) return "org.kuwai.update.pacnew";
    if (kinds.includes("upgrade")) return "org.kuwai.update.upgrade";
    if (kinds.includes("remove")) return "org.freedesktop.packagekit.package-remove";
    if (kinds.some(k => ["install", "deps", "aurdeps", "add"].includes(k))) return "org.freedesktop.packagekit.package-install";
    return kinds.includes("clean-cache") ? "org.kuwai.update.cache" : id;
}

export function describe(id, message) {
    const key = action(id, message);
    const [title, verb, risk = ""] = Object.prototype.hasOwnProperty.call(actions, key)
        ? actions[key] : ["Administrator access", "Continue"];
    return { title, verb, risk, update: key.startsWith("org.kuwai.update.") && title !== "Administrator access" };
}

export function clean(text) {
    return String(text || "").slice(0, 256).replace(/[\x00-\x1f\x7f-\x9f\u00ad\u061c\u200b-\u200f\u2028-\u202e\u2060-\u206f\ufeff]/g, " ").replace(/\s+/g, " ").trim();
}

export function quote(value) {
    return JSON.stringify(String(value)).replace(/[^\x20-\x7e]/g, ch => "\\u" + ch.charCodeAt(0).toString(16).padStart(4, "0"));
}

function bounded(text, limit) {
    return quote(text.slice(0, limit)) + (text.length > limit ? " … [shortened]" : "");
}

export function details(id, message) {
    const body = message ? "System message\n" + bounded(message, 2048) : "No system message";
    return body + "\n\nPolicy  " + bounded(id, 256);
}

export function keyboard(devices) {
    const keys = devices.keyboards || [];
    const main = keys.find(k => k.main) || keys[0] || {};
    const several = String(main.layout || "").split(",").filter(s => s.trim()).length > 1;
    return { caps: !!main.capsLock, layout: several ? clean(main.active_keymap) : "" };
}

export function status(busy, done, wrong, left, locked, seconds, notice) {
    if (done) return "Approved";
    if (locked) return "Account locked. Ask an administrator to unlock it.";
    if (seconds > 0) return "Account locked · Try again in " + Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0");
    if (busy) return "Checking password…";
    if (left === 1 || left === 2)
        return (wrong ? "Wrong password · " : "") + (left === 1 ? "Last try" : "2 tries left") + " · Cancel uses one try";
    if (wrong) return "Wrong password" + (left > 2 ? " · " + left + " tries left" : "");
    return clean(notice);
}
