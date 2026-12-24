"""Undoing the last full system update: what would go back, and running it.

The list is worked out by the same code root uses (bin/kuwai-update-root, read here without
root), so what you read before you say yes is what the password prompt names and what root does.
`U` is bin/kuwai-update's own namespace: its events, its Root and its restart report.
"""
import contextlib
import io
import json
import os
import re
import subprocess
import sys
import time
import types

ELSEWHERE = {}
TOKEN = re.compile(r"\d{1,4}:[0-9a-f]{64}")
ARCH_REPOS = ("core", "extra", "multilib")
WHOLE = "An undo takes the whole update back: Arch doesn't support a mix of old and new packages."
WHY = {
    "none": "There is no update to undo.",
    "unfinished": "The last update stopped halfway. Finish it first: check for updates and update in full.",
    "replaced": "The last update replaced a package with another one, so it can't be undone automatically.",
    "unsure": "Packages changed in a way the package log doesn't explain, so the last update can't be undone safely.",
    "cache": "The folder with the older packages isn't as the system made it, so nothing in it is trusted.",
    "missing": "Some of the older packages aren't on this computer any more.",
    "elsewhere": "Some of the older packages are gone, and the Arch archive doesn't have them.",
    "headers": "A kernel and its headers would end up at different versions, and drivers couldn't be built for it.",
    "modules": "A driver was built for the newer kernel and would stop working with the older one.",
    "graphics": "The parts of the graphics driver would end up at different versions, and the screen could stay black.",
    "boot": "The startup partition isn't mounted or is almost full, so the older kernel couldn't be put in place.",
    "signature": "An older package doesn't have a valid signature.",
    "dependencies": "Something you installed since needs the newer packages.",
    "system": "This computer's own updater looks after Arch packages. Go back with one of its snapshots.",
    "unreadable": "The package log couldn't be read.",
}


def planner(path):
    """bin/kuwai-update-root as a module, only to work things out: nothing here runs as root."""
    mod = types.ModuleType("kuwai_update_root_plan")
    mod.__file__ = path
    with open(path, encoding="utf-8") as f:
        exec(compile(f.read(), path, "exec"), mod.__dict__)
    mod.__dict__.update(ELSEWHERE)
    return mod


def says_no(why, names=()):
    return {"possible": False, "reason": why, "why": WHY.get(why, WHY["unsure"]), "names": list(names)[:40]}


def snapshot(U, plan):
    """A snapshot taken for this update, when snapper or Timeshift says there is one."""
    try:
        with open("/proc/self/mounts", encoding="utf-8") as f:
            if not any(w[1] == "/" and w[2] == "btrfs" for w in map(str.split, f) if len(w) > 2):
                return ""
    except OSError:
        return ""
    if os.path.isfile("/etc/snapper/configs/root") and U.shutil.which("snapper"):
        try:
            r = U.sh(["snapper", "--csvout", "-c", "root", "list", "--columns", "number,date"], timeout=10)
        except (OSError, subprocess.TimeoutExpired):
            r = None
        near = []
        for line in r.stdout.splitlines()[1:] if r and r.returncode == 0 else []:
            number, _, date = line.partition(",")
            try:
                at = time.mktime(time.strptime(date.strip().strip('"')[:19], "%Y-%m-%d %H:%M:%S"))
            except ValueError:
                continue
            if number.isdigit() and 0 <= plan["at"] - at <= 86400:
                near.append(int(number))
        if near:
            return f"Snapper has a snapshot from before this update (number {max(near)})."
    if any("timeshift" in h for h in plan["hooks"]):
        return "Timeshift was set to make a snapshot just before this update."
    return ""


def spare(U):
    """paccache's own words for leaving alone what an undo still needs."""
    try:
        names = planner(U.HELPER_SRC).kept_for_undo()
    except (OSError, SyntaxError):
        names = []
    return ["-i", ",".join(names)] if names else []


def look(U):
    """(plan, planner, refusal): the plan as root would make it, or why there is none."""
    if U.system_upgrades_itself():
        return None, None, says_no("system")
    root = None
    try:
        root = planner(U.HELPER_SRC)
        plan = root.last_undo()
        why, names = root.undo_trouble(plan)
        if why:
            return None, root, says_no(why, names)
        root.cache_folder()
        plan["missing"] = [n for n, _, before in plan["moves"] if not root.cached_package(n, before)]
        repos = U.repo_of(plan["missing"]) if plan["missing"] else {}
        elsewhere = [n for n in plan["missing"] if repos.get(n) not in ARCH_REPOS]
        return (None, root, says_no("elsewhere", elsewhere)) if elsewhere else (plan, root, None)
    except (OSError, ValueError) as ex:
        why = getattr(ex, "why", "unreadable")
        return None, root, says_no(why, ex.names if why in ("replaced", "cache") else [])


