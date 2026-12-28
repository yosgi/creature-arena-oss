"""Shipwreck Bay: a great ship lies on the beach, everybody came ashore alive, and the village beside it is
built from her timber.

The whole ground is one drawing. Its letters say both what a cell is (LAND) and what is painted there
(web/maps/shipwreck_bay_ground.js reads the same drawing).
"""

# d trodden path, p duckboards, c old paving, S steps, v spillway, o washing pool, B bridge over it, t salt pan,
# m the ridges between the pans, n garden bed, f wet flat, K cliff, X hull of the wreck, q her deck, g the gangplank, i islet, + deck on piles.
GROUND_PLAN = '''
KKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKK
KKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKK
KKKKKK..,.....KKKKK,,,,,,KKK,..ddd..vvKKKKK.,.........,,,,KKKKKK
KKKK.,,,,,,,.....,,,,,,,,,,,,,,ddd.cvvKK.,,,,,,,....,,,,,,,,KKKK
KKK,,,,,,,,,,,.....,,,,,,,,,,,,ddd.cvv..,,,,,,,,,...,,,,,,,,,KKK
KKK,,,,,,,,,,,..mttttmmmmmm,,,,ddd.cvv.,,,,,,,,,,,.,,,,,,,,,,,KK
KK,,,,,,,,,,,,,.mttttmttttm,,,dddd.cvv..,,,,,,,,,...,,,,,,,,,.KK
KK.,,,,ddd,,,,..mttttmttttm,,,dddd.cvv...,,,,,,,....,,,,,,,,,.KK
KK,,,,,,,dddd,..mttttmttttm.,ddddd.cvv......,.........,,,,,...KK
KK,,,,,,,,,,ddd.mmmmmmmmmmm..dddd..cvv............,.....,,,,,.KK
KKK,,,,,,.....ddmtttmtttttm..dddd..cvv.......dddddddd,,,,,,,,KKK
KKK,,,,,.......dmtttmtttttm,dddd...cvv..ddddd,d,,,,,dd,,,,,,,KKK
KKKK~~~~~~~....dmmmmmtttttm,dddddddcBBddd..,,d,,,,,,,d,,,,,,,,KK
KK~~~~~~~~~~~~.dmttttmmmmmm,dddddddcvv......d,,,,,,,,d,...,,,,KK
KK~~~~~~~~~~~~~.mttttmtttmm,ddd..,.cvv....ddKK,,,,,,,dddddddd,KK
KK~~~~iii~~~~~~.mttttmtttmm,dddd,,,cvv....d..K....,.........d.KK
KK~~~~iii~~~~~~.mttttmmmmmm.dddd,,,cvv.,,,d.KK............,.d.KK
KK~~~~~~~~~~~~~.mmmmmmmmmmmddddd,,,cvvc,,,d,,...............d.KK
KK~~~~~~~~~~~~~~dddddddd..dddddd.,.cvvccc,,d,,.............ddKKK
KK~~~~~~~~~~~~~~~.......ddddddddd..cooooc,,dddddddddddddddddKKKK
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
KK~~~~~~~~~~~~~~~.....ddddddd..........dppppppppppppppppppppd.KK
KK~~~~~~~~~~~~~~....ddd...ddXXXqqXqqqXXddd.dddddddddddddd...d.KK
KK~~~~~~~~~~~~~fffddfff...ddXXXqqqqqqqgdd......p........p.....KK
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
LAND = dict(q='=', g='=', i='~', c='=', d='=', p='=', S='=', m='=', B='=', f='.', K='#', X='#', v='#', o='#', t='#', n='#')
SIGN = (32, 21)  # as in zones.py
# The wreck's own block is the hatch; the rest of the hull is in the drawing. Between her rail and the far one one
# walks on deck: the hull is drawn in front of them (shipwreck_bay_wreck.js), deck and masts behind.
SIZE = dict(wreck=1)


def row_of(n):
    return [(x, 0) for x in range(n)]


SOLID = {
    'sb_helm': row_of(1), 'sb_pump': row_of(1), 'sb_salt': row_of(1), 'sb_shed': row_of(3), 'sb_names': row_of(5), 'sb_basket': row_of(1),
    # Between the ribs one can walk: only their feet and the keel's ends are in the way.
    'sb_ribs': [(0, 0), (1, 0), (5, 0), (6, 0)], 'sb_wheel': row_of(1), 'sb_strand': row_of(1), 'sb_coil': row_of(1),
    'sb_bottles': row_of(3), 'sb_sail': row_of(6), 'sb_shelter': [(-1, 0), (2, 0)], 'sb_boat': row_of(2), 'sb_nets': row_of(3), 'sb_fish': row_of(3),
    'sb_wash': row_of(3), 'sb_post': row_of(1), 'sb_way': row_of(1), 'sb_tub': row_of(1), 'sb_crates': row_of(2), 'sb_anchor': row_of(1),
    'sb_rock': row_of(1), 'sb_drift': row_of(3), 'sb_scraps': row_of(1), 'sb_sew': row_of(1),
}
PROPS = [
    # Cargo along her north side: nobody climbs over the rail there, one goes on board by the gangplank (38,32).
    # (30,30) stays free: somebody in an old save stands there.
    ('sb_tub', 28, 30, 1), ('sb_coil', 29, 30, 0), ('sb_crates', 31, 30, 0), ('sb_tub', 33, 30, 0), ('sb_nets', 34, 30, 1), ('sb_coil', 37, 30, 1),
    ('sb_deck', 37, 35), ('sb_masts', 33, 31), ('sb_foremast', 37, 31), ('sb_helm', 31, 31),
    # Salt works: the wheel lifts sea water into the first pan; the last ones are white and are raked.
    ('sb_pump', 15, 15), ('sb_salt', 27, 7, 0), ('sb_salt', 27, 10, 1), ('sb_salt', 14, 7, 1), ('sb_shed', 24, 4),
    # The lookout with everybody's name boards
    ('sb_names', 5, 5), ('bench', 11, 6), ('sb_basket', 4, 8), ('sb_rock', 12, 4, 0), ('sb_tuft', 3, 9, 1),
    ('sb_tuft', 13, 11, 0),
    # Dunes: the older ship, the rope walk, the garden
    ('sb_ribs', 47, 8), ('sb_rock', 55, 5, 0), ('sb_rock', 41, 5, 1), ('sb_sail', 54, 13),
    ('sb_tuft', 44, 7, 0), ('sb_tuft', 56, 10, 1), ('sb_scraps', 60, 13), ('sb_sew', 43, 13, 0), ('sb_sew', 56, 20, 1), ('sb_tuft', 48, 14, 1), ('sb_rock', 59, 16, 2),
    ('sb_wheel', 46, 17), *[('sb_strand', x, 17, int(x % 3 == 0)) for x in range(47, 58)], ('sb_coil', 58, 17, 0),
    ('sb_coil', 59, 17, 1), ('sb_crates', 57, 21, 1), ('sb_tub', 48, 23, 0),
    ('sb_boat', 41, 8, 0), ('sb_drift', 40, 13, 0), ('sb_tuft', 39, 6, 1), ('sb_tuft', 46, 12, 0), ('sb_wash', 55, 9, 0),
    ('sb_rock', 52, 14, 1), ('sb_tuft', 59, 10, 1), ('sb_crates', 53, 4, 1), ('sb_bottles', 57, 7), ('sb_nets', 44, 4, 0),
    # Along the road
    ('sb_rock', 28, 5, 1), ('sb_tuft', 34, 9, 0), ('sb_post', 34, 19), ('sb_post', 28, 23), ('sb_way', 34, 23),
    ('sb_tuft', 33, 16, 1), ('sb_anchor', 26, 30), ('sb_drift', 23, 21, 0),
    # West beach: boats keel up, nets, the shelter
    ('sb_shelter', 22, 28), ('sb_nets', 18, 30, 0), ('sb_boat', 23, 33, 0), ('sb_boat', 16, 35, 1),
    ('sb_drift', 22, 35, 1), ('sb_post', 26, 34), ('sb_rock', 16, 32, 1),
    # The village
    ('sb_post', 43, 32), ('sb_post', 59, 31), ('sb_tub', 48, 28, 1), ('sb_tub', 54, 28, 2), ('sb_crates', 60, 28, 0),
    ('sb_nets', 44, 23, 1), ('sb_fish', 57, 23), ('sb_wash', 52, 34, 0),
    ('sb_boat', 28, 37, 1),
]
DECALS = [('bay_ground', 0, 0, 63, 47, GROUND_PLAN)]
PLAY = [
    dict(id='bay_salt', at=(21, 9), do='rake', verb='耙盐', name='盐田', aim=(1, 0), stand=((-10, 0, 6), (12, 0, 2))),
    dict(id='bay_rope', at=(46, 18), do='twist', verb='摇绳轮', name='绳道', aim=(0, -1), stand=((-9, 0, 4), (13, 0, 4))),
    dict(id='bay_swing', at=(49, 9), do='seat', verb='坐下', name='船骨秋千', aim=(0, -1),
         seats=[(22, -30, 'swing', 0, -14), (44, -30, 'swing', 0, -14)],
         lines=dict(day='这些船骨比大船还老。村里的孩子都在这儿学会数数。', night='船骨中间全是星星。',
                    rain='雨顺着船骨往下流，木头闻起来像海。')),
    dict(id='bay_names', at=(7, 6), do='look', verb='看看', name='船名墙', aim=(0, -1),
         lines=dict(day='每条船一块板子，记号都不一样。大船沉了，船上的人一个都没少。', night='最上面那块擦得最亮，夜里也看得见。',
                    rain='雨把板子洗得干干净净。有一块还空着，留给下一条船。')),
    dict(id='bay_view', at=(11, 7), do='seat', verb='坐下', name='望海坡的长椅', aim=(0, -1),
         seats=[(1, -26, 'sit', 0, -14), (23, -26, 'sit', 0, -14)],
         lines=dict(day='从这儿数得清湾里每一条船。', night='火篮亮着，晚归的船就认得路。', rain='海和天连成一片，只有栈道还看得见。')),
    dict(id='bay_soak', at=(38, 22), do='seat', verb='泡泡脚', name='洗衣池', aim=(0, -1),
         seats=[(-11, -12, 'sit', 4, 2), (13, -12, 'sit', 4, 2)],
         lines=dict(day='山上下来的水，凉得脚趾头都缩起来了。', night='水里有一整池星星，一动就碎，一停又拼好。', rain='上面下雨，下面泡脚，哪儿都是湿的。')),
    dict(id='bay_clam', at=(18, 33), do='dig', verb='挖一挖', name='退潮的泥滩', only='bay_flat_free', stand=((-9, 0, 4), (11, 0, 4))),
    dict(id='bay_knock', at=(35, 36), do='hull', verb='敲敲船板', name='大船', aim=(0, -1), stand=((-9, 0, 0), (11, 0, 0))),
    dict(id='bay_helm', at=(31, 32), do='helm', verb='转舵轮', name='大船的舵轮', aim=(0, -1), stand=((-4, 0, 4), (18, 0, 4))),
    dict(id='bay_bottles', at=(58, 8), do='bottles', verb='听一听', name='漂流瓶架', aim=(0, -1), stand=((-9, 0, 4), (13, 0, 4))),
    # The great sail out here to dry: by day one sews, by night a lantern hangs behind it (activities/bay_play.py).
    dict(id='bay_sail', at=(57, 14), do='sail', verb='补一针', name='晒帆场', aim=(0, -1), stand=((-9, 0, 4), (13, 0, 4))),
    dict(id='bay_shelter', at=(23, 29), do='seat', verb='坐进去', name='倒扣的小船', aim=(0, -1),
         seats=[(-18, -19, 'sit', 0, -10), (6, -19, 'sit', 0, -10)],
         lines=dict(day='船底有个小洞，漏下来一粒阳光。', night='里面留着一块旧毯子，还是暖的。', rain='雨在头顶敲，一滴也进不来。')),
]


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
