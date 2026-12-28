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
# The narrow track on which the felled trees went out to the halt; nothing has run on this part for years.
RAIL = [(8.5, 7.3), (13, 7.2), (18, 7.1), (24, 7.1), (29, 6.6), (35, 6.2), (40, 6.4), (44, 6.9), (48.5, 7), (51.5, 8), (54, 9.7)]
STREAM = [(44, 1), (43.4, 5), (41.4, 9), (40, 13), (38.6, 17), (39.4, 21), (40.2, 25), (42.6, 29),
          (44, 33), (43.4, 37), (40.6, 40), (37.6, 43), (36.6, 47)]
POOL = (8.5, 36.5, 4.4, 3.1)
CUT_OFF = [(45, 30), (52, 33), (15, 39)]
ISLET = (8, 9)  # two rocks in the pool; without them the deep water draws a hard rectangle
HOLLOW = (30, 17.6, 6.4, 4.1)
CLEARING = (53.5, 13.4, 6.6, 5.0)
GLADES = [HOLLOW, CLEARING, (23.4, 14, 3, 1.4), (25.2, 9.4, 5.6, 3.1), (28.6, 11.6, 3.2, 1.7), (16.4, 6.2, 5.9, 2.9),
          (23, 6.6, 2.6, 1.4), (9, 12.6, 4.6, 3.8),
          (10, 24.4, 5.8, 5.2), (32, 27.4, 3.2, 2.4), (27.4, 29.6, 4, 2.4), (8.6, 36.5, 6.6, 5.2),
          (24.4, 34.6, 4.6, 4.2), (29.6, 39.6, 4.4, 2.9), (48.4, 33, 3.7, 5.4), (45, 42.6, 5.6, 2.7),
          (57, 23.6, 4.6, 3.4), (52.4, 28.6, 4, 2.4), (15, 30, 4, 2.4), (36, 28.6, 3, 2)]
# Cells that stories stand on; these and their neighbours stay open.
KEEP = [(30, 18), (8, 11), (7, 22), (32, 27), (38, 12), (48, 35), (43, 43), (24, 38), (30, 40), (20, 12),
        (24, 32), (52, 14), (48, 30), (34, 16), (27, 30), (29, 21), (43, 14), (35, 7), (28, 13), (36, 16)]
# The oldest trees: the middle of their roots. Pines keep one cell away.
ELDERS = [(34, 13), (5, 11)]
# Whole decks (first and last column, first and last row): no plank sticks out, none is missing.
DECKS = [(39, 41, 23, 25), (39, 42, 12, 13)]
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
    trod = [q for p in PATHS for q in curve(p)]+[q for q in curve(RAIL) if q[0] > 26]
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
    for x0, x1, y0, y1 in DECKS:
        for y in range(y0-1, y1+2):
            for x in range(x0-1, x1+2):
                if x0 <= x <= x1 and y0 <= y <= y1:
                    rows[y][x] = '+'
                elif rows[y][x] == '+':
                    rows[y][x] = '~'
    for x in ISLET:
        rows[36][x] = 'R'
    for x in (58, 59, 60, 61):  # the wood closes up to both stones of the gate
        rows[20][x] = rows[21][x] = rows[27][x] = rows[28][x] = 'T'
    # The lake reaches in from the west; the misty bridge comes over it and lands in column 6.
    for y, reach in zip(range(18, 32), (2, 3, 4, 5, 6, 6, 6, 6, 6, 6, 5, 4, 3, 2)):
        for x in range(reach):
            rows[y][x] = '+' if 23 <= y <= 25 else '~'
    for x in (6, 7, 8):
        rows[21][x] = '#'  # the railing flares out here
    for a, b in ELDERS:
        for x in range(a-1, a+2):
            rows[b][x] = '.'
            rows[b+1][x] = '.'
    for a, b in KEEP:
        for y in range(b-1, b+2):
            for x in range(a-1, a+2):
                if rows[y][x] in 'T~':
                    rows[y][x] = '.'
    rows[41][6] = rows[41][10] = '.'  # so that one can walk all around the pool
    # Single cells behind a thing that nobody can get to: trees, or the terrain would turn them into bare rock.
    for x, y in CUT_OFF:
        rows[y][x] = 'T'
    # Bushes where big things would hide the head of whoever stands behind them: the shelter, the old trees, the stones.
    for x, y in [(x, 4) for x in range(12, 21)]+[(6, 9), (7, 9), (8, 9), (6, 10), (7, 10), (35, 12), (36, 12), (37, 11), (58, 22), (58, 26)]:
        rows[y][x] = 'T'


