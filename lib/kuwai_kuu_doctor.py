"""Static, side-effect-free dependency and conflict diagnostics for Kuu."""
import fcntl
import importlib.util
import json
import os
from pathlib import Path
import re
import shlex
import stat
import sys
import time
import tomllib

HELP_EXAMPLES = """\
Examples:
  Fast demo (offline, no display or mic):
    python tests/act/kuu_demo.py
    bin/kuwai-kuu --doctor
    bin/kuwai-kuu --doctor --events

  Gestures by voice (hands-free pointing in a Kuwai Hyprland session):
    bin/kuwai-kuu --duplex --overlay
    bin/kuwai-kuu --duplex --overlay --screen --ocr

  Opt-in flags (all stay off until requested):
    bin/kuwai-kuu --mic --speak --controls --navigate
    bin/kuwai-kuu --screen --vision MODEL --build-log PATH --retry-pid PID
    bin/kuwai-kuu --events --screen --controls
"""

SCHEMA_VERSION = 1
PRINCIPAL = "agent:kuu-session"
HYPR_SIG = re.compile(r"^[A-Za-z0-9_]{1,128}$")
MODEL_NAME = re.compile(r"^[a-zA-Z0-9_.:/-]{1,160}$")
PC_VAR = re.compile(r"\$\{([A-Za-z0-9_]+)\}")
PC_REQ_SPLIT = re.compile(r"[,\s]+")
PC_OPS = {"=", "!=", "<", "<=", ">", ">="}
VALID_ENGINES = ("parakeet", "cohere")
ACTIVE_DICTATION = ("recording", "streaming", "transcribing")
LOCAL_OLLAMA_HOSTS = {
    "",
    "127.0.0.1",
    "127.0.0.1:11434",
    "http://127.0.0.1:11434",
    "localhost",
    "localhost:11434",
    "http://localhost:11434",
    "0.0.0.0:11434",
    "http://0.0.0.0:11434",
}
NOTICE = (
    "Static local check only. Installed files do not verify live audio, "
    "compositor, D-Bus, or model readiness."
)
CAPABILITY_ORDER = ("speech", "webrtc", "session", "atspi", "ocr", "log_retry", "vision")


def _path_entries(value):
    return [Path(p) for p in (value or "").split(os.pathsep) if p]


def _is_exec(path):
    try:
        st = os.stat(path)
    except OSError:
        return False
    return stat.S_ISREG(st.st_mode) and os.access(path, os.X_OK)


def _is_socket(path):
    try:
        return stat.S_ISSOCK(os.stat(path).st_mode)
    except OSError:
        return False


def _find_bin(name, path_dirs):
    for folder in path_dirs:
        candidate = folder / name
        if _is_exec(candidate):
            return candidate
    return None


def _remap(sysroot, raw_path):
    path = Path(raw_path)
    if sysroot == Path("/"):
        return path
    if path.is_absolute():
        try:
            path.relative_to(sysroot)
            return path
        except ValueError:
            return sysroot / str(path).lstrip("/")
    return sysroot / path


def _has_python_module(name, sysroot, python_paths, require_file=None):
    if python_paths is not None:
        roots = [Path(p) for p in python_paths]
    elif sysroot != Path("/"):
        roots = []
        for pattern in ("usr/lib/python*/site-packages", "usr/lib/python*/dist-packages",
                        "usr/lib64/python*/site-packages", "usr/lib64/python*/dist-packages"):
            roots.extend(sorted(sysroot.glob(pattern)))
    else:
        try:
            spec = importlib.util.find_spec(name)
        except (ImportError, ValueError, OSError):
            return False
        if spec is None:
            return False
        if not require_file:
            return True
        locations = spec.submodule_search_locations or ()
        return any((Path(loc) / require_file).is_file() for loc in locations)

    for folder in roots:
        pkg = folder / name
        if pkg.is_dir() and (pkg / "__init__.py").is_file():
            if not require_file or (pkg / require_file).is_file():
                return True
        if not require_file and (folder / f"{name}.py").is_file():
            return True
        if not require_file and any(folder.glob(f"{name}.cpython-*.so")):
            return True
    return False


def _lock_held(path):
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC)
    except OSError:
        return False
    try:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            return False
        try:
            fcntl.flock(fd, fcntl.LOCK_SH | fcntl.LOCK_NB)
        except BlockingIOError:
            return True
        except OSError:
            return False
        try:
            fcntl.flock(fd, fcntl.LOCK_UN)
        except OSError:
            pass
        return False
    finally:
        os.close(fd)


def _read_voxtype_engine(config_home):
    path = config_home / "voxtype/config.toml"
    if not path.is_file():
        return None, False
    try:
        with path.open("rb") as f:
            raw = f.read(65536)
        doc = tomllib.loads(raw.decode("utf-8"))
    except (OSError, UnicodeError, ValueError):
        return None, True
    engine = doc.get("engine") if isinstance(doc, dict) else None
    if engine in VALID_ENGINES:
        return engine, True
    return None, True


def _dictation_active(runtime_dir):
    if not runtime_dir:
        return False
    state_path = runtime_dir / "voxtype/state"
    try:
        fd = os.open(state_path, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC)
    except OSError:
        return False
    try:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            return False
        head = os.read(fd, 32).decode("ascii", "ignore").strip().lower()
    except OSError:
        return False
    finally:
        os.close(fd)
    return any(head.startswith(prefix) for prefix in ACTIVE_DICTATION)


def _read_session_state(runtime_dir, state_home):
    locked = None
    session_file = False
    if runtime_dir:
        path = runtime_dir / "kuwai/session.json"
        if path.is_file():
            session_file = True
            try:
                doc = json.loads(path.read_text(encoding="utf-8")[:65536])
                if isinstance(doc, dict) and isinstance(doc.get("locked"), bool):
                    locked = doc["locked"]
            except (OSError, ValueError):
                pass
    sharing = None
    workspace_model = False
    state_path = state_home / "kuwai/state"
    if state_path.is_file():
        try:
            for line in state_path.read_text(errors="replace")[:65536].splitlines():
                key, sep, value = line.partition("=")
                if not sep:
                    continue
                if key == "sharing":
                    if value == "0":
                        sharing = False
                    elif value:
                        sharing = True
                elif key == "workspace_model" and value:
                    workspace_model = True
        except OSError:
            pass
    sensitive = bool(runtime_dir and (runtime_dir / "voxtype/sensitive_field").exists())
    return {
        "session_file": session_file,
        "locked": locked,
        "sharing": sharing,
        "workspace_model": workspace_model,
        "sensitive_field": sensitive,
    }


