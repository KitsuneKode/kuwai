"""What the film needs and kuwai doesn't draw: type, the made-up project's sign-in screen, a plain phone."""
import functools
import io
import os
import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
FONTS = ROOT / "site/public/fonts"
OVER = 2


@functools.cache
def face(weight):
    """PIL reads no woff2, so the site's own Geist is unpacked once."""
    from fontTools.ttLib import TTFont
    font = TTFont(FONTS / f"Geist{weight if weight.startswith('Mono') else '-' + weight}.woff2")
    font.flavor = None
    out = Path(tempfile.gettempdir()) / f"kuwai-Geist-{weight}.ttf"
    if not out.exists():
        part = out.with_suffix(f".{os.getpid()}")
        font.save(part)
        part.rename(out)
    return out


@functools.cache
def type_of(weight, size):
    return ImageFont.truetype(face(weight), size, layout_engine=ImageFont.Layout.BASIC)


def line_width(words, font, tight):
    return sum(font.getlength(c) + tight for c in words) - tight if words else 0


def write(draw, at, words, font, ink, tight=0.0, anchor="l"):
    """One line, letter by letter, with kerning from the font and tracking of our own."""
    x, y = at
    whole = font.getlength(words) + tight * (len(words) - 1)
    x -= {"l": 0, "m": whole / 2, "r": whole}[anchor]
    for i, letter in enumerate(words):
        draw.text((x + font.getlength(words[:i + 1]) - font.getlength(letter) + tight * i, y), letter, font=font, fill=ink, anchor="ls")
    return whole


def sign_in(out, width=1170, height=2400):
    """The page the agents work on: one step to sign in, under a pond with rings on it."""
    unit, half = width / 390, OVER
    pond = Image.new("RGB", (width * half, round(height * 0.44) * half), "#1f6f69")
    draw = ImageDraw.Draw(pond)
    middle = pond.width * 0.62, pond.height * 0.56
    for n, tone in enumerate(("#23776f", "#2a8078", "#348b82", "#43988e", "#58a79c")):
        wide = unit * half * (330 - n * 66)
        draw.ellipse([middle[0] - wide, middle[1] - wide * 0.42, middle[0] + wide, middle[1] + wide * 0.42], fill=tone)
    page = Image.new("RGB", (width, height), "#f6f3ec")
    page.paste(pond.resize((width, pond.height // half), Image.LANCZOS))
    draw = ImageDraw.Draw(page)
    write(draw, (unit * 28, unit * 76), "Pondside", type_of("SemiBold", round(unit * 22)), "#ffffff", -unit * 0.4)
    top = page.height * 0.44 / unit
    write(draw, (unit * 28, unit * (top + 70)), "Welcome", type_of("SemiBold", round(unit * 54)), "#14211f", -unit * 2)
    write(draw, (unit * 28, unit * (top + 126)), "back.", type_of("SemiBold", round(unit * 54)), "#14211f", -unit * 2)
    write(draw, (unit * 28, unit * (top + 170)), "One step, and you’re in.", type_of("Regular", round(unit * 20)), "#5c6b68", -unit * 0.2)
    draw.rounded_rectangle([unit * 28, unit * (top + 206), unit * 362, unit * (top + 268)], unit * 16, fill="#ffffff", outline="#d8d3c6", width=round(unit * 1.2))
    write(draw, (unit * 48, unit * (top + 244)), "you@pondside.example", type_of("Regular", round(unit * 19)), "#7b8784", -unit * 0.1)
    draw.rounded_rectangle([unit * 28, unit * (top + 284), unit * 362, unit * (top + 346)], unit * 16, fill="#1f6f69")
    write(draw, (width / 2, unit * (top + 322)), "Sign in", type_of("SemiBold", round(unit * 21)), "#ffffff", -unit * 0.2, "m")
    page.save(out)
    return out


@functools.lru_cache(maxsize=8)
def rounded(size, radius):
    big = Image.new("L", (size[0] * 4, size[1] * 4), 0)
    ImageDraw.Draw(big).rounded_rectangle([0, 0, size[0] * 4 - 1, size[1] * 4 - 1], radius * 4, fill=255)
    return big.resize(size, Image.LANCZOS)


def mark(size, ink="light"):
    """kuwai's own mark, from the brand folder."""
    source = ROOT / "site/public/assets/brand" / ("kuwai-mark.svg" if ink == "light" else "kuwai-mark-dark.svg")
    made = subprocess.run(["magick", "-background", "none", "-density", "1200", source, "-resize", f"{size}x{size}", "png:-"], capture_output=True, check=True)
    return Image.open(io.BytesIO(made.stdout)).convert("RGBA")
