"""Tide Town: a small harbour below the woods. Three steps of land, a lighthouse on a rock, and
every road ends at the water.

The whole ground is one drawing. Its letters say both what a cell is (LAND) and how it is paved
(web/maps/tide_town_ground.js reads the same drawing).
"""

# c harbour cobbles, d earth, q quay slabs, t headland terrace, p boardwalk, s sand, S stairs,
# W retaining wall, K cliff, v spring channel, V its two falls, B bridge over it.
GROUND_PLAN = '''
TTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT
TTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT
TTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT
TTTTTTTT,T.TTTTTTTTTTTT.TTTTTTTdddTTT.T.T.T.T.TT.T.T,T,T,,T.TTTT
TT.TTTTT...,TTTTTTTTTTT.TTTTT.TdddTTT,,.......,T,.TTTT....TTT.TT
TT.TT...,...TTTTTTTTTTT..T.....ddd..............TTTT,,..,,...TTT
TTTTT,,.......TTTT..TTTT.......ddd.,,,,.,,......T....,,,......TT
TTTTT...,,,,.TTTTT....T........ddd..........,,,,T..T....,,,,.TTT
TT..,,,,......TTTT............ddd...,,,.,,,,....TTTT.T,,......TT
TT...,..,,....TTTT............ddd.....,,,...,...,.....,..,,.,.TT
TTT,...,...,,T.TTT...........ddddddd,,....,,..,..,,,,........TTT
TT...,,..,.....TTTT..........ddd...ddddd,,..,...,...dddddd,.,.TT
TT.,.,.,..,.....,TT.........dddd....,..dddddd,...dddd.,.,..,,TTT
TTT...,....,...,T..ddd..dddddddd...,.,,..,..dddddd.,..v,......TT
TTT,.,....,...,.,T.dddddddddddd.....,..,,..,.,ddd.,..vvv,..,,TTT
TT.,.,....ddddddddddddd.....dddd...,.,.,,....,.dd,.,.vvv...,,.TT
TT..,.,...dddd,.,............ddd....,.WWWWWWWWWSSWWWWVWWWWWWW.TT
TTT.......dd.WWWWWWWWWWWWWWWWSSSWWWWWWW........dd....v.......TTT
TT.WWWWWWWSSWW...............ccc...............dd....v........TT
TT........dd.................ccc...............dd....v.......TTT
TTT.......dd................cccccccc...........dd....v........TT
TTT.......dd............c.cccccccccccc.........dd....v.......TTT
TT........dd............c.cccccccccccc.........cc....v........TT
TT........dd.......ccccccccccccccccccccccccccccccccccBcccc....TT
TTTcccc.......ccccccccccccc.cccccccccccccccccccccccccBcccccccTTT
TT..cccccc..ccccccc..c......ccccccccccc.......c......v........TT
TT......ccccccc......c......cccccccc..........c......v.......TTT
TTT..........c.......c......cccccccc..........c......v........TT
TTT..........c.......c......cccccccc..........c......v.......TTT
TT..sppppppppccccccccccccccccccccccccccccccccccccccccBcccccc..TT
TT..sppppppppppccccccccccccccccccccccccccccccccccccccBcccccc..TT
TTTWWWWSSWWWssssKKKKKKKtttKKWWWSSSWWWWWWWWWWWWWWWWWWWVWWSSWWWTTT
TTsssssssssssssssKKKKKttSSKKssqqqqqqqqqqqq~~~~~~~~~~~~ssssssssTT
TTssssssssssssss~KKKKKKtSSKKssqqqqqqqqqqqq~~~~~~~~~~~sssssssssTT
TTssssssssssss~~~KKttttttttKssqqqqqqqqqqqq+~~~~~~~~~~sssssssssTT
TTsssssssssss~~~KKttttttttKKssqqqqqqqqqqqq+~~~~~~~~~~sssssssssTT
TTssssssssss~~~~KKttttttttK~~s~~~+++~~~~~++~~~~~~~~~~~ssssssssTT
~~sssssss~~~~~~~~KKttttttKK~~~~~~+++~~~~~++++++++++~~~sssssss~~~
~~~~sss~~~~~~~~~~~KKttttKK~~~~~~~+++~~~~~++++++++++~~~~~sssss~~~
~~~~~~~~~~~~~~~~~~~KKKKKKK~~~~~~~+++~~~~~~~~~~~~~~~~~~~~~~~~~~~~
~~~~~~~~~~~~~~~~~~~~KKKKK~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
'''.split()
LAND = dict(c='=', d='=', q='=', t='=', p='=', S='=', s='.', W='#', K='#', v='#', V='#', B='=')


def shape(rows, pave):
    paved = {cell for kind, x, y, *_ in PROPS for cell in footprint(kind, x, y)}
    for y, line in enumerate(GROUND_PLAN):
        for x, letter in enumerate(line):
            kind = LAND.get(letter, letter)
            # Things stand on open ground only, so clear the paving under them; it is still drawn.
            rows[y][x] = '.' if kind == '=' and (x, y) in paved else kind


def footprint(kind, x, y):
    from world.map_detail import SOLID as shared
    return [(x+dx, y+dy) for dx, dy in {**shared, **SOLID}.get(kind, ())]


def quiet(x, y):
    """No wild creature between the houses, on the quay or on the headland."""
    return 17 <= y <= 34 and not (y >= 32 and (x < 12 or x > 54)) or 35 <= x <= 50 and 5 <= y <= 17


SOLID = {}
PROPS = [('bench', 37, 9)]

DECALS = [
    ('tide_ground', 0, 0, 63, 47, GROUND_PLAN),
    ('flowers', 38, 5, 47, 9), ('flowers', 35, 12, 41, 15),
]

PLAY = [
    dict(id='town_bench', at=(37, 10), do='seat', verb='坐下', name='花边长椅',
         seats=[(1, -26, 'sit', 0, -14), (23, -26, 'sit', 0, -14)]),
]