def _has_active_lease(state_home, now_ms):
    path = state_home / "kuwai/act/leases.json"
    if not path.is_file():
        return False
    try:
        doc = json.loads(path.read_text(encoding="utf-8")[:131072])
    except (OSError, ValueError):
        return False
    rows = doc.get("leases") if isinstance(doc, dict) else None
    if not isinstance(rows, list):
        return False
    for row in rows:
        if (isinstance(row, dict)
                and row.get("principal") == PRINCIPAL
                and row.get("paused") is False
                and isinstance(row.get("id"), str) and row["id"]
                and type(row.get("expires_ms")) is int and row["expires_ms"] > now_ms
                and isinstance(row.get("scope"), list) and "nav" in row["scope"]):
            return True
    return False


def _pc_search_dirs(env, sysroot):
    dirs = _path_entries(env.get("PKG_CONFIG_PATH"))
    if env.get("PKG_CONFIG_LIBDIR"):
        dirs.extend(_path_entries(env["PKG_CONFIG_LIBDIR"]))
    else:
        for rel in ("usr/lib/pkgconfig", "usr/lib64/pkgconfig", "usr/share/pkgconfig",
                    "usr/lib/x86_64-linux-gnu/pkgconfig", "usr/lib/aarch64-linux-gnu/pkgconfig",
                    "usr/local/lib/pkgconfig"):
            dirs.append(sysroot / rel)
    return dirs


def _expand_pc(value, variables):
    text = value
    for _ in range(8):
        updated = PC_VAR.sub(lambda m: variables.get(m.group(1), m.group(0)), text)
        if updated == text:
            break
        text = updated
    return text


def _parse_pc_requires(raw):
    tokens = [tok for tok in PC_REQ_SPLIT.split(raw.strip()) if tok]
    names = []
    skip_next = False
    for tok in tokens:
        if skip_next:
            skip_next = False
            continue
        if tok in PC_OPS:
            skip_next = True
            continue
        if any(op in tok for op in (">=", "<=", "!=", "=", "<", ">")):
            continue
        names.append(tok)
    return names


def _parse_pc(path):
    variables = {"pcfiledir": str(path.parent)}
    fields = {}
    try:
        text = path.read_text(encoding="utf-8", errors="replace")[:65536]
    except OSError:
        return None
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        eq = line.find("=")
        colon = line.find(":")
        if eq != -1 and (colon == -1 or eq < colon):
            key, val = line[:eq].strip(), line[eq + 1:].strip()
            variables[key] = _expand_pc(val, variables)
        elif colon != -1:
            key, val = line[:colon].strip(), line[colon + 1:].strip()
            fields[key] = _expand_pc(val, variables)
    return fields


def _find_pc(name, dirs):
    filename = f"{name}.pc"
    for folder in dirs:
        candidate = folder / filename
        if candidate.is_file():
            return candidate
    return None


def _check_webrtc(root, env, sysroot, path_dirs):
    source = root / "lib/kuu_audio.cpp"
    gxx = _find_bin("g++", path_dirs)
    pkg_config = _find_bin("pkg-config", path_dirs)
    pc_dirs = _pc_search_dirs(env, sysroot)
    pc_file = _find_pc("webrtc-audio-processing-2", pc_dirs)

    present = []
    missing = []
    version = None
    requires_missing = []
    header_found = False
    lib_found = False

    if source.is_file():
        present.append("lib/kuu_audio.cpp")
    else:
        missing.append("lib/kuu_audio.cpp")
    if gxx:
        present.append("g++")
    else:
        missing.append("g++")
    if pkg_config:
        present.append("pkg-config")
    else:
        missing.append("pkg-config")

    include_dirs = [sysroot / "usr/include/webrtc-audio-processing-2"]
    lib_dirs = [
        sysroot / "usr/lib",
        sysroot / "usr/lib64",
        sysroot / "usr/lib/x86_64-linux-gnu",
        sysroot / "usr/lib/aarch64-linux-gnu",
        sysroot / "usr/local/lib",
    ]
    lib_names = ["webrtc-audio-processing-2"]

    if pc_file:
        fields = _parse_pc(pc_file) or {}
        version = fields.get("Version") or None
        present.append("webrtc-audio-processing-2.pc")
        try:
            cflags = shlex.split(fields.get("Cflags", ""))
        except ValueError:
            cflags = []
        for idx, tok in enumerate(cflags):
            if tok.startswith("-I") and len(tok) > 2:
                include_dirs.insert(0, _remap(sysroot, tok[2:]))
            elif tok == "-I" and idx + 1 < len(cflags):
                include_dirs.insert(0, _remap(sysroot, cflags[idx + 1]))
        try:
            libs = shlex.split(fields.get("Libs", ""))
        except ValueError:
            libs = []
        for idx, tok in enumerate(libs):
            if tok.startswith("-L") and len(tok) > 2:
                lib_dirs.insert(0, _remap(sysroot, tok[2:]))
            elif tok == "-L" and idx + 1 < len(libs):
                lib_dirs.insert(0, _remap(sysroot, libs[idx + 1]))
            elif tok.startswith("-l") and len(tok) > 2:
                lib_names.insert(0, tok[2:])
        req_pkgs = (_parse_pc_requires(fields.get("Requires", ""))
                    + _parse_pc_requires(fields.get("Requires.private", "")))
        seen_req = set()
        for pkg in req_pkgs:
            if pkg in seen_req:
                continue
            seen_req.add(pkg)
            if not _find_pc(pkg, pc_dirs):
                requires_missing.append(pkg)
    else:
        missing.append("webrtc-audio-processing-2.pc")

    for inc in include_dirs:
        if (inc / "api/audio/audio_processing.h").is_file():
            header_found = True
            break
    if header_found:
        present.append("api/audio/audio_processing.h")
    else:
        missing.append("api/audio/audio_processing.h")

    for folder in lib_dirs:
        if not folder.is_dir():
            continue
        for lib_name in lib_names:
            if (folder / f"lib{lib_name}.so").exists() or any(folder.glob(f"lib{lib_name}.so.*")):
                lib_found = True
                break
        if lib_found:
            break
    if lib_found:
        present.append("libwebrtc-audio-processing-2.so")
    else:
        missing.append("libwebrtc-audio-processing-2.so")

    for pkg in requires_missing:
        missing.append(f"{pkg}.pc")

    if not missing:
        status = "deps_present"
        label = f" ({version})" if version else ""
        summary = f"g++, pkg-config, webrtc-audio-processing-2{label}, header, and shared library found"
    elif present:
        status = "partial"
        summary = f"missing build dependencies: {', '.join(missing)}"
    else:
        status = "missing"
        summary = "WebRTC audio build toolchain and library metadata are missing"

    guidance = []
    if "g++" in missing or "pkg-config" in missing:
        guidance.append("Install a C++17 compiler (g++) and pkg-config / pkgconf for --duplex.")
    if ("webrtc-audio-processing-2.pc" in missing or "api/audio/audio_processing.h" in missing
            or "libwebrtc-audio-processing-2.so" in missing):
        guidance.append("Install webrtc-audio-processing 2.x development headers and library (webrtc-audio-processing-2).")
    if requires_missing:
        guidance.append(f"Install pkg-config dependencies required by webrtc-audio-processing-2: {', '.join(requires_missing)}.")

    return {
        "status": status,
        "live_verified": False,
        "flags": ["--duplex"],
        "summary": summary,
        "present": present,
        "missing": missing,
        "details": {
            "pc_version": version,
            "requires_missing": requires_missing,
        },
        "caveat": (
            "Static build inputs only; compiling lib/kuu_audio.cpp and resolving "
            "WebRtcVad_* symbols is only verified when --duplex builds the adapter."
        ),
        "guidance": guidance,
    }


