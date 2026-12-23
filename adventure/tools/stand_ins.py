"""Draws the stand-ins for creatures whose sprites are not installed: web/stand_ins/<type>.png.

    python3 adventure/tools/stand_ins.py

Each sheet has the layout of a sprite sheet: eight directions (front first, counter-clockwise), and
as many frames as the longest pose that a scene asks for. The files are committed. Needs Pillow.
"""
from pathlib import Path
import sys

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'server'))
from transport.stand_ins import COLORS, FRAMES, SIZE  # noqa: E402

INK, WHITE = '#2b2d42', '#ffffff'
# Per direction: where the face is, to the side and down, and how many eyes are seen.
FACES = ((0, 0, 2), (3, 0, 2), (6, 0, 1), (4, -1, 0), (0, -1, 0), (-4, -1, 0), (-6, 0, 1), (-3, 0, 2))
# Height above the ground and squash of the body in the four steps of a hop.
STEPS = ((0, 1), (1, 0), (2, 0), (1, 0))


def shade(color, part):
    return tuple(round(int(color[i:i+2], 16)*part) for i in (1, 3, 5))


def frame(color, face, step):
    image = Image.new('RGBA', (SIZE, SIZE))
    draw = ImageDraw.Draw(image)
    side, down, eyes = face
    up, squash = step
    top, bottom = 11-up+squash, 28-up
    for x in (10, 18):  # ears
        draw.ellipse((x-squash, top-5, x+4-squash, top+5), fill=color, outline=INK)
    for x in (10, 17):  # feet stay on the ground
        draw.ellipse((x, 26, x+5, 29), fill=shade(color, .7), outline=INK)
    draw.ellipse((7-squash, top, 25+squash, bottom), fill=color, outline=INK)
    draw.arc((9-squash, top+2, 23+squash, bottom-2), 20, 160, fill=shade(color, .8), width=2)
    middle = 16+side
    for x in {2: (middle-4, middle+3), 1: (middle,), 0: ()}[eyes]:
        draw.rectangle((x, top+6+down, x+1, top+8+down), fill=INK)
        draw.point((x, top+6+down), fill=WHITE)
    if not eyes:  # a tail from behind
        draw.ellipse((14-side, bottom-8, 18-side, bottom-4), fill=shade(color, .8), outline=INK)
    return image


def sheet(color):
    image = Image.new('RGBA', (SIZE*FRAMES, SIZE*len(FACES)))
    for row, face in enumerate(FACES):
        for n in range(FRAMES):
            image.paste(frame(color, face, STEPS[n % len(STEPS)]), (n*SIZE, row*SIZE))
    return image


if __name__ == '__main__':
    out = ROOT/'web/stand_ins'
    out.mkdir(exist_ok=True)
    for kind, color in COLORS.items():
        sheet(color).quantize(32).save(out/(kind+'.png'), optimize=True)
    print(f'Wrote {len(COLORS)} files to {out}')
