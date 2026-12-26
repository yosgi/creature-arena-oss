"""Starfall Lake: a wide, quiet mountain lake so still that the stars fall into it, crossed by a long
boardwalk that takes corners. Everybody who lives here waits for something.

The whole ground is one drawing. Its letters say both what a cell is (LAND) and how it looks
(web/maps/starfall_lake_ground.js reads the same drawing).
"""

# d path of earth and needles, s pebbles, m wet ground, g flagstones of the star terrace, S steps, K rock ledge,
# b boardwalk, B footbridge, v brook, w weir, r tall reeds, o stepping stones, i island and j islet (water here;
# regions.py and seas.py put the land there, which cannot be reached on foot), x and e the road and the bridge beyond
# the cell that leaves the map.
GROUND_PLAN = '''
TTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT
TTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT
TTTTTT....TTT...TTTTTTTTTTTTTTTddd..TTTTTTTTTTTTTTvv...TTTTT.TTT
TTTTTT.......K.TTTTTTTT.TTTTTT.ddd...TTTT....TTTT.vv...TTTTT..TT
TTTTTT.......K..TTTTTT...TTTT..ddd.........,,,,,,,vv..TTTTTTT.TT
TT......gggg.K........ddd......ddd...........,,,..vv.TTTTTTTTTTT
TT......gggg.K....ddddddddddddddddddddddddd.......vv..TTTTTTT.TT
TT......gggg.K..ddddddssssssssssddsssssssdddddddddBB...TTTTT..TT
TT...ggggggg.Kddds.ssss~~~~~~~~~~~~~~~~~~~~~sssdddBBdd...T....TT
TTT.gggggggg.Kddssss~~~~~~~~~~~~~~~~~~~~~~~~~~~ssdvv.........TTT
TTT..ggggggg.Kddss~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~svvdd.......TTT
TT.....gg....Kddss~~~~~~~~~~~~~iii~~~~~~~~~~~~~~~~vvsdd..TTTTTTT
TTTKKKKSSKKK.dds~~~~~~~~~~~~~iiiiii~~~~~~~~~~~~~~~~~ssd.......TT
TTTKKKKSSKK.dds~~~~~~~~~~~~~iiiiiiii~~~~~~~~~~~~~~~~~sddTTTTTTTT
TT........ddds~~~~~~~~~~~~~~iiiiiiii~~~~~~~~~~~~~~~~~sddTTTTTTTT
TT.,,,.ddddds~~~~~~~~~~~~~~~~iiiiii~~~~~~~~~~jjj~~~~~~sddTTTT.TT
TT.,,,.dddds~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~jjj~~~~~~sddTTTT.TT
TT.,,,.ddds~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~sddTTT..TT
TT.....ddds~~~~~~~~~~~~~~~~~~~~~bb~~~~~~~~~~~~~~~~~~~~~dd.....~~
TT.....dds~~~~~~~~~~~~~~~~~~~~~~bb~~~~~~~~~~~~~~~~~~~~~dd..s.~~~
TT..d..ddd~~~~~~~~~~~~~~~~~~~~~~bb~~~~~~~~~~~~~~~~~~~~~dd.ss~~~~
TT..d...dd~~~~~~~~~~~~~~~~~~~bbbbbbbbbbbbbbbbbb~~~~~~~~ddss~~~~~
TT..d...dd~~~~~~~~~~~~~~~~bbbbbbbbbbbbbbbbbbbbb~~~~~~~~dds~~~~~~
xxdddddddbbbbbbbbbbbbb~~~~bbbbbbbbbbbbbbbbbbbbb~~~~~~~~dbbbbbbee
xxdddddddbbbbbbbbbbbbb~~~~~~bbbbbbbbb~~~~~~~bbbbbbbbbbbbbbbbbbee
xxdddddddbbbbbbbbbbbbb~~~~~~bbbbbbbbb~~~~~~~bbbbbbbbbbbbbbbbbbee
TT.....ddm~~~~~~~~~bbbbbbbbbbbbbbbbbb~~~~~~~bbbbbbbbbbbbd~~~~~~~
TTmmmm.ddm~~~~~~~~~bbbbbbbbbbbbbbbbbb~~~~~~~~~~~~~~~~~sdds~~~~~~
TTmmmmmddmm~~~~~~~~bbbbbbbbbbbbbbbbbb~~~~~~~~~~~~~~~~~sddss~~~~~
TTmmmmmddmmm~~~~~~~~~~~~~~~~~~~~~~~~bb~~~~~~~~~~~~~~~ssdd.ss~~~~
TTmmmmmddmmm~~~~~~~~~~~~~~~~~~~~~~~~bb~~~~~~~~~~~~~~ssddd..s.~~~
TTmmmmmddmmms~~~~~~~~~~~~~~~~~~~~~~~bb~~~~~~~~~~~~sssddd...T..~~
TTT....ddd..ss~~~~~~sssss~~~~~ssrrrsbb~~~wwssssssss.ddd..TTTTTTT
TTT.....ddd.s~~bbb~~s..ss~~~~~ssrrr.bbsssvv.......dddd...TTTTTTT
TTT......ddds~~bbb~~s...s~~~~~sddddd.....vv..dddddddd....TTTTTTT
TTT.......ddd~~bbb~~sdddsKKKKKdddddddddddBBddddddddd.....TTTTTTT
TT.........ddd~bbb~~.ddddddddddddddddddddBBdddddTTTTTTTT...TTTTT
TT..........dd.dddddd...dddddddddd...,,,.vv...dTT.......,,,.TTTT
TT..........dddddddddddddddddd..dd..TTT,.vv..~o~~......,,,,,TTTT
TT...T..,,,,,dd.ddddddddd.......dd.TTTTT.vv.~~o~~~......,,T..TTT
TT.TTTTT,,,,,,,....,,,,,,,T....ddd.TTTTT.vv.~~o~~~d...d.TTTTT.TT
TTTTTTTTT,,,,,,,....,,,,TTTTT..ddd.TTTTT.vv.~~o~~~d...d.TTTTT.TT
TTTTTTTTT,,,,,,........TTTTTTT.ddd.TTTTT.vv..~o~~ddddddTTTTTTTTT
TTTTTTTTTTTT,..........TTTTTTT.dddTTTTTT.vv...ddd.......TTTTT.TT
TTTTTTTTTTTTTT..........TTTTT..dddTTTTT..vv.TT....,,,,,TTTTTT.TT
TTTTTTTTTTTTTTT.....TTTTTTT...TdddTTTTT..vvTTTTT..,,,,TTTTTTTTTT
TTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTvvTTTTTTTTTTTTTTTTTTTTT
TTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT
'''.split()
LAND = dict(d='=', s='.', m='.', g='=', S='=', K='#', b='+', B='=', v='~', w='#', r='#', o='+', i='~', j='~', x='#', e='#')