def _check_speech(args, config_home, runtime_dir, path_dirs, session_state, conflicts):
    bins = ("setpriv", "espeak-ng", "sox", "pw-record", "pw-cat", "stdbuf", "voxtype")
    found = {name: bool(_find_bin(name, path_dirs)) for name in bins}
    present = [name for name in bins if found[name]]
    missing = [name for name in bins if not found[name]]

    configured_engine, config_exists = _read_voxtype_engine(config_home)
    requested_engine = getattr(args, "engine", None)
    selected_engine = requested_engine or configured_engine
    if selected_engine:
        present.append(f"engine:{selected_engine}")
    else:
        missing.append("voxtype local engine (parakeet or cohere)")
        if config_exists:
            conflicts.append({
                "code": "unsupported_voxtype_engine",
                "capability": "speech",
                "message": "voxtype/config.toml does not configure a supported local Kuu engine (parakeet or cohere).",
                "guidance": "Pass --engine parakeet or --engine cohere, or set engine in voxtype/config.toml.",
            })

    mic_lock = bool(runtime_dir and _lock_held(runtime_dir / "kuwai/kuu-mic.lock"))
    if mic_lock:
        conflicts.append({
            "code": "mic_lock_held",
            "capability": "speech",
            "message": "Another Kuu session currently holds kuu-mic.lock.",
            "guidance": "Stop the existing Kuu microphone session before starting --mic or --duplex.",
        })

    dictating = _dictation_active(runtime_dir)
    if dictating:
        conflicts.append({
            "code": "dictation_active",
            "capability": "speech",
            "message": "Another local Voxtype dictation capture is currently active.",
            "guidance": "Finish or stop the active dictation tool before using --mic or --duplex.",
        })

    speak_ok = found["setpriv"] and found["espeak-ng"]
    mic_ok = found["setpriv"] and found["pw-record"] and found["voxtype"] and bool(selected_engine)
    duplex_ok = (found["setpriv"] and found["pw-cat"] and found["stdbuf"]
                 and found["espeak-ng"] and found["sox"] and found["voxtype"] and bool(selected_engine))

    blocked_codes = {"mic_lock_held", "dictation_active", "flag_mic_duplex", "flag_mic_events", "flag_mic_tty"}
    speech_blocked = any(c["code"] in blocked_codes for c in conflicts)
    if (getattr(args, "mic", False) or getattr(args, "duplex", False)) and (
            session_state["locked"] is True or session_state["sharing"] is True):
        speech_blocked = True

    def _mode_status(ok, needs_present, allow_block=True):
        if allow_block and speech_blocked:
            return "blocked"
        if ok:
            return "deps_present"
        return "partial" if any(needs_present) else "missing"

    modes = {
        "speak": "deps_present" if speak_ok else ("partial" if found["espeak-ng"] or found["setpriv"] else "missing"),
        "mic": _mode_status(mic_ok, [found["pw-record"], found["voxtype"], bool(selected_engine)]),
        "duplex": _mode_status(duplex_ok, [found["pw-cat"], found["stdbuf"], found["espeak-ng"], found["sox"], found["voxtype"]]),
    }

    if speech_blocked:
        status = "blocked"
        summary = "speech capture is blocked by an active conflict or privacy state"
    elif speak_ok and mic_ok and duplex_ok:
        status = "deps_present"
        summary = f"local TTS, PipeWire capture/playback, and Voxtype binaries found (engine: {selected_engine})"
    elif present:
        status = "partial"
        summary = f"some speech dependencies present; missing: {', '.join(missing)}"
    else:
        status = "missing"
        summary = "speech synthesis and local capture/ASR binaries are missing"

    guidance = []
    if not found["espeak-ng"]:
        guidance.append("Install espeak-ng for spoken replies (--speak / --duplex).")
    if not found["sox"]:
        guidance.append("Install sox for 16 kHz duplex playback resampling (--duplex).")
    if not found["pw-record"] or not found["pw-cat"]:
        guidance.append("Install pipewire-utils (pw-record, pw-cat) for microphone capture and duplex audio.")
    if not found["voxtype"]:
        guidance.append("Install local voxtype with a local parakeet or cohere model for --mic / --duplex.")
    if not selected_engine:
        guidance.append("Configure engine = \"parakeet\" or \"cohere\" in voxtype/config.toml, or pass --engine.")
    if not found["setpriv"] or not found["stdbuf"]:
        guidance.append("Install util-linux (setpriv) and coreutils (stdbuf) for supervised audio helpers.")

    return {
        "status": status,
        "live_verified": False,
        "flags": ["--speak", "--mic", "--duplex", "--engine"],
        "summary": summary,
        "present": present,
        "missing": missing,
        "details": {
            "engine_configured": configured_engine,
            "engine_selected": selected_engine,
            "modes": modes,
        },
        "caveat": (
            "Installed binaries and engine selection do not verify a live microphone, "
            "PipeWire audio routing, speaker output, or downloaded Voxtype ASR weights."
        ),
        "guidance": guidance,
    }


