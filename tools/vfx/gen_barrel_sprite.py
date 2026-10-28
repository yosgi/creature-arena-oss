#!/usr/bin/env python3
# 用法：python3 -I tools/vfx/gen_barrel_sprite.py [assets/props/barrel.png] [--preview 预览.png]
# 生成场上补给木桶的像素图条（项目原创，非外部素材）：一行 4 格，每格 CELL_W×CELL_H，图在格内 (1,1) 起、四周留 1 像素透明边防采样串格。
#   0 完好 / 1 裂纹（中血）/ 2 重裂（低血）/ 3 纯白剪影（受击闪白时叠加）
# 造型：鼓腹桶身 + 竖向桶板缝 + 两道随桶身弧度下弯的铁箍 + 俯视可见的桶盖；左上受光、右侧背光，深棕描边保证在土色地面上可读。
# 改尺寸要同步 scripts/view/arena_view.gd 的 BARREL_SPRITE_* 常量。
import math
import sys

from PIL import Image

W, H = 19, 25            # 单帧像素（含描边）
CELL_W, CELL_H = W + 2, H + 2
FRAMES = 4
CX = W // 2              # 中心列 9
LID_CY = 3               # 桶盖椭圆中心行
LID_RX, LID_RY = 6.5, 2.4
BODY_TOP, BODY_BOT = 3, 23   # 桶身侧面起止行（底沿另加弧度）

OUTLINE = (43, 22, 10, 255)
WOOD = [(98, 50, 22, 255), (133, 72, 33, 255), (168, 98, 46, 255), (199, 128, 63, 255), (228, 165, 96, 255)]
SEAM = (82, 40, 17, 255)
HOOP = [(50, 58, 68, 255), (96, 108, 120, 255), (150, 163, 175, 255), (214, 222, 228, 255)]
LID = [(120, 66, 30, 255), (156, 92, 44, 255), (186, 120, 62, 255), (214, 152, 90, 255)]
CRACK = (36, 17, 7, 255)
CRACK_EDGE = (232, 178, 112, 255)
WHITE = (255, 255, 255, 255)


def half_w(y: float) -> float:
    # 鼓腹：上下口半宽 6.5，腰部 8.8（含描边；不到 9，免得腰线单像素外凸）
    t = (y - BODY_TOP) / float(BODY_BOT - BODY_TOP)
    return 6.5 + 2.3 * math.sin(math.pi * min(max(t, 0.0), 1.0))


def bottom_y(x: int) -> float:
    # 底沿：正面看是下弯的椭圆弧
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
                # 桶盖：外圈深色箍口，内圈两条横向木板缝，左上亮
                if not in_lid(x, y, 1.3):
                    px[x, y] = LID[0]
                elif y == LID_CY:
                    px[x, y] = LID[1]
                else:
                    px[x, y] = LID[3] if (x - CX) < -1 and y < LID_CY else LID[2]
                continue
            hw = half_w(y)
            u = (x - CX) / hw                      # -1..1
            # 圆柱受光：左偏中最亮，右缘最暗
            light = math.cos((u + 0.35) * math.pi * 0.62)
            k = 0 if light < 0.15 else 1 if light < 0.45 else 2 if light < 0.78 else 3
            if -0.55 < u < -0.3:
                k = 4 if light > 0.9 else k
            c = WOOD[k]
            # 桶板缝：随鼓腹弯曲的竖线
            for s in (-0.62, -0.2, 0.22, 0.64):
                if round(s * hw) == x - CX:
                    c = SEAM if k >= 1 else OUTLINE
            # 铁箍：两道，正面下弯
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


# 裂纹：折线顶点（像素坐标），逐段连成 8 连通的裂缝；裂缝右侧补亮边（木茬），铁箍上不画裂缝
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
CHIPS_2 = [(13, 1), (14, 1), (14, 2), (15, 2)]   # 桶盖右上缺口：挖空成透明并补描边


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