def quiet(x, y):
    """No wild creatures at the bridge head, in the hollow and at the ditch, where scenes play."""
    return (x <= 14 and 19 <= y <= 28 or 24 <= x <= 36 and 13 <= y <= 22 or 4 <= x <= 13 and 9 <= y <= 14
            or 40 <= x <= 49 and 40 <= y <= 45 or 30 <= x <= 34 and 25 <= y <= 29 or x >= 54 and 20 <= y <= 27)


SOLID = {
    'fw_bellpost': [(0, 0)], 'fw_net': [(0, 0), (1, 0), (2, 0), (3, 0)], 'fw_jars': [(0, 0), (1, 0)],
    'fw_halt': [(x, 0) for x in range(5)], 'fw_lamp': [(0, 0)], 'fw_elder': [(-1, 0), (0, 0), (1, 0)],
    'fw_echo': [(0, 0), (1, 0)], 'fw_stump': [(0, 0)], 'fw_logs': [(0, 0), (1, 0), (2, 0)],
    'fw_nursery': [(x, 0) for x in range(5)], 'fw_gate': [(0, 0)], 'fw_glow': [(0, 0)], 'fw_reeds': [(0, 0)],
    'fw_hollowlog': [(-1, 0), (0, 0), (1, 0)], 'fw_nestlog': [(0, 0), (1, 0), (2, 0), (3, 0)], 'fw_nestend': [(0, 0), (1, 0)],
    'fw_truck': [(0, 0), (1, 0)], 'fw_boulder': [(0, 0)], 'fw_bench': [(0, 0), (1, 0)],
    'fw_foxstump': [(0, 0)],
}

SIZE = {'fog_cabin': 1}

PROPS = [
    # ---- The bell road and its lamps ----
    ('fw_bellpost', 15, 22), ('fw_bellpost', 23, 24), ('fw_bellpost', 35, 22), ('fw_bellpost', 49, 22),
    ('fw_lamp', 19, 22), ('fw_lamp', 33, 22), ('fw_lamp', 44, 22), ('fw_lamp', 47, 26), ('fw_lamp', 16, 13),
    # ---- Bridge head and the old woman's side ----
    ('fw_bridgelight', 6, 22), ('fw_bench', 9, 27), ('fw_boulder', 13, 28), ('fw_elder', 5, 11, 1), ('fw_stump', 11, 10), ('fw_fern', 10, 16), ('fw_fern', 7, 14, 1),
    # ---- Halt of the little train ----
    ('fw_halt', 16, 5), ('fw_lamp', 12, 6), ('fw_fern', 18, 9), ('fw_truck', 34, 6), ('fw_piles', 42, 7),
    # ---- Fog nets ----
    ('fw_net', 25, 8), ('fw_net', 22, 13, 1), ('fw_jars', 28, 10),
    # ---- The bridges over the stream ----
    ('fw_footrail', 39, 11), ('fw_footpost', 39, 13), ('fw_footrail', 39, 22, 1), ('fw_footpost', 39, 25, 1),
    # ---- The hollow: a nest between fallen trunks ----
    ('fw_nestlog', 28, 14), ('fw_nestend', 36, 16),
    ('fw_elder', 34, 13, 1), ('fw_stump', 24, 15), ('fw_stump', 25, 15), ('fw_fern', 23, 16, 1), ('fw_fern', 36, 17), ('fw_glow', 37, 17),
    ('fw_fern', 26, 21), ('fw_fern', 34, 20, 1),
    # ---- Clearing ----
    ('fw_logs', 55, 10), ('fw_nursery', 54, 15), ('fw_stump', 50, 10), ('fw_stump', 52, 17), ('fw_stump', 59, 13), ('fw_stump', 50, 15),

    # ---- Stone gate ----
    ('fw_gate', 59, 22), ('fw_gate', 59, 26, 1), ('fw_boulder', 54, 21, 1), ('fw_boulder', 55, 26),
    # ---- Lower shore and the ditch ----
    ('fw_foxstump', 32, 26),
    ('fw_reeds', 46, 30), ('fw_reeds', 46, 31, 1), ('fw_reeds', 46, 33), ('fw_reeds', 46, 36, 1), ('fw_reeds', 39, 26, 1),
    ('fw_boulder', 51, 33), ('fw_fern', 50, 31), ('fw_stake', 47, 41), ('fw_stump', 49, 44),
    # ---- Deep wood ----
    ('fw_hollowlog', 28, 38), ('fw_glow', 21, 36), ('fw_glow', 28, 35, 1), ('fw_glow', 33, 41), ('fw_glow', 32, 38, 1), ('fw_boulder', 27, 33), ('fw_fern', 25, 34),
    ('fw_fern', 22, 37, 1), ('fw_fern', 30, 36), ('fw_boulder', 17, 29, 1), ('fw_fern', 25, 29),
    # ---- Still pool ----
    ('fw_echo', 14, 35), ('fw_reeds', 2, 37), ('fw_reeds', 14, 39, 1), ('fw_fern', 9, 32, 1), ('fw_stump', 7, 40), ('fw_boulder', 10, 40),
]