def _check_session(root, env, home, runtime_dir, state_home, path_dirs, session_state, lease_active, stdin_tty, conflicts):
    present = []
    missing = []

    wayland = env.get("WAYLAND_DISPLAY") or ""
    wayland_socket = False
    if wayland:
        present.append("WAYLAND_DISPLAY")
        wpath = Path(wayland) if Path(wayland).is_absolute() else (runtime_dir / wayland if runtime_dir else None)
        if wpath and _is_socket(wpath):
            wayland_socket = True
            present.append("wayland_socket")
        else:
            missing.append("wayland_socket")
    else:
        missing.append("WAYLAND_DISPLAY")

    sig = env.get("HYPRLAND_INSTANCE_SIGNATURE") or ""
    hypr_sockets = False
    if sig and HYPR_SIG.fullmatch(sig):
        present.append("HYPRLAND_INSTANCE_SIGNATURE")
        if runtime_dir:
            hypr_dir = runtime_dir / "hypr" / sig
            s1 = _is_socket(hypr_dir / ".socket.sock")
            s2 = _is_socket(hypr_dir / ".socket2.sock")
            if s1 and s2:
                hypr_sockets = True
                present.append("hypr_sockets")
            else:
                if not s1:
                    missing.append("hypr/.socket.sock")
                if not s2:
                    missing.append("hypr/.socket2.sock")
        else:
            missing.append("XDG_RUNTIME_DIR")
    else:
        missing.append("HYPRLAND_INSTANCE_SIGNATURE")

    kuwai_rt = bool(runtime_dir and (runtime_dir / "kuwai").is_dir())
    if kuwai_rt:
        present.append("kuwai_runtime")
    else:
        missing.append("kuwai_runtime")

    if session_state["session_file"]:
        present.append("kuwai/session.json")
    else:
        missing.append("kuwai/session.json")

    if _find_bin("hyprctl", path_dirs):
        present.append("hyprctl")
    else:
        missing.append("hyprctl")

    if _find_bin("qs", path_dirs):
        present.append("qs")
    else:
        missing.append("qs")

    shell_candidates = []
    if env.get("KUWAI_SHELL_DIR"):
        shell_candidates.append(Path(env["KUWAI_SHELL_DIR"]))
    shell_candidates.extend([root / "shell", home / ".local/share/kuwai/shell"])
    shell_present = any((c / "shell.qml").is_file() for c in shell_candidates)
    if shell_present:
        present.append("shell/shell.qml")
    else:
        missing.append("shell/shell.qml")

    point_lock = bool(runtime_dir and _lock_held(runtime_dir / "kuwai/kuu-point.lock"))
    if point_lock:
        conflicts.append({
            "code": "overlay_lock_held",
            "capability": "session",
            "message": "Another Kuu session currently holds kuu-point.lock.",
            "guidance": "Stop the other --overlay session before starting a new marker writer.",
        })

    if session_state["locked"] is True:
        conflicts.append({
            "code": "session_locked",
            "capability": "session",
            "message": "Kuwai session.json reports the desktop is locked.",
            "guidance": "Unlock the desktop before starting live Kuu voice or screen features.",
        })
    if session_state["sharing"] is True:
        conflicts.append({
            "code": "screen_sharing_active",
            "capability": "session",
            "message": "Kuwai state reports screen sharing is active.",
            "guidance": "Stop screen sharing before using Kuu microphone, screen, or action features.",
        })
    if session_state["sensitive_field"]:
        conflicts.append({
            "code": "sensitive_field_active",
            "capability": "session",
            "message": "Voxtype sensitive_field guard is present in runtime state.",
            "guidance": "Leave the sensitive/password field before requesting screen or log reads.",
        })

    blocked = (session_state["locked"] is True or session_state["sharing"] is True
               or session_state["sensitive_field"] or point_lock)
    core_ok = (wayland_socket and hypr_sockets and kuwai_rt
               and session_state["locked"] is False and session_state["sharing"] is False
               and _find_bin("hyprctl", path_dirs) is not None
               and _find_bin("qs", path_dirs) is not None and shell_present)

    if blocked:
        status = "blocked"
        summary = "session privacy guard or overlay lock currently blocks live Kuu use"
    elif core_ok:
        status = "deps_present"
        lease_note = "active lease" if lease_active else "no active agent:kuu-session lease"
        summary = f"Hyprland/Wayland sockets, Kuwai runtime, unlocked state, and shell files found ({lease_note})"
    elif wayland or sig or kuwai_rt or session_state["session_file"]:
        status = "partial"
        if session_state["sharing"] is None:
            missing.append("kuwai/state (sharing=0)")
        summary = f"partial session state; missing: {', '.join(missing)}"
    else:
        status = "missing"
        summary = "no active Hyprland/Wayland session markers detected in environment"

    guidance = []
    if not hypr_sockets or not wayland_socket:
        guidance.append("Run inside a Kuwai Hyprland session, try `bin/kuwai-sandbox-session`, or run `python tests/act/kuu_demo.py` offline.")
    if not kuwai_rt or not session_state["session_file"] or session_state["sharing"] is None:
        guidance.append("Start Kuwai's shell (`kuwai restart` or sandbox session) so session.json and state exist.")
    if not lease_active:
        guidance.append("Grant an agent:kuu-session lease before using --navigate, --controls, --retry-pid, or piped --screen/--build-log.")

    return {
        "status": status,
        "live_verified": False,
        "flags": ["--overlay", "--controls", "--navigate"],
        "summary": summary,
        "present": present,
        "missing": missing,
        "details": {
            "wayland_socket": wayland_socket,
            "hypr_sockets": hypr_sockets,
            "runtime_dir": kuwai_rt,
            "session_locked": session_state["locked"],
            "screen_sharing": session_state["sharing"],
            "sensitive_field": session_state["sensitive_field"],
            "lease_active": lease_active,
            "stdin_tty": stdin_tty,
            "shell_present": shell_present,
        },
        "caveat": (
            "Sockets were checked on disk without connecting; compositor responsiveness, "
            "shell IPC, and overlay mapping are not verified statically."
        ),
        "guidance": guidance,
    }


