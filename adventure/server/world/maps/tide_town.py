"""Tide Town: a small harbour below the woods. Three steps of land, a lighthouse on a rock, and
every road ends at the water.

The whole ground is one drawing. Its letters say both what a cell is (LAND) and how it is paved
(web/maps/tide_town_ground.js reads the same drawing).
"""

# c harbour cobbles, d earth, q quay slabs, t headland terrace, p boardwalk, s sand, S stairs,
# W retaining wall, K cliff, h the steep turf below the street, g the platform under the gym, v spring channel, V its two falls, B bridge over it.
GROUND_PLAN = '''
TTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT
TTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT
TTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT...,.......TTTTTTTTTTTTTTTT
TTTTTTTT,T..,.TTTTTT..,.......TdddTT.........,....TTTT,T,.,...TT
TTTTT......,...TTT.........,...dddTTT,,.......,TTTTTTT....TT..TT
TTTTT...,...TTTTTTT.,....T.....ddd..............TTTT,,..,,....TT
TTTTT,,.......TTTTd....T.......ddd.,,,,.,,......T....,,,......TT
TTTTT...,,,,.T...Td...T...,....ddd..........,,,,T..T....,,,,..TT
TT..,,,,.......,..d..,......,.ddd...,,,.,,,,....TTTT.T,,......TT
TT...,..,,.......,dd.....,....ddd.....,,,...,...,.....,ppppp..TT
TTT,...,...,,......d.........ddddddd,,....,,..,..,,,,..ppppp.TTT
TT...,,..,........Td.........ddd.,.ddddd,,..,...,...dddddd,.,.TT
TT.,.,.,..,........d........dddd....,..dddddd,...dddd.,.,..,,TTT
TT....,....,...,...ddd..dddddddd...,.,,..,..dddddddd.,........TT
TT.,.,d...,...,..T.dddddddddddd..,..,..,,..,.,..ddddvvv....,,TTT
TT.,.,ddddddddddddddddd.....dddd...,.,.WWWWWWWW..,ddvvv....,,.TT
TT..,.,...dd.....................WWWWWWW......WWWWSSWVWWWW....TT
TTT.......dd....WWWWWWWWWWWWWSSSWW................dd.v...WWWWWTT
TT.WWWWWWWSSWWWWW............ccc..................dd.v........TT
TT........dd.................ccc..................dd.v.......TTT
TTT.......dd................cccccccc..............dd.v........TT
TTT.......dd............c.cccccccccccccccc.......Tdd.v.......TTT
TT........dd............c.cccccccccccc............dd.v........TT
TT........dd.ccccccccccccccccccccccccccccccccccc,.ddcBcccc....TT
TTTcccc.......cccccccccccccccccccccccccccccccccccccccBcccccccTTT
TT..cccccc..ccccccc..c......cccccccccccccccccccccccc.vccccc..TTT
TT......ccccccc......c......cccccccc..........c......v.......TTT
TTT..........c.......c......cccccccc..........c......v........TT
TTT..........c.......c......cccccccc.......ccccccccccv.......TTT
TT..sppppppppccccccccccccccccccccccccccccccccccccccccBcccccc..TT
TT..sppppppppppcccccccccccccccccccccccccccWWWWWWWWWWcBcccccc..TT
TTTWWWWSSWWWsssssWWWWWWtttWWWWWSSSWWWWWWWWW~~~~~~~~WWVWWccc...TT
TTsssssssssssssssKhhhhtKSShKqqqqqqqqqqqqqq~~~~~~~~~~~~WWWSSWWWTT
TTssssssssssssss~KhhhhhhSSKKqqqqqqqqqqqqqq~~~~~~~~~~~sssssssssTT
TTssssssssssss~~~KKttttttttKssqqqqqqqqqqqq++ggggg+~~~sssssssssTT
TTsssssssssss~~~KKttttttttKKssqqqqqqqqqqqq++ggggg+~~~sssssssssTT
TTssssssssss~~~~KKttttttttK~~s~~~+++~~~~~+++ggggg+~~~~ssssssssTT
KKsssssss~~~~~~~~KKttttttKK~~~~~~+++~~~~~++++++++++~~~sssssss~KK
KK~~sss~~~~~~~~~~~KKttttKK~~~~~+++++++~~~++++++++++~~~~~sssss~KK
KK~~~~~~~~~~~~~~~~KKttttKK~~~~~+++++++~~~~~~~~~~~~~~~~~~~~~~~~KK
KK~~~~~~~~~~~~~~~~~KKKKKK~~~~~~+++++++~~~~~~~~~~~~~~~~~~~~~~~~KK
~~~~~~~~~~~~~~~~~~~~KKKK~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~iii~~~~~~~~~~~~
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~iii~~~~~~~~~~~~
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
'''.split()
LAND = dict(i='~', c='=', d='=', q='=', t='=', p='=', S='=', s='.', W='#', K='#', h='#', g='#', v='#', V='#', B='=')


