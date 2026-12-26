"""The misty woods: a wood one finds the way through by ear. People of the harbour used to live on
its fog: nets comb the water out of it, jars catch the dew and bell posts lead along the road. Now
trees are felled and a ditch is dug, and the fog runs out.

Cells of the districts: bridge head (0..13, 19..27), the old woman's side (4..17, 9..17), halt of the
little train (10..20, 3..8), fog nets (21..28, 6..12), hollow (23..37, 13..22), clearing
(47..60, 8..19), stone gate (54..61, 20..27), lower shore (44..53, 28..38), ditch (36..50, 40..45),
deep wood (16..34, 32..44), still pool (4..14, 31..42).
"""
from math import hypot, sin

from world.zones import HEIGHT, WIDTH


def curve(points):
    """A smooth line through points, sampled about three times per cell."""
    p, out = [points[0], *points, points[-1]], []
    for a, b, c, d in zip(p, p[1:], p[2:], p[3:]):
        n = max(2, round(hypot(c[0]-b[0], c[1]-b[1])*3))
        for i in range(n):
            t = i/n
            out.append(tuple(round((2*v+(w-u)*t+(2*u-5*v+4*w-x)*t*t+(3*v-u-3*w+x)*t**3)/2, 2)
                             for u, v, w, x in zip(a, b, c, d)))
    return [*out, tuple(points[-1])]


# The bell road and its branches: points, and half the width in cells.
ROADS = [
    ([(2, 24), (7, 24), (12, 23.4), (17, 25), (22, 26), (27, 24.6), (32, 24), (36, 24)], 1.35),
    ([(36, 24), (41, 24), (45, 25), (49, 23.4), (54, 23), (59, 24), (62, 24)], 1.3),
    ([(41, 23.6), (44, 20), (46, 16), (46.6, 11), (48, 7), (48, 3)], 1.05),  # north, to the town wall
    ([(14, 7), (15, 10), (18.5, 13.5), (20.5, 18), (20.5, 22), (21, 26)], 1.05),  # from the halt
]
# Trodden, not built: drawn as worn grass, never as road cells.
PATHS = [
    [(11, 22.5), (9.5, 19), (9, 15), (8.4, 12)],                 # one pair of feet and four paws
    [(20.5, 16), (24, 17), (28, 18.6)],                          # into the hollow
    [(32, 23), (31.6, 21), (30.4, 19.6)],
    [(19, 13.5), (22, 11.6), (26, 10.6)],                        # to the nets
    [(34, 14), (36.4, 12.6), (39, 12.2), (43, 12.4), (46, 12.6)],  # over the footbridge
    [(48, 13), (51, 13.4), (55, 13)],
    [(24, 26.5), (24, 30), (23, 34), (24, 37), (28, 39.4)],      # down into the deep wood
    [(22, 33), (17, 35), (13, 36)],                              # to the still pool
    [(49, 36), (52, 37.4), (55, 38)],                            # to the young tree that can be cut
    [(47, 25.6), (48.6, 29), (48, 34), (47, 39), (45, 42)],      # along the lower shore
]
STREAM = [(44, 1), (43.4, 5), (41.4, 9), (40, 13), (38.6, 17), (39.4, 21), (40.2, 25), (42.6, 29),
          (44, 33), (43.4, 37), (40.6, 40), (37.6, 43), (36.6, 47)]
POOL = (8.5, 36.5, 4.4, 3.1)
HOLLOW = (30, 17.6, 6.4, 4.1)
CLEARING = (53.5, 13.4, 6.6, 5.0)
GLADES = [HOLLOW, CLEARING, (24.4, 9.2, 4.3, 2.9), (15.2, 6.2, 4.7, 2.6), (9, 12.6, 4.6, 3.8),
          (10, 24, 5.4, 4.2), (32, 27.4, 3.2, 2.4), (27.4, 29.6, 4, 2.4), (8.6, 36.5, 6.6, 5.2),
          (24.4, 34.6, 4.6, 4.2), (29.6, 39.6, 4.4, 2.9), (48.4, 33, 3.7, 5.4), (45, 42.6, 5.6, 2.7),
          (57, 23.6, 4.6, 3.4), (52.4, 28.6, 4, 2.4), (15, 30, 4, 2.4), (36, 28.6, 3, 2)]
# Cells that stories stand on; these and their neighbours stay open.
KEEP = [(30, 18), (8, 11), (7, 22), (32, 27), (38, 12), (48, 35), (43, 43), (24, 38), (30, 40), (20, 12),
        (24, 32), (52, 14), (48, 30), (34, 16), (27, 30)]
CROSSINGS = [(12, 36, 43, True), (13, 36, 43, True), (34, 41, 46, False)]  # row, columns, planks


def within(x, y, oval, wobble=0):
    cx, cy, a, b = oval
    return ((x-cx)/a)**2+((y-cy)/b)**2 < 1+wobble*sin(x*1.7+y*2.3)


def shape(rows, pave):
    wide = {}
    for points, half in ROADS:
        for i, (u, v) in enumerate(curve(points)):
            r = half*(1+.12*sin(i*.47))
            for y in range(int(v-2), int(v+3)):
                for x in range(int(u-2), int(u+3)):
                    if 2 <= x < WIDTH-2 and 2 <= y < HEIGHT-2 and hypot(x-u, y-v) < r:
                        wide[x, y] = '='
    trod = [q for p in PATHS for q in curve(p)]
    water = curve(STREAM)
    for y in range(HEIGHT):
        for x in range(WIDTH):
            edge = min(x, y, WIDTH-1-x, HEIGHT-1-y) < 2
            free = any(within(x, y, g, .22) for g in GLADES) or any(hypot(x-u, y-v) < 1.25 for u, v in trod)
            free = free or any(hypot(x-u, y-v) < 1.2 for (u, v) in wide)
            rows[y][x] = 'T' if edge or not free else ',' if sin(x*.9+y*.4)+sin(y*1.1-x*.3) > 1.15 else '.'
            if not edge and min(hypot(x-u, y-v) for u, v in water) < 1.45+.3*sin(y*.7):
                rows[y][x] = '~'
            if within(x, y, POOL, .08):
                rows[y][x] = '~'
    for (x, y), kind in wide.items():
        rows[y][x] = '+' if rows[y][x] == '~' else kind
    for y, x0, x1, planks in CROSSINGS:
        for x in range(x0, x1+1):
            if rows[y][x] == '~':
                rows[y][x] = '+'
            elif rows[y][x] == 'T':
                rows[y][x] = '.'
    # The lake reaches in from the west; the misty bridge comes over it and lands in column 6.
    for y, reach in zip(range(18, 32), (2, 3, 4, 5, 6, 6, 6, 6, 6, 6, 5, 4, 3, 2)):
        for x in range(reach):
            rows[y][x] = '+' if 23 <= y <= 25 else '~'
    for x in (6, 7, 8):
        rows[21][x] = '#'  # the railing flares out here
    for a, b in KEEP:
        for y in range(b-1, b+2):
            for x in range(a-1, a+2):
                if rows[y][x] in 'T~':
                    rows[y][x] = '.'


def quiet(x, y):
    """No wild creatures at the bridge head, in the hollow and at the ditch, where scenes play."""
    return (x <= 14 and 19 <= y <= 28 or 24 <= x <= 36 and 13 <= y <= 22 or 4 <= x <= 13 and 9 <= y <= 14
            or 40 <= x <= 49 and 40 <= y <= 45 or 30 <= x <= 34 and 25 <= y <= 29 or x >= 54 and 20 <= y <= 27)