def _check_atspi(root, env, sysroot, path_dirs, python_paths):
    present = []
    missing = []

    helper = root / "lib/kuwai_kuu_atspi.py"
    if helper.is_file():
        present.append("lib/kuwai_kuu_atspi.py")
    else:
        missing.append("lib/kuwai_kuu_atspi.py")

    has_gi = _has_python_module("gi", sysroot, python_paths)
    if has_gi:
        present.append("python:gi")
    else:
        missing.append("python:gi")

    typelib_dirs = _path_entries(env.get("GI_TYPELIB_PATH")) + [
        sysroot / "usr/lib/girepository-1.0",
        sysroot / "usr/lib64/girepository-1.0",
        sysroot / "usr/lib/x86_64-linux-gnu/girepository-1.0",
        sysroot / "usr/lib/aarch64-linux-gnu/girepository-1.0",
        sysroot / "usr/local/lib/girepository-1.0",
    ]
    has_typelib = any((folder / "Atspi-2.0.typelib").is_file() for folder in typelib_dirs)
    if has_typelib:
        present.append("Atspi-2.0.typelib")
    else:
        missing.append("Atspi-2.0.typelib")

    launcher_paths = [
        sysroot / "usr/lib/at-spi-bus-launcher",
        sysroot / "usr/libexec/at-spi-bus-launcher",
        sysroot / "usr/lib/at-spi2-core/at-spi-bus-launcher",
    ]
    has_launcher = bool(_find_bin("at-spi-bus-launcher", path_dirs)) or any(_is_exec(p) for p in launcher_paths)
    if has_launcher:
        present.append("at-spi-bus-launcher")
    else:
        missing.append("at-spi-bus-launcher")

    bus_env = bool(env.get("AT_SPI_BUS_ADDRESS") or env.get("DBUS_SESSION_BUS_ADDRESS"))
    if bus_env:
        present.append("dbus_session_env")
    else:
        missing.append("DBUS_SESSION_BUS_ADDRESS/AT_SPI_BUS_ADDRESS")

    if not missing:
        status = "deps_present"
        summary = "PyGObject, Atspi-2.0 typelib, AT-SPI bus launcher, and session bus env found"
    elif has_gi and has_typelib:
        status = "partial"
        summary = f"AT-SPI bindings installed; missing: {', '.join(missing)}"
    elif present:
        status = "partial" if any(p in ("python:gi", "Atspi-2.0.typelib") for p in present) else "missing"
        summary = f"missing AT-SPI dependencies: {', '.join(missing)}"
    else:
        status = "missing"
        summary = "AT-SPI Python bindings and typelib are missing"

    guidance = []
    if not has_gi:
        guidance.append("Install PyGObject (python-gobject / python3-gi) for --screen.")
    if not has_typelib or not has_launcher:
        guidance.append("Install at-spi2-core (and gir1.2-atspi-2.0 on Debian/Ubuntu) for AT-SPI 2 support.")
    if not bus_env:
        guidance.append("Run inside a desktop session with DBUS_SESSION_BUS_ADDRESS or AT_SPI_BUS_ADDRESS set.")

    return {
        "status": status,
        "live_verified": False,
        "flags": ["--screen", "--retry-pid"],
        "summary": summary,
        "present": present,
        "missing": missing,
        "details": {"bus_env": bus_env},
        "caveat": (
            "AT-SPI bus was not contacted or launched; live screen reads also require "
            "the focused app to expose an accessibility tree with an unprotected focused element."
        ),
        "guidance": guidance,
    }


