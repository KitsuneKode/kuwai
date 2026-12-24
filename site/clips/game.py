"""A small game that exists only in the film: a fox runs home along paper hills. It gives the game bar something to sit on."""
import math
import random
import time

import gi

gi.require_version("Gdk", "3.0")
gi.require_version("Gtk", "3.0")
from gi.repository import Gdk, GLib, Gtk

GLib.set_prgname("paper-fox")
SKY = ((0.0, "#2b1650"), (0.38, "#8c2f6b"), (0.66, "#f0633f"), (1.0, "#ffc061"))
HILLS = ((0.60, 0.050, 0.06, "#c4476a", 1.7), (0.68, 0.060, 0.14, "#8a2f63", 2.3), (0.76, 0.050, 0.30, "#54214f", 3.1))
GROUND, SPEED = 0.86, 0.62
RNG = random.Random(5)
SPARKS = [(n * 0.21 + RNG.random() * 0.08, 0.60 + 0.14 * RNG.random()) for n in range(400)]
STONES = [1.15 + n * 1.24 for n in range(60)]


def ink(c, tone, alpha=1.0):
    c.set_source_rgba(*(int(tone[i:i + 2], 16) / 255 for i in (1, 3, 5)), alpha)


def height(x, seed):
    return math.sin(x * 2.1 + seed) * 0.6 + math.sin(x * 4.7 + seed * 2) * 0.3 + math.sin(x * 9.3 + seed * 3) * 0.1


def leap(t):
    """How high the fox is. It jumps each stone it meets."""
    at = t * SPEED + 0.30
    for stone in STONES:
        near = (at - stone + 0.20) / 0.40
        if 0 < near < 1:
            return 4 * near * (1 - near) * 0.17
    return 0.0


def fox(c, t, up):
    """The whole animal in units of its own length, nose to the right."""
    beat = t * 17
    bob = 0 if up else math.sin(beat * 2) * 0.012
    c.translate(0, bob)
    c.rotate(-0.22 if up else 0)
    ink(c, "#0c0a12")
    c.set_line_cap(1)
    for x, phase in ((-0.20, 0.0), (-0.13, 0.9), (0.16, math.pi), (0.23, math.pi + 0.9)):
        swing = 0.75 if up else math.sin(beat + phase) * 0.8
        c.set_line_width(0.052)
        c.move_to(x, -0.13)
        c.line_to(x + math.sin(swing) * 0.10, -0.13 + 0.09)
        c.line_to(x + math.sin(swing) * 0.17 - 0.03, 0.05 - abs(math.cos(swing)) * 0.02)
        c.stroke()
    c.move_to(-0.30, -0.22)
    c.curve_to(-0.16, -0.33, 0.12, -0.31, 0.27, -0.30)
    c.curve_to(0.33, -0.22, 0.27, -0.11, 0.18, -0.10)
    c.curve_to(0.02, -0.06, -0.18, -0.07, -0.28, -0.12)
    c.close_path()
    c.fill()
    wave = math.sin(beat * 0.5) * 0.05 - up * 0.6
    c.move_to(-0.24, -0.24)
    c.curve_to(-0.42, -0.36 + wave, -0.58, -0.34 + wave, -0.80, -0.20 + wave)
    c.curve_to(-0.62, -0.12 + wave, -0.42, -0.10 + wave, -0.24, -0.13)
    c.close_path()
    c.fill()
    ink(c, "#ff9f1c")
    c.move_to(-0.60, -0.325 + wave)
    c.line_to(-0.92, -0.17 + wave)
    c.line_to(-0.58, -0.125 + wave)
    c.line_to(-0.66, -0.19 + wave)
    c.line_to(-0.57, -0.225 + wave)
    c.line_to(-0.665, -0.26 + wave)
    c.close_path()
    c.fill()
    ink(c, "#0c0a12")
    c.move_to(0.20, -0.30)
    c.line_to(0.235, -0.50)
    c.line_to(0.315, -0.40)
    c.line_to(0.385, -0.495)
    c.line_to(0.40, -0.36)
    c.line_to(0.565, -0.245)
    c.curve_to(0.50, -0.19, 0.38, -0.19, 0.30, -0.20)
    c.close_path()
    c.fill()
    ink(c, "#ffffff")
    c.move_to(0.365, -0.315)
    c.line_to(0.43, -0.29)
    c.line_to(0.375, -0.28)
    c.close_path()
    c.fill()


def draw(area, c):
    import cairo
    wide, tall = area.get_allocated_width(), area.get_allocated_height()
    t = time.monotonic() - BEGAN
    sky = cairo.LinearGradient(0, 0, 0, tall * 0.8)
    for at, tone in SKY:
        sky.add_color_stop_rgb(at, *(int(tone[i:i + 2], 16) / 255 for i in (1, 3, 5)))
    c.set_source(sky)
    c.paint()
    unit = min(wide, tall * 0.8)
    ink(c, "#ffe9b0")
    c.arc(wide * 0.68, tall * 0.44, unit * 0.17, 0, 7)
    c.fill()
    run = t * SPEED
    for level, high, pace, tone, seed in HILLS:
        ink(c, tone)
        c.move_to(0, tall)
        for x in range(0, wide + 8, 8):
            c.line_to(x, tall * (level - high * height(x / tall * 1.4 + run * pace, seed)))
        c.line_to(wide, tall)
        c.close_path()
        c.fill()
    ink(c, "#1c0f26")
    c.rectangle(0, tall * GROUND, wide, tall)
    c.fill()
    span = tall * 1.0
    for stone in STONES:
        x = (stone - run) * span
        if -span * 0.2 < x < wide + span * 0.2:
            ink(c, "#1c0f26")
            c.move_to(x - span * 0.07, tall * GROUND + 2)
            c.line_to(x - span * 0.035, tall * (GROUND - 0.075))
            c.line_to(x + span * 0.025, tall * (GROUND - 0.09))
            c.line_to(x + span * 0.07, tall * GROUND + 2)
            c.close_path()
            c.fill()
    mine, got = 0.30 * span, 0
    lift = leap(t)
    for x, y in SPARKS:
        at = (x - run) * span
        if at < mine + span * 0.02:
            got += 1
        elif at < wide + 40:
            ink(c, "#fff3c4", 0.25)
            c.arc(at, tall * y, tall * 0.017, 0, 7)
            c.fill()
            ink(c, "#fff3c4")
            c.arc(at, tall * y, tall * 0.0075, 0, 7)
            c.fill()
    c.save()
    c.translate(mine, tall * (GROUND - 0.008 - lift))
    c.scale(tall * 0.24, tall * 0.24)
    fox(c, t, 1 if lift > 0.02 else 0)
    c.restore()
    c.select_font_face("Geist", 0, 1)
    c.set_font_size(unit * 0.05)
    ink(c, "#fff3c4")
    c.move_to(unit * 0.05, unit * 0.09)
    c.show_text(f"{got * 25 + 1150}")


BEGAN = time.monotonic() - 1.0
window = Gtk.Window(title="Paper Fox")
window.set_decorated(False)
window.connect("destroy", Gtk.main_quit)
area = Gtk.DrawingArea()
area.connect("draw", draw)
area.add_tick_callback(lambda *_: (area.queue_draw(), True)[1])
window.add(area)
window.show_all()
window.get_window().set_cursor(Gdk.Cursor.new_from_name(window.get_display(), "none"))
window.fullscreen()
Gtk.main()
