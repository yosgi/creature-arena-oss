"""North Wind Mountain: a deep gorge splits the snow mountain in two, and a bridge makes one family of the four
households on both sides. While it is down they call across the wind; once it stands a pot of soup can walk over it.

The whole ground is one drawing. Its letters say both what a cell is (LAND) and how it looks
(web/maps/north_wind_ground.js reads the same drawing). Places of the story are in world/north_map.py.
"""

# M rock of the mountain, K a low ledge, V the gorge, B the bridge (a wall until it stands, see north_walls), d trodden
# road, c the path along the cliff, b the small log bridge, v the frozen brook, s the sledge run, i the frozen pond,
# F the fold, # what the page draws (snowmen, stump, snow lamp, round stone), R a single boulder, T a tree, . snow.
GROUND_PLAN = '''
MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM
MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM
MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMdddMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM
MMMMMMMMMMMMMMvvvMMMMT.....TTMMdddMM............MM.......TMMMMMM
MMM...........vvv...T........MMdddMM........................MMMM
MMMcccccccccccbbbccccccccccccMMdddMM.......................MMMMM
MMMcccccccccccbbbccccccccccccccddddddddddd.............VVVVVVVVV
MMMccMMMMVVVVVVVVVVVV.........ddddd...########....VVVVVVVVVVVVVV
MMMccMMMVVVVVVVVVVVVVVV.......ddddd..........VVVVVVVVVVVVVVVVVVV
MMMccMMVVVVVVVVVVVVVVVVVVVVVVVVBBBVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
MMMccMVVVVVVVVVVVVVVVVVVVVVVVVVBBBVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
MMMccMVVVVVVVVVVVVVVVVVVVVVVVVVBBBVVVVVVVVVVVVVVVVVVVVVMMMMMMMMM
MMMccMVVVVVVVVVVVVVVVVVVVVVVVVVBBBVVVVVVVVVVVVVVVVMMMMMMMMMMMMMM
MMMccMMVVVVVVVVVVVVVVVVVVVVVVVVBBBVVVVVVVVVVV..KKKKKKKKKKKKMMMMM
MMMccMMMVVVVVVVVVVVVV.......dddddddddd.........KKK......KKKMMMMM
MMMcc.................T....dddddddddddd....................MMMMM
MMMcc......FFFFFFFF.........ddddddddd........................MMM
MMMcc......F......F........#ddddddddd......T.T....ddddddd....MMM
MMMcc......F.................dddddddd............dddddddd....MMM
MMMccddddd.F.................dddddddddddddd.....dddddddddd...MMM
MMMcddddd..F......F..........dddddddddddddddd..ddddddddddd...MMM
MMMcdddd...FFFFFFFF.........dddddd........ddddddddddddd......MMM
MMM.dddd.................dddddddddd..........dddddddddddddd..MMM
MMddddddddddddd........ddddddddddddd....T.........ddddddddddddMM
MMdddddddddddddddddddddddddd....dddd..TT.....T........ddddddddMM
MMddddddddddddddddddddddd.......dddd..........T.........ddddddMM
MMMTTT.........................dddd...KKKMMMMM...............MMM
MMMMT...................T.....dddd...sss.MM.................MMMM
MMMM.........................dddd....sss.MM...........#....MMMMM
MMMM.........................ddd.....sss.MM..RR............M.MMM
MMMMT........................ddd.....ssssMM..............R...MMM
MMMMT........................ddd......sssMM..........R..RR...MMM
MMMM...................ddddddddd......sss..M.................MMM
MMMM.T..#..............ddddddddd......ssss.M...RR.........MMMMMM
MMMMT........................dddd......sss.MMM............MMMMMM
MMMMT.........................dddd.....sss.MMMMM...MMMMMM..MMMMM
MMMM.T.........................dddd....sss.M..............MMMMMM
MMMM............................dddd..ssss.....iiiiiiii...MMMMMM
MMMMT....................T......dddd.ssss....iiiiiiiiiiii.M..MMM
MMMMTT...T.....................dddd.sssss...iiiiiiiiiiiiii...MMM
MMMMT.T...T.......TT......T.T..ddd..ssss.....iiiiiiiiiiiiiM..MMM
MMMMT.................T....TTMMdddMM..........iiiiiiiiiii.M..MMM
MMMMTT.............T....T...MMMdddMM............iiiiii....MMMMMM
MMMMTTTTTT......T...T..T..TTMMMdddMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM
MMMMTTTTTTTTTTTTTTTTTTTTTTTTMMMdddMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM
MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMdddMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM
MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM
MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM
'''.split()
LAND = dict(M='#', K='#', B='=', d='=', c='=', b='=', v='#', s='.', i='.', F='#')
BLOCKED = '#MKvF'