def _check_ocr(root, env, sysroot, path_dirs, python_paths, atspi_status, conflicts):
    present = []
    missing = []

    helper = root / "lib/kuwai_kuu_ocr.py"
    if helper.is_file():
        present.append("lib/kuwai_kuu_ocr.py")
    else:
        missing.append("lib/kuwai_kuu_ocr.py")

    for name in ("grim", "hyprctl"):
        if _find_bin(name, path_dirs):
            present.append(name)
        else:
            missing.append(name)

    usr_setpriv = sysroot / "usr/bin/setpriv"
    if _is_exec(usr_setpriv):
        present.append("/usr/bin/setpriv")
    else:
        missing.append("/usr/bin/setpriv")
        if _find_bin("setpriv", path_dirs):
            conflicts.append({
                "code": "ocr_setpriv_path",
                "capability": "ocr",
                "message": "lib/kuwai_kuu_ocr.py invokes /usr/bin/setpriv directly, which is missing even though setpriv is on PATH.",
                "guidance": "Install util-linux at /usr/bin/setpriv or align kuwai_kuu_ocr.py with your environment.",
            })

    usr_tesseract = sysroot / "usr/bin/tesseract"
    if _is_exec(usr_tesseract):
        present.append("/usr/bin/tesseract")
    else:
        missing.append("/usr/bin/tesseract")
        if _find_bin("tesseract", path_dirs):
            conflicts.append({
                "code": "ocr_tesseract_path",
                "capability": "ocr",
                "message": "lib/kuwai_kuu_ocr.py invokes /usr/bin/tesseract directly, which is missing even though tesseract is on PATH.",
                "guidance": "Install tesseract at /usr/bin/tesseract so the isolated OCR helper can run it.",
            })

    has_pil = _has_python_module("PIL", sysroot, python_paths, require_file="Image.py")
    if has_pil:
        present.append("python:PIL")
    else:
        missing.append("python:PIL")

    tess_candidates = []
    if env.get("TESSDATA_PREFIX"):
        prefix = Path(env["TESSDATA_PREFIX"])
        tess_candidates.extend([prefix / "eng.traineddata", prefix / "tessdata/eng.traineddata"])
    tess_candidates.extend([
        sysroot / "usr/share/tessdata/eng.traineddata",
        sysroot / "usr/local/share/tessdata/eng.traineddata",
    ])
    for folder in sorted((sysroot / "usr/share/tesseract-ocr").glob("*/tessdata")):
        tess_candidates.append(folder / "eng.traineddata")
    has_eng = any(p.is_file() for p in tess_candidates)
    if has_eng:
        present.append("tessdata:eng")
    else:
        missing.append("tessdata:eng")

    ocr_conflict = any(c["capability"] == "ocr" for c in conflicts)
    if ocr_conflict:
        status = "blocked"
        summary = "OCR helper path mismatch detected for /usr/bin/tesseract or /usr/bin/setpriv"
    elif not missing and atspi_status == "deps_present":
        status = "deps_present"
        summary = "grim, hyprctl, /usr/bin/tesseract, Pillow, and English tessdata found"
    elif not missing:
        status = "partial"
        summary = "OCR tools found, but --ocr also requires AT-SPI (--screen)"
    elif any(x in present for x in ("grim", "/usr/bin/tesseract", "python:PIL", "tessdata:eng")):
        status = "partial"
        summary = f"missing OCR dependencies: {', '.join(missing)}"
    else:
        status = "missing"
        summary = "OCR capture and recognition dependencies are missing"

    guidance = []
    if "grim" in missing:
        guidance.append("Install grim for unobscured window-region capture.")
    if "python:PIL" in missing:
        guidance.append("Install Pillow (python-pillow / python3-pil) for image preprocessing.")
    if "/usr/bin/tesseract" in missing:
        guidance.append("Install tesseract (at /usr/bin/tesseract) for --ocr fallback.")
    if "tessdata:eng" in missing:
        guidance.append("Install English Tesseract language data (tesseract-data-eng / tesseract-ocr-eng).")
    if atspi_status != "deps_present":
        guidance.append("Resolve AT-SPI dependencies too: --ocr only runs as a fallback under --screen.")

    return {
        "status": status,
        "live_verified": False,
        "flags": ["--screen", "--ocr"],
        "summary": summary,
        "present": present,
        "missing": missing,
        "details": {
            "atspi_status": atspi_status,
            "tessdata_eng": has_eng,
        },
        "caveat": (
            "Static files only; Hyprland screencopy permission, unobscured layer checks, "
            "and Tesseract execution were not run."
        ),
        "guidance": guidance,
    }


def _check_log_retry(args, root, proc_root, path_dirs, uid, atspi_status, lease_active, conflicts):
    present = []
    missing = []

    for rel in ("lib/kuwai_kuu_build.py", "lib/kuwai_kuu_retry.py", "lib/kuwai_kuu_press.py"):
        if (root / rel).is_file():
            present.append(rel)
        else:
            missing.append(rel)

    if _find_bin("setpriv", path_dirs):
        present.append("setpriv")
    else:
        missing.append("setpriv")

    build_log_status = "not_requested"
    build_log_path = getattr(args, "build_log", None)
    if build_log_path is not None:
        try:
            st = os.stat(build_log_path, follow_symlinks=False)
            if stat.S_ISREG(st.st_mode) and st.st_uid == uid:
                build_log_status = "valid_target"
                present.append("build_log_target")
            else:
                build_log_status = "invalid_target"
                conflicts.append({
                    "code": "invalid_build_log",
                    "capability": "log_retry",
                    "message": "--build-log target must be a regular file owned by your account (not a symlink, directory, or FIFO).",
                    "guidance": "Point --build-log to an existing regular test log file that you own.",
                })
        except OSError:
            build_log_status = "invalid_target"
            conflicts.append({
                "code": "invalid_build_log",
                "capability": "log_retry",
                "message": "--build-log target does not exist or cannot be stat'd.",
                "guidance": "Create or choose an existing regular test log file that you own before starting.",
            })

    retry_pid_status = "not_requested"
    retry_pid = getattr(args, "retry_pid", None)
    if retry_pid is not None:
        if retry_pid < 2:
            retry_pid_status = "invalid_target"
            conflicts.append({
                "code": "invalid_retry_pid",
                "capability": "log_retry",
                "message": "--retry-pid must be a running build application PID >= 2.",
                "guidance": "Pass the PID of your running build window alongside --screen.",
            })
        else:
            stat_file = proc_root / str(retry_pid) / "stat"
            try:
                st = os.stat(stat_file, follow_symlinks=False)
                if stat.S_ISREG(st.st_mode) and st.st_uid == uid:
                    retry_pid_status = "valid_target"
                    present.append("retry_pid_target")
                else:
                    retry_pid_status = "invalid_target"
                    conflicts.append({
                        "code": "invalid_retry_pid",
                        "capability": "log_retry",
                        "message": "--retry-pid process is not owned by your account.",
                        "guidance": "Pass the PID of a running build app owned by your user.",
                    })
            except OSError:
                retry_pid_status = "invalid_target"
                conflicts.append({
                    "code": "invalid_retry_pid",
                    "capability": "log_retry",
                    "message": "--retry-pid does not match a running process.",
                    "guidance": "Start the build app first and pass its current PID with --screen --retry-pid PID.",
                })
        if not lease_active:
            conflicts.append({
                "code": "retry_lease_missing",
                "capability": "log_retry",
                "message": "--retry-pid requires an active, unpaused agent:kuu-session lease.",
                "guidance": "Grant an agent:kuu-session lease before using --retry-pid.",
            })

    log_retry_blocked = any(c["capability"] == "log_retry" for c in conflicts)
    if log_retry_blocked:
        status = "blocked"
        summary = "requested --build-log or --retry-pid target or prerequisite is blocked"
    elif missing:
        status = "partial" if present else "missing"
        summary = f"missing log/retry helpers: {', '.join(missing)}"
    elif atspi_status == "deps_present":
        status = "deps_present"
        lease_note = "active lease" if lease_active else "no active agent:kuu-session lease"
        summary = f"log watcher and retry helpers installed ({lease_note})"
    else:
        status = "partial"
        summary = "log watcher helpers installed; --retry-pid also requires AT-SPI (--screen)"

    guidance = []
    if "setpriv" in missing:
        guidance.append("Install util-linux (setpriv) for the isolated retry press helper.")
    if atspi_status != "deps_present":
        guidance.append("Install AT-SPI dependencies to enable --retry-pid (not needed for --build-log alone).")
    if not lease_active:
        guidance.append("Grant an active agent:kuu-session lease before using --retry-pid (or piped --build-log).")

    return {
        "status": status,
        "live_verified": False,
        "flags": ["--build-log", "--retry-pid"],
        "summary": summary,
        "present": present,
        "missing": missing,
        "details": {
            "build_log": build_log_status,
            "retry_pid": retry_pid_status,
            "lease_active": lease_active,
        },
        "caveat": (
            "Log contents and process arguments were not read; live retry also requires "
            "a single visible Retry build button on a failed build window."
        ),
        "guidance": guidance,
    }


