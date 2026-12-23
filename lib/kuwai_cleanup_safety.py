"""Shared safety checks for storage, cleanup, and sweep helpers."""
import os
from pathlib import Path

from kuwai_agent_registry import AGENTS

DOWNLOAD_EXTS = (".part", ".crdownload", ".download", ".partial", ".aria2", ".!qb", ".filepart", ".opdownload", ".downloading")
VM_EXTS = (".qcow2", ".qcow", ".vmdk", ".vdi", ".vhdx", ".vhd", ".ova", ".ovf", ".hdd", ".iso")
VM_LARGE_EXTS = (".img", ".raw")
VM_DIRS = {"vms", "libvirt", "qemu", "gnome-boxes", "virtualbox vms", "fresh-vm"}
MODEL_EXTS = (".gguf", ".ggml", ".safetensors", ".ckpt")
MODEL_LARGE_EXTS = (".onnx", ".pt", ".pth", ".mlmodel", ".tflite")
MODEL_DIRS = {"ollama", "huggingface", "voxtype", "whisper", "faster-whisper", "lm-studio", "llama.cpp", "models"}
RUNTIME_DIRS = {".rustup", ".nvm", ".fnm", ".volta", ".pyenv", ".asdf", ".sdkman", ".rbenv"}
CLIPBOARD_DIRS = {"cliphist"}
LARGE_VM_BYTES = 64 << 20
LARGE_MODEL_BYTES = 16 << 20

REASONS = {
    "download": "Active download in progress · try again later",
    "clipboard": "Clipboard history is protected · check before clearing",
    "runtime": "CLI runtime is protected · check before clearing",
    "models": "Local models are protected · check before clearing",
    "vm": "VM images are protected · check before clearing",
    "linked": "Linked to another location · check before clearing",
    "incomplete": "Couldn’t check every file · nothing cleared",
    "protected": "Contains protected data · check before clearing",
}


def reason_message(reason):
    return REASONS.get(reason, REASONS["protected"])


def _norm(path):
    p = os.path.abspath(str(path))
    return "/" if p == "/" else p.rstrip("/")


def _under(path, root):
    p, r = _norm(path), _norm(root)
    return p == r or (r == "/" and p.startswith("/")) or p.startswith(r + "/")


def has_symlink_component(path, stop=None):
    p = _norm(path)
    limit = _norm(stop) if stop and _under(p, stop) else None
    while True:
        if os.path.islink(p):
            return True
        if limit and p == limit:
            return False
        parent = os.path.dirname(p)
        if parent == p:
            return False
        p = parent


def protected_roots(home=None, env=None):
    env = os.environ if env is None else env
    h = _norm(home or env.get("HOME") or Path.home())
    cache = _norm(env.get("XDG_CACHE_HOME") or os.path.join(h, ".cache"))
    data = _norm(env.get("XDG_DATA_HOME") or os.path.join(h, ".local", "share"))
    state = _norm(env.get("XDG_STATE_HOME") or os.path.join(h, ".local", "state"))
    config = _norm(env.get("XDG_CONFIG_HOME") or os.path.join(h, ".config"))

    items = [
        ("/", "protected"),
        (h, "protected"),
        (cache, "protected"),
        (data, "protected"),
        (state, "protected"),
        (config, "protected"),
        (os.path.join(cache, "cliphist"), "clipboard"),
        (os.path.join(cache, "kuwai", "clip"), "clipboard"),
        (os.path.join(data, "cliphist"), "clipboard"),
        (os.path.join(state, "kuwai", "clip"), "clipboard"),
        (os.path.join(h, ".local", "bin"), "runtime"),
        (os.path.join(h, ".bun", "bin"), "runtime"),
        (os.path.join(h, ".nvm"), "runtime"),
        (os.path.join(h, ".fnm"), "runtime"),
        (os.path.join(data, "fnm"), "runtime"),
        (os.path.join(h, ".volta"), "runtime"),
        (os.path.join(h, ".rustup"), "runtime"),
        (os.path.join(h, ".cargo", "bin"), "runtime"),
        (os.path.join(h, ".pyenv"), "runtime"),
        (os.path.join(data, "mise"), "runtime"),
        (os.path.join(h, ".asdf"), "runtime"),
        (os.path.join(h, ".deno"), "runtime"),
        (os.path.join(h, ".nix-profile"), "runtime"),
        (os.path.join(data, "uv", "python"), "runtime"),
        (os.path.join(h, ".sdkman"), "runtime"),
        (os.path.join(h, ".rbenv"), "runtime"),
        (os.path.join(h, ".ollama"), "models"),
        ("/var/lib/ollama", "models"),
        ("/usr/share/ollama/.ollama/models", "models"),
        (os.path.join(cache, "huggingface"), "models"),
        (os.path.join(cache, "whisper"), "models"),
        (os.path.join(cache, "torch"), "models"),
        (os.path.join(cache, "transformers"), "models"),
        (os.path.join(cache, "vllm"), "models"),
        (os.path.join(cache, "llama.cpp"), "models"),
        (os.path.join(cache, "lm-studio"), "models"),
        (os.path.join(cache, "gpt4all"), "models"),
        (os.path.join(cache, "ollama"), "models"),
        (os.path.join(cache, "kuwai", "dictation"), "models"),
        (os.path.join(data, "voxtype"), "models"),
        (os.path.join(data, "ollama"), "models"),
        (os.path.join(data, "whisper"), "models"),
        (os.path.join(data, "faster-whisper"), "models"),
        (os.path.join(data, "lm-studio"), "models"),
        (os.path.join(h, ".lmstudio"), "models"),
        (os.path.join(data, "libvirt"), "vm"),
        ("/var/lib/libvirt", "vm"),
        (os.path.join(data, "gnome-boxes"), "vm"),
        (os.path.join(data, "boxes"), "vm"),
        (os.path.join(data, "qemu"), "vm"),
        (os.path.join(cache, "libvirt"), "vm"),
        (os.path.join(cache, "kuwai", "fresh-vm"), "vm"),
        (os.path.join(h, "VMs"), "vm"),
        (os.path.join(h, "VirtualBox VMs"), "vm"),
        (os.path.join(h, ".vagrant.d"), "vm"),
    ]
    for key, tag in (
        ("OLLAMA_MODELS", "models"),
        ("HF_HOME", "models"),
        ("HUGGINGFACE_HUB_CACHE", "models"),
        ("TORCH_HOME", "models"),
        ("NVM_DIR", "runtime"),
        ("FNM_DIR", "runtime"),
        ("VOLTA_HOME", "runtime"),
        ("RUSTUP_HOME", "runtime"),
        ("PYENV_ROOT", "runtime"),
        ("MISE_DATA_DIR", "runtime"),
        ("ASDF_DATA_DIR", "runtime"),
        ("DENO_DIR", "runtime"),
    ):
        val = env.get(key)
        if val:
            items.append((_norm(val), tag))
    for agent in AGENTS:
        root = agent.get("versions", {}).get("root")
        if root:
            items.append((os.path.join(h, root), "runtime"))
            if root.startswith(".local/share/"):
                items.append((os.path.join(data, root[len(".local/share/"):]), "runtime"))
    for key in ("CARGO_HOME", "BUN_INSTALL"):
        val = env.get(key)
        if val:
            items.append((_norm(os.path.join(val, "bin")), "runtime"))
    clip_db = env.get("CLIPHIST_DB_PATH")
    if clip_db:
        parent = _norm(os.path.dirname(clip_db))
        if parent and parent != h and parent != "/":
            items.append((parent, "clipboard"))

    out = []
    seen = set()
    for root, tag in items:
        for cand in {root, _norm(os.path.realpath(root))}:
            if (cand, tag) not in seen:
                seen.add((cand, tag))
                out.append((cand, tag))
    return out