# Where wood was cut: around the stumps, the pile of logs and the saplings (x, y, how far).
SAWN = [(50, 10, 2.2), (56, 11, 3), (52, 17, 2), (59, 13, 2), (50, 15, 2.2), (56, 15, 3)]
# Beds in the moss of the hollow: one for Weezing and small ones for its young (x, y, half width, half height).
BEDS = [(30, 17.5, 2.1, 1.15), (27.3, 16.6, .72, .46), (28.5, 15.5, .66, .42), (32.6, 15.9, .7, .45), (32.6, 18.6, .66, .42)]
# Shallow water on the roads, where the ruts are deepest.
PUDDLES = [(30.6, 24.5, 1.1, .34), (34.2, 23.5, .7, .24), (26, 25.4, .8, .27), (17.6, 24.6, .9, .3), (11.4, 23.9, .7, .24),
           (20.2, 17.4, .55, .3), (46.7, 14.6, .6, .3), (45.4, 24.7, .8, .26), (52.4, 23.6, .9, .28), (56.2, 24.7, .6, .22)]
# Violet mushrooms grow in rings and rows where it is dark: x, y, how far, how many.
SHROOMS = [(18, 35, 2.4, .9), (25.6, 32.4, 1.7, .8), (31, 41.4, 2.4, .9), (6.4, 13.4, 1.9, .8), (22.4, 19.4, 1.5, .7), (36, 28.4, 1.8, .7),
           (52, 28.6, 1.8, .6), (10, 33, 1.6, .5)]


def track(points):
    """The line of the rails, each point with its way from the start in pixels."""
    out, way = [], 0
    for a, b in zip([points[0], *curve(points)], curve(points)):
        way += hypot(b[0]-a[0], b[1]-a[1])*24
        out.append((*b, round(way, 1)))
    return out


DECALS = [
    *(('fw_road', 2, 2, 61, 45, curve(p)[::2]) for p, _ in ROADS), ('fw_floor', 2, 2, 61, 45), ('fw_hollow', 23, 13, 37, 22, HOLLOW), ('fw_beds', 25, 14, 35, 20, BEDS), ('fw_sawdust', 47, 8, 61, 18, SAWN),
    *(('fw_path', 2, 2, 61, 45, curve(p)[::2]) for p in PATHS), ('fw_platform', 16, 6, 20, 6),
    ('fw_puddles', 2, 2, 61, 45, PUDDLES), ('fw_shrooms', 2, 2, 61, 45, SHROOMS), ('fw_rails', 6, 4, 56, 12, track(RAIL)),
    ('fw_stones', 48, 21, 61, 26, 59), ('fw_mud', 44, 31, 51, 38, [(47.5, 34.5, 3.2)]), ('fw_mud', 39, 39, 51, 46, [(43, 42.5, 2.6), (47, 42.5, 3.2)]),
    ('fw_tracks', 40, 26, 53, 45, curve([(48.8, 42.2), (49.3, 40), (49.4, 37), (49.6, 33), (49.8, 29.6), (50.4, 26.8), (52.6, 25)])[::2]),
    ('fw_ditch', 38, 41, 49, 45, (39.2, 48.2, 43)),
]


def bell(n, x, y, turns):
    """One of the bells along the road; each has its own tone, and the fog opens round it."""
    return dict(id=f'fw_bell{n}', at=(x, y), wide=(-1, 1), do='try', verb='敲一下', name='雾铃', turns=turns,
                pair='两声叠在一起，雾一下子退出去好远。')


