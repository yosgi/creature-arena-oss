"""Starfall Lake: a wide, quiet mountain lake so still that the stars fall into it, crossed by a long
boardwalk that takes corners. Everybody who lives here waits for something.

The whole ground is one drawing. Its letters say both what a cell is (LAND) and how it looks
(web/maps/starfall_lake_ground.js reads the same drawing).
"""

# d path of earth and needles, s pebbles, m wet ground, g flagstones of the star terrace, S steps, K rock ledge,
# b boardwalk, B footbridge, v brook, w weir, r tall reeds, o stepping stones, i island and j islet (water here;
# regions.py and seas.py put the land there, which cannot be reached on foot), x and e the road and the bridge beyond
# the cell that leaves the map, u a gap among the trees that nobody can get to.
GROUND_PLAN = '''
TTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT
TTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT
TTTTTT....TTT...TTTTTTT..TTTTTTddd.TTTTTT...TTTTTTvv...TTTTTuTTT
TTTTTT.......K.TTTTTTTT.TTTuTT.ddd.T.TT......TTTT.vv...TTTTTuuTT
TTTTTT.......K..TTTTTT...TTTT.Tddd.T.......,,,,,,,vv..TTTTTTTuTT
TT......gggg.K........ddd......ddd...........,,,..vv.TTTTTTTTTTT
TTT.....gggg.K....ddddddddddddddddddddddddd.......vv..TTTTTTT.TT
TTT.....gggg.K..ddddddssssssssssddsssssssdddddddddBB...TTTTT..TT
TTTT.ggggggg.Kddds.ssss~~~~~~~~~~~~~~~~~~~~~sssdddBBdd...T....TT
TTTTgggggggg.Kddssss~~~~~~~~~~~~~~~~~~~~~~~~~~~ssdvv.........TTT
TTT..ggggggg.Kddss~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~svvdd.....TTTTT
TT.....gg....Kddss~~~~~~~~~~~~~iii~~~~~~~~~~~~~~~~vvsdd..TTTTTTT
TTTKKKKSSKKK.dds~~~~~~~~~~~~~iiiiii~~~~~~~~~~~~~~~~~ssd.......TT
TTTKKKKSSKKKdds~~~~~~~~~~~~~iiiiiiii~~~~~~~~~~~~~~~~~sdd..TTTTTT
TTTT......ddds~~~~~~~~~~~~~~iiiiiiii~~~~~~~~~~~~~~~~~sdd.TTTTTTT
TTT,,,.ddddds~~~~~~~~~~~~~~~~iiiiii~~~~~~~~~~jjj~~~~~~sddTTTT.TT
TT.,,,.dddds~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~jjj~~~~~~sddTTTT.TT
TT.,,,.ddds~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~sddTTT..TT
TT.....ddds~~~~~~~~~~~~~~~~~~~~~bb~~~~~~~~~~~~~~~~~~~~~dd.....rr
TT.....dds~~~~~~~~~~~~~~~~~~~~~~bb~~~~~~~~~~~~~~~~~~~~~dd..m.rr~
TTT.d..ddd~~~~~~~~~~~~~~~~~~~~~bbbb~~~~~~~~~~~~~~~~~~~~dd.mmrr~~
TTT.d...dd~~~~~~~~~~~~~~~~~~~bbbbbbbbbbbbbbbbbb~~~~~~~~ddmmrr~~~
TT..d...dd~~~~~~~~~~~~~~~~bbbbbbbbbbbbbbbbbbbbb~~~~~~~~ddmr~~~~~
xxdddddddbbbbbbbbbbbbb~~~~bbbbbbbbbbbbbbbbbbbbb~~~~~~~~dbbbbbbee
xxdddddddbbbbbbbbbbbbb~~~~~~bbbbbbbbb~~~~~~~bbbbbbbbbbbbbbbbbbee
xxdddddddbbbbbbbbbbbbb~~~~~~bbbbbbbbb~~~~~~~bbbbbbbbbbbbbbbbbbee
TTT....ddm~~~~~~~~~bbbbbbbbbbbbbbbbbb~~~~~~~bbbbbbbbbbbbd~~~~~~~
TTmmmm.ddm~~~~~~~~~bbbbbbbbbbbbbbbbbb~~~~~~~~~~~~~~~~~sddmrr~~~~
TTmmmmmddmm~~~~~~~~bbbbbbbbbbbbbbbbbb~~~~~~~~~~~~~~~~~sddmmrr~~~
TTmmmmmddmmm~~~~~~~~~~~~~~~~~~~~~~~~bb~~~~~~~~~~~~~~~ssdd.mmrr~~
TTmmmmmddmmm~~~~~~~~~~~~~~~~~~~~~~~~bb~~~~~~~~~~~~~~ssddd..m.rr~
TTmmmmmddmmms~~~~~~~~~~~~~~~~~~~~~~~bb~~~~~~~~~~~~sssddd...T..rr
TTTTT..ddd..ss~~~~~~sssss~~~~~sssrrsbb~~~wwssssssss.ddd...TTTTTT
TTTT....ddd.s~~bbb~~s..ss~~~~~sssrr.bbsssvv.......dddd....TTTTTT
TTT......ddds~~bbb~~s...s~~~~~sddddd.....vv..dddddddd...TTTTTTTT
TTT.......ddd~~bbb~~sdddsKKKKKdddddddddddBBddddddddd.....TTTTTTT
TTT........ddd~bbb~~.ddddddddddddddddddddBBddddd..TTTTTT...TTTTT
TT..........dd.dddddd...dddddddddd...,,,.vv...dT........,,,.TTTT
TTTT........dddddddddddddddddd..dd..TTT,.vv..~o~~......,,,,,TTTT
TTTT.T..,,,,,dd.ddddddddd.......dd..TTTT.vv.~~o~~~......,,T..TTT
TTuTTTTT,,,,,,,....,,,,,,,T....ddd...TTT.vv.~~o~~~d...d.TTTTTuTT
TTTTTTTTT,,,,,,,....,,,,T..TT..ddd..TTTT.vv.~~o~~~d...d.TTTTTuTT
TTTTTTTTT,,,,,,..........TTTTT.ddd.TTTTT.vv..~o~~ddddddTTTTTTTTT
TTTTTTTTTT..,...........TTTTTT.dddTTTTTT.vv...ddd.......TTTTTuTT
TTTTTTTTTTTTTT..........TTTTT..dddTTTTT..vv.TT....,,,,,TTTTTTuTT
TTTTTTTTTTTTTTT.....TTTTTTT...TdddTTTTT..vvTTTTT..,,,,TTTTTTTTTT
TTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTvvTTTTTTTTTTTTTTTTTTTTT
TTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT

'''.split()
LAND = dict(d='=', s='.', m='.', g='=', S='=', K='#', b='+', B='=', v='~', w='#', r='#', o='+', i='~', j='~', x='#', e='#', u='#')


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