def _ollama_model_store_state(env, home, sysroot):
    roots = []
    if env.get("OLLAMA_MODELS"):
        roots.append(Path(env["OLLAMA_MODELS"]) / "manifests")
    roots.extend([
        home / ".ollama/models/manifests",
        sysroot / "usr/share/ollama/.ollama/models/manifests",
        sysroot / "var/lib/ollama/.ollama/models/manifests",
    ])
    saw_unreadable = False
    for folder in roots:
        try:
            if not folder.is_dir():
                continue
            for _, _, files in os.walk(folder):
                if files:
                    return "present"
        except PermissionError:
            saw_unreadable = True
        except OSError:
            continue
    return "unreadable" if saw_unreadable else "empty_or_absent"


def _check_vision(args, root, env, home, sysroot, path_dirs, python_paths, atspi_status, conflicts):
    present = []
    missing = []

    helper = root / "lib/kuwai_kuu_vision.py"
    if helper.is_file():
        present.append("lib/kuwai_kuu_vision.py")
    else:
        missing.append("lib/kuwai_kuu_vision.py")

    for name in ("ollama", "grim", "hyprctl"):
        if _find_bin(name, path_dirs):
            present.append(name)
        else:
            missing.append(name)

    has_pil = _has_python_module("PIL", sysroot, python_paths, require_file="Image.py")
    if has_pil:
        present.append("python:PIL")
    else:
        missing.append("python:PIL")

    model = getattr(args, "vision", None)
    model_arg = "not_requested"
    if model is not None:
        if not MODEL_NAME.fullmatch(model) or "cloud" in model.casefold():
            model_arg = "invalid"
            conflicts.append({
                "code": "invalid_vision_model",
                "capability": "vision",
                "message": "--vision model must be a valid local Ollama model name and cannot be a cloud model.",
                "guidance": "Choose a local vision model name without 'cloud' (e.g. a locally pulled Ollama vision tag).",
            })
        else:
            model_arg = "valid"

    ollama_host = (env.get("OLLAMA_HOST") or "").strip().rstrip("/")
    ollama_host_conflict = ollama_host not in LOCAL_OLLAMA_HOSTS
    if ollama_host_conflict:
        conflicts.append({
            "code": "ollama_host_mismatch",
            "capability": "vision",
            "message": "OLLAMA_HOST does not match loopback 127.0.0.1:11434 used by lib/kuwai_kuu_vision.py.",
            "guidance": "Serve local Ollama on 127.0.0.1:11434 (unset OLLAMA_HOST or point it to 127.0.0.1:11434).",
        })

    store_state = _ollama_model_store_state(env, home, sysroot)
    vision_blocked = any(c["capability"] == "vision" for c in conflicts)

    if vision_blocked:
        status = "blocked"
        summary = "local vision configuration conflicts with loopback local-only constraints"
    elif not missing and atspi_status == "deps_present":
        status = "deps_present"
        store_note = "local manifests found" if store_state == "present" else "local model manifests not confirmed"
        summary = f"ollama, grim, hyprctl, and Pillow installed ({store_note})"
    elif not missing:
        status = "partial"
        summary = "vision tools installed, but --vision also requires AT-SPI (--screen)"
    elif any(x in present for x in ("ollama", "grim", "python:PIL")):
        status = "partial"
        summary = f"missing local vision dependencies: {', '.join(missing)}"
    else:
        status = "missing"
        summary = "local Ollama binary and capture/image dependencies are missing"

    guidance = []
    if "ollama" in missing:
        guidance.append("Install local Ollama (`ollama`) and pull a local vision model before using --screen --vision MODEL.")
    if "grim" in missing:
        guidance.append("Install grim for unobscured window capture.")
    if "python:PIL" in missing:
        guidance.append("Install Pillow (python-pillow / python3-pil) for 448x320 capture thumbnails.")
    if store_state == "empty_or_absent":
        guidance.append("Pull a local vision model into Ollama before live use (doctor does not query or download models).")
    if atspi_status != "deps_present":
        guidance.append("Resolve AT-SPI dependencies too: --vision binds answers to visible accessibility items under --screen.")

    return {
        "status": status,
        "live_verified": False,
        "flags": ["--screen", "--vision"],
        "summary": summary,
        "present": present,
        "missing": missing,
        "details": {
            "model_arg": model_arg,
            "model_store": store_state,
            "ollama_host_conflict": ollama_host_conflict,
        },
        "caveat": (
            "Loopback Ollama on 127.0.0.1:11434 was not contacted and no model was called; "
            "vision capability and local-only metadata are checked when a question runs."
        ),
        "guidance": guidance,
    }


