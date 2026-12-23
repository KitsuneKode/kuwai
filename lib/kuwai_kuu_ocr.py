import io
import json
import math
import signal
import subprocess
import sys

from PIL import Image, ImageOps

MAX_BYTES = 32 << 20
MAX_PIXELS = 16_777_216
MAX_SIDE = 16384
MAX_LINES = 256


def join_fragments(groups):
    rows = []
    for words in sorted(groups, key=lambda group: group[0][0]):
        x, y, _, bottom, *_ = words[0]
        for row in reversed(rows):
            _, top, right, base, *_ = row[-1]
            overlap = min(base, bottom) - max(top, y)
            if 0 <= x - right <= min(base - top, bottom - y) and 2 * overlap >= max(base - top, bottom - y):
                row.extend(words)
                break
        else:
            rows.append(words)
    return rows


def lines(tsv, size, logical):
    width, height = size
    sx, sy = logical[0] / width, logical[1] / height
    groups = {}
    for row in tsv.splitlines():
        fields = row.split("\t")
        if len(fields) != 12 or fields[0] != "5":
            continue
        text = fields[11].strip()
        if not text or len(text) > 256 or not text.isprintable():
            continue
        try:
            key = tuple(map(int, fields[1:5]))
            x, y, w, h = map(int, fields[6:10])
            confidence = float(fields[10])
        except ValueError:
            continue
        if not (35 <= confidence <= 100 and 0 <= x < x + w <= width and 0 <= y < y + h <= height):
            continue
        if key not in groups and len(groups) >= MAX_LINES:
            break
        groups.setdefault(key, []).append((x, y, x + w, y + h, confidence, text))

    items = []
    for words in join_fragments(groups.values()):
        if sum(word[4] for word in words) < 55 * len(words):
            continue
        text = " ".join(word[5] for word in words)
        if len(text) > 1024 or not any(c.isalnum() for c in text):
            continue
        left = math.floor(min(word[0] for word in words) * sx)
        top = math.floor(min(word[1] for word in words) * sy)
        right = min(logical[0], math.ceil(max(word[2] for word in words) * sx))
        bottom = min(logical[1], math.ceil(max(word[3] for word in words) * sy))
        items.append({"text": text, "role": "line", "rect": [left, top, right - left, bottom - top]})
    return sorted(items, key=lambda item: (item["rect"][1], item["rect"][0]))


def recognize(png, logical):
    if len(png) > MAX_BYTES or not all(0 < n <= MAX_SIDE for n in logical):
        return []
    with Image.open(io.BytesIO(png), formats=["PNG"]) as source:
        if max(source.size) > MAX_SIDE or source.width * source.height > MAX_PIXELS or source.is_animated:
            return []
        if "A" in source.getbands() or "transparency" in source.info:
            rgba = source.convert("RGBA")
            gray = Image.new("L", source.size, 255)
            gray.paste(rgba.convert("L"), mask=rgba.getchannel("A"))
        else:
            gray = source.convert("L")
    low, high = gray.getextrema()
    if low == high:
        return []
    dark = gray.resize((1, 1), Image.Resampling.BOX).getpixel((0, 0)) < 128
    gray = ImageOps.autocontrast(gray)
    if dark:
        gray = ImageOps.invert(gray)
    scale = min(2, 2 * logical[0] / gray.width, MAX_SIDE / max(gray.size),
                math.sqrt(5_000_000 / (gray.width * gray.height)))
    if scale != 1:
        gray = gray.resize(tuple(max(1, round(n * scale)) for n in gray.size), Image.Resampling.BICUBIC)
    header = f"P5\n{gray.width} {gray.height}\n255\n".encode()
    result = subprocess.run(
        ["/usr/bin/setpriv", "--pdeathsig", "KILL", "/usr/bin/tesseract",
         "stdin", "stdout", "-l", "eng", "--psm", "11", "tsv"],
        input=header + gray.tobytes(), stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        env={"OMP_THREAD_LIMIT": "1"}, timeout=4, check=True,
    )
    return lines(result.stdout.decode("utf-8"), gray.size, logical)


def expired(*_):
    raise TimeoutError


if __name__ == "__main__":
    signal.signal(signal.SIGALRM, expired)
    signal.alarm(5)
    try:
        width, height = map(int, sys.argv[1:])
        items = recognize(sys.stdin.buffer.read(MAX_BYTES + 1), (width, height))
    except (OSError, ValueError, SyntaxError, Image.DecompressionBombError, subprocess.SubprocessError):
        items = []
    finally:
        signal.alarm(0)
    print(json.dumps({"items": items}, separators=(",", ":")))
