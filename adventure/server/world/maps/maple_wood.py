"""Maple Wood."""

GROUND = [
    *[('.', y, 36, 41) for y in range(5, 10)],
    # The logging camp. Rows 29 and 30 are the railway, so it sits to the south
    ('.', 36, 22, 26), ('.', 37, 19, 26), ('.', 38, 21, 25),
]

PROPS = [
    ('bigmaple', 27, 25), ('fallen', 22, 12), ('fallen', 50, 19),
    *[('leafpile', x, y, n % 3) for n, (x, y) in enumerate(
        [(25, 25), (20, 20), (11, 20), (38, 32), (16, 43), (34, 25), (22, 17), (41, 32),
         (57, 27), (21, 41)])],
    ('logstack', 18, 35), ('logstack', 17, 38), ('chopping', 20, 38), ('campfire', 24, 36),
    ('logseat', 23, 37), ('logseat', 25, 37),
    ('pavilion', 36, 8), ('lantern', 27, 18), ('lantern', 34, 15), ('lantern', 28, 10),
    ('lantern', 34, 10), ('lantern', 43, 12),
]

DECALS = [
    ('leafcarpet', 21, 19, 34, 30), ('leafcarpet', 4, 17, 16, 23),
    ('leafcarpet', 36, 19, 41, 24), ('leafcarpet', 14, 38, 24, 45),
    ('straw', 16, 35, 28, 40), ('steps', 37, 9, 39, 12),
]

PLAY = [
    dict(id='maple_fire', at=(24, 37), do='seat', verb='烤一烤', name='火堆和红薯',
         seats=[(-24, 1, 'sit', 6, 10), (24, 1, 'sit', 2, 10)]),
    dict(id='maple_ring', at=(27, 26), do='seat', verb='坐下', name='大枫树',
         seats=[(-1, -22, 'sit', 0, -1), (25, -22, 'sit', 0, -1)]),
    dict(id='maple_tea', at=(38, 8), do='seat', verb='坐下', name='茶亭',
         seats=[(-23, -10, 'sit', 6, -2), (23, -10, 'sit', 2, -2)]),
]