def block(x0, y0, x1, y1):
    return tuple((x, y) for y in range(y0, y1+1) for x in range(x0, x1+1))


SOLID = {
    'sl_bath': [(x, y) for y in (-1, 0) for x in range(4)],
    'sl_halves': [(x, y) for y in (-2, -1, 0) for x in range(-2, 3)],
    'sl_star': [(x, y) for y in (-1, 0) for x in (-1, 0, 1)],
    'sl_lamp': row_of(1), 'sl_scope': row_of(1), 'sl_bench': row_of(2), 'sl_rack': row_of(3), 'sl_bottles': row_of(1),
    'sl_shelf': row_of(3), 'sl_planted': row_of(3), 'sl_rock': row_of(1), 'sl_pile': row_of(1),
}

COVERS = {
    'sl_reeds': (-29, -53, 29, 1), 'sl_stakes': (-35, -30, 34, 1), 'sl_lamp': (-6, -54, 21, 1), 'sl_roof': (-24, -79, 48, 0),
    'sl_bottles': (-40, -94, 38, 1),
}


def rail(y, first, last, floats=()):
    """The rail on the lee side of the boardwalk; the open side looks out over the lake."""
    return [('sl_rail', x, y, 2 if x == last else 1 if x in floats else 0) for x in range(first, last+1)]


