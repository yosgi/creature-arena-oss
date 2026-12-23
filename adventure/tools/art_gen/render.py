"""Small renderer for the pixel art of original creatures.

A creature is a set of ellipsoids (parts) with coordinates in pixels: x sideways, y up, z forward,
origin at the feet. They are turned to the eight directions of PMD SpriteCollab, seen by an
orthographic camera about 30 degrees from above, shaded in 4 steps from the surface normal, and
outlined in a dark colour, also where one part covers another.

Only needs numpy and Pillow, and the same input always gives the same pixels.
"""
import colorsys
import math

import numpy as np
from PIL import Image

PITCH = math.radians(30)
# Light comes from the front, above and left.
LIGHT = np.array([-0.55, 0.85, 0.5])
LIGHT = LIGHT / np.linalg.norm(LIGHT)
# Large canvas for rendering, with the feet at (CANVAS_W/2, FOOT_Y).
CANVAS_W, CANVAS_H, FOOT_Y = 128, 128, 84
OUTLINE = (24, 18, 28)


def _hex(c):
    c = c.lstrip('#')
    return tuple(int(c[i:i + 2], 16) for i in (0, 2, 4))


def ramp(base):
    """Four shades (dark, shadow, base, highlight) and an outline colour from one base colour;
    shadows are cooler and highlights warmer.
    """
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
    """Turns around z (roll), then x (pitch), then y (yaw), in degrees."""
    ax, ay, az = (math.radians(v) for v in (rx, ry, rz))
    cx, sx, cy, sy, cz, sz = math.cos(ax), math.sin(ax), math.cos(ay), math.sin(ay), math.cos(
        az), math.sin(az)
    Rx = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]])
    Ry = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    Rz = np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
    return Ry @ Rx @ Rz


def transform(parts, R=None, pivot=(0, 0, 0), t=(0, 0, 0), scale=(1, 1, 1), only=None):
    """Transforms parts in place: scale around the origin, rotate around pivot, then move. only
    limits it to some groups.
    """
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
    """The lowest y of all parts. Half the height of an ellipsoid is |row 2 of R * r|."""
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
    """Renders the parts for one direction to the large RGBA canvas (numpy uint8, HxWx4)."""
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
        # normal of the ellipsoid: local gradient / r, turned back to world space
        normal = (local / p.r) @ inv
        normal /= np.linalg.norm(normal, axis=1, keepdims=True)
        tt[closer] = t[closer]
        ii[closer] = i
        nn[closer] = normal
    img = np.zeros((n, 4), np.uint8)
    depth = best_t.copy()
    owner = best_i.copy()
    _shade(img, best_i, best_n, parts, palettes)
    # Translucent parts, such as moth wings, are blended over the opaque pixel behind them.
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
    """Eyes: a white highlight in the top left corner of every connected patch that is large
    enough.
    """
    eyes = {i for i, p in enumerate(parts) if p.mat == 'eye'}
    for i in eyes:
        ys, xs = np.nonzero(owner == i)
        if len(ys) >= 3:
            k = np.lexsort((xs, ys))[0]
            img[ys[k], xs[k], :3] = (250, 250, 246)


def _inner_lines(img, depth, owner, parts, palettes):
    """Where parts of different groups meet with a clear difference in depth, darken the pixel
    behind, which outlines the part in front.
    """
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
    """Picks a frame size that is a multiple of step from the opaque area of all frames, with the
    feet at (fw/2, fh/2+4).
    """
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
    """rows[dir][frame] -> one PNG sheet with 8 rows of directions."""
    cols = len(rows[0])
    out = Image.new('RGBA', (fw * cols, fh * len(rows)), (0, 0, 0, 0))
    for r, frames in enumerate(rows):
        for c, f in enumerate(frames):
            out.paste(Image.fromarray(f, 'RGBA'), (c * fw, r * fh))
    return out
