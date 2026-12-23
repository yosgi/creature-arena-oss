"""原创伙伴像素图的小型渲染器。

每只伙伴由若干椭球（部件）拼成，部件坐标以像素为单位：x 横向、y 向上、z 朝前，原点在脚底。
渲染时按 PMD SpriteCollab 的八方向约定转身，用正交相机俯视约 30° 求交，
再把法线光照量化成 4 档色阶，最后描深色外轮廓和前后遮挡处的内轮廓。
只依赖 numpy 和 Pillow，结果完全确定（同样的输入总是得到同样的像素）。
"""
import colorsys
import math

import numpy as np
from PIL import Image

PITCH = math.radians(30)
# 光从左上前方来。
LIGHT = np.array([-0.55, 0.85, 0.5])
LIGHT = LIGHT / np.linalg.norm(LIGHT)
# 渲染用的大画布，脚底在 (CANVAS_W/2, FOOT_Y)。
CANVAS_W, CANVAS_H, FOOT_Y = 128, 128, 84
OUTLINE = (24, 18, 28)


def _hex(c):
    c = c.lstrip('#')
    return tuple(int(c[i:i + 2], 16) for i in (0, 2, 4))


def ramp(base):
    """由一个基色派生 4 档色阶（暗、阴影、基色、高光）和描边色；阴影偏冷，高光偏暖。"""
    r, g, b = (v / 255 for v in _hex(base))
    h, s, v = colorsys.rgb_to_hsv(r, g, b)

    def tone(dh, ds, dv):
        hh = (h + dh) % 1.0
        rgb = colorsys.hsv_to_rgb(hh, max(0, min(1, s * ds)), max(0, min(1, v * dv)))
        return tuple(int(round(x * 255)) for x in rgb)

    warm = 0.02 if 0.08 < h < 0.6 else -0.02
    return dict(
        dark=tone(-warm * 1.6, 1.18, 0.52),
        shade=tone(-warm, 1.1, 0.76),
        base=_hex(base),
        light=tone(warm * 0.8, 0.78, 1.16),
        line=tone(-warm * 2, 1.2, 0.3),
    )


class Part:
    __slots__ = ('c', 'r', 'R', 'pal', 'group', 'mat', 'alpha')

    def __init__(self, c, r, pal, group, rot=(0, 0, 0), mat='shade', alpha=255):
        self.c = np.array(c, float)
        self.r = np.array(r, float)
        self.R = euler(*rot)
        self.pal = pal
        self.group = group
        self.mat = mat
        self.alpha = alpha


def euler(rx=0, ry=0, rz=0):
    """先绕 z（翻滚）、再绕 x（俯仰）、最后绕 y（偏航）。角度用度。"""
    ax, ay, az = (math.radians(v) for v in (rx, ry, rz))
    cx, sx, cy, sy, cz, sz = math.cos(ax), math.sin(ax), math.cos(ay), math.sin(ay), math.cos(
        az), math.sin(az)
    Rx = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]])
    Ry = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    Rz = np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
    return Ry @ Rx @ Rz


def transform(parts, R=None, pivot=(0, 0, 0), t=(0, 0, 0), scale=(1, 1, 1), only=None):
    """就地变换一组部件：先缩放（以原点为基准），再绕 pivot 旋转，最后平移。only 限定部件组。"""
    R = np.eye(3) if R is None else R
    pivot, t, scale = np.array(pivot, float), np.array(t, float), np.array(scale, float)
    for p in parts:
        if only is not None and p.group not in only:
            continue
        c = p.c * scale
        p.r = p.r * scale[[0, 1, 2]] if not np.allclose(scale, 1) else p.r
        p.c = R @ (c - pivot) + pivot + t
        p.R = R @ p.R
    return parts


def lowest(parts):
    """部件整体的最低点（y）。椭球在 y 方向的半高 = |R 第 2 行 * r|。"""
    return min(p.c[1] - np.linalg.norm(p.R[1] * p.r) for p in parts)


def _yaw(direction):
    a = math.pi / 2 - direction * math.pi / 4
    f = np.array([math.cos(a), 0.0, math.sin(a)])
    x = np.array([f[2], 0.0, -f[0]])
    return np.column_stack([x, [0, 1, 0], f])


def _rays():
    xs = np.arange(CANVAS_W) + 0.5 - CANVAS_W / 2
    ys = FOOT_Y - (np.arange(CANVAS_H) + 0.5)
    sx, sy = np.meshgrid(xs, ys)
    right = np.array([1.0, 0, 0])
    up = np.array([0, math.cos(PITCH), -math.sin(PITCH)])
    d = np.array([0, -math.sin(PITCH), -math.cos(PITCH)])
    o = sx[..., None] * right + sy[..., None] * up - 200 * d
    return o.reshape(-1, 3), d


RAY_O, RAY_D = _rays()