def summary(U):
    """What the Updates panel's row needs: whether, when and how many."""
    plan, _, no = look(U)
    if no:
        return {"possible": False}
    return {"possible": True, "at": plan["at"], "count": len(plan["moves"])}


def review(U):
    """Everything to read before saying yes. Nothing is changed or fetched."""
    plan, root, no = look(U)
    if no:
        return no
    moves, missing = plan["moves"], plan["missing"]
    names = {n for n, _, _ in moves}
    running = U.running_package()
    restart = U.restart_why(names)
    if running in names and "the kernel" not in restart:
        restart.insert(0, "the kernel")
    return {"possible": True, "token": root.undo_token(moves), "at": plan["at"], "count": len(moves),
            "packages": [{"name": n, "from": now, "to": before} for n, now, before in moves],
            "missing": missing, "built": plan["built"], "added": plan["added"], "since": plan["since"],
            "restart": restart, "losesModules": running in names, "snapshot": snapshot(U, plan)}


def notes(r):
    """The review's remarks as sentences, most important first: [{id, tone, title, detail}]."""
    out = []
    if r["losesModules"]:
        out.append({"id": "kernel", "tone": "warn", "title": "Restart right after",
                    "detail": "The kernel you are running is replaced. Until you restart, newly connected devices may not work."})
    elif r["restart"]:
        out.append({"id": "restart", "tone": "plain", "title": "Needs a restart",
                    "detail": "It takes back " + listed(r["restart"]) + "."})
    if r["missing"]:
        n = len(r["missing"])
        out.append({"id": "missing", "tone": "warn", "title": f"{n} older package{'s are' if n > 1 else ' is'} no longer on this computer",
                    "detail": shortened(r["missing"]) + ". " + ("They come" if n > 1 else "It comes") + " from the Arch archive, with the signature checked."})
    if r["built"]:
        n = len(r["built"])
        out.append({"id": "aur", "tone": "plain", "title": f"{n} AUR package{'s stay' if n > 1 else ' stays'} at the newer version",
                    "detail": shortened(r["built"]) + ". You built " + ("them" if n > 1 else "it") + " yourself, so there is no signed older copy. If one stops working, build it again."})
    extra = r["added"] + r["since"]
    if extra:
        n = len(extra)
        out.append({"id": "added", "tone": "plain", "title": f"{n} package{'s' if n > 1 else ''} installed with or after the update stay{'' if n > 1 else 's'}",
                    "detail": shortened(extra) + "."})
    if r["snapshot"]:
        out.append({"id": "snapshot", "tone": "plain", "title": "A snapshot can take you back too", "detail": r["snapshot"]})
    out.append({"id": "data", "tone": "plain", "title": "Your files stay as they are",
                "detail": "An app that converted its own data for the newer version may not read it with the older one."})
    return out


def listed(words):
    return words[0] if len(words) == 1 else ", ".join(words[:-1]) + " and " + words[-1]


def shortened(names, most=6):
    return ", ".join(names[:most]) + (f" and {len(names) - most} more" if len(names) > most else "")


def in_words(r):
    if not r["possible"]:
        return r["why"] + ("\n  " + shortened(r["names"], 12) if r.get("names") else "")
    lines = [f"Undo the update of {time.strftime('%-d %B %Y, %H:%M', time.localtime(r['at']))}: {r['count']} "
             + ("packages go back" if r["count"] > 1 else "package goes back")]
    lines += [f"  {p['name']}  {p['from']} → {p['to']}" for p in r["packages"]]
    for n in notes(r):
        lines += ["", n["title"], "  " + n["detail"]]
    return "\n".join(lines)


