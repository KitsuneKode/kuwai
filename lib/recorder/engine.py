"""Pure helpers for Kuwai Recorder: argv building, capabilities/status parsing, and library listing."""
import datetime as dt
import json
import os
from pathlib import Path

VIDEO_EXTS = {".mp4", ".mkv", ".webm", ".mov"}

PRESETS = (
    {"id": "share", "title": "Share", "subtitle": "H.264 8-bit · Universal compatibility"},
    {"id": "sharp", "title": "Sharp", "subtitle": "HEVC 10-bit · Crisp code & UI text"},
    {"id": "showcase", "title": "Showcase", "subtitle": "AV1 10-bit · Archival quality"},
    {"id": "hdr", "title": "HDR", "subtitle": "HEVC 10-bit PQ · Wide gamut"},
)

SOURCES = (
    {"id": "monitor", "label": "Active Monitor"},
    {"id": "region", "label": "Region"},
    {"id": "focused", "label": "Focused Window"},
    {"id": "portal", "label": "Portal Picker"},
)

AUDIO_MODES = (
    {"id": "none", "label": "Muted"},
    {"id": "system", "label": "System Audio"},
    {"id": "both", "label": "System + Mic"},
)

FPS_CHOICES = (30, 60, 120)
REPLAY_WINDOW_CHOICES = (30, 60, 120, 180)
REPLAY_CLIP_CHOICES = (0, 15, 30, 60)


def recordings_dir():
    raw = os.environ.get("KUWAI_REC_DIR")
    if raw:
        return Path(raw)
    return Path.home() / "Videos" / "Recordings"


def format_elapsed(seconds):
    s = max(0, int(round(float(seconds or 0))))
    h, rem = divmod(s, 3600)
    m, sec = divmod(rem, 60)
    if h > 0:
        return f"{h:d}:{m:02d}:{sec:02d}"
    return f"{m:02d}:{sec:02d}"


def format_bytes(num):
    n = max(0, int(num or 0))
    for unit in ("B", "KB", "MB", "GB"):
        if n < 1024 or unit == "GB":
            return f"{n:.1f} {unit}" if unit != "B" else f"{n} B"
        n /= 1024.0
    return "0 B"


def parse_json_obj(raw):
    try:
        doc = json.loads(raw or "{}")
        return doc if isinstance(doc, dict) else {}
    except (ValueError, TypeError):
        return {}


def parse_status(raw):
    d = parse_json_obj(raw)
    return {
        "recording": bool(d.get("recording")),
        "paused": bool(d.get("paused")),
        "replay": bool(d.get("replay")),
        "elapsed": max(0, int(d.get("elapsed") or 0)),
        "replay_seconds": max(0, int(d.get("replay_seconds") or 0)),
        "source": str(d.get("source") or ""),
        "preset": str(d.get("preset") or ""),
        "fps": int(d.get("fps") or 0),
        "audio": str(d.get("audio") or ""),
        "file": str(d.get("file") or ""),
    }


def parse_capabilities(raw):
    d = parse_json_obj(raw)
    return {
        "has_gsr": bool(d.get("has_gsr")),
        "has_slurp": bool(d.get("has_slurp")),
        "av1": bool(d.get("av1")),
        "hevc": bool(d.get("hevc")),
        "hdr": bool(d.get("hdr")),
        "color_10bit": bool(d.get("color_10bit")),
        "monitors": list(d.get("monitors") or []),
    }


def capability_badges(caps):
    badges = []
    if caps.get("av1"):
        badges.append("AV1")
    if caps.get("hevc"):
        badges.append("HEVC")
    if caps.get("color_10bit"):
        badges.append("10-bit")
    if caps.get("hdr"):
        badges.append("HDR")
    return badges


def build_start_argv(rec_bin, opts):
    source = str(opts.get("source") or "monitor")
    fps = int(opts.get("fps") or 60)
    audio = str(opts.get("audio") or "none")
    preset = str(opts.get("preset") or "sharp")
    fps_mode = str(opts.get("fps_mode") or "vfr")
    container = str(opts.get("container") or "mp4")
    cursor = opts.get("cursor", True)
    display = str(opts.get("display") or "").strip()

    argv = [
        str(rec_bin), "start",
        "--source", source,
        "--fps", str(fps),
        "--audio", audio,
        "--preset", preset,
        "--fps-mode", fps_mode,
        "--container", container,
    ]
    if not cursor:
        argv.append("--no-cursor")
    if display and source == "monitor":
        argv.extend(["--display", display])
    return argv


def build_replay_argv(rec_bin, action, opts=None):
    o = opts or {}
    if action == "start":
        argv = [
            str(rec_bin), "replay", "start",
            "--seconds", str(int(o.get("seconds") or 60)),
            "--fps", str(int(o.get("fps") or 60)),
            "--audio", str(o.get("audio") or "system"),
            "--preset", str(o.get("preset") or "sharp"),
            "--source", str(o.get("source") or "monitor"),
        ]
        if o.get("cursor") is False:
            argv.append("--no-cursor")
        if o.get("display") and str(o.get("source") or "monitor") == "monitor":
            argv.extend(["--display", str(o["display"])])
        return argv
    if action == "save":
        argv = [str(rec_bin), "replay", "save"]
        last_s = int(o.get("last") or 0)
        if last_s > 0:
            argv.extend(["--last", str(last_s)])
        return argv
    return [str(rec_bin), "replay", str(action)]


def list_recordings(directory=None, limit=24):
    root = Path(directory) if directory else recordings_dir()
    if not root.is_dir():
        return []
    found = []
    for p in root.iterdir():
        if not p.is_file() or p.suffix.lower() not in VIDEO_EXTS:
            continue
        try:
            st = p.stat()
        except OSError:
            continue
        ts = dt.datetime.fromtimestamp(st.st_mtime)
        found.append({
            "path": str(p),
            "name": p.name,
            "ext": p.suffix.lstrip(".").upper(),
            "size_bytes": st.st_size,
            "size_text": format_bytes(st.st_size),
            "mtime": st.st_mtime,
            "date_text": ts.strftime("%b %d · %H:%M"),
        })
    found.sort(key=lambda x: -x["mtime"])
    return found[:limit]
