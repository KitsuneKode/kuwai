import io
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

import kuwai_buckets as b


def decode(source, probe):
    limits = ["-limit", "thread", "2", "-limit", "width", "16384", "-limit", "height", "16384",
              "-limit", "memory", "1400MiB", "-limit", "map", "0", "-limit", "disk", "0"]
    name = "heic:/input[0]"
    args = (["identify", *limits, "-ping", "-format", "%w %h", name] if probe else
            [*limits, name, "-auto-orient", "-thumbnail", "1600x1600>", "-background", "white",
             "-alpha", "remove", "-strip", "-depth", "8", "ppm:-"])
    cap = 64 if probe else 8 << 20
    source.seek(0)
    with tempfile.TemporaryFile() as output:
        subprocess.run(["bwrap", "--unshare-all", "--die-with-parent", "--new-session",
                        "--ro-bind", "/usr", "/usr", "--symlink", "usr/lib", "/lib64", "--symlink", "usr/lib", "/lib",
                        "--ro-bind-data", str(source.fileno()), "/input", "--ro-bind", "/dev/null", "/dev/null",
                        "--remount-ro", "/", "--clearenv", "--setenv", "PATH", "/usr/bin",
                        "/usr/bin/prlimit", "--as=2147483648", f"--fsize={cap}", "--cpu=10", "--core=0",
                        "--", "/usr/bin/magick", *args],
                       stdin=subprocess.DEVNULL, stdout=output, stderr=subprocess.DEVNULL, pass_fds=(source.fileno(),),
                       timeout=12, check=True, env={"PATH": "/usr/bin"})
        output.seek(0)
        return output.read(cap)


def convert(content):
    from PIL import Image
    if not shutil.which("magick") or not Path("/usr/lib/libheif.so.1").is_file():
        raise b.Told("Install the imagemagick and libheif packages to save HEIC pictures.")
    if not shutil.which("bwrap"):
        raise b.Told("Install the bubblewrap package to open HEIC pictures safely.")
    with tempfile.TemporaryFile() as source:
        source.write(content)
        width, height = map(int, decode(source, True).split())
        if not 0 < width * height <= 50000000 or max(width, height) > 16384:
            raise b.Told("Choose a picture up to 50 megapixels and 16,384 pixels on each side.")
        raw = decode(source, False)
    header = re.match(rb"P6\n(\d{1,4}) (\d{1,4})\n255\n", raw)
    if not header:
        raise ValueError
    width, height = map(int, header.groups())
    if not 0 < min(width, height) <= max(width, height) <= 1600 or len(raw) - header.end() != width * height * 3:
        raise ValueError
    image = Image.frombytes("RGB", (width, height), raw[header.end():])
    out = io.BytesIO()
    image.save(out, format="JPEG", quality=82)
    return out.getvalue()