def protected_path_reason(path, home=None, env=None, allow_paths=()):
    allowed = {_norm(os.path.realpath(a)) for a in allow_paths}
    cands = [_norm(path), _norm(os.path.realpath(path))]
    if any(c in allowed for c in cands):
        return None
    roots = protected_roots(home=home, env=env)
    for cand in cands:
        for root, tag in roots:
            if cand == root:
                return tag
            if tag != "protected" and (_under(cand, root) or _under(root, cand)):
                return tag
    return None


def _file_reason(name, path, in_vm_dir=False, in_model_dir=False):
    low = name.lower()
    if low == ".downloading" or low.startswith("download-"):
        return "download"
    for ext in DOWNLOAD_EXTS:
        if low.endswith(ext) and len(low) > len(ext):
            return "download"
    if low.endswith(VM_EXTS):
        return "vm"
    if low.endswith(VM_LARGE_EXTS):
        if in_vm_dir:
            return "vm"
        try:
            if os.lstat(path).st_size >= LARGE_VM_BYTES:
                return "vm"
        except OSError:
            pass
    if low.endswith(MODEL_EXTS):
        return "models"
    if low.endswith(MODEL_LARGE_EXTS):
        if in_model_dir:
            return "models"
        try:
            if os.lstat(path).st_size >= LARGE_MODEL_BYTES:
                return "models"
        except OSError:
            pass
    return None


def scan_protected_content(path, max_entries=4000, max_depth=6, skip_dirs=(), *, strict=False):
    p = str(path)
    try:
        dev = os.lstat(p).st_dev
    except OSError:
        return "incomplete" if strict else None
    name = os.path.basename(p.rstrip("/"))
    if not os.path.isdir(p) or os.path.islink(p):
        return _file_reason(name, p)

    skip = set(skip_dirs)
    stack = [(p, 0, name.lower() in VM_DIRS, name.lower() in MODEL_DIRS)]
    seen = 0
    while stack:
        cur, depth, in_vm, in_model = stack.pop()
        try:
            it = os.scandir(cur)
        except OSError:
            if strict:
                return "incomplete"
            continue
        with it:
            for entry in it:
                seen += 1
                if seen > max_entries:
                    return "incomplete" if strict else None
                ename = entry.name
                low = ename.lower()
                if low == ".downloading" or low.startswith("download-"):
                    return "download"
                is_dir = False
                try:
                    is_dir = entry.is_dir(follow_symlinks=False)
                except OSError:
                    if strict:
                        return "incomplete"
                    continue
                if is_dir:
                    if low in CLIPBOARD_DIRS or (low == "clip" and os.path.basename(cur).lower() == "kuwai"):
                        return "clipboard"
                    if low in MODEL_DIRS:
                        return "models"
                    if low in RUNTIME_DIRS:
                        return "runtime"
                    if low in VM_DIRS:
                        return "vm"
                    if ename in skip:
                        continue
                    if strict and (depth + 1 >= max_depth or entry.stat(follow_symlinks=False).st_dev != dev):
                        return "incomplete"
                    if depth + 1 < max_depth:
                        stack.append((entry.path, depth + 1, in_vm or low in VM_DIRS, in_model or low in MODEL_DIRS))
                else:
                    hit = _file_reason(ename, entry.path, in_vm_dir=in_vm, in_model_dir=in_model)
                    if hit:
                        return hit
    return None


def removal_guard(path, *, max_entries=250000, max_depth=64, skip_dirs=()):
    try:
        return scan_protected_content(path, max_entries, max_depth, skip_dirs, strict=True)
    except OSError:
        return "incomplete"
