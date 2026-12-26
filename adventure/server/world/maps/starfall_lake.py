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


def block(x0, y0, x1, y1):
    return tuple((x, y) for y in range(y0, y1+1) for x in range(x0, x1+1))


SOLID = {
    'sl_bath': [(x, y) for y in (-1, 0) for x in range(4)],
    'sl_hut': [(x, y) for y in (-2, -1, 0) for x in range(-2, 3)],
    'sl_halves': [(x, y) for y in (-2, -1, 0) for x in range(-2, 3)],
    'sl_star': [(x, y) for y in (-1, 0) for x in (-1, 0, 1)],
    'sl_lamp': row_of(1), 'sl_scope': row_of(1), 'sl_bench': row_of(2), 'sl_rack': row_of(3), 'sl_bottles': row_of(1),
    'sl_shelf': row_of(3), 'sl_planted': row_of(3), 'sl_rock': row_of(1),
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
    ('sl_bath', 37, 5), ('sl_scope', 10, 7), ('sl_bench', 26, 5), ('sl_bottles', 52, 3), ('sl_rock', 15, 4, 1), ('sl_rock', 47, 6, 0),
    # Auntie Sedge's yard in the west, the ferry stage and what the lake gave back
    ('sl_rack', 3, 30), ('sl_mat', 3, 33), ('sl_shelf', 4, 36), ('sl_rock', 20, 33, 1), ('sl_rock', 46, 33, 0),
    ('sl_boat', 39, 31, 0),
    # The meadow in the south west: an old boat full of flowers, a drifted trunk, stones
    ('sl_planted', 16, 42), ('sl_rock', 10, 41, 1), ('sl_rock', 21, 43, 0), ('sl_sedge', 12, 39, 1), ('sl_sedge', 17, 40, 2),
]
DECALS = [
    ('lake_ground', 0, 0, 63, 47, GROUND_PLAN),
    ('daisies', 3, 38, 13, 43), ('flowers', 14, 39, 24, 44), ('daisies', 49, 43, 55, 44), ('flowers', 4, 14, 6, 17), ('daisies', 40, 3, 46, 5),
]
PLAY = [
    # Nobody is asked in: the hut is Auntie Sedge's own, and she is mostly out among the reeds.
    dict(id='lake_hut', at=(4, 20), do='look', verb='看看', name='芦苇屋的门帘',
         lines=dict(day='门帘后面飘出一股干芦苇的香味。别人家，不好随便进。',
                    night='门帘缝里漏出一点灯光。这么晚了，不吵人家了。',
                    rain='雨点打在芦苇顶上，沙沙沙沙。屋檐底下一滴也没漏。')),
    # Roads that are not open yet: a rope of reed between posts, a lantern, and a board that says why.
    dict(id='lake_north_shut', at=(32, 6), do='look', verb='看看', name='拦路的草绳', shut='red_rock_valley', aim=(0, -1),
         walls=block(30, 3, 34, 5),
         lines=dict(day='木牌上写着「坡上滚石头，搬完再走」。旁边已经码了整整齐齐一小堆。',
                    night='草绳上挂着一盏灯。坡上静悄悄的，今天的石头搬完了，明天的还没滚下来。')),
    dict(id='lake_east_shut', at=(56, 24), do='look', verb='看看', name='拦路的草绳', shut='fog_woods', aim=(1, 0),
         walls=block(58, 23, 61, 25),
         lines=dict(day='木牌上写着「雾太大，看不见桥那头。看得见了再走」。你看了看，确实看不见。',
                    night='草绳上挂着一盏灯。灯光照出去三步，就被雾吃掉了。')),
    dict(id='lake_south_shut', at=(32, 39), do='look', verb='看看', name='拦路的草绳', shut='shipwreck_bay',
         walls=block(30, 41, 34, 44), aim=(0, 1),
         lines=dict(day='木牌上写着「水渠漫上来了，路是软的，干了再走」。底下有个很深的脚印，看来有人没信。',
                    night='草绳上挂着一盏灯。路那头咕嘟咕嘟的，水还没退。')),
    dict(id='lake_halves_blue', at=(50, 40), do='knock', verb='敲门', name='蓝色的半边'),
    dict(id='lake_halves_red', at=(54, 40), do='knock', verb='敲门', name='红色的半边'),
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
         lines=dict(day='船没解开，水自己一晃一晃的。坐着不动，也像走了很远。', night='船边全是星星。船一晃，它们就散开，过一会儿又聚回来。',
                    rain='雨点在船边敲出一圈一圈的水纹。船里也积了一点，脚得抬着。')),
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
    dict(id='lake_mat', at=(4, 34), do='look', verb='看看', name='没编完的席子',
         lines=dict(day='席子编到最后一个角，停住了。角上留着几根长长的芦苇，等人回来。', night='席子上躺着一片月光，正好一人宽。',
                    rain='席子卷起来了一半，另一半没来得及。')),
    dict(id='lake_sluice', at=(40, 33), do='look', verb='看看', name='小水闸', aim=(1, 0),
         lines=dict(day='湖水从木板缝里挤过去，一出来就跑快了。前面是大海，它大概听说了。', night='水声到了夜里特别大，好像一直在说「快到了，快到了」。',
                    rain='下雨天水多，两扇木板都在抖。')),
    dict(id='lake_frogs', at=(46, 43), do='look', verb='听一听', name='青蛙池',
         lines=dict(day='池子里安安静静的。你一走开，身后就「呱」了一声。', night='呱。呱呱。呱。左边的问，右边的答，谁也不让谁。',
                    rain='全都出来了，叫得比雨还响。')),
]
