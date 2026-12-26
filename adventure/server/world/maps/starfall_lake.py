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
TT.........ddd~bbb~~.ddddddddddddddddddddBBdddddTTT.TTTTT..TTTTT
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


SIZE = {'lake_hut': 2}
SOLID = {}
PROPS = []
DECALS = [('lake_ground', 0, 0, 63, 47, GROUND_PLAN)]
PLAY = [
    dict(id='lake_scope', at=(10, 8), do='look', verb='看一看', name='望远镜'),
]
