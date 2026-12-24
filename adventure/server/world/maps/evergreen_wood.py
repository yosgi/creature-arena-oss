"""Evergreen Wood."""

GROUND = [
    # Trodden grass around the fallen log; nothing grows inside the mushroom ring either
    *[('.', y, 34, 45) for y in (8, 9, 10, 11)],
    ('.', 6, 7, 10), ('.', 7, 6, 11), ('.', 8, 6, 11), ('.', 9, 6, 11), ('.', 10, 7, 10),
]

PROPS = [
    ('biglog', 36, 11), ('fallen', 51, 12), ('fallen', 8, 34),
    ('mushroom', 6, 6, 0), ('mushroom', 11, 6, 1), ('mushroom', 5, 9, 2),
    ('mushroom', 12, 9, 0), ('mushroom', 7, 11, 1), ('mushroom', 10, 11, 2),
    ('feeder', 28, 19), ('stump', 13, 31), ('treehouse', 57, 40),
    ('mushroom', 38, 6, 1), ('mushroom', 24, 23, 0), ('mushroom', 44, 43, 2),
]

DECALS = [
    ('fairyring', 6, 6, 11, 10), ('ferns', 24, 14, 33, 21), ('ferns', 2, 38, 20, 45),
    ('ferns', 44, 37, 61, 45), ('ferns', 12, 27, 20, 33),
    ('ferns', 33, 12, 47, 21), ('needles', 34, 9, 45, 10),
]

PLAY = [
    dict(id='ever_feed', at=(28, 20), do='feed', verb='撒一把', name='鸟食台'),
    dict(id='ever_stump', at=(13, 32), do='seat', verb='坐下', name='大树桩',
         seats=[(0, -32, 'sit', 0, -14), (24, -32, 'sit', 0, -14)]),
    dict(id='ever_tree', at=(57, 41), do='seat', verb='爬上去', name='观鸟树屋',
         seats=[(-14, -80, 'high', 0, -14), (38, -80, 'high', 0, -14)]),
]
