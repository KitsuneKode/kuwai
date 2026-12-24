"""The person who calls in the film. Nobody: a few shapes in evening light."""
from PIL import Image, ImageDraw


def caller(out, size=512):
    k = size * 4 / 100
    room = Image.new("RGB", (size * 4, size * 4), "#f2b38b")
    draw = ImageDraw.Draw(room)

    def disc(x, y, wide, tall, tone):
        draw.ellipse([(x - wide) * k, (y - tall) * k, (x + wide) * k, (y + tall) * k], fill=tone)

    disc(78, 24, 26, 26, "#ffd9a8")
    disc(50, 46, 27, 30, "#2b1d2e")
    draw.rounded_rectangle([23 * k, 44 * k, 77 * k, 84 * k], 14 * k, fill="#2b1d2e")
    disc(50, 108, 40, 32, "#1f6f69")
    draw.rounded_rectangle([42 * k, 60 * k, 58 * k, 82 * k], 7 * k, fill="#b9704f")
    disc(50, 50, 18.5, 22, "#d08a63")
    draw.pieslice([29 * k, 18 * k, 71 * k, 60 * k], 180, 360, fill="#2b1d2e")
    disc(43, 51, 2.0, 2.6, "#2b1d2e")
    disc(57, 51, 2.0, 2.6, "#2b1d2e")
    draw.arc([43 * k, 54 * k, 57 * k, 65 * k], 20, 160, fill="#7d3b32", width=round(1.8 * k))
    room.resize((size, size), Image.LANCZOS).save(out)
    return out
