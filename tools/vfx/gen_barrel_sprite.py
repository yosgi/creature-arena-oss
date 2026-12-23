#!/usr/bin/env python3
# Draws the barrel sprite strip, original art of this project:
#   python3 -I tools/vfx/gen_barrel_sprite.py [assets/props/barrel.png] [--preview preview.png]
# Four cells: intact, cracked, badly cracked, white hit flash. Each image starts at (1, 1) and has a
# transparent border against texture bleeding. After changing the size, update BARREL_SPRITE_* in
# scripts/view/arena_view.gd.
import math
import sys

from PIL import Image

W, H = 19, 25  # frame size with outline
CELL_W, CELL_H = W + 2, H + 2
FRAMES = 4
CX = W // 2  # centre column
LID_CY = 3  # centre row of the lid
LID_RX, LID_RY = 6.5, 2.4
BODY_TOP, BODY_BOT = 3, 23  # top and bottom row of the body; the lower edge is curved

OUTLINE = (43, 22, 10, 255)
WOOD = [(98, 50, 22, 255), (133, 72, 33, 255), (168, 98, 46, 255), (199, 128, 63, 255), (228, 165, 96, 255)]
SEAM = (82, 40, 17, 255)
HOOP = [(50, 58, 68, 255), (96, 108, 120, 255), (150, 163, 175, 255), (214, 222, 228, 255)]
LID = [(120, 66, 30, 255), (156, 92, 44, 255), (186, 120, 62, 255), (214, 152, 90, 255)]
CRACK = (36, 17, 7, 255)
CRACK_EDGE = (232, 178, 112, 255)
WHITE = (255, 255, 255, 255)


def half_w(y: float) -> float:
    # Bulge: half width 6.5 at both ends and 8.8 at the waist; 9 would leave a single pixel sticking
    # out
    t = (y - BODY_TOP) / float(BODY_BOT - BODY_TOP)
    return 6.5 + 2.3 * math.sin(math.pi * min(max(t, 0.0), 1.0))


def bottom_y(x: int) -> float:
    # The lower edge curves down
    u = (x - CX) / half_w(BODY_BOT)
    return BODY_BOT + 1.2 * math.sqrt(max(0.0, 1.0 - u * u))


def in_lid(x: int, y: int, shrink: float = 0.0) -> bool:
    dx = (x - CX) / (LID_RX - shrink)
    dy = (y - LID_CY) / (LID_RY - shrink * 0.45)
    return dx * dx + dy * dy <= 1.0


def in_body(x: int, y: int) -> bool:
    if y < LID_CY or y > bottom_y(x):
        return False
    return abs(x - CX) <= half_w(y)


