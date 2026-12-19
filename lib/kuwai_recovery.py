"""Receipts for verified, project-local Sweep moves."""
import ctypes
import json
import os
from pathlib import Path
import time
import uuid

from kuwai_in_use import busy_paths


def projects_root():
    return Path(os.environ.get("KUWAI_SWEEP_ROOT") or Path.home() / "Projects").resolve()


def checked(project, original, held):
    try:
        if not project.is_absolute() or not project.is_relative_to(projects_root()) or project == projects_root():
            return False
        if not original.is_relative_to(project) or original == project or not held.is_relative_to(project):
            return False
        if project.resolve() != project or original.parent.resolve() != original.parent or held.resolve() != held:
            return False
        branch = held.relative_to(project).parts
        return (len(branch) >= 2 and branch[0].startswith(".sweep-trash-") and held.exists()
                and not any(part in (".git", "..", "refs") or part.startswith(".sweep-trash-")
                            for part in original.relative_to(project).parts))
    except (OSError, RuntimeError):
        return False


def record_moves(state, project, report, write):
    if not isinstance(report, dict) or not isinstance(report.get("trashMoves"), list):
        return 0
    moves = []
    for row in report["trashMoves"]:
        if not isinstance(row, dict) or not all(isinstance(row.get(k), str) for k in ("path", "destination")):
            continue
        original, held = Path(row["path"]), Path(row["destination"])
        if checked(project, original, held):
            st = held.stat()
            moves.append([str(original), str(held), st.st_dev, st.st_ino])
    if moves:
        path = state / "sweep-recovery" / (uuid.uuid4().hex + ".json")
        write(path, {"project": str(project), "moves": moves, "at": int(time.time())})
    return len(moves)


def receipts(state):
    for file in (state / "sweep-recovery").glob("*.json"):
        try:
            if file.is_symlink():
                continue
            entry = json.loads(file.read_text())
            project = Path(entry["project"])
            if not project.is_relative_to(projects_root()) or not entry["moves"]:
                continue
            yield file, entry
        except (ValueError, KeyError, OSError, TypeError):
            continue


def restore_moves(state, ident, write):
    for file, entry in receipts(state):
        if "sweep-" + file.stem != ident:
            continue
        project = Path(entry["project"])
        done, left = [], []
        rename = getattr(ctypes.CDLL(None), "renameat2", None)
        busy = busy_paths([project])
        for move in entry["moves"]:
            original, held = map(Path, move[:2])
            try:
                if not busy and rename and checked(project, original, held):
                    st = held.stat()
                    if [st.st_dev, st.st_ino] == move[2:] and rename(-100, os.fsencode(held), -100, os.fsencode(original), 1) == 0:
                        done.append(str(original))
                        continue
            except OSError:
                pass
            left.append(move)
        write(file, {**entry, "moves": left})
        return {"restored": done, "notRestored": [m[0] for m in left]}
    return {"restored": [], "notRestored": [ident]}
