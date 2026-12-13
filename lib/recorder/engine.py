"""Pure helpers for Kuwai Recorder: argv building matching kuwai-rec, capabilities/status parsing, and library listing."""
import datetime as dt
import json
import os
import time
from pathlib import Path

VIDEO_EXTS = {".mp4", ".mkv", ".webm", ".mov"}

PRESETS = (
    {"id": "share", "title": "Share", "subtitle": "H.264 8-bit · Universal compatibility"},
    {"id": "sharp", "title": "Sharp", "subtitle": "HEVC full-range · Crisp code & UI text"},
    {"id": "showcase", "title": "Showcase", "subtitle": "AV1 4:4:4 · Archival quality"},
    {"id": "hdr", "title": "HDR", "subtitle": "AV1 HDR · Wide gamut"},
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
REPLAY_CLIP_CHOICES = ("", "10s", "30s", "60s")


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


def parse_status(rec_raw, replay_raw="{}", *, now_ts=None):
    d = parse_json_obj(rec_raw)
    r = parse_json_obj(replay_raw)
    now = now_ts if now_ts is not None else time.time()
    recording = d.get("state") == "recording"
    since = int(d.get("since") or 0)
    end = (d.get("pausedSince") or now) if d.get("paused") else now
    elapsed = max(0, int(end - since - (d.get("pausedTotalMs") or 0) / 1000)) if recording and since > 0 else 0
    replay = r.get("state") == "replay"
    return {
        "recording": recording,
        "pid": str(d.get("pid") or ""),
        "paused": bool(d.get("paused")) if recording else False,
        "can_pause": recording and d.get("canPause") is True,
        "replay": replay,
        "elapsed": elapsed,
        "replay_seconds": int(r.get("seconds") or 0),
        "source": str(d.get("target") or ""),
        "preset": str(d.get("preset") or ""),
        "fps": int(d.get("fps") or 0),
        "audio": str(d.get("audio") or ""),
        "file": str(d.get("path") or ""),
    }


def parse_capabilities(raw):
    d = parse_json_obj(raw)
    backend = str(d.get("backend") or "none")
    presets = d.get("presets") if isinstance(d.get("presets"), dict) else {}
    codecs = {str(v.get("codec") or "") for v in presets.values() if isinstance(v, dict)}
    return {
        "backend": backend,
        "has_gsr": backend == "gpu-screen-recorder",
        "replay": bool(d.get("replay")),
        "pause": bool(d.get("pause")),
        "av1": any("av1" in c for c in codecs),
        "hevc": any("hevc" in c for c in codecs),
        "hdr": any("hdr" in c for c in codecs),
        "monitors": list(d.get("monitors") or []),
        "out_dir": str(d.get("outDir") or ""),
    }


def capability_badges(caps):
    badges = []
    if caps.get("has_gsr"):
        badges.append("NVENC")
    if caps.get("av1"):
        badges.append("AV1")
    if caps.get("hevc"):
        badges.append("HEVC")
    if caps.get("hdr"):
        badges.append("HDR")
    if caps.get("replay"):
        badges.append("Replay")
    return badges


def build_start_argv(rec_bin, opts):
    source = str(opts.get("source") or "monitor")
    display = str(opts.get("display") or "").strip()
    target = display if (source == "monitor" and display) else source
    fps = int(opts.get("fps") or 60)
    audio = str(opts.get("audio") or "system")
    preset = str(opts.get("preset") or "sharp")
    fps_mode = str(opts.get("fps_mode") or "vfr")
    container = str(opts.get("container") or "mp4")
    cursor = "yes" if opts.get("cursor", True) else "no"
    return [
        str(rec_bin), "start",
        target, audio, str(fps), preset,
        "--fps-mode", fps_mode,
        "--container", container,
        "--cursor", cursor,
    ]


def build_replay_argv(rec_bin, action, opts=None):
    o = opts or {}
    if action == "start":
        source = str(o.get("source") or "monitor")
        display = str(o.get("display") or "").strip()
        target = display if (source == "monitor" and display) else source
        audio = str(o.get("audio") or "system")
        fps = str(int(o.get("fps") or 60))
        secs = str(int(o.get("seconds") or 60))
        preset = str(o.get("preset") or "sharp")
        return [str(rec_bin), "replay", "start", target, audio, fps, secs, preset]
    if action == "save":
        span = str(o.get("span") or "").strip()
        argv = [str(rec_bin), "replay", "save"]
        if span:
            argv.append(span)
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