def base_frame() -> Image.Image:
    im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    px = im.load()
    solid = [[in_body(x, y) or in_lid(x, y) for x in range(W)] for y in range(H)]
    for y in range(H):
        for x in range(W):
            if not solid[y][x]:
                continue
            edge = any(not (0 <= x + dx < W and 0 <= y + dy < H and solid[y + dy][x + dx]) for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            if edge:
                px[x, y] = OUTLINE
                continue
            if in_lid(x, y):
                # Lid: dark rim, two planks, lit from the upper left
                if not in_lid(x, y, 1.3):
                    px[x, y] = LID[0]
                elif y == LID_CY:
                    px[x, y] = LID[1]
                else:
                    px[x, y] = LID[3] if (x - CX) < -1 and y < LID_CY else LID[2]
                continue
            hw = half_w(y)
            u = (x - CX) / hw                      # -1..1
            # Lit as a cylinder: brightest left of the centre, darkest at the right edge
            light = math.cos((u + 0.35) * math.pi * 0.62)
            k = 0 if light < 0.15 else 1 if light < 0.45 else 2 if light < 0.78 else 3
            if -0.55 < u < -0.3:
                k = 4 if light > 0.9 else k
            c = WOOD[k]
            # Plank seams follow the bulge
            for s in (-0.62, -0.2, 0.22, 0.64):
                if round(s * hw) == x - CX:
                    c = SEAM if k >= 1 else OUTLINE
            # Two iron hoops, curving down
            sag = round(0.9 * math.sqrt(max(0.0, 1.0 - u * u)))
            for hy in (7, 18):
                r = y - sag - hy
                if r in (0, 1):
                    hk = 0 if light < 0.15 else 1 if light < 0.5 else 2
                    if r == 0 and -0.6 < u < -0.1:
                        hk = 3
                    c = HOOP[hk] if r == 0 else HOOP[max(0, hk - 1)]
            px[x, y] = c
    return im


# Cracks as polylines in pixels, with a bright right edge and none across the hoops
CRACKS_1 = [
    [(7, 9), (6, 11), (7, 13), (6, 15), (7, 17)],
    [(7, 13), (9, 14)],
]
CRACKS_2 = CRACKS_1 + [
    [(12, 4), (13, 6)],
    [(12, 9), (13, 11), (12, 13), (13, 15), (12, 16)],
    [(13, 11), (15, 12)],
    [(9, 20), (10, 22)],
    [(4, 12), (5, 14)],
]
CHIPS_2 = [(13, 1), (14, 1), (14, 2), (15, 2)]  # missing piece at the lid's upper right: transparent, with an outline


def line_px(a, b):
    (x0, y0), (x1, y1) = a, b
    n = max(abs(x1 - x0), abs(y1 - y0))
    return [(round(x0 + (x1 - x0) * i / n), round(y0 + (y1 - y0) * i / n)) for i in range(n + 1)]


def cracked(src: Image.Image, paths, chips=()) -> Image.Image:
    im = src.copy()
    px = im.load()
    pts = []
    for path in paths:
        for a, b in zip(path, path[1:]):
            for p in line_px(a, b):
                if p not in pts:
                    pts.append(p)
    for x, y in pts:
        if px[x, y][3] == 0 or px[x, y] == OUTLINE or px[x, y] in HOOP:
            continue
        px[x, y] = CRACK
    for x, y in pts:
        q = px[x + 1, y]
        if px[x, y] == CRACK and q[3] > 0 and q not in (OUTLINE, CRACK) and q not in HOOP:
            px[x + 1, y] = CRACK_EDGE
    for x, y in chips:
        px[x, y] = (0, 0, 0, 0)
    for x, y in chips:
        for dx, dy in ((0, 1), (-1, 0), (1, 0)):
            q = (x + dx, y + dy)
            if q not in chips and px[q][3] > 0:
                px[q] = OUTLINE
    return im


def silhouette(src: Image.Image) -> Image.Image:
    im = Image.new("RGBA", src.size, (0, 0, 0, 0))
    a = src.load()
    b = im.load()
    for y in range(src.height):
        for x in range(src.width):
            if a[x, y][3] > 0:
                b[x, y] = WHITE
    return im


def main() -> int:
    args = [a for a in sys.argv[1:]]
    preview = ""
    if "--preview" in args:
        i = args.index("--preview")
        preview = args[i + 1]
        del args[i:i + 2]
    out = args[0] if args else "assets/props/barrel.png"
    base = base_frame()
    frames = [base, cracked(base, CRACKS_1), cracked(base, CRACKS_2, CHIPS_2), silhouette(base)]
    sheet = Image.new("RGBA", (CELL_W * FRAMES, CELL_H), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        sheet.paste(f, (i * CELL_W + 1, 1))
    sheet.save(out)
    if preview:
        bg = Image.new("RGBA", sheet.size, (176, 124, 78, 255))
        bg.alpha_composite(sheet)
        bg.resize((sheet.width * 10, sheet.height * 10), Image.NEAREST).save(preview)
    return 0


if __name__ == "__main__":
    sys.exit(main())
