"""Shipwreck Bay: a great ship lies on the beach, everybody came ashore alive, and the village beside it is
built from her timber.

The whole ground is one drawing. Its letters say both what a cell is (LAND) and what is painted there
(web/maps/shipwreck_bay_ground.js reads the same drawing).
"""

# d trodden path, p duckboards, c old paving, S steps, v spillway, o washing pool, B bridge over it, t salt pan,
# m the ridges between the pans, n garden bed, f wet flat, K cliff, X hull of the wreck, i islet, + deck on piles.
GROUND_PLAN = '''
KKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKK
KKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKK
KKKKKK..,.....KKKKK,,,,,,KKK,..ddd..vvKKKKK.,.........,,,,KKKKKK
KKKK.,,,,,,,.....,,,,,,,,,,,,,,ddd.cvvKK.,,,,,,,....,,,,,,,,KKKK
KKK,,,,,,,,,,,.....,,,,,,,,,,,,ddd.cvv..,,,,,,,,,...,,,,,,,,,KKK
KKK,,,,,,,,,,,..mmmmmmmmmmm,,,,ddd.cvv.,,,,,,,,,,,.,,,,,,,,,,,KK
KK,,,,,,,,,,,,,.mttttmttttm,,,dddd.cvv..,,,,,,,,,...,,,,,,,,,.KK
KK.,,,,ddd,,,,..mttttmttttm,,,dddd.cvv...,,,,,,,....,,,,,,,,,.KK
KK,,,,,,,dddd,..mttttmttttm.,ddddd.cvv......,.........,,,,,...KK
KK,,,,,,,,,,ddd.mmmmmmmmmmm..dddd..cvv............,.....,,,,,.KK
KKK,,,,,,.....ddmttttmttttm..dddd..cvv.......dddddddd,,,,,,,,KKK
KKK,,,,,.......dmttttmttttm,dddd...cvv..ddddd,d,,,,,,,,,,,,,,KKK
KKKK~~~~~~~....dmttttmttttm,dddddddcBBddd..,,d,,,,,,,,,,,,,,,,KK
KK~~~~~~~~~~~~.dmmmmmmmmmmm,dddddddcvv......d,,,,,,,,,,,,,,,,,KK
KK~~~~~~~~~~~~~.mttttmttttm,ddd..,.cvv.....ddK,,,,,,,,,,,,,,,,KK
KK~~~~iii~~~~~~.mttttmttttm,dddd,,,cvv....dd.K....,.....,,,,,.KK
KK~~~~iii~~~~~~.mttttmttttm.dddd,,,cvv.,,,dKKK............,...KK
KK~~~~~~~~~~~~~.mmmmmmmmmmmddddd,,,cvvc,,,d,,.................KK
KK~~~~~~~~~~~~~~dddddddd..dddddd.,.cvvccc,,d,,...............KKK
KK~~~~~~~~~~~~~~~.......ddddddddd..cooooc,,dddddddddddddddd.KKKK
KK~~~~~~~~~~~~~~~~~..........dddd..cooooc,,,dd,,,,,...d..,..KKKK
KK~~~~~~~~++++~~~~~~~........dddd..cooooc..dd,,,,,,,..d,,,,,,KKK
KK~~~~~+++++++++++~~~~........ddd..ccccccdd.,,,,,nnnn,d,,,,,,,KK
KK~++~~++++++++++++++~~.,.....ddd.....KKK........nnnn.d,,,,,,.KK
KK+++++++~~~~~~~++++++++ddddd.ddddd...KKKK.dddddddddddddddddd.KK
KK+++++++~~~~~~~~~~+++++ddddddddddd..KKKKKKd....d.....d.....d.KK
KK~~~~~~~~~~~~~~~~~~~,,,,,,ddddddddd.KKKKKK.....d.....d.....d.KK
KK~~~~~~~~~~~~~~~~~~....,..dddd.dddddKKKKKd.....d.....d.....d.KK
KK~~~~~~~~~~~~~~~~~........ddd.ddd.dddd...d.....d.....d.....d.KK
KK~~~~~~~~~~~~~~~~.......dddd..ddd..ddddd.d..p..d..p..d..p..d.KK
KK~~~~~~~~~~~~~~~.....ddddddd..dd....dddppppppppppppppppppppd.KK
KK~~~~~~~~~~~~~~....ddd...ddXXXXXXXXXXXddd.dddddddddddddd...d.KK
KK~~~~~~~~~~~~~fffddfff...ddXXXXXXXXXXXdd......p........p.....KK
KK~~~~~~~~~~~~~ffffffff...ddXXXXXXXXXXXdd......p........p.....KK
KK~~~~~~~~~~~~~ffffffff..dddXXXXXXXXXXXdd......p........p.....KK
KK~~~~~~~~~~~~~ffffffff..dd.XXXXXXXXXXXdd......p..~~~~~.pppp..KK
KK~~~~~~~~~~~~~~f~~~~ff..dd.....KK.....dd..dddd+~~~~~~~~~ffffKKK
KK~~~~~~~~~~~~~~~~~~~~~.++d.....KKddddddddddff~+~~~~~~~~~fffffKK
KK~~~~~~~~~~~~~~~~~~~~~~++~~~~...........~~~~~~+~~~~~~~~~~ffffKK
KK~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~fffffffff~~~~~~+~~~~~~~~~~fffKKK
KK~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~fffffff~~~~~~+~~~~~~~~~~~.KKKK
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~KKK
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~KKK
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~KK
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~KK
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~KK
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
'''.split()
LAND = dict(i='~', c='=', d='=', p='=', S='=', m='=', B='=', f='.', K='#', X='#', v='#', o='#', t='#', n='#')
SIGN = (32, 21)  # as in zones.py
# The wreck's own block is the hatch; the rest of the hull is in the drawing.
SIZE = dict(wreck=1)
SOLID = {}
PROPS = []
DECALS = [('bay_ground', 0, 0, 63, 47, GROUND_PLAN)]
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
    """No wild creature in the village, on the pans or in the lee of the wreck. The dunes, the beaches and the
    lookout are theirs."""
    return 39 <= x <= 61 and 24 <= y <= 40 or 15 <= x <= 27 and 5 <= y <= 18 or 27 <= x <= 40 and 28 <= y <= 40
