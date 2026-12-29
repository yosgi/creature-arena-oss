"""The mist pines: a dry, bright wood of tall pines, planted in straight rows by the children of the old
school. One counts here, and hides: nine numbered posts lead up the road to the blue door, and the tenth
number is missing until the story ends.

Cells of the districts: school and yard (24..40, 11..23), counting road (27..37, 17..47), planted rows
(4..16, 5..21), old running track (7..19, 26..34), garden with the weather hut (39..45, 12..21), nursery
(44..55, 28..36), snow view (50..57, 20..28), maple corner (53..59, 5..12), behind the school
(25..38, 6..11), washing brook, way home (8..16, 36..42), end of the old road (50..57, 35..41),
nook (42..50, 2..4).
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


# Sandy roads: points, and half the width in cells.
ROADS = [
    ([(32, 18), (32, 21), (32.3, 25), (33.2, 28.6), (32.4, 32), (31.2, 35.4), (31.4, 38.6), (32, 41.4), (32, 47)], 1.25),
    ([(0, 24), (6, 24), (12, 24.2), (17, 25), (21, 24.6), (26, 24), (32, 24.6)], 1.25),
    ([(32, 25), (37, 25.8), (41.6, 25.6), (46, 24), (50, 24.4), (54, 25), (59, 24), (63, 24)], 1.25),
    ([(46.4, 24), (48, 21), (48.2, 18), (46.4, 15), (45, 12)], 1.1),      # to the old mine
    ([(48.2, 18), (51, 15), (54.4, 11.6), (59, 8), (63, 6)], 1.15),       # to the maples
]
# Trodden by feet; drawn as worn needles, never as road cells.
PATHS = [
    [(12.4, 23), (12, 20), (11.4, 16)],                                   # into the planted rows
    [(15.4, 17), (19, 17), (24, 17)],                                     # over the stepping stones
    [(14, 27), (13.6, 31), (13, 35), (10.6, 40)],                         # the way home from school
    [(32, 30.4), (28.4, 30.2)],                                           # to the washing place
    [(33.4, 33), (37, 32), (42, 32), (47, 32)],                                       # over the fallen trunk
    [(48, 25.6), (49.6, 29), (51, 32.6), (54, 37)],                       # through the nursery
    [(54, 36), (54, 40), (56, 40), (57.4, 37), (57.6, 33), (56, 29), (54.6, 26)],  # past the young tree
    [(56, 9.4), (55.4, 5), (52.4, 2.4), (49, 2.2)],                                  # to the nook
    [(39.4, 15), (37.8, 11), (34, 9)],                                    # round the back of the school
]
BROOK = [(19, 0), (18.2, 5), (19, 10), (20.4, 15), (20.2, 20), (20.6, 25), (22.4, 29.4), (25.2, 32.6), (24.8, 37),
         (22.4, 42), (20, 47)]
# Open ground: middle and half sizes; the corners are round, the rims uneven.
GLADES = [
    (32, 17, 8.6, 6.2), (31.6, 8.8, 6.8, 2.9), (10, 13, 6.6, 8.4), (13, 30, 6.6, 4.6), (42, 17, 3.6, 4.4),
    (50, 32.4, 6.2, 4.2), (53.6, 24, 4.2, 4.4), (56.4, 8.6, 3.6, 3.8), (46, 3, 4.4, 1.5), (31, 28, 5.4, 3.6),
    (37.6, 32.6, 2.6, 2.4), (12, 39, 4.6, 3.4), (53.6, 38, 3.8, 3.4), (32, 36.4, 5.4, 4.2),
]
# Where the children planted: every third cell of these columns and rows carries a pine.
PLANTED = (range(5, 16, 3), range(6, 21, 3))
CUT_OFF = [(15, 6), (4, 9)]  # single cells nobody can get to
LANE = {(11, 15), (11, 18), (5, 6), (14, 21), (5, 18), (11, 12)}  # left out: the path, the corners, the broad pine
# The nine numbers, from the southern way in up to the blue door. The tenth is on the old pine beside the yard.
POSTS = [(34, 39), (29, 37), (33, 35), (28, 34), (35, 31), (36, 28), (29, 23), (35, 23), (30, 19)]
# Cells that stories, posts and things stand on; these and their neighbours stay open.
KEEP = [(34, 21), (28, 17), (36, 18), (25, 17), (25, 14), (29, 27), (13, 27), (13, 29), (32, 30), (34, 25), (30, 24),
        (30, 22), (43, 20), (54, 22), (56, 10), (33, 9), (45, 13), (59, 9)]  # and wherever one stands to do something
WATER = [(26, 29), (27, 29), (26, 30), (27, 30), (28, 30), (26, 31), (27, 31)]  # the washing place, where one can fish as well
STONES = [(x, 17) for x in range(18, 24)]
DECK = (19, 22, 24, 26)  # first and last column, first and last row of the bridge
# Closed up: the tree of the windy path, what stands beside both young trees that can be cut, and the rows
# of trees that keep one from walking round a closed road or the fallen trunk.
WALLS = [(27, 21), (51, 1), (51, 3), (55, 41),
         *((55, y) for y in range(35, 40)),  # the row beyond the young tree: whoever does not cut it walks round
         *((x, y) for x in (41, 42, 43) for y in (29, 30, 31, 33, 34, 35)),
         *((x, y) for x in range(0, 6) for y in (21, 22, 26, 27)), *((x, y) for x in range(58, 64) for y in (21, 22, 26, 27))]


def within(x, y, glade):
    cx, cy, a, b = glade
    return abs((x-cx)/a)**2.6+abs((y-cy)/b)**2.6 < 1+.16*sin(x*1.7+y*2.3)


def joined(path):
    """The path as it is drawn: an end beside a road runs on into the road."""
    road = [q for points, _ in ROADS for q in curve(points)]
    out = list(path)
    for end, at in ((path[0], 0), (path[-1], len(path)+1)):
        near = min(road, key=lambda q: hypot(q[0]-end[0], q[1]-end[1]))
        if .2 < hypot(near[0]-end[0], near[1]-end[1]) < 2.8:
            out.insert(at, near)
    return out


def shape(rows, pave):
    roads = {}
    for points, half in ROADS:
        for i, (u, v) in enumerate(curve(points)):
            r = half*(1+.1*sin(i*.43))
            for y in range(int(v-2), int(v+3)):
                for x in range(int(u-2), int(u+3)):
                    if 2 <= x < WIDTH-2 and 2 <= y < HEIGHT-2 and hypot(x-u, y-v) < r:
                        roads[x, y] = True
    trod = [q for p in PATHS for q in curve(p)]
    water = curve(BROOK)
    for y in range(HEIGHT):
        for x in range(WIDTH):
            rim = min(x, y, WIDTH-1-x, HEIGHT-1-y) < 2
            free = not rim and (any(within(x, y, g) for g in GLADES) or any(hypot(x-u, y-v) < 1.05 for u, v in trod))
            rows[y][x] = 'T' if not free else ',' if sin(x*.8+y*.5)+sin(y*.9-x*.4) > 1.2 else '.'
            if min(hypot(x-u, y-v) for u, v in water) < 1.25:
                rows[y][x] = '~'
    for x, y in [*KEEP, *(p['at'] for p in PLAY), (52, 30), (54, 30), (45, 30)]:
        for v in range(y-1, y+2):
            for u in range(x-1, x+2):
                if rows[v][u] in 'T~':
                    rows[v][u] = '.'
    for x in PLANTED[0]:
        for y in PLANTED[1]:
            if (x, y) not in LANE:
                rows[y][x] = 'T'
    for x, y in WALLS+CUT_OFF:
        rows[y][x] = 'T'
    for x, y in WATER:
        rows[y][x] = '~'
    for x, y in STONES:
        rows[y][x] = '+' if rows[y][x] == '~' else '.'
    rows[2][51] = rows[40][55] = '.'  # where the young trees stand
    for x, y in roads:
        if rows[y][x] != '~':
            rows[y][x] = '='
    x0, x1, y0, y1 = DECK
    for y in range(y0-1, y1+2):
        for x in range(x0-1, x1+2):
            if x0 <= x <= x1 and y0 <= y <= y1:
                rows[y][x] = '+'


def quiet(x, y):
    """No wild creatures where the scenes play: the yard, the blue door and the washing place."""
    return 24 <= x <= 39 and 11 <= y <= 22


SOLID = {
    'mp_post': [(0, 0)], 'mp_count': [(0, 0)], 'mp_hide': [(0, 0)], 'mp_weather': [(0, 0), (1, 0)], 'mp_shed': [(0, 0), (1, 0)],
    'mp_cart': [(0, 0), (1, 0)], 'mp_jump': [(0, 0)], 'mp_firewood': [(0, 0), (1, 0)], 'mp_barrow': [(0, 0)], 'mp_tub': [(0, 0)],
    'mp_home': [(0, 0)], 'mp_pots': [(0, 0)], 'mp_shop': [(0, 0), (1, 0)], 'mp_basket': [(0, 0)], 'mp_sapling': [(0, 0)],
    'mp_den': [(0, 0), (1, 0)], 'mp_can': [(0, 0)], 'mp_nest': [(0, 0)],
}
PROPS = [
    ('fallen', 42, 32), *(('mp_post', x, y, n+1) for n, (x, y) in enumerate(POSTS)),
    ('mp_count', 25, 13), ('mp_nest', 38, 13),                                                    # the yard
    ('mp_firewood', 29, 8), ('mp_den', 32, 7), ('mp_barrow', 35, 9),                                                 # behind the school
    ('mp_hide', 11, 12), ('mp_nest', 8, 8),                                                       # the planted rows
    ('mp_weather', 42, 16), ('mp_shed', 41, 19), ('mp_cart', 40, 13),                             # the garden
    ('bench', 9, 33), ('mp_jump', 17, 28), ('mp_basket', 18, 31),                                 # the running track
    ('mp_shop', 36, 36),                                                                          # the counting road
    *(('mp_sapling', x, 29, 4 if x == 45 else 0) for x in (45, 46, 47)),                          # the nursery
    *(('mp_sapling', x, 34, 5 if x == 46 else 1) for x in (46, 48, 50)),
    *(('mp_sapling', x, 31, 6 if x == 53 else 2) for x in (53, 55)), ('mp_can', 50, 32), ('logstack', 53, 29),
    ('bench', 54, 21), ('mp_nest', 51, 23),                                                       # the snow view
    ('mp_tub', 54, 8), ('mp_home', 14, 38), ('mp_pots', 52, 39),
]

# Where the ground is grass instead of needles: middle and half sizes.
LAWNS = [(32, 18.6, 8.4, 4.8), (13, 30, 6.6, 4.4), (42, 17.6, 3.4, 4), (54, 21.8, 3.6, 2.3), (50, 32.6, 5.4, 3.6), (53.6, 38, 3, 2.4)]
# Drawn on the ground by the children: the lanes of the track, and a hopscotch before the yard.
TRACK = (8, 28, 18, 32)
DECALS = [
    ('mp_ford', 20, 17, 21, 18),
    ('mp_needles', 2, 2, 61, 45), ('mp_lawn', 2, 2, 61, 45, LAWNS),
    *(('mp_path', 2, 2, 61, 45, curve(joined(p))[::2]) for p in PATHS),
    ('mp_road', 2, 2, 61, 45, [curve(p)[::2] for p, _ in ROADS]),
    ('mp_track', *TRACK), ('mp_hop', 35, 18, 35, 21), ('mp_slabs', 51, 35, 54, 38),
]


def post(n, x, y):
    return dict(id=f'mp_post{n}', at=(x, y+1), do='count', n=n, verb='拍一下', name='数字木牌')


PLAY = [
    *(post(n+1, x, y) for n, (x, y) in enumerate(POSTS)),
    dict(id='mp_hide', at=(11, 13), wide=(-1, 1), do='seat', verb='躲起来', leave='出来', name='最粗的那棵松树',
         seats=[(-13, -31, 'sit', 0, -26), (13, -31, 'sit', 0, -26)],
         lines=dict(day='藏好了！……帽子露出来一点。没关系，没人看见。', night='树后面黑黑的，正好藏人。别出声。', rain='树又粗又高，雨也找不到你。')),
    dict(id='mp_rake', at=(7, 19), wide=(-1, 1), do='heap', verb='耙一下', name='松针堆', seats=[(-11, -27, 'sit', 0, 4), (13, -27, 'sit', 0, 4)],
         words=lambda minute: '哗啦！整个人陷进去了。松针扎扎的，香香的。'),
    dict(id='mp_line', at=(11, 30), do='try', face=6, verb='蹲下看看', name='起跑线',
         turns=('白线描过好多遍，最底下那层是蓝色的。', '线后面有两排小脚印，都把脚尖踩在线上。', '「各就各位——」谁也没喊，可你的脚自己站好了。'),
         pair='你们一起看着对面那条线。谁先笑，谁就输了。'),
    dict(id='mp_cones', at=(17, 32), wide=(-1, 1), do='try', face=5, verb='投一个', name='松果筐',
         turns=('松果画了一个弯，进了！', '又进了。筐子晃了一下。', '三个全进！筐子自己清空了，再来。'), pair='你一个，我一个，两颗松果在半空中碰了一下。'),
    dict(id='mp_track', at=(9, 34), wide=(0, 1), do='seat', verb='坐下', name='跑道边的长凳',
         seats=[(0, -42, 'sit', 0, -14), (24, -42, 'sit', 0, -14)],
         lines=dict(day='凳子上刻着一排名次。第一名，第一名，第一名……全是第一名。', night='跑道上只剩月亮在慢慢地走。', rain='雨点在跑道上赛跑，谁也没停。')),
    dict(id='mp_weather', at=(42, 17), wide=(0, 1), do='weather', verb='看看', name='百叶箱'),
    dict(id='mp_water', at=(48, 33), wide=(-1, 1), aim=(0, 1), do='sprinkle', face=0, verb='浇一浇', name='二年级种的小松树'),
    dict(id='mp_snow', at=(54, 22), wide=(0, 1), do='seat', verb='坐下', name='望雪坡的长凳',
         seats=[(0, -42, 'sit', 0, -14), (24, -42, 'sit', 0, -14)],
         lines=dict(day='树在这儿让开了一条缝。风从东边来，凉凉的，有雪的味道。', night='东边的天比别处亮一点。是雪在发光。', rain='这边下雨，那边的山上，大概正在下雪。')),
    dict(id='mp_home', at=(14, 39), do='look', verb='看看', name='放学木牌',
         lines=dict(day='一排矮矮的箭头，都指着草原。最低的那个，要蹲下来才看得见。', night='摸一摸，箭头还在。天黑了也不会走错。', rain='雨水顺着箭头，一滴一滴往家的方向流。')),
    dict(id='mp_leaf', at=(54, 9), wide=(-1, 1), do='try', verb='抓一把', name='枫叶桶',
         turns=('哗——红的黄的，落了一头。', '里面有一片大得能当帽子。', '最底下那片，还是绿的。它不着急。'), pair='你抓一把，我抓一把，两个人站在一小场雨里。'),
    dict(id='mp_listen', at=(33, 11), wide=(-1, 1), do='listen', verb='听一听', name='校舍的后窗'),
    dict(id='mp_shop', at=(36, 37), wide=(0, 1), do='try', verb='买一个', name='松果小卖部',
         turns=('松果，一片叶子一个。你放下一片叶子。', '橡子买三送一。那「一」是一颗小石头。', '罐子上写着「不要偷看」。里面写着「叫你别看」。'), pair='你当老板，我当客人。……换我当老板。'),
    dict(id='mp_firewood', at=(29, 9), wide=(0, 1), do='look', verb='看看', name='柴堆',
         lines=dict(day='劈得整整齐齐的。最上面那根画着一张笑脸。', night='柴堆里有谁翻了个身，又睡了。', rain='棚子底下，一根都没湿。')),
    dict(id='mp_den', at=(32, 8), wide=(0, 1), do='seat', verb='钻进去', leave='出来', name='树枝小屋',
         seats=[(0, -27, 'sit', 0, 4), (24, -27, 'sit', 0, 4)],
         lines=dict(day='门上写着「大人不许进」。里面刚好坐得下两个人。', night='谁留了一盏小灯。小屋里暖暖的，像还有人在等。',
                    rain='屋顶漏了一滴，又漏一滴。往中间挤一挤，就淋不着了。')),
    dict(id='mp_cart', at=(40, 14), wide=(0, 1), do='look', verb='看看', name='旧矿车',
         lines=dict(day='最后一车没装石头，装了土。花是自己来的。', night='花都合上了。车轮在月亮底下亮了一点点。', rain='车底有个洞，雨水漏得慢慢的，花正好喝。')),
    dict(id='mp_pots', at=(52, 40), do='look', verb='看看', name='旧花盆',
         lines=dict(day='古道的石板到这儿就断了。不知道是谁留了两盆花，等人回来。', night='白花在夜里比灯还好找。', rain='花盆底下躲着一只小虫子。你们假装没看见它。')),
]
