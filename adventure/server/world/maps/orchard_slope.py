"""Orchard Slope."""
from world.maps.common import rail

GROUND = [
    # Two neat blocks of fruit trees: clear the grass first, then plant in rows
    *[('.', y, 35, 46) for y in range(4, 14)],
    *[('T', y, x, x) for y in (4, 8, 12) for x in (37, 40, 43, 46)],
    *[('.', y, 5, 14) for y in range(30, 36)],
    *[('T', y, x, x) for y in (30, 34) for x in (6, 9, 12)],
    *[('.', y, 21, 27) for y in range(8, 12)],
]

PROPS = [
    ('ladder', 41, 8), ('ladder', 10, 30), ('basket', 38, 5), ('basket', 44, 9),
    ('basket', 45, 12), ('basket', 8, 35), ('basket', 13, 31),
    ('stall', 37, 20), ('scarecrow', 24, 10),
    ('pumpkin', 21, 8, 0), ('pumpkin', 27, 9, 1), ('pumpkin', 22, 11, 2),
    ('pumpkin', 26, 11, 0),
    ('tub', 53, 33), ('barrels', 56, 31), ('cart', 58, 34),
    *rail(44, 20), ('lowrail', 23, 16),
    ('hive', 37, 41, 0), ('hive', 39, 41, 1), ('hive', 41, 41, 2), ('cart', 40, 31),
    ('basket', 38, 32),
    ('bench', 55, 12),
]

DECALS = [
    ('furrows', 21, 8, 27, 11), ('windfall', 35, 4, 47, 13), ('windfall', 5, 30, 14, 35),
    ('daisies', 34, 40, 45, 44),
    ('daisies', 51, 5, 60, 18), ('straw', 51, 31, 60, 36), ('windfall', 34, 28, 45, 37),
    ('daisies', 18, 28, 29, 41),
]

PLAY = [
    dict(id='orch_stall', at=(38, 21), do='treat', verb='拿一个', name='自取果摊'),
    dict(id='orch_tub', at=(53, 34), do='seat', verb='踩一踩', name='果酱大桶',
         seats=[(0, -28, 'stomp', 0, -14), (24, -28, 'stomp', 0, -14)]),
    dict(id='orch_crow', at=(24, 11), do='look', verb='扶一扶', name='稻草人'),
    dict(id='orch_bench', at=(55, 13), do='seat', verb='坐下', name='坡顶长椅',
         seats=[(1, -26, 'sit', 0, -14), (23, -26, 'sit', 0, -14)]),
]
