#!/usr/bin/env python3
"""Rebuild overheadflights.webp with round "LED" pixels, like the Tronbyt web UI's preview.

Tronbyt masks its previews with one circle per panel pixel, radius 0.3 of the pixel pitch.
Needs pixlet on the PATH (or PIXLET=/path/to/pixlet) and Pillow. Renders the sample data.
"""
import os, pathlib, subprocess, tempfile
from PIL import Image, ImageDraw

HERE = pathlib.Path(__file__).resolve().parent
SCALE, RADIUS, SMOOTH = 10, 0.3, 4  # output pixels per LED, dot radius, antialiasing factor
BACKGROUND = "#0b0c0f"  # Tronbyt's preview background


def dot_mask(w, h):
    cell = SCALE * SMOOTH
    dot = Image.new("L", (cell, cell), 0)
    lo, hi = cell * (0.5 - RADIUS), cell * (0.5 + RADIUS)
    ImageDraw.Draw(dot).ellipse([lo, lo, hi - 1, hi - 1], fill=255)
    dot = dot.resize((SCALE, SCALE), Image.LANCZOS)
    mask = Image.new("L", (w * SCALE, h * SCALE), 0)
    for y in range(h):
        for x in range(w):
            mask.paste(dot, (x * SCALE, y * SCALE))
    return mask


with tempfile.TemporaryDirectory() as tmp:
    raw = os.path.join(tmp, "raw.webp")
    subprocess.run([os.environ.get("PIXLET", "pixlet"), "render", str(HERE / "overhead_flights.star"), "-o", raw], check=True)
    im = Image.open(raw)
    mask = dot_mask(*im.size)
    frames, durations = [], []
    for i in range(im.n_frames):
        im.seek(i)
        im.load()
        big = im.convert("RGB").resize(mask.size, Image.NEAREST)
        frames.append(Image.composite(big, Image.new("RGB", mask.size, BACKGROUND), mask))
        durations.append(im.info.get("duration", 50))

frames[0].save(HERE / "overheadflights.webp", save_all=True, append_images=frames[1:],
               duration=durations, loop=0, lossless=True, method=4)