def _check_flag_conflicts(args, stdin_tty, conflicts):
    if args is None:
        return
    if getattr(args, "mic", False) and getattr(args, "duplex", False):
        conflicts.append({
            "code": "flag_mic_duplex",
            "capability": "speech",
            "message": "--mic and --duplex cannot be used together.",
            "guidance": "Choose either --mic (Enter-to-talk) or --duplex (hands-free).",
        })
    if getattr(args, "mic", False) or getattr(args, "duplex", False):
        if getattr(args, "events", False):
            conflicts.append({
                "code": "flag_mic_events",
                "capability": "speech",
                "message": "Microphone modes (--mic / --duplex) cannot be combined with --events.",
                "guidance": "Run microphone modes interactively without --events.",
            })
        elif not stdin_tty:
            conflicts.append({
                "code": "flag_mic_tty",
                "capability": "speech",
                "message": "Microphone modes (--mic / --duplex) require an interactive terminal.",
                "guidance": "Start --mic or --duplex from an interactive terminal.",
            })
    screen = getattr(args, "screen", False)
    if (getattr(args, "ocr", False) or getattr(args, "vision", None) or getattr(args, "read_aloud", False)) and not screen:
        conflicts.append({
            "code": "flag_requires_screen",
            "capability": "atspi",
            "message": "--ocr, --vision, and --read-aloud require --screen.",
            "guidance": "Add --screen alongside --ocr, --vision MODEL, or --read-aloud.",
        })
    if getattr(args, "retry_pid", None) is not None and not screen:
        conflicts.append({
            "code": "flag_retry_requires_screen",
            "capability": "log_retry",
            "message": "--retry-pid requires --screen.",
            "guidance": "Pass --screen --retry-pid PID together.",
        })


def inspect(
    args=None,
    *,
    root=None,
    env=None,
    sysroot=Path("/"),
    proc_root=None,
    python_paths=None,
    stdin_tty=None,
    uid=None,
    now_ms=None,
):
    root = Path(root) if root is not None else Path(__file__).resolve().parents[1]
    sysroot = Path(sysroot)
    env = dict(os.environ if env is None else env)
    if proc_root is None:
        proc_root = sysroot / "proc" if sysroot != Path("/") else Path("/proc")
    else:
        proc_root = Path(proc_root)
    if stdin_tty is None:
        stdin_tty = bool(sys.stdin.isatty())
    if uid is None:
        uid = os.getuid()
    if now_ms is None:
        now_ms = int(time.time() * 1000)

    home = Path(env.get("HOME") or "/nonexistent")
    config_home = Path(env.get("XDG_CONFIG_HOME") or (home / ".config"))
    state_home = Path(env.get("XDG_STATE_HOME") or (home / ".local/state"))
    runtime_raw = env.get("XDG_RUNTIME_DIR") or ""
    runtime_dir = Path(runtime_raw) if runtime_raw else None
    path_dirs = _path_entries(env.get("PATH"))

    conflicts = []
    _check_flag_conflicts(args, stdin_tty, conflicts)

    session_state = _read_session_state(runtime_dir, state_home)
    lease_active = _has_active_lease(state_home, now_ms)

    webrtc = _check_webrtc(root, env, sysroot, path_dirs)
    session = _check_session(root, env, home, runtime_dir, state_home, path_dirs,
                             session_state, lease_active, stdin_tty, conflicts)
    speech = _check_speech(args, config_home, runtime_dir, path_dirs, session_state, conflicts)
    atspi = _check_atspi(root, env, sysroot, path_dirs, python_paths)
    if any(c["code"] == "flag_requires_screen" for c in conflicts):
        atspi["status"] = "blocked"
        atspi["summary"] = "--ocr, --vision, or --read-aloud was requested without --screen"
    ocr = _check_ocr(root, env, sysroot, path_dirs, python_paths, atspi["status"], conflicts)
    log_retry = _check_log_retry(args, root, proc_root, path_dirs, uid, atspi["status"], lease_active, conflicts)
    vision = _check_vision(args, root, env, home, sysroot, path_dirs, python_paths, atspi["status"], conflicts)

    capabilities = {
        "speech": speech,
        "webrtc": webrtc,
        "session": session,
        "atspi": atspi,
        "ocr": ocr,
        "log_retry": log_retry,
        "vision": vision,
    }
    counts = {k: 0 for k in ("deps_present", "partial", "missing", "blocked")}
    for cap in capabilities.values():
        counts[cap["status"]] += 1
    counts["conflicts"] = len(conflicts)

    return {
        "event": "doctor",
        "schema": SCHEMA_VERSION,
        "mode": "static",
        "live_verified": False,
        "notice": NOTICE,
        "summary": counts,
        "capabilities": capabilities,
        "conflicts": conflicts,
    }


def format_report(report):
    lines = [
        "Kuu doctor (static local check; live devices, sockets, and models not probed)",
        report["notice"],
        "",
    ]
    for name in CAPABILITY_ORDER:
        cap = report["capabilities"][name]
        lines.append(f"  {name:<10} {cap['status']:<12} {cap['summary']}")
        if cap["status"] == "deps_present":
            lines.append(f"  {'':<10} {'':<12} note: {cap['caveat']}")
        for hint in cap["guidance"][:2]:
            lines.append(f"  {'':<10} {'':<12} hint: {hint}")
    lines.append("")
    conflicts = report["conflicts"]
    if not conflicts:
        lines.append("Conflicts: none")
    else:
        lines.append(f"Conflicts ({len(conflicts)}):")
        for item in conflicts:
            lines.append(f"  - [{item['code']}] ({item['capability']}) {item['message']}")
            lines.append(f"    hint: {item['guidance']}")
    return "\n".join(lines)


def run(args, *, root=None, stream=None):
    stream = sys.stdout if stream is None else stream
    report = inspect(args, root=root)
    if getattr(args, "events", False):
        print(json.dumps(report), file=stream, flush=True)
    else:
        print(format_report(report), file=stream, flush=True)
    return 0