def shape(rows, pave):
    paved = {cell for kind, x, y, *_ in PROPS for cell in footprint(kind, x, y)}
    for y, line in enumerate(GROUND_PLAN):
        for x, letter in enumerate(line):
            kind = LAND.get(letter, letter)
            # Things stand on open ground only, so clear the paving under them; it is still drawn.
            rows[y][x] = '.' if kind in '=+' and (x, y) in paved else kind
    rows[SIGN[1]][SIGN[0]] = '.'  # the signpost stands on open ground too
    for col, row, count in FENCES:
        rows[row][col:col+count] = 'F'*count


def footprint(kind, x, y):
    from world.map_detail import SOLID as shared
    return [(x+dx, y+dy) for dx, dy in {**shared, **SOLID}.get(kind, ())]


def quiet(x, y):
    """No wild creature between the houses, on the quay or on the headland. The yards west and east
    of the houses, the beaches and the north are theirs."""
    return 17 <= y <= 38 and 14 <= x <= 53 or 40 <= x <= 47 and 9 <= y <= 13


def block(x0, y0, x1, y1):
    """All cells of a rectangle: the ground behind a fence, where nobody stands while it is there."""
    return [(x, y) for y in range(y0, y1+1) for x in range(x0, x1+1)]


def row_of(n):
    return [(k, 0) for k in range(n)]


