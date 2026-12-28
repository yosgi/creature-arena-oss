"""Red Rock Valley: a river of molten rock that never cools has warmed the red canyon and dried its water up.
Everybody moved away; only in the south west there is still a village with its lamps lit.

The whole ground is one drawing. Its letters say both what a cell is (LAND) and what is painted there
(web/maps/red_rock_valley_ground.js reads the same drawing). The village itself, houses or foundations, belongs to
the story (stories/valley.py) and is not in the drawing.
"""

# K cliff, ~ lava, o hot spring, + stone or crust one can cross, d trodden path, v paving of the village, s steps,
# b dry riverbed, h hot slab, n old terrace, "," dry grass, . red sand.
GROUND_PLAN = '''
KKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKK
KKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKK
KKKKKKKKKKK......KKKKKKKKKKKKKKKKKKKKK....KKKKK~~~KKKKKKK....KKK
KKKK..KKKK.......KKK,,,,..KKKKKKKKKKKKK......KK~~~..KKK......KKK
KKK.......,,,.......,,,,,,KKKKKdddKKKKK...,,,,,~~~...........KKK
KKK...,,,,,,,,,.....,,,,,,KKKKKdddKKKKK,,,,,,,,~~~,.......,,.KKK
KK....,,,,,,,,,,,....,,,,,KKKKKdddKKKKK,,,ddd,,+++ddd....,,,,.KK
KK...,,,,,,,,,,,,.....,,,,KKKKKdddKKKKK,ddddd,~~~~..ddd.,,,,,.KK
KK...,,,,,,,,,,,............KK.ddd.KKKdddddd,~~~~~....d,,,,,,,KK
KK...,,,dddddddddddddd......KK.ddd.ddddddd..~~~~~~....dd,,,,,.KK
KK......ddddddddddddddddddddd..dddddddd...~~~~~~~.....d.,,,,,.KK
KK..................dddddddddddddddd....~~~~~~~~......dd..,,..KK
KKK.....KKK.........~~~~....dddddd....~~~~~~~~~~~~~~~~~~dd....KK
KKK....KKKKK.......~~~~~~......+++~~~~~~~~~~~~~~~~~~~~~~~dd...KK
KK.........~~~~~~~~~~~~~~~~~~~~+++~~~~~~~~~~~~~~~~~~~~~~~~~d..KK
KK........~~~~~~~~~~~~~~~~~~~~~+++~~~~~~~~~~~~~~~~....~~~~~~~dKK
KK.......~~~~~~~~~~~~~~~~~~~~~~+++~........~~~~~....,,,,.~~~~dKK
KK.......~~~~~~~~~.............+++..........+++....,,,,,.~~~~dKK
KK......~~~~~~~~~..............ddd..hhhhh...+++.....,,,...~~~dKK
KK......~~~~~..................ddd..hhhhh...~~~...........~~~dKK
KK......~~~~...................ddd..hhhhh...~~~~..........~~~dKK
KK......~dddddddddddddddddd....ddd.,,,,,,,..~~~~~........~~~~dKK
KK.....ddddddddddddddddddddddddddd,,,,,,,,....~~~~~....~++dddKKK
KK..dddddddKKKKKKKKKKKKK.......ddd.,,,,,,......~~~~~~~~~++dd..KK
KKK.ddddd..KKK.......KKK.......ddd..............~~~~~~~~dddd.KKK
KKK.ddd....KK.........KK.......ddddddd..,,.........~~...ddd..KKK
KKK....KKKKKK.........KK.......ddddddddddddddd......dddddd...KKK
KKK....KKK.KKKKKsssKKKKK.......dddd..dddddddddddddddddddd,,,.KKK
KKKKK..KKK.KKKKKsssKKKKK.....,,dddd...,,,,,.ddddddddd,,,,,,,,KKK
KKKKK............v...........,,,ddd............dd...,,,,,,,,,KKK
KKKKK............v...........,,,ddd............dd.nnnnnnnnn,..KK
KK..,............v.............dddd..nnnnnnnn..dddnnnnnnnnn...KK
KK.ddddvvvvvvvvvvvvvvvvvvvvvvvvdddd..nnnnnnnn...dd.........bbbbK
KK.ddddvvvvvvvvvvvvvvvvvvvvvvvvdddd.....,,,,,,,,dd.nnnnnnnbbbbbK
KKKKK.......v...vvv............dddd.....,,,,,,,ddd....bbbbbbbbbK
KKKKKK......v...vvv............dddd......,,,,,dddd.bbbbbbbbbbbKK
KKKKKK......v...vvv............dddd........,,,dbbbbbbbbbbbb..KKK
KKKKKK......vvvKvvv............dddbbbbbbbbbbbbbbbbbbbbbbb....KKK
KKKKK..vvvvvvKK.Kvvvvvvvvvvvvvvdddbbbbbbbbbbbbbbbbbbbb........KK
KKKKK........KK..........bbbbbbdddbbbbbbbbbbbbbbbb............KK
KKKKK.........KKK.......bbbbbbbdddb..................,,.......KK
KK...,,,,,,,bbbbbbbbbbbbbbbbb..ddd..ooooo..........,,,,,,,,,..KK
KKbbbbbbbbbbbbbbbbbbbbbbbobb...ddd.ooooooo........,,,,,,,,,,..KK
KKbbbbbbbbbbbbbbbbbbbbbooooo...ddd..oooooooooo....,,,,,,,,,,..KK
KKKKKKKKKKKKKKKKKKKKKKKoooooKKKKKKKKKKoKKKoooKKKKKKKKKKKKKKKKKKK
KKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKK
KKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKK
KKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKK
'''.split()
LAND = dict(K='#', o='#', d='=', v='=', s='=', h='.', b='.', n='.')
SIGN = (29, 23)  # as in zones.py

SOLID = {}
PROPS = []
DECALS = [('valley_ground', 0, 0, 63, 47, GROUND_PLAN)]
PLAY = []


def footprint(kind, x, y):
    from world.map_detail import SOLID as shared
    return [(x+dx, y+dy) for dx, dy in {**shared, **SOLID}.get(kind, ())]


def shape(rows, pave):
    paved = {cell for kind, x, y, *_ in PROPS for cell in footprint(kind, x, y)}
    for y, line in enumerate(GROUND_PLAN):
        for x, letter in enumerate(line):
            kind = LAND.get(letter, letter)
            # Things stand on open ground only, so clear the paving under them; it is still drawn.
            rows[y][x] = '.' if kind in '=+' and (x, y) in paved else kind
    rows[SIGN[1]][SIGN[0]] = '.'  # the signpost stands on open ground too


def quiet(x, y):
    """No wild creature in the village and on the grave hill, around the cart, on the roads and the bridge."""
    return (4 <= x <= 32 and 24 <= y <= 40 or 34 <= x <= 43 and 32 <= y <= 40 or 29 <= x <= 36 and 3 <= y <= 44
            or GROUND_PLAN[y][x] in 'd+h')
