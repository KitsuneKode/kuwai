import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

Scope {
    id: guard
    required property var u
    function refresh() {
        if (!local.running && !u.running && u.helperState !== "working") local.running = true;
    }
    Process {
        id: local
        command: [guard.u.bin, "preflight"]
        stdout: StdioCollector {
            onStreamFinished: {
                let state;
                try { state = JSON.parse(text); } catch (e) { return; }
                if (!state?.helper || guard.u.running || guard.u.helperState === "working") return;
                guard.u.helperSeen = state.helper;
                if (state.helper.state === "ok") guard.u.pendingStart = null;
                if (state.helper.state !== "ok" && guard.u.helperState === "done") guard.u.helperState = "";
                guard.u.pacLocked = !!state.locked;
                if (state.locked) guard.u.touchPac();
            }
        }
    }
    property var fixtureIds: null
    readonly property var openIds: fixtureIds || (u.total > 0 ? Hyprland.toplevels.values.reduce((ids, t) => {
        const o = t.lastIpcObject || {};
        return ids.concat([t.wayland?.appId, o.class, o.initialClass].filter(Boolean).map(id => id.toLowerCase().replace(/[^a-z0-9]/g, "")));
    }, []) : [])
    property var overrides: []
    readonly property bool needsSigned: u.helperStale && u.helperInfo.trust !== "release"
    readonly property bool archNeedsSigned: u.steady && !u.handedOff
    readonly property string signedLine: u.helperInfo.trust !== "mismatch" ? "Set up a signed release of kuwai before installing these packages."
        : u.helperInfo.direction === "ahead" ? "This kuwai is newer than the signed release on this computer. Wait for a matching release."
        : u.helperInfo.direction === "behind" ? "This kuwai is older than the signed release on this computer. Update kuwai first."
        : u.helperInfo.direction === "equal" ? "The version numbers match, but the installer differs. Use the signed copy of kuwai."
        : "This copy of kuwai differs from the signed release. Wait for a matching release."
    readonly property string lockLine: "Another package manager is working. Wait for it to finish."
    readonly property string undoIssue: u.blockedLine || issue(false, true) || (u.data?.bootLow ? "Free space on the startup drive first." : "")
    readonly property string archRisk: u.repoLive.map(p => risk(p)).filter(Boolean).join(" ")
    readonly property bool archOn: u.includeRepo && (!archRisk || overrides.includes("arch"))
    readonly property var risks: u.aurLive.concat(u.flatpak).map(p => risk(p)).filter(Boolean)
    readonly property string selectionIssue: u.blockedLine || (u.agents.offline ? "Connect to the internet to update." : "") || issue(archOn && u.repoLive.length > 0, u.chosenAur.length > 0)
    readonly property bool setup: u.helperStale && !needsSigned && (u.chosenAur.length > 0 || (archOn && u.repoLive.length && archNeedsSigned))
    readonly property bool terminalReady: !u.agents.offline && !u.blocked && !u.checkMissed && !u.pacLocked && !u.checking && !u.pendingStart && !u.data?.bootLow && !u.data?.cacheLow && !archRisk && !risks.length
        && !(u.helperStale && ((archNeedsSigned && u.repoLive.length) || (!u.aurReadOnly && u.aurLive.length)))
    readonly property bool allReady: terminalReady
    function issue(repo, aur) {
        if (!repo && !aur) return "";
        if (u.pacLocked) return lockLine;
        if (repo && u.data?.bootLow) return "Free 150 MB on the startup drive first.";
        if ((repo || aur) && u.data?.cacheLow) return "Free 3 GB for downloaded packages first.";
        if (repo && u.data?.repoError) return "Check the Arch package list again first.";
        if (u.helperStale && (aur || (repo && u.steady && !u.handedOff)) && u.helperInfo.trust !== "release")
            return "A matching signed release of kuwai is needed.";
        return "";
    }
    onOpenIdsChanged: if (overrides.length) overrides = []
    function risk(p) {
        if (p.runtime) return "";
        const name = String(p.name || "").replace(/-(git|bin|appimage)$/, "");
        if (p.localCopy) return name + " has a local copy. Check which version you use first.";
        if (["kuwai", "quickshell", "hyprland"].includes(name)) return "kuwai is using " + (name === "kuwai" ? "this desktop" : name) + ". Save your work before updating.";
        const key = name.toLowerCase().replace(/[^a-z0-9]/g, "");
        const app = String(p.app || "").toLowerCase().replace(/[^a-z0-9]/g, "");
        const titles = {t3code:"T3 Code", kitty:"Kitty", firefox:"Firefox", googlechrome:"Chrome", ghostty:"Ghostty", chromium:"Chromium"};
        const agent = u.agents.rows.find(r => r.source === "Arch" && (r.package === p.name || r.id === name));
        if (agent && u.agents.inUse(agent)) return "Close " + agent.name + " before updating.";
        if (openIds.some(id => id === key || (app && id === app) || (key === "t3code" && id.endsWith("t3code"))
                || (key === "ghostty" && id.endsWith("ghostty")) || (key === "zenbrowser" && id === "zen")))
            return "Close " + (titles[key] || p.name) + " before updating.";
        return "";
    }
    function allow(id, on) {
        overrides = overrides.filter(x => x !== id).concat(on ? [id] : []);
    }
    function included(p) { return !risk(p) || overrides.includes(p.id || p.name); }
    function logRows(lines, running, saved) {
        if (lines.length) return lines;
        return [running ? "Waiting for the first update step…" : saved ? "Choose Open log file for the saved details." : "No log was saved for this update."];
    }
    function summary(r) {
        if (!r) return "";
        const parts = [];
        const repo = (r.phases || []).find(p => p.id === "repo" && p.ok);
        const names = (repo?.transaction || []).map(item => item.split(" ")[0]);
        if (r.repo) parts.push("Arch updated" + (names.length ? " · " + names.slice(0, 5).join(", ") + (names.length > 5 ? " and " + (names.length - 5) + " more" : "") : ""));
        if (r.deps && !r.repo) parts.push("Build dependencies installed");
        if (r.undone) parts.push(r.undone + (r.undone === 1 ? " package went back" : " packages went back"));
        if (r.installed?.length) parts.push("AUR installed · " + r.installed.join(", "));
        if (r.flatpak) parts.push("Flatpak updated" + (r.flatpakApps?.length ? " · " + r.flatpakApps.join(", ") : ""));
        if (r.added?.length) parts.push(r.added.join(", ") + " installed");
        if (r.removed?.length) parts.push(r.removed.join(", ") + " removed");
        return parts.join("\n");
    }
    function problem(r, error) {
        if (!r || r.cancelled || (r.ok && !error && !r.unknown && !r.partial)) return "";
        const raw = String(error || r.reason || r.error || "");
        if (r.unknown || /before finishing|answer in time/i.test(raw)) return "The update stopped reporting progress. Check again before restarting.";
        if (r.locked || raw.includes("package manager")) return lockLine;
        if (r.needsHelper) return "Check the signed release before continuing.";
        if (r.undone !== undefined || u.plan?.undo) {
            if (r.restartReview) return "The older kernel may be incomplete. Update in full before restarting.";
            if (r.partial) return "Only some packages went back. Update in full before restarting.";
            if (/archive/i.test(raw)) return "Couldn’t download the older packages. Check your connection and review the undo again.";
            return "Check the package list and review the undo again before continuing.";
        }
        if (r.securityLater?.length) return "Some security fixes need newer packages. Check for a later update.";
        if (r.removed && /removed/i.test(raw)) return "This app couldn’t be removed. Check whether another package needs it.";
        if (/changed between/i.test(raw)) return "The packages changed. Check again and review the new versions.";
        if (/password|authoriz/i.test(raw)) return "The password wasn’t accepted. Start again when you’re ready.";
        if (/space|GB free|MB free/.test(raw)) return "Free some space and check again.";
        if (r.flatpak === false) return "Some Flatpak updates failed. Check your connection and try again.";
        if (r.deps === false) return "Build dependencies couldn’t be installed. Check again before building.";
        if (r.repo === false) return "Arch didn’t finish updating. Check the log before trying again.";
        if (r.skipped?.length) return "Check the skipped packages below, then check for updates again.";
        return "Check the log, then check for updates again.";
    }
    function skipped(item) {
        if (/build failed/i.test(item.why)) return "The build failed. Check the log before trying again.";
        if (item.benign) return "This version is already installed.";
        if (/review|changed/i.test(item.why)) return "Review the current recipe before trying again.";
        if (/fetch|download/i.test(item.why)) return "Check your connection, then review the recipe again.";
        if (/needs|dependencies/i.test(item.why)) return "Review and install the required packages first.";
        return "The build or installation failed. Check the log before trying again.";
    }
}
