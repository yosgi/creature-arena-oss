"""Moonview Cave."""

GROUND = [
    # Water like a mirror
    ('~', 6, 7, 9), ('~', 7, 6, 10), ('~', 8, 6, 10), ('~', 9, 7, 9),
    ('.', 5, 7, 9), ('.', 6, 5, 6), ('.', 6, 10, 11), ('.', 8, 5, 5), ('.', 8, 11, 11),
    ('.', 9, 6, 6), ('.', 9, 10, 10), ('.', 10, 5, 11), ('.', 7, 4, 5), ('.', 7, 11, 12),
    ('.', 8, 4, 4), ('.', 9, 4, 5), ('.', 9, 11, 12),
]

PROPS = [
    ('bigcrystal', 28, 19, 0), ('bigcrystal', 5, 5, 1), ('crystal', 12, 7, 0),
    ('crystal', 4, 10, 1), ('crystal', 11, 11, 2),
    *[('chime', 38 + 2 * n, y, n) for n, y in enumerate((10, 9, 8, 9, 10))],
    ('minecart', 17, 20), ('crystal', 31, 19, 1), ('crystal', 24, 22, 2),
    ('stalagmite', 45, 36, 0), ('stalagmite', 58, 35, 1), ('stalagmite', 47, 38, 1),
    ('stalagmite', 8, 35, 0), ('stalagmite', 13, 36, 1),
    ('bench', 52, 36),
]

DECALS = [
    ('rails', 9, 20, 23, 20), ('glowmoss', 44, 33, 60, 38), ('glowmoss', 3, 5, 13, 11),
    ('glowmoss', 34, 8, 48, 11), ('sunpatch', 50, 34, 55, 38),
    ('glowmoss', 2, 31, 14, 37), ('glowmoss', 26, 17, 31, 24), ('poolrim', 5, 5, 11, 10, 1),
]

PLAY = [
    dict(id='cave_chime', at=(42, 9), do='ring', verb='敲一敲', name='会唱歌的水晶', top=5),
    dict(id='cave_pool', at=(8, 10), do='look', verb='照一照', name='镜子池'),
    dict(id='cave_bench', at=(52, 37), do='seat', verb='坐下', name='天光下的长椅',
         seats=[(1, -26, 'sit', 0, -14), (23, -26, 'sit', 0, -14)]),
]