def shape(rows, pave):
    paved = {cell for kind, x, y, *_ in PROPS for cell in footprint(kind, x, y)}
    for y, line in enumerate(GROUND_PLAN):
        for x, letter in enumerate(line):
            kind = LAND.get(letter, letter)
            # Things stand on open ground only, so clear the paving under them; it is still drawn.
            rows[y][x] = '.' if kind in '=+' and (x, y) in paved else kind


def footprint(kind, x, y):
    from world.map_detail import SOLID as shared
    return [(x+dx, y+dy) for dx, dy in {**shared, **SOLID}.get(kind, ())]


def quiet(x, y):
    """No wild creature near the houses, on the terrace or where the story plays; the shores, the wood and the
    meadow in the south west are theirs."""
    return x <= 12 and 12 <= y <= 31 or 20 <= x <= 40 and 31 <= y <= 38 or 44 <= x <= 58 and 36 <= y <= 43


def row_of(n):
    return [(k, 0) for k in range(n)]


SIZE = {}
SOLID = {
    'sl_hut': [(x, y) for y in (-2, -1, 0) for x in range(-2, 3)],
    'sl_halves': [(x, y) for y in (-2, -1, 0) for x in range(-2, 3)],
    'sl_star': [(x, y) for y in (-1, 0) for x in (-1, 0, 1)],
    'sl_lamp': row_of(1), 'sl_scope': row_of(1), 'sl_bench': row_of(2), 'sl_rack': row_of(3), 'sl_bottles': row_of(1),
    'sl_shelf': row_of(3), 'sl_rock': row_of(1),
}


def rail(y, first, last, floats=()):
    """The rail on the lee side of the boardwalk; the open side looks out over the lake."""
    return [('sl_rail', x, y, 2 if x == last else 1 if x in floats else 0) for x in range(first, last+1)]


PROPS = [
    # Auntie Sedge's hut, the house the two brothers have divided, the star hut on the hill
    ('sl_hut', 4, 19), ('sl_halves', 52, 39), ('sl_star', 9, 4),
    # The boardwalk: rails in the south only, a lamp at every corner. None where the story plays or somebody fishes.
    *rail(25, 10, 18, (12, 16)), *rail(28, 20, 35, (24, 31)), *rail(23, 39, 40), *rail(23, 42, 42),
    *rail(26, 47, 54, (50,)), *rail(25, 56, 61, (58,)), ('sl_notch', 41, 23),
    ('sl_lamp', 19, 28), ('sl_lamp', 29, 21, 1), ('sl_lamp', 36, 21), ('sl_lamp', 46, 21, 1), ('sl_lamp', 56, 27),
    ('sl_lamp', 7, 22, 1), ('sl_lamp', 38, 34), ('sl_lamp', 10, 37, 1),
    ('sl_roof', 34, 22),
    # Reeds where the ground says so, sedge around them.
    *[('sl_reeds', x, y, (x+y) % 3) for x in (32, 33, 34) for y in (32, 33)],
    ('sl_sedge', 3, 26, 0), ('sl_sedge', 5, 27, 1), ('sl_sedge', 9, 30, 2), ('sl_sedge', 10, 31, 0), ('sl_sedge', 11, 30, 1),
    # The star hill, the north shore and the brook
    ('sl_scope', 10, 7), ('sl_bench', 26, 5), ('sl_bottles', 52, 3), ('sl_rock', 15, 4, 1), ('sl_rock', 47, 6, 0),
    # Auntie Sedge's yard in the west, the ferry stage and what the lake gave back
    ('sl_rack', 3, 30), ('sl_mat', 3, 32), ('sl_shelf', 4, 36), ('sl_rock', 20, 33, 1), ('sl_rock', 46, 33, 0),
    ('sl_boat', 39, 31, 0),
]
DECALS = [('lake_ground', 0, 0, 63, 47, GROUND_PLAN)]
PLAY = [
    dict(id='lake_halves_blue', at=(50, 40), do='knock', verb='敲门', name='蓝色的半边'),
    dict(id='lake_halves_red', at=(54, 40), do='knock', verb='敲门', name='红色的半边'),
    dict(id='lake_scope', at=(10, 8), do='look', verb='看一看', name='望远镜'),
]
