"""White Sand."""

GROUND = [
    # A lagoon in the palm grove
    ('~', 7, 15, 18), ('~', 8, 14, 20), ('~', 9, 14, 20), ('~', 10, 14, 19), ('~', 11, 16, 18),
    # Clear some beach grass around the bench and the sand castle
    ('.', 33, 22, 25), ('.', 34, 24, 26),
]

PROPS = [
    ('palm', 13, 8, 0), ('palm', 21, 7, 1), ('palm', 16, 6, 2), ('palm', 13, 12, 1),
    ('palm', 19, 12, 0), ('palm', 12, 10, 2),
    ('hammock', 22, 10),
    ('hut', 39, 10, 0), ('hut', 42, 10, 1), ('hut', 45, 10, 2),
    ('clam', 50, 5),
    ('umbrella', 14, 30, 0), ('umbrella', 21, 30, 1), ('umbrella', 27, 31, 2),
    ('loungers', 19, 31), ('cooler', 24, 30),
    ('castle', 29, 34), ('lookout', 36, 31), ('driftseat', 9, 33),
    ('palm', 39, 31, 0), ('palm', 47, 30, 2), ('palm', 57, 28, 1), ('palm', 24, 19, 2),
]

DECALS = [
    ('ripples', 24, 3, 28, 9), ('ripples', 44, 3, 53, 9), ('ripples', 9, 14, 19, 20),
    ('ripples', 34, 14, 47, 20),
    ('poolrim', 13, 6, 21, 12, 2), ('ripples', 5, 28, 14, 32), ('ripples', 50, 29, 60, 34),
    ('tideline', 2, 30, 61, 40),
    ('planks', 40, 11, 47, 12), ('planks', 43, 13, 43, 21), ('planks', 43, 28, 43, 32),
    ('towel', 15, 31, 15, 31, 0), ('towel', 28, 32, 28, 32, 1), ('towel', 22, 32, 22, 32, 2),
    ('moat', 28, 33, 30, 35),
]

PLAY = [
    dict(id='sand_castle', at=(29, 35), do='build', verb='堆一堆', name='沙堡', top=5),
    dict(id='sand_loungers', at=(20, 32), do='seat', verb='躺下', name='沙滩躺椅',
         seats=[(-24, -20, 'recline', 0, -14), (0, -20, 'recline', 0, -14)]),
    dict(id='sand_hammock', at=(24, 11), do='seat', verb='躺下', name='吊床',
         seats=[(-12, -29, 'lie', 0, -14)]*2,
         pair=[(-25, -27, 'sit', 0, -14), (1, -27, 'sit', 0, -14)]),
    dict(id='sand_lookout', at=(36, 32), do='seat', verb='爬上去', name='瞭望椅',
         seats=[(-12, -63, 'sit', 0, -14), (12, -63, 'sit', 0, -14)]),
    dict(id='sand_clam', at=(51, 6), do='look', verb='听一听', name='大贝壳'),
    dict(id='sand_drift', at=(10, 34), do='seat', verb='坐下', name='漂来的木头',
         seats=[(-24, -28, 'sit', 0, -14), (2, -28, 'sit', 0, -14)]),
]