def shape(rows, pave):
    for y, line in enumerate(GROUND_PLAN):
        for x, letter in enumerate(line):
            rows[y][x] = LAND.get(letter, letter)


def quiet(x, y):
    """No wild creature on the bridge heads, in the fold and on the snow where the sheep run, in the yard on the
    northern side, before the tea stall, where the iron pot is put down, on the sledge run and on the cliff path."""
    return (11 <= x <= 30 and 15 <= y <= 22 or 26 <= x <= 44 and 13 <= y <= 20 or 26 <= x <= 50 and 2 <= y <= 8
            or 20 <= x <= 33 and 28 <= y <= 36 or 46 <= x <= 52 and 27 <= y <= 32 or 35 <= x <= 42 and 26 <= y <= 42
            or 47 <= x <= 58 and 14 <= y <= 20 or x <= 4)


def block(x0, y0, x1, y1):
    return tuple((x, y) for y in range(y0, y1+1) for x in range(x0, x1+1))


def row_of(n):
    return [(k, 0) for k in range(n)]


SIZE = dict.fromkeys(('north_shed', 'north_farm', 'north_forge', 'north_stall', 'north_home'), 2)
SOLID = {
    'nw_break': row_of(3), 'nw_hay': row_of(1), 'nw_wool': row_of(3), 'nw_cans': row_of(1), 'nw_lamp': row_of(1), 'nw_saw': row_of(2),
    'nw_planks': row_of(2), 'nw_echo': row_of(1), 'nw_bench': row_of(2), 'nw_wood': row_of(2), 'nw_sleds': row_of(1),
    'nw_goal': row_of(3), 'nw_logs': row_of(3), 'nw_cellar': row_of(3), 'nw_harp': row_of(3), 'nw_vane': row_of(1), 'nw_hut': row_of(3),
    'nw_bellows': row_of(2), 'nw_anvil': row_of(1), 'nw_ore': row_of(1), 'nw_rail': [(0, k) for k in range(6)], 'nw_wash': row_of(3),
    'nw_rock': row_of(1), 'nw_barrel': row_of(1),
}
PROPS = [
    # Aunt Qiu's farm: hay for the winter, milk cans, wool hung up to dry.
    ('nw_hay', 10, 17), ('nw_cans', 10, 20), ('nw_wool', 9, 22), ('nw_hay', 21, 16, 1),
    # The bridge head and Mubo's yard: timber, the saw horse, the stump.
    ('nw_saw', 42, 18), ('nw_planks', 43, 16), ('nw_barrel', 40, 15),
    # Uncle Tie's forge: bellows, anvil, ore, the rails of the mine.
    ('nw_bellows', 48, 16), ('nw_anvil', 57, 17), ('nw_ore', 57, 15), ('nw_rail', 59, 16), ('nw_ore', 58, 15, 1),
    # The stones that answer, one on each rim.
    ('nw_echo', 25, 14), ('nw_echo', 25, 8, 1),
    # The northern side: a shelter on the way, the washing line of the house, the ice harp and the vane at the wind gap.
    ('nw_hut', 21, 4), ('nw_wash', 36, 3), ('nw_bench', 50, 4), ('nw_harp', 54, 3), ('nw_vane', 53, 6),
    ('nw_rock', 57, 5), ('nw_rock', 28, 4, 1),
    # Hoppip's slope: woven hurdles that hold off the wind.
    ('nw_break', 11, 31), ('nw_break', 18, 29, 1), ('nw_break', 15, 37, 2),
    # The tea stall, the clearing of the Machop, the snow cellar.
    ('nw_bench', 27, 34, 1), ('nw_wood', 21, 31, 1), ('nw_logs', 13, 40), ('nw_cellar', 21, 37), ('nw_barrel', 28, 29, 1),
    # The sledge run and its finish.
    ('nw_sleds', 35, 26), ('nw_goal', 37, 42),
    # The boulder field and the pond.
    ('nw_rock', 58, 26, 1), ('nw_rock', 46, 32), ('nw_rock', 43, 38, 1), ('nw_rock', 57, 42),
    # Lamps where the roads bend.
    ('nw_lamp', 13, 22), ('nw_lamp', 26, 25), ('nw_lamp', 36, 23), ('nw_lamp', 33, 30), ('nw_lamp', 29, 36), ('nw_lamp', 41, 21), ('nw_lamp', 53, 25),
]
DECALS = [('north_ground', 0, 0, 63, 47, GROUND_PLAN)]
PLAY = [
    # The pass behind the bridge lies under a snow slide until Machamp comes over and clears it (stories/north_stage.py).
    dict(id='north_pass_shut', at=(32, 6), do='look', verb='看看', name='塌下来的雪', shut='maple_wood', aim=(0, -1),
         walls=block(31, 2, 33, 5),
         lines=dict(day='木牌上写着「雪塌了，要个力气大的来铲」。底下添了一行小字：「小棠试过了，不行」。',
                    night='雪墙比人还高，月光照得它发青。木牌上写着「雪塌了，要个力气大的来铲」。')),
    dict(id='north_sled', at=(36, 27), do='sled', verb='坐雪橇', name='雪橇道', aim=(1, 0)),
    dict(id='north_echo_s', at=(25, 15), do='echo', verb='喊一声', name='会回话的石头'),
    dict(id='north_echo_n', at=(25, 7), do='echo', verb='喊一声', name='会回话的石头', aim=(0, 1), face=0),
    dict(id='north_saw', at=(43, 19), do='try', verb='拉锯', name='锯木架', work=[(-26, -12, 6), (26, -12, 2)], hold=1.8,
         turns=('嘶啦，嘶啦。锯末落在雪上，闻着是甜的。', '锯到一半，木头「咔」地自己断了。', '滚下来一片圆木片，年轮数到十三圈。'),
         pair='你拉过来，我拉过去。木头一下就断成了两截。'),
    dict(id='north_bellows', at=(49, 17), do='try', verb='拉风箱', name='炉子的风箱',
         turns=('呼——炉火一下亮了，半边雪地都红了。', '呼哧，呼哧。火苗蹿得比人还高。', '铁叔在里头喊：「行啦行啦，再吹房子要飞了！」'),
         pair='一个推，一个拉，炉膛里轰的一声。铁叔吓得把锤子都掉了。'),
    dict(id='north_cart', at=(58, 19), do='cart', verb='推一把', name='矿车', aim=(1, 0)),
    dict(id='north_tea', at=(28, 35), do='seat', verb='坐下', name='茶棚的长凳',
         seats=[(-24, -28, 'sit', 0, -12), (0, -28, 'sit', 0, -12)],
         lines=dict(day='茶杯捧在手里，半天才不烫。山谷那头有人在喊什么，听不清，好像是高兴的事。',
                    night='灯笼照着一小块雪地。茶一凉，暖婆婆就悄悄换一杯热的。',
                    rain='雪一落到茶棚顶上就没声音了。只剩水壶在咕嘟咕嘟。')),
    dict(id='north_logs', at=(14, 41), do='try', verb='抬圆木', name='腕力们的圆木',
         turns=('你抬起一头，另一头还赖在雪里。旁边的脚印又小又深，有谁天天在这儿练。', '嘿——哟——还是只抬起来一头。一个人不行。', '你歇了口气，拍拍圆木。它不算重，它就是长。'),
         turns_late=('你抬起一头，另一头还赖在雪里。旁边的脚印又小又深，不知道是谁练到这么晚。', '嘿——哟——还是只抬起来一头。一个人不行。', '你歇了口气，拍拍圆木。它不算重，它就是长。'),
         pair='一人一头，嘿——哟！圆木稳稳地离了地，雪从上面哗啦啦地滑下来。'),
    dict(id='north_ice', at=(50, 36), do='look', verb='看冰底下', name='镜子冰湖', aim=(0, 1),
         lines=dict(day='冰底下，一条大鱼慢慢游过来，停住了。它也在看你。', night='冰底下黑黑的。过了一会儿，两只圆眼睛亮了一下。',
                    rain='雪在冰面上铺了薄薄一层。你擦出一个圆圈，底下正好有条鱼路过。')),
    dict(id='north_harp', at=(55, 4), do='try', verb='敲冰柱', name='冰琴',
         turns=('叮。最短的那根，声音最高。', '咚——最长的那根，尾音在山谷里转了一圈。', '叮、咚、叮。对岸有谁跟着哼了半句。', '这根裂了一道，声音哑哑的，也好听。'),
         pair='一人一根轮着敲，居然敲成了一首歌。'),
    dict(id='north_bench', at=(50, 5), do='seat', verb='坐下', name='风口的长椅',
         seats=[(0, -26, 'sit', 0, -14), (24, -26, 'sit', 0, -14)],
         lines=dict(day='风从谷底往上吹，雪花是往天上飞的。', night='对岸的窗子亮了一扇，又亮了一扇。',
                    rain='雪一片一片，都往对岸飘。喊一声，声音也跟着飘过去了。')),
    dict(id='north_hut', at=(22, 5), do='look', verb='避避风', name='避风亭',
         lines=dict(day='一站进来，风声就小了。柱子上刻着一道一道的身高，最矮的一道写着「小棠，五岁」。',
                    night='亭子里挂着一盏小灯，油刚添过。有人每天都从这儿走。',
                    rain='雪从亭子两边斜着过去，正好漏掉你。')),
    dict(id='north_fall', at=(12, 5), do='look', verb='看冰瀑', name='冻住的小瀑布', aim=(2, -1), eye=(15, 9),
         lines=dict(day='整条瀑布跳到一半，冻住了。冰里头夹着一片红叶，是从山那边漂来的。',
                    night='冰瀑青幽幽的，里面像点着灯。', rain='新雪盖在冰瀑上，毛茸茸的。红叶还在里头。')),
    dict(id='north_man', at=(41, 15), do='build', top=5, verb='堆雪人', name='谷边的雪堆',
         steps=('先滚一个大雪球。越滚越大，差点推不动。', '再滚一个小的，摞上去，拍拍紧。', '两颗小石子当眼睛。它看见你了。', '一根胡萝卜！鼻子歪一点，更像样。',
                '围上旧围巾，堆好啦！它朝着对岸，站得笔直。'),
         full='它站得好好的，朝着对岸。明早太阳一晒，就没有了。'),
    # Hoppip's slope: whoever drifts too far finds home by this light.
    dict(id='north_lamp', at=(10, 33), aim=(-1, 0), do='build', top=5, verb='堆雪灯', name='毽子草的雪灯',
         steps=('滚几个雪球，围成一个圈。', '再摞一圈，中间留个洞。', '最上面盖一个。手套全湿了。', '暖婆婆给的蜡烛头，小心放进去。', '点着啦！雪球一个个亮起来，像一窝小月亮。'),
         full='雪灯亮着。飘远的毽子草看见光，就认得回来的路了。'),
    # The boulder field, where somebody small likes everything that glitters.
    dict(id='north_geode', at=(56, 28), aim=(-1, 0), do='build', top=3, verb='敲一敲', name='圆滚滚的石头',
         steps=('咚。石头没事，手麻了。', '咔。裂开一条缝，里面闪了一下。', '啪！里面是空的，长满了蓝水晶，像一间小房子。'),
         full='蓝水晶一闪一闪。旁边的大石头后面，有谁咽了一下口水。'),
    dict(id='north_door', at=(7, 19), do='barn', verb='敲敲门', name='秋嫂的羊舍'),
    dict(id='north_cellar', at=(22, 38), do='look', verb='掀开看看', name='雪窖',
         lines=dict(day='白菜一颗挨一颗，盖着稻草，像在睡觉。你把门轻轻关上了。', night='里头黑漆漆的，一股萝卜味。你把门轻轻关上了。')),
]