SIZE = dict(gym_tide=2, tide_lab=2, tide_photo=2, tide_tackle=2, tide_bakery=2, tide_boat=2, tide_light=1)
SOLID = {
    'tide_home': [(x, y) for y in (-2, -1, 0) for x in range(-2, 3)],
    'tt_lamp': row_of(1), 'tt_stack': row_of(2), 'tt_nets': row_of(3), 'tt_line': row_of(3),
    'tt_crane': row_of(2), 'tt_market': row_of(3), 'tt_scale': row_of(1), 'tt_grill': row_of(2),
    'tt_bollard': row_of(1), 'tt_pots': row_of(2), 'tt_winch': row_of(1),
    'tt_slip': [(-1, 0), (0, 0), (1, 0)], 'tt_upturned': row_of(3), 'tt_anchor': row_of(2),
    'tt_bunting': row_of(1), 'tt_saw': row_of(3), 'tt_board': row_of(2), 'tt_table': row_of(2),
    'tt_chess': row_of(1), 'tt_weather': row_of(1), 'tt_bell': row_of(1), 'tt_bed': row_of(3),
    'tt_flowers': row_of(1), 'tt_tub': row_of(1), 'tt_apple': row_of(1),
    'tt_rock': row_of(1), 'tt_kites': row_of(2), 'tt_well': row_of(2), 'tt_cart': row_of(2),
    'tt_shelter': row_of(2), 'tt_caught': row_of(1), 'tt_shells': row_of(3), 'tt_tail': row_of(1), 'tt_tuft': row_of(1),
}
COVERS = {
    'tt_shelter': (-18, -61, 44, 0), 'tt_mast': (-17, -83, 17, 0), 'tt_lamp': (-5, -51, 15, 0), 'tt_bollard': (-7, -16, 12, 5),
    'tt_grass': (-19, -26, 21, 2),
}
# Low garden fences a Rapidash rider can jump: (column, row, number of cells).
SIGN = (33, 21)  # as in zones.py
FENCES = [(3, 16, 4), (55, 19, 4)]
PROPS = [('tt_fence', x+n, y, n % 3) for x, y, count in FENCES for n in range(count)] + [
    # Homes nobody enters (you can knock, see PLAY): the big blue family house, the timber house, the net maker's
    # stone house, the pink one by the east beach and the farm.
    ('tide_home', 15, 22, 0), ('tide_home', 21, 22, 1), ('tide_home', 39, 20, 2),
    ('tide_home', 57, 28, 3), ('tide_home', 6, 13, 4),
    # The farm and its orchard
    ('tt_apple', 5, 6, 0), ('tt_apple', 9, 5, 1), ('tt_apple', 12, 7, 0), ('tt_apple', 8, 8, 1),
    ('tt_apple', 12, 10, 2), ('tt_apple', 4, 9, 2), ('basket', 10, 8),
    ('tt_bed', 11, 13, 0), ('tt_bed', 14, 15, 1), ('tt_bed', 14, 12, 2),
    # The meadow, the research house's garden and the lookout
    ('bench', 37, 9), ('tt_weather', 23, 15), ('tt_flowers', 22, 11, 1), ('tt_flowers', 34, 7, 2),
    ('tt_lamp', 33, 13), ('tt_bell', 58, 9), ('tt_flowers', 55, 8, 0), ('tt_rock', 60, 12, 1),
    ('tt_rock', 45, 4, 0), ('tt_apple', 53, 7, 1),
    # Kites are flown on the meadow; the bakery's honey comes from here too.
    ('tt_kites', 41, 7), ('pinwheel', 39, 5, 0), ('pinwheel', 47, 6, 1), ('pinwheel', 36, 13, 2),
    ('hive', 47, 12, 0), ('hive', 49, 11, 1), ('picnic', 38, 13),
    ('tt_caught', 52, 10),  # one kite never came down, nor did what was thrown after it
    # West of the street: washing and nets
    ('tt_line', 6, 21, 0), ('tt_line', 15, 10, 1), ('tt_nets', 3, 27, 0), ('tt_stack', 8, 28, 1),
    ('tt_nets', 8, 27, 1), ('tt_flowers', 12, 20, 3), ('tt_stack', 5, 19, 0),
    # Along the street
    ('tt_lamp', 18, 25), ('tt_lamp', 28, 22), ('tt_lamp', 48, 22, 2), ('tt_lamp', 55, 22, 2),
    ('tt_lamp', 12, 28, 1), ('tt_lamp', 61, 30, 2), ('tt_lamp', 28, 28),
    ('tt_tub', 19, 25, 0), ('tt_tub', 22, 25, 1), ('tt_stack', 24, 25, 3),
    ('tt_anchor', 28, 19), ('tt_bunting', 27, 21), ('tt_bunting', 36, 21), ('tt_tub', 35, 20, 3),
    ('tt_flowers', 34, 18, 0), ('tt_flowers', 35, 18, 2), ('tt_flowers', 27, 18, 1),
    ('tt_tub', 28, 26, 0),
    # The square: a well, a flower cart and a bench
    ('tt_well', 36, 22), ('tt_cart', 25, 20), ('bench', 30, 28),
    # The sweet side: photo studio, tables, a flower garden behind the spring
    ('tt_board', 42, 22), ('tt_ribbon', 49, 21), ('tt_table', 47, 27, 0), ('tt_table', 50, 27, 1),
    ('tt_saw', 35, 27),
    ('tt_flowers', 56, 20, 0), ('tt_flowers', 57, 20, 1),
    ('tt_flowers', 58, 20, 2), ('tt_flowers', 59, 21, 3),
    ('tt_apple', 60, 19, 1), ('tt_flowers', 43, 18, 1),
    # The quay
    ('tt_market', 35, 32), ('tt_scale', 34, 32), ('tt_crane', 40, 32), ('tt_stack', 38, 32, 2),
    ('tt_grill', 31, 34), ('tt_winch', 39, 35), ('tt_pots', 40, 33), ('tt_bollard', 37, 35), ('tt_lamp', 30, 32, 1), ('tt_lamp', 36, 35, 1),
    # The landing stage of the ferry
    ('tt_shelter', 32, 38), ('tt_mast', 31, 40), ('tt_rail', 31, 40, 3), ('tt_rail', 35, 40, 3),
    ('tt_rail', 41, 38, 4), ('tt_rail', 48, 38, 3),
    # Foot of the lighthouse
    ('tt_chess', 19, 35), ('bench', 24, 35), ('tt_lamp', 26, 34),
    # The two beaches
    ('tt_slip', 9, 33, 6560), ('tt_pots', 4, 33), ('tt_stack', 13, 32, 3), ('tt_upturned', 5, 35, 0),
    ('tt_upturned', 59, 34, 1), ('tt_grass', 14, 34, 0), ('tt_grass', 28, 35, 2), ('tt_grass', 28, 32, 1),
    ('tt_grass', 54, 36, 0), ('tt_grass', 3, 37, 1), ('tt_rock', 54, 33, 0), ('tt_rock', 2, 35, 1),
    ('tt_shells', 5, 37), ('tt_tail', 59, 36),
    # The tall grass the story sends them to, open on all sides.
    ('tt_tuft', 43, 8, 0), ('tt_tuft', 45, 8, 1), ('tt_tuft', 46, 10, 2), ('tt_tuft', 42, 10, 1),
]