def command(U, args, ask=input):
    """`kuwai update undo`: show it, and start it after a yes."""
    if args == ["--json"]:
        r = review(U)
        print(json.dumps({**r, "notes": notes(r)} if r["possible"] else r))
        return 0
    if args:
        print(WHOLE + " Run it without a package name.", file=sys.stderr)
        return 2
    r = review(U)
    print(in_words(r))
    if not r["possible"]:
        return 1
    if not sys.stdin.isatty():
        print("\nNothing was changed. Run this in a terminal, or open Software Update, to go ahead.")
        return 0
    n = len(r["missing"])
    question = (f"Fetch {n} older package{'s' if n > 1 else ''} and undo the update?" if n else "Undo the update?")
    try:
        answer = ask(f"\n{question} [y/N] ")
    except EOFError:
        answer = ""
    if answer.strip().lower() not in ("y", "yes"):
        print("Nothing was changed.")
        return 0
    said = io.StringIO()
    with contextlib.redirect_stdout(said):
        rc = U.main(["start", "--undo=" + r["token"], *([f"--fetch={n}"] if n else [])])
    if rc:
        print(json.loads(said.getvalue()).get("error", "The undo couldn't start."), file=sys.stderr)
        return rc
    return U.follow()


def wanted(args):
    """(token, how many to fetch) from `run`'s arguments, or None when this run isn't an undo."""
    if not any(a.startswith("--undo") for a in args):
        return None
    if len(args) > 2 or not args[0].startswith("--undo=") or not TOKEN.fullmatch(args[0][len("--undo="):]):
        raise SystemExit("kuwai-update: an undo runs on its own, as it was reviewed")
    fetch = 0
    if len(args) == 2:
        m = re.fullmatch(r"--fetch=([1-9]\d{0,3})", args[1])
        if not m:
            raise SystemExit("kuwai-update: an undo runs on its own, as it was reviewed")
        fetch = int(m[1])
    return args[0][len("--undo="):], fetch


def failed(U, root, rc):
    """What went wrong, in words, and whether anything can have changed."""
    if rc in U.AUTH_FAIL:
        return U.cancelled_msg(rc=rc), {"cancelled": True}
    if rc == U.HELPER_LOST:
        return ("The undo stopped before it said how it went. It may still be finishing: "
                "open Software Update again in a minute, and don't restart before then."), {"unknown": True}
    if rc == U.PLAN_CHANGED:
        return "Packages changed since you looked, so nothing was undone. Open the review again.", {}
    if rc == U.UNDO_FETCH:
        return "The older packages couldn't be fetched from the Arch archive. Nothing was changed.", {}
    if rc == U.UNDO_KERNEL:
        return ("The older kernel isn't completely in place. Don't restart yet: update again, "
                "which puts the newest kernel back."), {"restartReview": True}
    if rc == U.UNDO_REFUSED:
        why, names = getattr(root, "refused", None) or ("unsure", [])
        return WHY.get(why, WHY["unsure"]) + (f" ({shortened(names)})" if names else "") + " Nothing was changed.", {}
    if getattr(root, "moved", False):
        return "Not every package went back. Update in full, so everything fits together again, before you restart.", {"partial": True}
    return "The system refused to put the packages back. Nothing was changed.", {}


def run(U, token, fetch):
    """The undo itself, in the same place and with the same events as an update."""
    services, kernel, behind = U.failed_services(), U.running_package(), U.missing_modules()
    count = int(token.split(":")[0])
    R = U.Run()
    result = {"ok": False, "repo": None, "deps": None, "built": [], "skipped": [], "installed": [], "phases": [], "log": R.path,
              "undone": 0}
    R.emit(e="plan", repo=False, aur=[], flatpak=[], add=[], remove=[], undo=count)

    def stop(msg, **more):
        R.emit(e="error", msg=msg)
        R.emit(e="done", **{**result, **more})
        return 1

    helper = U.helper_state()
    if helper["state"] != "ok":
        return stop(U.UPDATER_FIRST, needsHelper=helper)
    R.emit(e="phase", id="check", label="Checking space and power")
    tight = U.check_disk_space(True, True)
    if tight:
        return stop(tight)
    root = U.Root(R)
    try:
        R.emit(e="phase", id="undo", label=f"Putting {count} package{'s' if count > 1 else ''} back")
        rc = root.open({"undo": token, **({"fetch": fetch} if fetch else {})})
        rc = rc or root.run("undo", progress="undo")
        root.moved = bool(R.touched)
        result["phases"].append({"id": "undo", "ok": rc == 0})
        if rc:
            msg, more = failed(U, root, rc)
            if more.get("unknown") or more.get("restartReview") or more.get("partial"):
                U.restart_report(R, root, result, kernel, behind)
            if more.get("restartReview"):
                U.note_restart(["the kernel"], True, True)
            return stop(msg, **more)
    finally:
        root.close()
    result.update(ok=True, undone=count, prompts=root.prompts)
    R.emit(e="phase", id="after", label="Finishing")
    U.restart_report(R, root, result, kernel, behind)
    U.failure_report(result, services)
    R.emit(e="done", **result)
    return 0
