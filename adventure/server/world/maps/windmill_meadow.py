"""Windmill Meadow."""
from world.maps.common import rail

GROUND = [
    *[('.', y, 6, 21) for y in range(27, 31)],
    # The tadpoles' pond
    ('~', 37, 9, 12), ('~', 38, 8, 13), ('~', 39, 8, 14), ('~', 40, 9, 12),
]

PROPS = [
    ('oak', 21, 18), ('windsock', 15, 12),
    *[('pinwheel', x, y, n % 4) for n, (x, y) in enumerate(
        [(28, 32), (34, 33), (28, 35), (34, 39), (28, 39), (34, 41), (27, 30), (38, 23),
         (28, 19), (34, 13), (28, 13), (28, 8)])],
    ('hayroll', 53, 37), ('hayroll', 57, 40), ('hayroll', 52, 43), ('hayroll', 59, 44),
    ('haystack', 56, 34),
    ('picnic', 39, 11), ('windpine', 7, 36), ('windpine', 57, 8),
    ('lowrail', 50, 19), *rail(12, 18), ('fallen', 22, 37),
]

DECALS = [
    *[('tulips', 6, 27 + n, 12, 27 + n, n) for n in range(4)],
    *[('tulips', 14, 27 + n, 21, 27 + n, n + 1) for n in range(4)],
    ('petals', 16, 15, 27, 20), ('straw', 50, 33, 61, 45), ('poolrim', 6, 35, 16, 42),
    ('flowers', 4, 34, 18, 44), ('daisies', 50, 3, 61, 17), ('daisies', 34, 9, 43, 14),
    ('daisies', 8, 3, 20, 13),
]

PLAY = [
    dict(id='mead_swing', at=(22, 19), do='seat', verb='荡秋千', name='大橡树',
         seats=[(-58, -37, 'swing', 0, 8), (34, -37, 'swing', 0, 8)]),
    dict(id='mead_hay', at=(56, 35), do='seat', verb='爬上去', name='干草堆',
         seats=[(-1, -50, 'sit', 0, -14), (24, -50, 'sit', 0, -14)]),
    dict(id='mead_picnic', at=(39, 12), do='seat', verb='坐下', name='野餐垫',
         seats=[(-9, -24, 'sit', 0, -10), (36, -24, 'sit', 0, -10)]),
]