DECALS = [
    ('tide_ground', 0, 0, 63, 47, GROUND_PLAN),
    ('flowers', 38, 5, 47, 9), ('flowers', 35, 12, 41, 15), ('daisies', 52, 5, 60, 9),
    ('windfall', 3, 5, 14, 10), ('daisies', 55, 19, 60, 22), ('daisies', 13, 24, 19, 26),
    ('tideline', 2, 32, 13, 38), ('tideline', 53, 32, 61, 38),
]

PLAY = [
    dict(id='town_bench', at=(37, 10), do='seat', verb='坐下', name='花边长椅',
         seats=[(1, -26, 'sit', 0, -14), (23, -26, 'sit', 0, -14)]),
    dict(id='tide_seat', at=(24, 36), do='seat', verb='坐下', name='灯塔下的长椅',
         seats=[(1, -26, 'sit', 0, -14), (23, -26, 'sit', 0, -14)],
         lines=dict(day='从这儿看，海一直连到天上。', night='光扫过去，海亮一下，又黑了。',
                    rain='海和雨分不出来了，全是灰蓝色的。')),
    dict(id='tide_ferry', at=(32, 39), do='seat', verb='坐下', name='渡口的候船亭', aim=(0, -1),
         seats=[(5, -21, 'sit', 0, -14), (27, -21, 'sit', 0, -14)],
         lines=dict(day='时刻表被海风吹掉了一半，剩下的那半写着「人齐就开」。', night='船灯一红一绿，倒在水里，一晃一晃的。',
                    rain='雨打在顶棚上，嗒嗒嗒。船照样开，船上那片条纹雨篷也跟着嗒嗒响。'),
         closed=('shipwreck_bay', dict(
             day='时刻表边上添了一行粉笔字：「对岸的码头在修，修好就开」。',
             night='船灯一红一绿，倒在水里。时刻表边上有行粉笔字：「对岸的码头在修，修好就开」。',
             rain='雨打在顶棚上，嗒嗒嗒。粉笔字淋不着：「对岸的码头在修，修好就开」。'))),
    dict(id='tide_table', at=(47, 28), do='seat', verb='坐下', name='面包房的小桌',
         seats=[(-14, -20, 'sit', 6, 2), (38, -20, 'sit', 2, 2)],
         lines=dict(day='桌布上有一圈杯子印。桌子底下还有几粒面包渣。', night='面包房的窗子还亮着，香味飘了一街。',
                    rain='伞够大，淋不着。水渠里的水声大了一点。')),
    dict(id='tide_saw', at=(36, 28), do='seat', verb='坐上去', name='船板跷跷板',
         seats=[(-32, -31, 'seesaw', 6, -10), (32, -31, 'seesaw', 2, -10)],
         lines=dict(day='咯吱。这块板以前在海上，现在也还是一上一下的。', night='咯吱，咯吱。轻一点，隔壁睡了。', rain='板子湿漉漉的，咯吱变成了咕叽。')),
    dict(id='tide_board', at=(42, 23), do='seat', verb='把脸伸进去', leave='不照了', name='照相馆的立牌',
         seats=[(2, -42, 'peek', 0, -18), (24, -42, 'peek', 0, -18)],
         lines=dict(day='洞刚好露出一张脸。弥生说，笑大一点。', night='黑乎乎的，也得笑一个。', rain='脸湿了，身子没湿。')),
    dict(id='tide_bell', at=(58, 10), do='bell', verb='敲钟', name='瞭望台的雾钟',
         stand=((-12, -2, 4), (13, -2, 4))),
    dict(id='tide_float', at=(52, 20), do='float', verb='放纸船', name='水渠',
         aim=(1, 0), stand=((0, -9, 6), (0, 11, 6))),
    dict(id='tide_paint', at=(9, 34), do='paint', verb='刷一刷', name='待修的小船',
         stand=((-15, -2, 4), (17, -2, 4))),
    dict(id='tide_pot', at=(40, 35), do='pot', verb='摇绞盘', name='蟹笼',
         aim=(-1, 0), stand=((0, 0, 2), (-24, -13, 0))),
    dict(id='tide_scale', at=(34, 33), do='weigh', verb='称一称', name='鱼市的大秤',
         stand=((-17, 0, 4), (19, 0, 4))),
    dict(id='tide_skip', at=(56, 38), do='skip', verb='打水漂', name='扁石头',
         water=True, aim=(0, 1), stand=((-10, 0, 0), (13, 0, 0))),
    dict(id='tide_kite', at=(41, 8), do='kite', verb='放风筝', name='风筝架',
         aim=(0, -1), stand=((-8, 2, 4), (22, 2, 4))),
    dict(id='tide_caught', at=(52, 11), do='look', verb='看看', name='挂着风筝的树',
         lines=dict(day='风筝挂住了，扔鞋去够。鞋也挂住了，扔扫帚去够。……现在都在树上。',
                    night='椅背上夹着张纸条：「明天借梯子。」纸条已经晒黄了。',
                    rain='鞋里接了小半鞋雨水。扫帚尖上滴答，滴答。')),
    # The beaches: shells in order of size, and somebody asleep under the sand.
    dict(id='tide_shells', at=(6, 36), do='look', verb='看看', name='一排贝壳', aim=(0, 1),
         lines=dict(day='贝壳从小排到大，最后空着一个大圈。圈里写着：「还没找到这么大的」。',
                    night='贝壳从小排到大，照着月亮，一颗比一颗亮。最后那个圈还空着。',
                    rain='最大的那只贝壳接满了雨水，像一只小碗。')),
    dict(id='tide_tail', at=(59, 37), do='look', verb='看看', name='沙堆里的尾巴',
         lines=dict(day='沙堆里伸出一截粉色的尾巴，晃一下，又晃一下。旁边插着小牌子：「没丢，在睡觉」。',
                    night='尾巴还在这儿。小牌子换了一块：「还在睡」。',
                    rain='雨落在尾巴上，它一点也不在乎。小牌子上写着：「没丢，在睡觉」。')),
    # The tree with Acheng's ribbon, until the lane behind it leads to the lake.
    dict(id='tide_ribbon', at=(49, 22), do='look', verb='看看', name='系着丝带的树', until='starfall_lake',
         lines=dict(day='树上系着一条红丝带，是阿澄系的。后面的小路让芦苇盖住了，这阵子还过不去。',
                    night='红丝带在黑地里也看得见。后面的小路这阵子还过不去。')),
    # Roads that are not open yet: a fence, and what lies about there.
    dict(id='tide_west_shut', at=(7, 24), do='look', verb='看看', name='拦路的围栏', shut='rocky_shore',
         aim=(-1, 0), walls=((5, 24), (5, 25), (5, 23), (2, 23), (3, 23), (4, 23), (5, 26), *block(2, 24, 4, 26)),
         lines=dict(day='木牌上写着「浪把栈道的板子卷走了，修好再走」。旁边堆着新锯的木板。', night='围栏上挂着一盏灯。那头黑乎乎的，浪声很近。')),
    dict(id='tide_east_shut', at=(56, 24), do='look', verb='看看', name='拦路的围栏', shut='white_sand',
         aim=(1, 0), walls=((58, 22), (58, 23), (58, 24), (60, 21), (59, 25), (60, 25), *block(59, 22, 61, 24)),
         lines=dict(day='木牌上写着「沙子把路埋了，正在挖」。桶里还插着一把铲子。', night='围栏上挂着一盏灯。今天挖到这里，沙堆又高了一点。')),
    dict(id='tide_trail_shut', at=(20, 14), do='look', verb='看看', name='拦路的围栏', shut='evergreen_wood',
         walls=((18, 13), (19, 13), (20, 13), (21, 13)),
         lines=dict(day='木牌上写着「大风刮倒了一棵树，锯开了再走」。锯子还卡在树干里，旁边一堆新锯末。',
                    night='围栏上挂着一盏灯。树锯了一半，留了张纸条：「明天接着锯」。',
                    rain='木牌上写着「大风刮倒了一棵树，锯开了再走」。锯末泡了雨，软乎乎的，像一碗燕麦粥。')),
    # North, until Ampharos is looked after: the note is Uncle Qiao's.
    dict(id='tide_north_shut', at=(32, 6), do='look', verb='看看', name='拦路的围栏', shut='windmill_meadow',
         aim=(0, -1), walls=tuple(block(30, 3, 34, 5)),
         lines=dict(day='木牌上贴着张纸条：「去风车草原的，先到灯塔下来找我一趟。乔叔」。',
                    night='围栏上挂着一盏灯，照着一张纸条：「去风车草原的，先到灯塔下来找我一趟。乔叔」。')),
    # The ferry: before the bay is part of the story it waits here. The same waves took the boards of the boardwalk.
    dict(id='tide_ferry_shut', at=(36, 39), do='look', verb='看看', name='渡船', shut='shipwreck_bay',
         aim=(1, 0), walls=(),
         lines=dict(day='船靠着没走。窗上贴着张纸条：「对岸的码头在修，修好就开」。',
                    night='船靠着没走，在黑地里轻轻晃。窗上贴着张纸条：「对岸的码头在修，修好就开」。',
                    rain='船靠着没走，雨篷嗒嗒响。窗上贴着张纸条：「对岸的码头在修，修好就开」。')),
    dict(id='tide_home_farm', at=(6, 14), do='knock', verb='敲门', name='果园人家'),
    dict(id='tide_home_stairs', at=(15, 23), do='knock', verb='敲门', name='蓝墙人家'),
    dict(id='tide_home_balcony', at=(21, 23), do='knock', verb='敲门', name='阳台人家'),
    dict(id='tide_home_attic', at=(39, 21), do='knock', verb='敲门', name='阁楼人家'),
    dict(id='tide_home_pink', at=(57, 29), do='knock', verb='敲门', name='粉墙人家'),
]
