"""Containers by their own names, asked of the engine that runs them, and only when one is running."""
import json
import re
import subprocess

SCOPE = re.compile(r"(libpod|docker)-([0-9a-f]{64})\.scope")
HELPER = re.compile(r"libpod-conmon-[0-9a-f]{64}\.scope|podman-pause-[0-9a-f]+\.scope")
ENGINE = {"libpod": "podman", "docker": "docker"}


def of_unit(unit):
    """(engine, container id) of a container's cgroup name, or None."""
    m = SCOPE.fullmatch(unit)
    return (ENGINE[m.group(1)], m.group(2)) if m else None


def published(value):
    """[{port, host}] from the engine's own list: Podman gives objects, Docker "0.0.0.0:8080->80/tcp, …"."""
    out = []
    if isinstance(value, list):
        for p in value:
            first = p.get("host_port") or 0
            for n in range(max(1, min(64, p.get("range") or 1))):
                if first and p.get("protocol", "tcp") == "tcp":
                    out.append({"port": first + n, "host": p.get("host_ip") or "0.0.0.0"})
    else:
        for host, port in re.findall(r"(\S+?):(\d+)->\d+/tcp", str(value or "")):
            out.append({"port": int(port), "host": host.strip("[]") or "0.0.0.0"})
    return out


def parse(text):
    """{id: {name, image, ports}} of `ps --format json` (Podman: one list) or one object a line (Docker)."""
    try:
        rows = json.loads(text)
        rows = rows if isinstance(rows, list) else [rows]
    except ValueError:
        rows = []
        for line in text.splitlines():
            try:
                rows.append(json.loads(line))
            except ValueError:
                continue
    out = {}
    for r in rows:
        cid = r.get("Id") or r.get("ID") or ""
        names = r.get("Names") or ""
        name = names[0] if isinstance(names, list) and names else str(names).split(",")[0]
        labels = r.get("Labels") or {}
        if isinstance(labels, str):
            labels = dict(x.split("=", 1) for x in labels.split(",") if "=" in x)
        if cid:
            out[cid] = {"name": name, "image": str(r.get("Image") or "").split("/")[-1], "ports": published(r.get("Ports")),
                        "project": labels.get("com.docker.compose.project") or labels.get("io.podman.compose.project") or ""}
    return out


def ask(engine, run=subprocess.run):
    form = ["--format", "json"] if engine == "podman" else ["--no-trunc", "--format", "{{json .}}"]
    try:
        r = run([engine, "ps", *form], capture_output=True, text=True, timeout=4)
    except (OSError, subprocess.TimeoutExpired):
        return {}
    return parse(r.stdout) if r.returncode == 0 else {}