PLAY = [
    bell(0, 15, 23, ('当——。雾往后退了一圈。', '当——。湖那边慢了半拍，也响了一声。')),
    bell(1, 23, 25, ('叮——。这一只声音高一点。', '叮——。树上有谁抖了抖翅膀。')),
    bell(2, 35, 23, ('咚——。低低的，脚底都麻了一下。', '咚——。雾里露出了桥。')),
    bell(3, 49, 23, ('铛——。往东走的人，听的就是这一声。', '铛——。石门那边嗡嗡地应着。')),
    dict(id='fw_dew', at=(25, 9), wide=(-1, 2), do='try', verb='弹一下', name='雾网',
         turns=('哗。一网的水珠全掉进了水槽。', '网上又挂满了。雾在这儿走一趟，就留下一杯水。', '滴答，滴答，滴答。'),
         turns_rain=('雨和雾挂在同一张网上，分不出谁是谁。', '水槽满了，咕咚咕咚往罐子里跑。'),
         pair='你们一人弹一头，中间下了一场小雨。'),
    dict(id='fw_jar', at=(28, 11), wide=(0, 1), do='look', verb='看看', name='露水罐',
         lines=dict(day='满满一罐。水里有树，还有一张凑过来的脸。', night='罐子里睡着一小片月亮。', rain='罐口的水一圈一圈的，快要溢出来了。')),
    dict(id='fw_halt_bench', at=(18, 6), do='seat', verb='坐下', name='小站的长椅',
         seats=[(-12, -29, 'sit', 0, -14), (14, -29, 'sit', 0, -14)],
         lines=dict(day='站牌上的字被雾泡淡了。坐一会儿，听听铁轨有没有响。', night='只有这盏灯醒着。雾绕着它慢慢地转。',
                    rain='雨在屋顶上走来走去，一滴也没进来。')),
    dict(id='fw_shore', at=(9, 28), do='seat', verb='坐下', name='岸边的长椅',
         seats=[(0, -20, 'sit', 0, -14), (24, -20, 'sit', 0, -14)],
         lines=dict(day='看不见湖，听得见。水一下一下地拍着桥脚。', night='桥头的灯在雾里化开了，像四颗糖。', rain='雨落在湖上，沙沙的，很远。')),
    dict(id='fw_listen', at=(24, 16), do='seat', verb='坐下听听', name='老树桩', seats=[(0, -24, 'sit', 0, -14), (24, -24, 'sit', 0, -14)],
         lines=dict(day='闭上眼睛。有水，有叶子，还有谁在轻轻地呼气。', night='整片林子都放低了声音。', rain='雨先打在叶子上，过一会儿，才打在你身上。')),
    dict(id='fw_echo', at=(14, 36), wide=(0, 1), do='try', verb='喊一声', name='回声石',
         turns=('「喂——」……「喂——」', '「有人吗——」……「有人——」', '「晚饭吃什么——」……石头想了好久。'),
         pair='你们一起喊。回来的声音，听着像有四个人。'),
    dict(id='fw_plant', at=(56, 14), wide=(-2, 2), do='build', verb='种一棵', name='小树苗', top=5,
         steps=('第一棵站住了。土拍实一点。', '第二棵，根上还带着青苔。', '第三棵有点歪，扶一扶。', '第四棵。叶子上已经挂了一颗水珠。',
                '五棵都种好了。等它们长高，雾就有地方歇了。'),
         face=0, full='五棵小树都站得好好的。明天再来看。', full_rain='小树喝着雨，叶子一点一点的。'),
    dict(id='fw_logs', at=(56, 11), wide=(-1, 1), do='look', verb='看看', name='木头堆',
         lines=dict(day='切口还是新的，摸着有点黏。年轮多得数不过来。', night='木头堆黑黑的，闻起来还是一棵树。', rain='雨水顺着年轮，一圈一圈地流。')),
    dict(id='fw_mushroom', at=(21, 35), wide=(-1, 1), do='try', face=0, verb='碰一碰', name='夜光菇',
         turns=('它亮了一下，像被挠了痒痒。', '亮了。旁边那朵也跟着亮了。', '噗，冒出一小团亮粉。'), pair='你碰一下，我碰一下，两朵蘑菇聊起天来了。'),
    dict(id='fw_den', at=(26, 39), wide=(-1, 0), do='try', face=5, verb='碰碰铃铛', name='倒下的老树',
         turns=('叮。树洞里亮起两只眼睛，眨了一下，又没了。', '叮。里面窸窸窣窣的。一颗橡果滚了出来。', '叮。洞口多了一小片羽毛。是谢礼吗？'),
         turns_rain=('叮。两只眼睛往里挪了挪，给你让出一块干的地方。',), pair='你们一人碰一下。里面也小声地回了一下：叮。'),
    dict(id='fw_truck', at=(37, 6), wide=(0, 1), do='look', face=2, verb='看看', name='旧平板车',
         lines=dict(day='车板缝里还卡着树皮。以前木头坐着它去小站，现在它自己坐在草里。', night='铁轨在月光里亮了一小截，再往前，就是草了。', rain='雨在车板上积了一小洼，有片叶子在里面当船。')),
    dict(id='fw_stone', at=(57, 22), wide=(-1, 0), do='look', face=6, verb='看看', name='石门',
         lines=dict(day='石头上刻着一只手，掌心磨得发亮。过路的人都摸过它。', night='石门比天还黑一点，青苔凉凉的。', rain='雨水沿着石缝往下走，走得比人慢。')),
]