def render(parts, direction, palettes):
    """把部件按朝向渲染到 RGBA 大画布上（numpy uint8 数组 H×W×4）。"""
    W = _yaw(direction)
    n = RAY_O.shape[0]
    best_t = np.full(n, np.inf)
    best_i = np.full(n, -1)
    best_n = np.zeros((n, 3))
    glass_t = np.full(n, np.inf)
    glass_i = np.full(n, -1)
    glass_n = np.zeros((n, 3))
    for i, p in enumerate(parts):
        M = W @ p.R
        c = W @ p.c
        inv = M.T
        o = ((RAY_O - c) @ inv.T) / p.r
        d = (inv @ RAY_D) / p.r
        a = d @ d
        b = 2 * (o @ d)
        cc = np.einsum('ij,ij->i', o, o) - 1
        disc = b * b - 4 * a * cc
        hit = disc >= 0
        t = np.full(n, np.inf)
        t[hit] = (-b[hit] - np.sqrt(disc[hit])) / (2 * a)
        if p.alpha < 255:
            closer = t < glass_t
            tt, ii, nn = glass_t, glass_i, glass_n
        else:
            closer = t < best_t
            tt, ii, nn = best_t, best_i, best_n
        if not closer.any():
            continue
        local = o[closer] + t[closer, None] * d
        normal = (local / p.r) @ inv  # 椭球法线：局部梯度 / r，再转回世界
        normal /= np.linalg.norm(normal, axis=1, keepdims=True)
        tt[closer] = t[closer]
        ii[closer] = i
        nn[closer] = normal
    img = np.zeros((n, 4), np.uint8)
    depth = best_t.copy()
    owner = best_i.copy()
    _shade(img, best_i, best_n, parts, palettes)
    # 半透明部件（如雾翅蛾的翅膀）叠在它后面的不透明像素上。
    front = (glass_i >= 0) & (glass_t < best_t)
    if front.any():
        layer = np.zeros((n, 4), np.uint8)
        _shade(layer, glass_i, glass_n, parts, palettes)
        a = np.array([parts[i].alpha for i in glass_i[front]]) / 255.0
        under = img[front].astype(float)
        over = layer[front].astype(float)
        solid = under[:, 3] > 0
        mix = over[:, :3] * a[:, None] + under[:, :3] * (1 - a[:, None])
        rgb = np.where(solid[:, None], mix, over[:, :3])
        alpha = np.where(solid, 255, np.round(a * 255))
        img[front, :3] = np.round(rgb)
        img[front, 3] = alpha
        depth[front] = glass_t[front]
        owner[front] = glass_i[front]
    img = img.reshape(CANVAS_H, CANVAS_W, 4)
    depth = depth.reshape(CANVAS_H, CANVAS_W)
    owner = owner.reshape(CANVAS_H, CANVAS_W)
    _eye_glints(img, owner, parts)
    _inner_lines(img, depth, owner, parts, palettes)
    return _outline(img, owner, parts, palettes)


def _shade(img, idx, normals, parts, palettes):
    lit = normals @ LIGHT
    for i, p in enumerate(parts):
        m = idx == i
        if not m.any():
            continue
        pal = palettes[p.pal]
        if p.mat in ('eye', 'flat'):
            img[m, :3] = pal['base']
        else:
            l = lit[m]
            if p.mat == 'glow':
                l = l * 0.5 + 0.5
            tones = np.array([pal['dark'], pal['shade'], pal['base'], pal['light']])
            k = np.digitize(l, [-0.15, 0.3, 0.78])
            img[m, :3] = tones[k]
        img[m, 3] = 255 if p.alpha == 255 else p.alpha


def _eye_glints(img, owner, parts):
    """眼睛：每个连通块够大时，在左上角点一个白色高光。"""
    eyes = {i for i, p in enumerate(parts) if p.mat == 'eye'}
    for i in eyes:
        ys, xs = np.nonzero(owner == i)
        if len(ys) >= 3:
            k = np.lexsort((xs, ys))[0]
            img[ys[k], xs[k], :3] = (250, 250, 246)


def _inner_lines(img, depth, owner, parts, palettes):
    """不同部件组相邻且前后差距明显时，在靠后的那个像素上画深色线，前景部件就有了轮廓。"""
    H, W = owner.shape
    groups = np.array([hash(p.group) % 1000003 for p in parts] + [0])
    g = groups[owner]
    mark = np.zeros((H, W), bool)
    for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
        src_d = np.roll(depth, (dy, dx), (0, 1))
        src_g = np.roll(g, (dy, dx), (0, 1))
        src_o = np.roll(owner, (dy, dx), (0, 1))
        far = (owner >= 0) & (src_o >= 0) & (src_g != g) & (src_d < depth - 1.6)
        mark |= far
    for i, p in enumerate(parts):
        m = mark & (owner == i)
        if m.any() and p.mat not in ('eye',):
            img[m, :3] = palettes[p.pal]['dark'] if p.mat != 'flat' else palettes[p.pal]['shade']


def _outline(img, owner, parts, palettes):
    solid = img[..., 3] > 0
    ring = np.zeros_like(solid)
    for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
        ring |= np.roll(solid, (dy, dx), (0, 1))
    ring &= ~solid
    out = img.copy()
    out[ring] = (*OUTLINE, 255)
    return out


def crop_frames(frames, foot=(CANVAS_W // 2, FOOT_Y), step=8):
    """按所有帧的不透明包围盒，选一个对齐 step 的帧尺寸，使脚底落在 (fw/2, fh/2+4)。"""
    xs, ys = [], []
    for f in frames:
        a = f[..., 3] > 0
        if a.any():
            yy, xx = np.nonzero(a)
            xs += [xx.min(), xx.max()]
            ys += [yy.min(), yy.max()]
    fx, fy = foot
    half_w = max(fx - min(xs), max(xs) - fx + 1) + 1
    up = fy - min(ys) + 1
    down = max(ys) - fy + 2
    fw = int(math.ceil(2 * half_w / step) * step)
    fh = int(math.ceil(max(2 * (up - 4), 2 * (down + 4)) / step) * step)
    left, top = fx - fw // 2, fy - (fh // 2 + 4)
    return fw, fh, [f[top:top + fh, left:left + fw] for f in frames]


def sheet(rows, fw, fh):
    """rows[dir][frame] → 一张 PNG 图集（8 行朝向，帧横排）。"""
    cols = len(rows[0])
    out = Image.new('RGBA', (fw * cols, fh * len(rows)), (0, 0, 0, 0))
    for r, frames in enumerate(rows):
        for c, f in enumerate(frames):
            out.paste(Image.fromarray(f, 'RGBA'), (c * fw, r * fh))
    return out