PROPS = [
    # The house the two brothers have divided, the star hut on the hill. Auntie Sedge's hut can be entered: see
    # rooms/starfall_lake.py.
    ('sl_halves', 52, 39), ('sl_star', 9, 4),
    # The boardwalk: rails in the south only, a lamp at every corner. None where the story plays or somebody fishes.
    *rail(25, 10, 18, (12, 16)), *rail(28, 20, 35, (24, 31)), *rail(23, 39, 40), *rail(23, 42, 42),
    *rail(26, 47, 54, (50,)), *rail(25, 56, 61, (58,)), ('sl_notch', 41, 23),
    ('sl_lamp', 19, 28), ('sl_lamp', 29, 21, 1), ('sl_lamp', 36, 21), ('sl_lamp', 46, 21, 1), ('sl_lamp', 56, 27),
    ('sl_lamp', 7, 22, 1), ('sl_lamp', 38, 34), ('sl_lamp', 10, 37, 1),
    ('sl_roof', 34, 22),
    # Reeds where the ground says so, sedge around them.
    *[('sl_reeds', x, y, (x+y) % 3) for y, row in enumerate(GROUND_PLAN) for x, k in enumerate(row) if k == 'r'],
    # The water in the east is shallow and grown over: stakes of an old fish weir, and nothing swims there.
    ('sl_stakes', 60, 27, 0), ('sl_stakes', 61, 21, 1),
    ('sl_sedge', 3, 26, 0), ('sl_sedge', 5, 27, 1), ('sl_sedge', 9, 30, 2), ('sl_sedge', 10, 31, 0), ('sl_sedge', 11, 30, 1),
    # Low beside the cove, so that nobody at the post there is hidden.
    ('sl_sedge', 32, 32, 2), ('sl_sedge', 32, 33, 0),
    # The star hill, the north shore and the brook
    ('sl_bath', 37, 5), ('sl_scope', 10, 7), ('sl_bench', 26, 5), ('sl_bottles', 52, 3), ('sl_rock', 15, 4, 1), ('sl_rock', 47, 6, 0),
    # Auntie Sedge's yard in the west, the ferry stage and what the lake gave back
    ('sl_rack', 3, 30), ('sl_shelf', 4, 36), ('sl_rock', 20, 33, 1), ('sl_rock', 46, 33, 0),
    ('sl_boat', 39, 31, 0),
    # Beside the north road: the stones that have come down so far, piled up neatly.
    ('sl_pile', 35, 5),
    # The island, for whoever comes back over the water: a silver trunk to sit on. Nothing here is solid.
    ('sl_log', 29, 12), ('sl_sedge', 33, 12, 1), ('sl_sedge', 29, 15, 2),
    # The meadow in the south west: an old boat full of flowers, a drifted trunk, stones
    ('sl_planted', 16, 42), ('sl_rock', 10, 41, 1), ('sl_rock', 21, 43, 0), ('sl_sedge', 12, 39, 1), ('sl_sedge', 17, 40, 2),
]
DECALS = [
    ('lake_ground', 0, 0, 63, 47, GROUND_PLAN),
    ('daisies', 3, 38, 13, 43), ('flowers', 14, 39, 24, 44), ('daisies', 49, 43, 55, 44), ('flowers', 4, 14, 6, 17), ('daisies', 40, 3, 46, 5),
]
PLAY = [
    # Roads that are not open yet: a rope of reed between posts, a lantern, and a board that says why. In the east the
    # bridge is being mended: trestles stand across it, and behind them the planks are missing.
    dict(id='lake_north_shut', at=(32, 6), do='look', verb='看看', name='拦路的草绳', shut='red_rock_valley', aim=(0, -1),
         walls=block(30, 2, 34, 5),
         lines=dict(day='木牌上写着「坡上滚石头，搬完再走」。旁边已经码了整整齐齐一小堆。',
                    night='草绳上挂着一盏灯。坡上静悄悄的，今天的石头搬完了，明天的还没滚下来。')),
    dict(id='lake_east_shut', at=(56, 24), do='look', verb='看看', name='修桥的架子', shut='fog_woods', aim=(1, 0),
         walls=block(58, 23, 61, 25),
         lines=dict(day='木牌上写着「桥板松了，正在换。钉好了再走」。前头空了一截，看得见底下的水。',
                    night='架子上挂着一盏灯。灯光从空着的那一截漏下去，落在水面上。',
                    rain='木牌上写着「桥板松了，正在换」。底下添了一行小字：「下雨，歇一天」。')),
    dict(id='lake_south_shut', at=(32, 39), do='look', verb='看看', name='拦路的草绳', shut='shipwreck_bay',
         walls=block(30, 41, 34, 44), aim=(0, 1),
         lines=dict(day='木牌上写着「水渠漫上来了，路是软的，干了再走」。底下有个很深的脚印，看来有人没信。',
                    night='草绳上挂着一盏灯。路那头咕嘟咕嘟的，水还没退。')),
    dict(id='lake_halves_blue', at=(50, 40), do='halves', verb='敲门', name='蓝色的半边'),
    dict(id='lake_halves_red', at=(54, 40), do='halves', verb='敲门', name='红色的半边'),
    dict(id='lake_scope', at=(10, 8), do='look', verb='看一看', name='望远镜'),
    dict(id='lake_bench', at=(26, 6), do='seat', verb='坐下', name='漂来的长椅',
         seats=[(1, -26, 'sit', 0, -14), (23, -26, 'sit', 0, -14)]),
    # Warm water from the hill, before it runs into the lake: one sits on the far rim with the feet in it.
    dict(id='lake_bath', at=(38, 6), do='seat', verb='泡泡脚', name='热水池子',
         seats=[(4, -50, 'sit', 0, -8), (44, -50, 'sit', 0, -8)],
         lines=dict(day='脚趾头先进去，然后是脚后跟。烫、烫、烫……不烫了。', night='热气往上飘，星星在热气后面一抖一抖的。',
                    rain='头上是凉的，脚底是热的。谁也不想先起来。')),
    # The rowing boat beside the south branch; it stays tied up.
    dict(id='lake_boat', at=(37, 31), do='seat', verb='坐进去', name='系着的小船', aim=(1, 0),
         seats=[(50, -9, 'sit', 2, 4), (86, -9, 'sit', 6, 4)],
         lines=dict(day='船没解开，水自己一晃一晃的。坐着不动，也像走了很远。', night='船边全是星星。船一晃，它们就散开，过一会儿又聚回来。', dark='船底下黑漆漆的，一点光也没有。船轻轻一晃，水也不出声。',
                    rain='雨点在船边敲出一圈一圈的水纹。船里也积了一点，脚得抬着。')),
    # Only a partner that swims brings you here.
    dict(id='lake_log', at=(30, 12), do='seat', verb='坐下', name='岛上的老树干', seats=[(-20, -13, 'sit', 0, 10), (4, -13, 'sit', 0, 10)],
         lines=dict(day='从这儿看，栈道细细的一条，上面的人小得像蚂蚁。', night='四面都是星星。分不清哪边是天，哪边是湖。', dark='天上全是星星，湖里一颗也没有。湖黑黑的，像关了灯。',
                    rain='雨落在湖面上，从远到近，一片一片响过来。')),
    # What drifted in: bottles on the dead birch, everything else on the plank, for whoever has lost it.
    dict(id='lake_bottles', at=(52, 4), do='try', verb='敲一敲', name='瓶子树',
         turns=('叮。蓝瓶子的声音最高。', '咚。这只里面还剩一口湖水。', '叮，咚。旁边那只自己跟着响了。', '呜——风正好从瓶口吹过去，不是你敲的。'),
         pair='你敲一只，我敲一只。整棵树都跟着响了起来。'),
    dict(id='lake_shelf', at=(5, 37), do='look', verb='看看', name='湖还回来的东西',
         lines=dict(day='一只鞋，一只杯子，一把勺子，一个上了锁的小盒子。木板上刻着：「是你的就拿走，不是你的就擦一擦」。',
                    night='小盒子的锁孔里透出一点光。凑近一看，是一只萤火虫住进去了。',
                    rain='杯子接满了雨，鞋子也接满了雨。')),
    dict(id='lake_rack', at=(4, 31), do='look', verb='看看', name='晾着的芦苇',
         lines=dict(day='一捆一捆，从绿的晾到黄的。最黄的那捆一碰就沙沙响。', night='芦苇晾着没收，夜里凉，明天早上又得重新晒。',
                    rain='芦苇全淋湿了，白晾了。架子上夹着张纸条：「下雨不许叹气，苇姨」。')),
    dict(id='lake_mat', at=(7, 33), do='look', verb='看看', name='没编完的席子', aim=(-1, 0),
         lines=dict(day='席子编到最后一个角，停住了。角上留着几根长长的芦苇，等人回来。', night='席子上躺着一片月光，正好一人宽。',
                    rain='席子卷起来了一半，另一半没来得及。')),
    dict(id='lake_sluice', at=(40, 33), do='look', verb='开闸', name='小水闸', aim=(1, 0),
         lines=dict(day='木板吱呀呀升起来，湖水哗地跑了出去。前面是大海，它大概听说了。', night='闸一开，水带着一把星星跑了。水声一路喊着「快到了，快到了」。', dark='闸一开，黑黑的水慢吞吞地淌了出去。水渠里也没有星星。',
                    rain='雨天水多，闸一开，整条水渠都轰隆隆的。')),
    dict(id='lake_frogs', at=(46, 43), do='look', verb='打招呼', name='青蛙池',
         lines=dict(day='扑通。扑通，扑通……一只接一只，全跳下去了。水面上只剩几双眼睛。', night='呱声一下全停了。扑通，扑通。过了一会儿，有一只小声地问：「呱？」',
                    rain='雨里叫得正响，看见你，扑通扑通全下去了。反正都是湿的。')),
]
