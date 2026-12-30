"""Red Rock Valley: a river of molten rock that never cools has warmed the red canyon and dried its water up.
Everybody moved away; only in the south west there is still a village with its lamps lit.

The whole ground is one drawing. Its letters say both what a cell is (LAND) and what is painted there
(web/maps/red_rock_valley_ground.js reads the same drawing). The village itself, houses or foundations, belongs to
the story (stories/valley.py) and is not in the drawing.
"""

# K cliff, ~ lava, o the one pool, + stone or crust one can cross, d trodden path, v paving of the village, s steps,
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
KK...,,,,,,,bbbbbbbbbbbbbbbbb..ddd.....ooo.........,,,,,,,,,..KK
KKbbbbbbbbbbbbbbbbbbbbbbbbbb...ddd....ooooo.......,,,,,,,,,,..KK
KKbbbbbbbbbbbbbbbbbbbbbbbbbb...ddd....ooooo.......,,,,,,,,,,..KK
KKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKooKKKKKKKKKKKKKKKKKKKKKK
KKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKK
KKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKK
KKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKK
'''.split()
LAND = dict(K='#', o='#', d='=', v='=', s='=', h='.', b='.', n='.')
SIGN = (29, 23)  # as in zones.py

ACROSS = [(0, 0), (1, 0), (2, 0)]
SOLID = {
    **{k: [(0, 0)] for k in ('rv_rock', 'rv_cactus', 'rv_snag', 'rv_thorn', 'rv_basket', 'rv_toy', 'rv_vent', 'rv_half',
                             'rv_iron', 'rv_scarepost', 'rv_tree', 'rv_mound', 'rv_fire', 'rv_pony')},
    'rv_mill': [(-1, 0), (0, 0), (1, 0)], 'rv_shelf': [(-1, 0), (0, 0), (1, 0)], 'rv_lith': [(n, 0) for n in range(5)],
    'rv_scaffold': ACROSS, 'rv_blocks': [(0, 0), (1, 0)], 'rv_wagon': [(n, 0) for n in range(4)],
    'rv_cart': ACROSS,
}
PROPS = [
    # South: the pool, the cart of the two who live by the road, and the dry river with its wheel
    ('rv_basket', 39, 40), ('rv_gauge', 42, 42), ('rv_cart', 37, 35), ('rv_fire', 36, 36), ('rv_pony', 41, 35), ('rv_toy', 36, 33), ('rv_mill', 27, 41),
    ('rv_rock', 45, 40, 1), ('rv_cactus', 34, 39, 2), ('rv_rock', 29, 41, 3), ('rv_thorn', 47, 42), ('rv_shell', 9, 42), ('rv_shell', 14, 43, 1),
    ('rv_shell', 41, 38, 1), ('rv_shell', 50, 37), ('rv_shell', 57, 34, 1), ('rv_shell', 45, 37), ('rv_snag', 20, 43), ('rv_thorn', 6, 41, 1),
    ('rv_cactus', 4, 43, 1), ('rv_rock', 12, 43),
    # The crossing: bench over the village, the vent
    ('bench', 26, 25), ('rv_vent', 43, 28), ('rv_yams', 42, 28), ('rv_thorn', 28, 21, 2), ('rv_cactus', 38, 24, 1), ('rv_rock', 35, 24, 3),
    ('rv_rock', 28, 18, 2), ('rv_cactus', 25, 18), ('rv_thorn', 21, 19, 1), ('rv_rock', 17, 18, 1), ('rv_snag', 15, 20, 1), ('rv_cactus', 5, 18, 2),
    ('rv_rock', 4, 14), ('rv_thorn', 6, 16), ('rv_rock', 9, 25, 2),
    # The quarry
    ('rv_shelf', 8, 5), ('rv_lith', 16, 6), ('rv_scaffold', 12, 4), ('rv_blocks', 11, 7), ('rv_half', 22, 7), ('rv_blocks', 4, 7),
    ('rv_cactus', 24, 5, 1), ('rv_thorn', 14, 8, 3), ('rv_snag', 4, 10), ('rv_rock', 13, 12, 3), ('rv_thorn', 18, 11, 2),
    ('rv_cactus', 6, 12),
    # The railway: sleepers for the bridge, rails that end, the wagon that lies on its side
    ('rv_ties', 31, 4), ('rv_rail', 41, 4), ('rv_rail', 43, 4, 1), ('rv_rail', 45, 5, 2), ('rv_rail', 52, 8), ('rv_rail', 57, 8, 1), ('rv_rail', 59, 9, 2),
    ('rv_iron', 42, 3), ('rv_iron', 59, 6), ('rv_iron', 52, 10), ('rv_wagon', 54, 6), ('rv_cactus', 40, 6, 1), ('rv_rock', 60, 4, 1),
    ('rv_thorn', 57, 11, 1), ('rv_rock', 51, 4, 3), ('rv_snag', 60, 10, 1), ('rv_rock', 27, 8, 2), ('rv_thorn', 37, 11),
    # The round place in the fire keeps only its footprints. East slope: fields, the scarecrow, the red tree
    ('rv_scarepost', 54, 31), ('rv_tree', 55, 39), ('rv_petals', 55, 40), ('rv_mound', 47, 40), ('rv_mound', 50, 42), ('rv_rock', 60, 39, 1),
    ('rv_cactus', 58, 42, 2), ('rv_thorn', 52, 38, 1), ('rv_rock', 61, 31), ('rv_cactus', 53, 28), ('rv_snag', 60, 25),
    ('rv_cactus', 41, 23, 2), ('rv_rock', 38, 28, 3), ('rv_thorn', 44, 33, 1), ('rv_snag', 42, 32, 1), ('rv_cactus', 45, 36, 1),
    ('rv_rock', 59, 28, 2), ('rv_rock', 47, 25, 3),
]
DECALS = [('valley_ground', 0, 0, 63, 47, GROUND_PLAN)]
# Those that need more than words are in activities/valley_play.py.
PLAY = [
    dict(id='rr_boil', at=(38, 40), do='boil', verb='煮蛋', name='温泉篮子', aim=(1, 0), stand=((-20, 0, 6), (4, 0, 6))),
    # The river dried up and the village left; this water came long after, through the rocks from Starfall Lake.
    dict(id='rr_gauge', at=(43, 42), do='look', verb='看看', name='刻着线的木桩', aim=(-1, 0),
         lines=dict(day='一年刻一道水位。最底下那道旁边写着：「湖水从石头缝里渗过来了。村子早就空了。」',
                    night='夜里听得见，水在石头缝里咕噜咕噜地往外冒。', rain='雨下了半天，水面还是没碰到最上面那道线。')),
    dict(id='rr_slab', at=(38, 21), do='seat', verb='躺一会儿', name='热石板', aim=(0, -1),
         seats=[(-22, -30, 'lie', 2, -14), (24, -30, 'lie', 2, -14)],
         lines=dict(day='暖得骨头都软了。云慢慢走，你慢慢烫熟。', night='石板比被窝还热。星星一颗也不用数。', rain='雨一落下来就变成了白汽。背上还是暖的。')),
    dict(id='rr_vent', at=(43, 29), do='try', verb='烤红薯', name='地热孔', after=(1.7, 1.7, 1.7),
         turns=('「噗」的一声，红薯自己跳出来了！烫手，左手倒右手。', '等了一小会儿。「噗」！这一个烤得流糖了。', '「噗噗」！一次跳出来两个，正好分着吃。'),
         pair='两个红薯一起跳出来，在半空碰了一下。'),
    dict(id='rr_toy', at=(35, 33), do='upright', verb='扶起来', name='小木马', aim=(1, 0)),
    dict(id='rr_wheel', at=(27, 42), do='try', verb='推一推', name='不转的水车', aim=(0, -1), stand=((-9, 0, 4), (13, 0, 4)),
         turns=('吱——呀。转了一小格，又停了。', '掉下来一把干水草，还夹着一片小河蚌。', '水斗里躺着一只蜥蜴。它翻了个身，接着睡。'),
         pair='两个人一起推，水车转了整整半圈！灰扑扑地落下来，像下了一场小雨。'),
    dict(id='rr_view', at=(26, 26), do='seat', verb='坐下', name='坡上的长椅', wide=(0, 1),
         seats=[(0, -22, 'sit', 0, -14), (24, -22, 'sit', 0, -14)],
         lines=dict(day='从这儿往下看，整条街都在脚底下。', night='风里有石头的味道，暖的。', rain='雨在远处的熔岩上冒白汽，像有人在烧水。')),
    dict(id='rr_sand', at=(8, 6), do='sand', verb='装一层', name='七色沙', stand=((-10, 0, 4), (12, 0, 4))),
    dict(id='rr_lith', at=(18, 7), do='lith', verb='敲一下', name='石琴', wide=(-2, 2)),
    dict(id='rr_fence', at=(32, 7), do='look', verb='看看', name='旧铁路桥', aim=(0, -2), until='railside_waste',
         lines=dict(day='牌子上写着：「枕木还没到，先别过。」后面码着一堆，已经到了一半。', night='风从断掉的铁轨那头吹过来，呜——，像很远的火车。',
                    rain='新枕木淋湿了，闻着像刚锯开的树。')),
    dict(id='rr_wagon', at=(55, 7), do='seat', verb='坐进去', name='翻倒的货车厢', wide=(0, 1),
         seats=[(-4, -19, 'sit', 0, -1), (28, -19, 'sit', 0, -1)],
         lines=dict(day='车厢横过来躺着，正好当个凉棚。整条熔岩河都看得见。', night='熔岩把半边天照成橘红色。车厢里也是一格一格的光。', rain='雨敲在铁皮上，当当当。里面一滴也没有。')),
    dict(id='rr_row', at=(54, 32), do='mend', verb='扶正', name='稻草人', stand=((-10, 0, 4), (12, 0, 4))),
    dict(id='rr_tree', at=(55, 40), do='seat', verb='坐下', name='老红花树',
         seats=[(-15, -10, 'sit', 0, 1), (15, -10, 'sit', 0, 1)],
         lines=dict(day='一片花瓣落在鼻尖上。这棵树根扎得深，它自己找到了水。', night='花瓣在黑里一片一片地落，听得见。', rain='花把雨接住了，隔一会儿才滴下来一滴。')),
    # The long table in the street, while there is one: the bread is warm, and the dish never empties (stories/valley.py).
    dict(id='valley_table', at=(20, 33), do='seat', verb='坐下吃饼', name='长桌', only='valley_table_laid', aim=(0, 1), wide=(-1, 1),
         seats=[(-24, -2, 'sit', 0, -1), (24, -2, 'sit', 0, -1)],
         lines=dict(day='刚出炉的饼，一碰就掉渣。你掰下一大块。')),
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
    """No wild creature in the village and on the grave hill, around the cart, on the roads and the bridge."""
    return (4 <= x <= 32 and 24 <= y <= 40 or 34 <= x <= 43 and 32 <= y <= 40 or 29 <= x <= 36 and 3 <= y <= 44
            or GROUND_PLAN[y][x] in 'd+h')
