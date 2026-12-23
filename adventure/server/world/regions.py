"""Immutable maps and two-way crossings shared by all rooms. Coordinates are local.

Every outdoor zone and room has a stable string id (tide_town, room.lighthouse), and saves only
store ids. The integer index used at runtime follows the order of the two tables below: zones
first (0..OUTDOORS-1), then rooms (OUTDOORS+i).
Only append to these tables; never insert, delete or rename an id. A new zone shifts the index of
every room, but saves map ids back to the new index (see saves.py and test_zones.py).
"""
from collections import deque
from math import cos, sin, hypot, dist, ceil, atan2
from random import Random
from world import town_map

from world import north_map

from world import map_detail
from world.gym_plans import PLANS as GYM_PLANS
from world import seas

TILE = 24
WIDTH, HEIGHT = 64, 48
PASSABLE = '.=+,'
# Outdoor zones. Attributes instead of fixed indexes:
# seed        offset of the terrain seed; keeps every generated cell as it is
# density     how sparse trees and rocks are
# stone       borders and obstacles are rock instead of trees
# coast       sea in the south
# shape       special terrain: river (river_x is its middle), lake, lava, bands (ore), ridges,
# hedges, pond, inlet
# wild        level range of wild partners
# sign        cell of the signpost
# night_rare  the second rarity of the pool is more likely at night
# rain_pichu  Pichu gather at this cell in the rain
# ambusher    a species that attacks without warning
# storm       zones Raikou may visit in a thunderstorm, taken in table order
# lava        the water is lava, so no fishing
ZONES = [
    dict(id='mist_pines', name='雾松林', seed=0, density=1.65, shape='river', river_x=23,
         wild=(5, 8), sign=(34, 21), night_rare=True),
    dict(id='north_wind', name='北风山', seed=1, density=2.5, stone=True, shape='ridges',
         layout='gorge', landmarks=north_map.HOUSES,
         wild=(5, 8), sign=(32, 28)),
    dict(id='moonview_cave', name='月见洞', seed=2, density=1.95, stone=True, shape='bands',
         wild=(5, 8), sign=(30, 22), night_rare=True),
    dict(id='red_rock_valley', name='赤岩谷', seed=3, density=2.05, stone=True, shape='lava',
         wild=(5, 8), sign=(29, 23), lava=True),
    dict(id='evergreen_wood', name='常青林', seed=4, density=1.85, shape='river', river_x=23,
         wild=(2, 5), sign=(32, 21), ambusher='scyther'),
    dict(id='windmill_meadow', name='风车草原', seed=5, density=3.05, shape='river', river_x=44,
         wild=(2, 5), sign=(32, 27), storm=True),
    dict(id='ranch', name='牧场', seed=6, density=3.12, shape='hedges',
         wild=(2, 5), sign=(36, 23), storm=True),
    dict(id='starfall_lake', name='星落湖', seed=7, density=2.55, shape='lake',
         wild=(2, 5), sign=(28, 39), storm=True),
    dict(id='rocky_shore', name='岩岸', seed=8, density=2.1, stone=True, coast=True, shape='pond',
         wild=(2, 5), sign=(32, 21)),
    dict(id='tide_town', name='潮汐镇', seed=9, density=2.38, coast=True,
         wild=(1, 4), sign=(33, 21), rain_pichu=(29, 28)),
    dict(id='white_sand', name='白沙滩', seed=10, density=3.4, stone=True, coast=True,
         wild=(2, 5), sign=(32, 21)),
    dict(id='shipwreck_bay', name='沉船湾', seed=11, density=2.77, stone=True, coast=True,
         shape='inlet',
         wild=(2, 5), sign=(32, 21), night_rare=True, layout='village',
         landmarks=[(45, 28, 'bay_hut'), (51, 28, 'bay_hut'), (57, 28, 'bay_hut'),
                    (43, 35, 'bay_hut'), (59, 34, 'bay_hut')]),
    # Chapter one.
    # chapter     chapter shown on the world map, in the journal and on signposts
    # grid        cell on the world map (column, row); the twelve home zones fill 0..3 x 0..2 by
    # index
    # night_key   species that is more likely at night
    # town        a town: aggressive partners neither charge nor spawn here
    # layout      a town map drawn from scratch
    # landmarks   large buildings that cannot be entered but occupy cells
# nooks       corners behind a field-skill obstacle: (x, y, width, height, opening x, opening y,
# wall T/R); see carve and field_skills.json
    dict(id='maple_wood', name='枫树林', seed=12, density=1.8, shape='river', river_x=47,
         wild=(6, 10), sign=(30, 22), chapter=1, grid=(1, -1), night_key='mistmoth',
         nooks=[(4, 3, 3, 2, 5, 5, 'T'), (58, 34, 2, 2, 58, 33, 'R')]),
    dict(id='orchard_slope', name='果园坡', seed=13, density=2.9, shape='hedges',
         wild=(6, 10), sign=(30, 22), chapter=1, grid=(2, -1), night_key='mistmoth',
         nooks=[(55, 40, 2, 2, 55, 39, 'T'), (6, 40, 2, 2, 8, 40, 'R')]),
    dict(id='maple_bridge', name='枫桥镇', seed=14, density=2.5, layout='maple_town', town=True,
         wild=(7, 9), sign=(30, 27), chapter=1, grid=(2, -2), night_key='venonat',
         night_perch=(24, 38),
         # The big town (town_map.py) has blocks, a loop line and stalls. It is busy, so only a
         # few wild partners live here (population).
         population=8, landmarks=town_map.LANDMARKS,
         nooks=[(55, 40, 2, 2, 55, 39, 'T')]),
    # Chapter two.
    # dusk_key    species more likely from 16:00 to 20:00; drawn again at other times
    # night_perch the nocturnal species (night_key) only spawns near this cell
    # layout      lane: an east-west street lined with persimmon trees; railyard: old rails
    # running east-west
    dict(id='persimmon_lane', name='柿子巷', seed=15, density=2.6, layout='lane', town=True,
         wild=(8, 11), sign=(27, 27), chapter=2, grid=(3, -2), night_key='murkrow',
         dusk_key='origrane',
         nooks=[(56, 40, 2, 2, 56, 39, 'T')]),
    dict(id='railside_waste', name='铁道旁荒地', seed=16, density=2.3, stone=True, layout='railyard',
         wild=(9, 12), sign=(28, 21), chapter=2, grid=(3, -1), night_key='clockowl',
         night_perch=(20, 19),
         nooks=[(6, 6, 2, 2, 8, 6, 'R'), (55, 40, 2, 2, 55, 39, 'R')]),
    # Chapter three, west of home. Three roads lead here (from the evergreen wood, the misty pines
    # and the rocky shore), so it does not need chapters one or two.
    # shape: grove is the clearing under the old tree, stones are wind-worn stone rings, pillars
    # are the columns of the underground gallery.
    dict(id='deepwood', name='常青深林', seed=30, density=1.5, shape='river', river_x=44,
         wild=(11, 15), sign=(32, 18), chapter=3, grid=(-1, 1),
         nooks=[(5, 4, 3, 2, 6, 6, 'T'), (20, 40, 2, 2, 20, 39, 'T')]),
    dict(id='elder_heart', name='古树之心', seed=31, density=1.75, shape='grove',
         wild=(11, 15), sign=(26, 28), chapter=3, grid=(-1, 0), night_key='ledyba',
         landmarks=[(32, 15, 'elder_tree')], nooks=[(55, 38, 2, 2, 55, 37, 'T')]),
    dict(id='wind_stones', name='风蚀石阵', seed=32, density=2.6, stone=True, shape='stones',
         wild=(11, 15), sign=(30, 27), chapter=3, grid=(-1, 2),
         nooks=[(6, 38, 2, 2, 8, 38, 'R'), (55, 6, 2, 2, 55, 8, 'R')]),
    dict(id='sand_halls', name='沙下回廊', seed=33, density=2.3, stone=True, shape='pillars',
         wild=(11, 15), sign=(26, 28), chapter=3, grid=(-2, 1),
         nooks=[(55, 40, 2, 2, 55, 39, 'R')]),
    # Chapter four, east of the lake. The misty bridge leads to the misty woods, then east to Mist
    # Harbour and north to the clock district; a small train also runs from Maple station. It does
    # not need the earlier chapters.
    # layout: canals is a harbour with canals and stone bridges; belfry is a square of flagstones
    # around the stopped clock tower.
    # The middle third of the clock district's north side stays free for the road to chapter five.
    dict(id='fog_harbor', name='雾港古城', seed=40, density=2.6, coast=True, layout='canals', town=True,
         wild=(14, 18), sign=(30, 27), chapter=4, grid=(5, 1), night_key='paperkoi',
         landmarks=[(11, 17, 'city_arcade'), (12, 30, 'city_row'), (33, 14, 'city_exchange'),
                    (38, 21, 'city_row'), (32, 34, 'city_market'), (52, 16, 'city_row'),
                    (56, 27, 'city_arcade')],
         nooks=[(6, 6, 2, 2, 8, 6, 'T')]),
    dict(id='clock_district', name='钟楼区', seed=41, density=2.4, stone=True, layout='belfry',
         wild=(14, 18), sign=(28, 27), chapter=4, grid=(5, 0), night_key='lanternwisp',
         landmarks=[(16, 14, 'clocktower'), (14, 28, 'city_row'), (24, 15, 'city_arcade'),
                    (38, 15, 'city_row'), (52, 21, 'city_exchange'), (51, 37, 'city_row')],
         nooks=[(55, 38, 2, 2, 55, 37, 'R')]),
    dict(id='fog_woods', name='城外雾林', seed=42, density=1.7, shape='river', river_x=40,
         wild=(7, 10), sign=(27, 30), chapter=4, grid=(4, 1),
         nooks=[(55, 40, 2, 2, 55, 39, 'T')]),
    # Chapter five, north-east of home, entered from the railside waste or from the clock
    # district. Its three zones are connected to each other, so any order works.
    # shape: canyon has rock walls and a brook, ledges are slanted ridges in the wind pass, yard
    # is the ruined wall of the research station.
    dict(id='thunder_gorge', name='雷鸣峡谷', seed=50, density=2.4, stone=True, shape='canyon',
         wild=(17, 21), sign=(30, 27), chapter=5, grid=(4, -1),
         nooks=[(55, 40, 2, 2, 55, 39, 'R')]),
    dict(id='cliff_wind', name='断崖风道', seed=51, density=2.6, stone=True, shape='ledges',
         wild=(17, 21), sign=(30, 27), chapter=5, grid=(5, -1),
         nooks=[(6, 6, 2, 2, 8, 6, 'R')]),
    dict(id='lab_yard', name='废弃研究所外院', seed=52, density=2.5, stone=True, shape='yard',
         wild=(17, 21), sign=(22, 27), chapter=5, grid=(5, -2),
         nooks=[(55, 6, 2, 2, 55, 8, 'R')]),
]
NAMES = [a['name'] for a in ZONES]
OUTDOORS = len(ZONES)
# Rooms: id, id of the zone outside, door column, door row, look, name, search spot, text. Append
# only.
ROOM_TABLE = [
    ('room.lab', 'tide_town', 26, 12, 'red', '海风研究所', '观察手册', '咩利羊喜欢树下的甜果。它吃东西时，你可以再走近一点。'),
    ('room.photo_studio', 'tide_town', 46, 21, 'blue', '旧照相馆', '底片', '照片上有两个小孩，把脸贴在灯塔的窗户上。'),
    ('room.tackle_shop', 'tide_town', 17, 28, 'blue', '渔具铺', '潮汐表', '退潮后，灯塔东边的栈桥通往沉船湾。'),
    ('room.bakery', 'tide_town', 49, 28, 'red', '面包房', '纸袋', '袋子上写着「给电龙的，别放葡萄干」。'),
    ('room.lighthouse', 'tide_town', 28, 31, 'light', '旧灯塔', '救援日志', '最后一页只有一行字。\n「灯还亮着，船就找得到家。」'),
    ('room.windmill', 'windmill_meadow', 36, 19, 'mill', '风车磨坊', '磨坊账本', '十年前的秋天，磨坊给海边送了整整六车面粉。'),
    ('room.herder_hut', 'ranch', 27, 20, 'red', '牧人小屋', '羊铃', '铃铛里塞了棉花，旁边的纸条写着「小家伙刚睡着」。'),
    ('room.herbalist', 'ranch', 37, 27, 'blue', '草药房', '压花簿', '夹着一片来自雾松林的叶子。翻面能看见小小的脚印。'),
    ('room.wreck_hold', 'shipwreck_bay', 37, 35, 'wreck', '沉船底舱', '黄铜铭牌',
     '盐渍下面刻着一座灯塔。它的窗户和镇上的一模一样。'),
    ('room.miner_shelter', 'moonview_cave', 37, 20, 'cave', '矿工避难所', '旧头灯',
     '电池早就没电了。头灯里面，一颗小石头还在发光。'),
    # The town inn. Saves know the old id, so it stays.
    ('room.homing_tent', 'maple_bridge', 24, 20, 'town_inn', '红叶旅馆', '留言簿',
     '「隔壁房间的呼噜声像小火车。」下面有人回：「那就是小火车。」'),
    ('room.maple_gym', 'maple_bridge', 40, 20, 'gym_maple', '枫桥道馆', '便当菜单',
     '菜单最下面用红笔写着：「两个人吃饭才香。双人套餐，第二份半价。」'),
    # Chapter two.
    ('room.maple_station', 'maple_bridge', 32, 13, 'station', '中央站', '线路图',
     '一圈铁轨画成一片枫叶的样子。四个站都盖着小小的爪印章。'),
    ('room.signal_tower', 'railside_waste', 20, 20, 'signal', '旧信号塔', '扳道日志',
     '最后一页写着：「这条线停运了。信还会送到这儿来，先替它们收着。」'),
    ('room.lane_seven', 'persimmon_lane', 40, 21, 'red', '柿子巷七号', '门牌', '「7」字缺了一角，边上有几道小小的牙印。'),
    # Chapter three: two gyms, in any order.
    ('room.sandstone_gym', 'wind_stones', 41, 18, 'gym_sandstone', '沙岩道馆', '发掘记录',
     '记录本的第一页写着：「石头生来就是石头。我们只是把它从沙里请出来。」\n下面一行字被划掉了，还能看清半句：「……也许它不想出来。」'),
    ('room.deepwood_gym', 'deepwood', 22, 17, 'gym_deepwood', '深林道馆', '护林日志',
     '日志里记着每一棵树什么时候发芽。有一棵三年都没动静，旁边写着：「再等等。愿意长的树，自己会长。」'),
    # Chapter four.
    ('room.homing_hall', 'fog_harbor', 26, 20, 'city_hall', '归巢会会馆', '托球名册',
     '名册上一页一页贴着精灵球的小照片，旁边写着主人的名字和取回的日子。\n最后几页的球没有名字，只画了一个问号。'),
    ('room.shipwright', 'fog_harbor', 50, 32, 'red', '修船坊', '旧船票',
     '船票的日期被海水泡没了，背面用铅笔写着：「救上来的，都要送回家。」'),
    ('room.fog_gym', 'clock_district', 44, 30, 'city_gym', '雾港道馆', '雾港规矩',
     '墙上挂着一块木牌：「这座城里的伙伴不属于任何人。来比赛可以，赢了也别想带走谁。」'),
    # Chapter five.
    ('room.gorge_gym', 'thunder_gorge', 44, 16, 'gym_gorge', '峡谷道馆', '避雷记录',
     '墙上贴着一张手写的表：每一场雷雨几点开始、几点停。最后一栏写着：「它今天也来了，站在最高那块石头上。」'),
    ('room.lab_main', 'lab_yard', 32, 14, 'station', '研究所主楼', '门禁卡',
     '卡上的照片被刮掉了，只剩一行编号。背面用铅笔写着：「下班记得关总闸。」'),
    ('room.lab_archive', 'lab_yard', 46, 22, 'blue', '研究所档案室', '借阅登记',
     '登记本里最后几页被整齐地撕掉了，只剩订书钉。前面一页写着：「资料全部封存，钥匙交上去了。」'),
    ('room.wind_gym', 'ranch', 30, 27, 'gym_wind', '牧风道馆', '风铃铭牌',
     '穿过练习区的两扇门，就能到主擂台。听见风铃时，记得稳住脚步。'),
    # Three huts on the ranch (ranch_life.py).
    ('room.wool_shed', 'ranch', 9, 20, 'blue', '羊毛棚', '织布机', '织了一半的毯子绷在架子上。边上用粉笔画了十二道杠，划掉了九道。'),
    ('room.dog_house', 'ranch', 54, 20, 'red', '牧犬小屋', '旧奖牌', '「牧场接力，第二名。」背面刻着一行小字：「第一名是风，不算数。」'),
    ('room.cheese_house', 'ranch', 42, 12, 'blue', '奶酪坊', '身高刻度',
     '门框上一道一道的刻痕，最高的那道旁边写着：「爸爸，出海前量的。」'),
    # The Tide gym hall, east of the lighthouse (gym_plans.py).
    ('room.tide_gym', 'tide_town', 39, 29, 'gym_tide', '潮汐道馆', '潮位表',
     '表上每一格都圈着时间。最下面一行写着：「退潮走石头路，涨潮坐木筏。急的人等水，不急的人听水。」'),
    # The old school in the misty pines (stories/school.py); its floor plan is in PLANS.
    ('room.old_school', 'mist_pines', 32, 16, 'school', '旧校舍', '值日表',
     '每一格都写着值日生的名字。最下面一格每天都是同一个：「阿影，负责躲好」。'),
    # Maple town: the bakery and the four floors of Sprout Biotech. Upper floors have no street
    # door and are reached by lift or stairs (see UPSTAIRS).
    ('room.maple_bakery', 'maple_bridge', 25, 13, 'town_bread', '枫糖面包店', '今日黑板',
     '「今日特供：枫糖螺旋包。明日特供：今天没卖完的枫糖螺旋包。」'),
    ('room.sprout_lobby', 'maple_bridge', 50, 20, 'sprout', '晨芽生物', '访客登记簿',
     '每一页都签得整整齐齐。有一行是一个小爪印，后面写着：「它也要签。」'),
    ('room.sprout_checkup', 'maple_bridge', 50, 20, 'sprout_floor', '二楼体检中心', '身高尺',
     '尺子最下面画着一只绿毛虫，最上面画着一只大岩蛇，箭头指向天花板外面。'),
    ('room.sprout_lab', 'maple_bridge', 50, 20, 'sprout_floor', '三楼实验室', '育苗盆',
     '一排小苗，每一盆都插着名牌：大壮、二壮、还是大壮。'),
    ('room.sprout_canteen', 'maple_bridge', 50, 20, 'sprout_floor', '四楼食堂', '今日菜单',
     '「番茄炖饭、蘑菇浓汤、布丁（每人限一个，伙伴也算人）。」'),
]
# Rooms upstairs: the room below and the cell you land on going down. They have no door or cell in
# the town.
UPSTAIRS = {k: ('room.sprout_lobby', (4, 5))
            for k in ('room.sprout_checkup', 'room.sprout_lab', 'room.sprout_canteen')}
# Rooms larger than the normal 11x9 hut: width and row of the exit; the exit is always in column
# 5.
HALLS = {
    'room.sprout_lobby': dict(width=21, entry=12, inspect=(12, 2)),
    'room.sprout_checkup': dict(width=19, entry=11, inspect=(6, 2)),
    'room.sprout_lab': dict(width=21, entry=11, inspect=(6, 2)),
    'room.sprout_canteen': dict(width=19, entry=11, inspect=(6, 2)),
}
# Runtime index tables: REGION_IDS[z] is the stable id of region z, REGION_INDEX the reverse.
REGION_IDS = [a['id'] for a in ZONES]+[r[0] for r in ROOM_TABLE]
REGION_INDEX = {k: z for z, k in enumerate(REGION_IDS)}
assert len(REGION_INDEX) == len(REGION_IDS), 'duplicate region id'


def region_index(rid):
    """Stable id -> runtime index, or None for an unknown id."""
    return REGION_INDEX.get(rid) if isinstance(rid, str) else None


def region_id(z):
    """Runtime index -> stable id, or None when it is out of range or not an integer."""
    return REGION_IDS[z] if type(z) is int and 0 <= z < len(REGION_IDS) else None


Z = REGION_INDEX.__getitem__
TOWN = Z('tide_town')
# Position of a room in ROOMS (runtime index - OUTDOORS), by id.
ROOM_POS = {r[0]: n for n, r in enumerate(ROOM_TABLE)}
# region, column, row, facade, interior, object, note
ROOMS = [(Z(parent), *rest) for _, parent, *rest in ROOM_TABLE]

# Arena geometry shared by walking, encounters and the room renderer.
# Checkpoints are ordered from the entrance to the stage as (column, row).
GYM_ROOMS = {
    # The three rebuilt gyms keep plan, puzzle and furniture in gym_plans.py.
    **GYM_PLANS,
    'room.sandstone_gym': dict(width=27, entry=19, checkpoints=((8, 16), (20, 11)), stage=(19, 5)),
    'room.deepwood_gym': dict(width=25, entry=18, checkpoints=((14, 15), (6, 10)), stage=(8, 5)),
    'room.fog_gym': dict(width=27, entry=18, checkpoints=((21, 15), (13, 10)), stage=(13, 5)),
    'room.gorge_gym': dict(width=29, entry=20, checkpoints=((10, 17), (23, 11)), stage=(21, 5)),
}

# Rooms that are not a normal hut, drawn as a full plan (# walls and desks, . floor). entry is the
# row of the entrance, inspect the object on the wall.
# The old school has the hall on the left and a long corridor on top with windows; below it are
# the first classroom, the storeroom, the music room and the last classroom.
PLANS = {
    'room.old_school': dict(entry=14, inspect=(3, 2), rows=[
        '#############################################',
        '#############################################',
        '#############################################',
        '#...........................................#',
        '#...........................................#',
        '#...........................................#',
        '#........#.###########.####.#########.#######',
        '#........#.###########.####.#########.#######',
        '#........#..........#...##.........##.......#',
        '#........#..........#...##.........##.......#',
        '#........#..#..#..#.#...##.........##...#..##',
        '#........#..........#...##.........##.......#',
        '#........#..........#...##.........##.......#',
        '#........#..#..#..#.#...##.........##.......#',
        '#........#..........#...##.........##.......#',
        '#####.#######################################',
    ]),
}

# Each end has its own approach point. Some routes cross the coast by boat.
# EAST and SOUTH are shorthands for roads without explicit ends: EAST has a in the west and b in
# the east, SOUTH has a in the north and b in the south.
EAST = ((59, 24), (4, 24))
SOUTH = ((32, 41), (32, 5))
LINKS = [(Z(a), Z(b), name, *ends) for a, b, name, *ends in [
    ('mist_pines', 'north_wind', '松针坡', EAST), ('north_wind', 'moonview_cave', '矿车道', EAST),
    ('moonview_cave', 'red_rock_valley', '熔岩隧道', EAST),
    ('evergreen_wood', 'windmill_meadow', '溪上桥', EAST), ('windmill_meadow', 'ranch', '麦田小径', EAST),
    ('ranch', 'starfall_lake', '芦苇径', EAST),
    ('rocky_shore', 'tide_town', '西崖路', EAST), ('tide_town', 'white_sand', '贝壳小路', EAST),
    ('white_sand', 'shipwreck_bay', '断桅栈道', EAST),
    ('mist_pines', 'evergreen_wood', '林间古道', SOUTH),
    ('north_wind', 'windmill_meadow', '北风栈道', SOUTH),
    ('moonview_cave', 'ranch', '牧场井道', SOUTH), ('red_rock_valley', 'starfall_lake', '温泉坡', SOUTH),
    ('evergreen_wood', 'rocky_shore', '树根阶梯', SOUTH),
    ('windmill_meadow', 'tide_town', '风车路', SOUTH),
    ('ranch', 'white_sand', '牧羊道', SOUTH), ('starfall_lake', 'shipwreck_bay', '泄洪渠', SOUTH),
    ('tide_town', 'shipwreck_bay', '潮汐渡口', (35, 37), (25, 37)),
    ('tide_town', 'evergreen_wood', '护林小径', (19, 13), (48, 35)),
    ('mist_pines', 'moonview_cave', '旧矿道', (45, 12), (17, 12)),
    ('windmill_meadow', 'starfall_lake', '湖上渡船', (47, 33), (16, 34)),
    # Chapter one joins home at three points, and its zones are connected to each other.
    ('maple_wood', 'north_wind', '北山垭口', SOUTH),
    ('mist_pines', 'maple_wood', '松枫小径', (59, 8), (6, 42)),
    ('orchard_slope', 'moonview_cave', '果园石阶', SOUTH),
    ('maple_wood', 'orchard_slope', '枫果小道', EAST),
    ('maple_bridge', 'orchard_slope', '车站坡道', SOUTH),
    ('maple_wood', 'maple_bridge', '枫林小路', (57, 6), (6, 41)),
    # Chapter two: the lane is east of Maple town, and the railside waste leads south to the red
    # rock valley.
    ('maple_bridge', 'persimmon_lane', '柿子巷口', EAST),
    ('persimmon_lane', 'railside_waste', '铁道小路', SOUTH),
    ('railside_waste', 'red_rock_valley', '旧铁路桥', SOUTH),
    # Chapter three: three roads from the west side of home, and its zones are connected to each
    # other.
    ('deepwood', 'evergreen_wood', '林间深径', EAST), ('elder_heart', 'deepwood', '深林北径', SOUTH),
    ('elder_heart', 'mist_pines', '根桥', EAST), ('wind_stones', 'rocky_shore', '西崖沙道', EAST),
    ('sand_halls', 'wind_stones', '流沙阶梯', (40, 41), (14, 5)),
    ('sand_halls', 'deepwood', '沙根隧道', (59, 24), (8, 41)),
    # Chapter four: over the misty bridge into the misty woods, then the harbour in the east or
    # the clock district in the north. The little train from Maple station does not use a link.
    ('starfall_lake', 'fog_woods', '湖东雾桥', EAST), ('fog_woods', 'fog_harbor', '雾林石门', EAST),
    ('clock_district', 'fog_harbor', '钟楼长街', SOUTH),
    ('clock_district', 'fog_woods', '城墙外小道', (4, 34), (48, 5)),
    ('maple_bridge', 'fog_woods', '雾林小火车', (50, 8), (14, 6)),
    # Chapter five: from the railside waste into the gorge; its three zones are connected to each
    # other.
    ('railside_waste', 'thunder_gorge', '荒地东坡', (59, 12), (4, 20)),
    ('thunder_gorge', 'cliff_wind', '断崖铁索桥', EAST),
    ('lab_yard', 'cliff_wind', '研究所坡道', SOUTH),
    ('lab_yard', 'thunder_gorge', '旧电缆沟', (5, 38), (56, 5)),
]]
# The storm bridge from the wind pass (32,41) to the clock district (32,5). It is skipped when the
# clock district is not in ZONES.
if 'clock_district' in REGION_INDEX:
    LINKS.append((Z('cliff_wind'), Z('clock_district'), '雷雨栈桥', *SOUTH))
# These zones are closed until their story is rebuilt: a fence at the road says it is under
# repair. Remove a zone from this set once it is ready.
ROADWORKS = frozenset(Z(key) for key in (
    'orchard_slope', 'persimmon_lane', 'railside_waste', 'deepwood', 'elder_heart', 'wind_stones',
    'sand_halls',
    'fog_harbor', 'clock_district', 'thunder_gorge', 'cliff_wind', 'lab_yard'))


def outside(z):
    """The outdoor zone a room stands in; an outdoor zone is itself."""
    return z if z < OUTDOORS else ROOMS[z-OUTDOORS][0]


# Leave (39,31) free in front of the Tide gym; the fence goes on beside it.
FENCES = [(24, 25, 5), (36, 25, 5), (26, 18, 4), (35, 18, 4), (22, 31, 4), (41, 31, 3)]


def cell(pos):
    return tuple(int(v // TILE) for v in pos)


def center(x, y):
    return [x*TILE+12, y*TILE+12]


HOME = center(32, 24)  # Town centre, also the fallback for old saves
START = center(43, 11)
MEADOW_COLUMNS = range(35, 51)
MEADOW_ROWS = range(5, 18)


def neighbours(x, y):
    yield x+1, y
    yield x-1, y
    yield x, y+1
    yield x, y-1


def gates():
    result = [[] for _ in NAMES]
    for a, b, name, *ends in LINKS:
        if len(ends) == 1:
            ends = list(ends[0])
        for source, dest, (x, y), landing in [(a, b, *ends), (b, a, *ends[::-1])]:
            result[source].append(dict(x=x, y=y, to=dest, landing=landing, name=name, kind='gate'))
    for i, (z, x, y, kind, name, *_) in enumerate(ROOMS):
        rid = REGION_IDS[OUTDOORS+i]
        plan = (GYM_ROOMS | PLANS | HALLS).get(rid, {})
        entry_y, door = plan.get('entry', 7), plan.get('door', 5)
        if rid in UPSTAIRS:
            up, landing = UPSTAIRS[rid]
            result.append([dict(x=door, y=entry_y+1, to=Z(up), landing=landing, name='楼梯',
                                kind='exit')])
            continue
        result[z].append(dict(x=x, y=y+1, to=i+OUTDOORS, landing=(door, entry_y), name=name,
                              kind='door'))
        result.append([dict(x=door, y=entry_y+1, to=z, landing=(x, y+1), name='出门', kind='exit')])
    return result


GATES = gates()


def base(z, x, y, rng):
    # The waterline, ridges and vegetation follow each region's geography.
    zone = ZONES[z]
    shape = zone.get('shape')
    ridge = sin(x*.38+y*.21)+cos(y*.56-x*.2)+cos(x*.27+y*.11)
    stone = zone.get('stone', False)
    coast = zone.get('coast', False)
    if min(x, y, WIDTH-1-x, HEIGHT-1-y) < 2:
        return '~' if coast and y > HEIGHT-3 else 'R' if stone else 'T'
    if coast and y > 38+sin(x*.22)*2+cos(x*.53):
        return '~'
    if shape == 'river' and abs(x-zone['river_x']-sin(y*.23)*5) < 2.2:
        return '~'
    if shape == 'lake' and ((x-32)/22)**2+((y-22)/13)**2 < 1+.09*sin(x*.55):
        return '~'
    if shape == 'lava' and abs(y-17-5*sin(x*.22)) < 2.4:
        return '~'
    if shape == 'bands' and (y+int(4*sin(x*.24)))%14 in (0, 1, 2):
        return 'R'
    if shape == 'ridges' and (y+int(2*cos(x*.26)))%11 == 0 and x%13 < 10:
        return 'R'
    if shape == 'hedges' and x%16 in (0, 1) and y%12 < 9:
        return 'T'
    if shape == 'pond' and (x-16)**2+(y-30)**2 < 58:
        return '~'
    if shape == 'inlet' and x < 19+sin(y*.32)*5 and y > 12:
        return '~'
    if shape == 'grove':
        # A wide clearing under the old tree, dense forest around it.
        if ((x-32)/13)**2+((y-20)/9)**2 < 1:
            return ',' if (x+y)%5 == 0 else '.'
    if shape == 'stones':
        # Rings of wind-worn stones with sand between them.
        for cx, cy in ((17, 14), (47, 33), (15, 33), (48, 13)):
            d = hypot(x-cx, y-cy)
            if 4.3 < d < 5.5 and int((atan2(y-cy, x-cx)+3.1416)*8/3.1416)%2 == 0:
                return 'R'
    if (shape == 'pillars' and x%9 in (0, 1) and y%9 in (0, 1) and 3 < x < WIDTH-4
        and 3 < y < HEIGHT-4):
        return 'R'
    if shape == 'canyon':
        # The gorge: high rock walls on both sides and a winding brook on the floor.
        if abs(y-24-4*sin(x*.17)) > 15+2*sin(x*.5):
            return 'R'
        if abs(y-29-3*sin(x*.21)) < 1.1 and 6 < x < WIDTH-7:
            return '~'
    if shape == 'ledges' and (x+2*y+int(3*sin(y*.4)))%17 in (0, 1) and x%11 < 7:
        # The wind pass: slanted ridges with gaps between them.
        return 'R'
    if (shape == 'yard' and ((x%14 in (0, 1) and y%11 < 5) or (y%11 == 0 and x%14 < 6))
        and 4 < x < WIDTH-5 and 4 < y < HEIGHT-5):
        # The research yard: pieces of collapsed walls.
        return 'R'
    if ridge+rng.random()*1.4 > zone['density']:
        return 'R' if stone else 'T'
    return ',' if ridge < -.5 else '.'


def lane(rows, pave):
    """Persimmon lane: an east-west street (row 24), one crossing lane, and persimmon trees every
    few houses.
    """
    for y in range(14, 35):
        for x in range(6, 58):
            rows[y][x] = '=' if y == 24 or (x == 32 and y >= 17) else '.'
    for x in range(3, 61):
        pave(x, 24)
    for x, y in [(12, 21), (20, 21), (28, 21), (46, 21), (52, 21), (14, 27), (22, 27), (36, 27),
                 (44, 27), (52, 27)]:
        rows[y][x] = 'T'


def railyard(rows, pave):
    """Railside waste: old rails (rows 30 to 32) across the whole map, with a switch platform in
    the middle.
    """
    for y in range(29, 34):
        for x in range(3, WIDTH-3):
            rows[y][x] = '.'
    for y in range(26, 29):
        for x in range(40, 49):
            rows[y][x] = '.'
    # A gravel path from the old signal tower to the crossroads.
    for x in range(20, 33):
        pave(x, 22)


# The fishing village in shipwreck bay (stories/bay.py): no wild spawns inside, plus the cells of
# the well and the drying racks, and the pier into the sea.
VILLAGE = (40, 25, 61, 37)
VILLAGE_WELL = (51, 32)
VILLAGE_RACKS = ((54, 33), (55, 33))
VILLAGE_PIER = [(47, y) for y in range(36, 41)]


def village(rows, pave):
    """The fishing village east of shipwreck bay: three wooden houses face the street, and two in
    the south stand on both sides of a small inlet where Gyarados is.
    The inlet reaches into the middle of the village, so that it and the houses are visible
    together from the entrance.
    """
    x0, y0, x1, y1 = VILLAGE
    for y in range(y0, y1+1):
        for x in range(x0, x1+1):
            if rows[y][x] != '=' and not (x <= 42 and y <= 26):
                rows[y][x] = '.'
    # The village road from the crossroads, past the street and every door.
    for x in range(36, 60):
        pave(x, 30)
    for x in range(44, 50):
        pave(x, 31)
    for x, y in ((45, 29), (51, 29), (57, 29), (43, 36), (44, 36), (45, 36), (46, 36), (59, 35),
                 (47, 32), (47, 33), (47, 34), (47, 35), (56, 31), (56, 32), (56, 33), (56, 34),
                 (56, 35), (57, 35), (58, 35)):
        pave(x, y)
    # The inlet and the sea south of the village.
    for y in range(35, HEIGHT-2):
        for x in range(46, 57):
            if y >= 38 or x >= 49+(y == 35) and x <= 55-(y == 35):
                rows[y][x] = '~'
    for x in range(41, 46):
        for y in range(39, 42):
            rows[y][x] = '~'
    for x, y in ((46, 37), (48, 37), (48, 36), (56, 37), (57, 38), (57, 39), (57, 40), (58, 40)):
        rows[y][x] = '~'
    # The broken mast leans on the sand spit, with the cage in the water below it.
    for x, y in ((37, 38), (38, 38), (39, 38), (40, 38), (38, 39), (39, 39), (40, 39)):
        rows[y][x] = '.'
    # Sand on the east shore, where the barrel stands.
    for x in range(58, 62):
        for y in range(36, 40):
            rows[y][x] = '.'
    # The west beach: the net lies on the sand by the water.
    for x in range(16, 24):
        for y in range(33, 36):
            rows[y][x] = '.'
    for x, y in VILLAGE_PIER:
        rows[y][x] = '+'
    for x, y in (VILLAGE_WELL, *VILLAGE_RACKS):
        rows[y][x] = '#'


def canals(rows, pave):
    """Mist Harbour: two north-south canals (columns 18-19 and 44-45) reach the southern sea,
    joined by stone bridges, with a paved square in the middle. All bridges are on roads, so
    every bank can be reached.
    """
    for y in range(6, 40):
        for x in (18, 19, 44, 45):
            rows[y][x] = '~'
    for y in range(16, 33):
        for x in range(22, 42):
            rows[y][x] = '=' if 22 <= y <= 26 or 29 <= x <= 34 else '.'
    for x, y in [(24, 18), (39, 18), (24, 30), (39, 30), (28, 27), (36, 27)]:
        rows[y][x] = 'T'
    # Three bridges over each canal, with paving at both ends.
    for by in (12, 24, 33):
        for x in range(16, 22):
            pave(x, by)
    for by in (14, 24, 34):
        for x in range(42, 48):
            pave(x, by)
    # Long streets along the canals meet the bridges; the central cross street leads to the city
    # gate and the boatyard.
    for y in range(9, 37):
        for x in (15, 16, 21, 22, 41, 42, 47, 48):
            pave(x, y)
    for y in (23, 24, 25):
        for x in range(6, 60):
            if x not in (18, 19, 44, 45) or y == 24:
                pave(x, y)
    # The boatyard is on the east shore; a path from its door joins the east bridge.
    for y in range(24, 35):
        pave(50, y)


def lakeside(rows, pave):
    """The west end of the misty woods. The lake reaches in here, and the misty bridge (its exit
    cell is on the deck) comes over the water and lands in column 6.
    """
    for y, reach in zip(range(18, 32), (2, 3, 4, 5, 6, 6, 6, 6, 6, 6, 5, 4, 3, 2)):
        for x in range(reach):
            rows[y][x] = '+' if 23 <= y <= 25 else '~'
    # Keep the bridge head clear: pines used to hide whoever stood there.
    for y in range(22, 27):
        for x in range(6, 14):
            if rows[y][x] == 'T':
                rows[y][x] = ','
    # The bridge railing flares out here; walkers pass beside it.
    for x in (6, 7, 8):
        rows[21][x] = '#'


def belfry(rows, pave):
    """Clock district: a paved square with stone lamps at its corners, the stopped clock tower in
    the north-west and the gym in the south-east. The middle of the north side stays free.
    """
    for y in range(18, 32):
        for x in range(20, 45):
            rows[y][x] = '=' if 22 <= y <= 26 or 29 <= x <= 34 else '.'
    for x, y in [(22, 20), (42, 20), (22, 30), (42, 30)]:
        rows[y][x] = 'R'
    for x in range(17, 32):
        pave(x, 17)
    for y in range(24, 30):
        pave(44, y)


def carve(rows, x, y, w, h, ox, oy, wall):
    """Carve a corner: a clear w x h area with trees or rocks around it and one opening at (ox,
    oy), where a field-skill obstacle goes.
    The cell outside the opening is cleared too, so that the opening can be reached.
    """
    for v in range(y-1, y+h+1):
        for u in range(x-1, x+w+1):
            inside = x <= u < x+w and y <= v < y+h
            rows[v][u] = '.' if inside else wall
    rows[oy][ox] = '.'
    dx = (ox >= x+w)-(ox < x)
    dy = (oy >= y+h)-(oy < y)
    rows[oy+dy][ox+dx] = '.'


def schoolyard(rows, pave, x, y):
    """The yard of the old school: overgrown, with a stone path to the crossroads, a few trees,
    and room for the crooked tree and the swing.
    """
    for v in range(y-3, y+5):
        for u in range(x-8, x+6):
            if rows[v][u] in 'TR':
                rows[v][u] = ','
    for v in range(y+1, y+8):
        pave(x, v)


def landscape(z):
    rng = Random(409+ZONES[z]['seed'])
    rows = [[base(z, x, y, rng) for x in range(WIDTH)] for y in range(HEIGHT)]
    buildings = [(x, y, k) for n, (r, x, y, k, *_) in enumerate(ROOMS) if r == z
                 and REGION_IDS[OUTDOORS+n] not in UPSTAIRS]+[tuple(b)
                                                              for b in ZONES[z].get(
                                                                  'landmarks', ())]
    def pave(x, y):
        rows[y][x] = '+' if rows[y][x] in '~+' else '='

    for gate in GATES[z]:
        gx, gy = gate['x'], gate['y']
        length = max(abs(gx-32), abs(gy-24), 1)
        for i in range(length+1):
            t = i/length
            bend = sin(t*6.28)*2 if length > 10 else 0
            x = round(32+(gx-32)*t+(bend if abs(gx-32) < length else 0))
            y = round(24+(gy-24)*t+(bend if abs(gx-32) == length else 0))
            for u, v in [(x, y), *neighbours(x, y)]:
                pave(u, v)
    if z == TOWN:
        for y in range(17, 34):
            for x in range(21, 44):
                rows[y][x] = '=' if y == 24 or x == 32 or (y == 30 and 28 <= x <= 32) else '.'
        for x, y in [(25, 22), (49, 21), (26, 26), (38, 26), (29, 28), (23, 19), (41, 19)]:
            rows[y][x] = 'T'
        for col, row, count in FENCES:
            for x in range(col, col+count):
                rows[row][x] = 'F'
        # Shops stand on different stretches of road, and short branches connect their doors.
        for x, y0, y1 in ((17, 24, 29), (46, 22, 24), (49, 24, 29)):
            for y in range(y0, y1+1):
                pave(x, y)
        for x in range(26, 32):
            pave(x, 13)
        # A new journey starts on the grass north of town; the dirt road joins the main road
        # there.
        for y in MEADOW_ROWS:
            for x in MEADOW_COLUMNS:
                if rows[y][x] in 'TR':
                    rows[y][x] = '.'
        for x in range(32, 44):
            y = 16-(x-32)//4
            pave(x, y)
            if x in (36, 40):
                pave(x, y+1)
        for y in range(13, 15):
            pave(43, y)
        for y in range(30, 39):
            pave(35, y)
        # The road to the Tide gym joins the main road by the lighthouse and the path to the
        # ferry.
        for x in range(32, 40):
            pave(x, 30)
        for x in range(28, 33):
            pave(x, 32)
    if ZONES[z].get('layout') == 'maple_town':
        town_map.layout(rows)
    elif ZONES[z].get('layout') == 'lane':
        lane(rows, pave)
    elif ZONES[z].get('layout') == 'railyard':
        railyard(rows, pave)
    elif ZONES[z].get('layout') == 'canals':
        canals(rows, pave)
    elif ZONES[z].get('layout') == 'belfry':
        belfry(rows, pave)
    elif ZONES[z]['id'] == 'fog_woods':
        lakeside(rows, pave)
    elif ZONES[z].get('layout') == 'village':
        village(rows, pave)
    elif ZONES[z].get('layout') == 'gorge':
        north_map.shape(rows)
    if ZONES[z].get('layout') in ('canals', 'belfry') or ZONES[z]['id'] == 'ranch':
        x, y = ZONES[z]['sign']
        rows[y][x] = '.'  # A grass patch for the signpost, on the square or beside the dairy path
    for x, y, k in buildings:
        size = (town_map.SIZE[k] if k in town_map.SIZE else 4 if k == 'school' else 1
                if k in ('mill', 'light', 'signal', 'clocktower') else 3 if k.startswith('gym_')
                or k in ('station', 'elder_tree', 'city_hall', 'city_gym', 'city_exchange',
                         'city_market') else 2)
        if k == 'school':
            schoolyard(rows, pave, x, y)
        for yy in range(y-2, y+1):
            for xx in range(x-size, x+size+1):
                rows[yy][xx] = '#'
        pave(x, y+1)

    if ZONES[z]['id'] == 'maple_wood':
        town_map.wood_line(rows)
    if z == TOWN:
        carve(rows, 49, 6, 2, 2, 51, 6, 'T')
    for nook in ZONES[z].get('nooks', ()):
        carve(rows, *nook)
    map_detail.apply(ZONES[z]['id'], rows)

    reached = {(32, 24)}
    todo = deque(reached)
    while todo:
        for x, y in neighbours(*todo.popleft()):
            if (x, y) not in reached and rows[y][x] in PASSABLE:
                reached.add((x, y))
                todo.append((x, y))
    for gate in GATES[z]:
        if (gate['x'], gate['y']) not in reached:
            raise ValueError((z, gate))
    sites = []
    for y, row in enumerate(rows):
        for x, kind in enumerate(row):
            if kind in PASSABLE and (x, y) not in reached:
                row[x] = 'R'
            elif kind in '.,':
                if (z == TOWN
                    and (hypot(x-32, y-24) <= 5.5 or (x in MEADOW_COLUMNS and y in MEADOW_ROWS))):
                    continue
                if (ZONES[z].get('layout') == 'village' and VILLAGE[0] <= x <= VILLAGE[2]
                    and VILLAGE[1] <= y <= VILLAGE[3]+3):
                    continue
                if ZONES[z].get('layout') == 'gorge' and north_map.quiet(x, y):
                    continue
                sites.append(center(x, y))
    return dict(rows=[''.join(r) for r in rows], buildings=buildings, gates=GATES[z],
                fences=FENCES if z == TOWN else []), sites


# Tile footprints double as inspection hit boxes and stop characters crossing furniture.
FURNITURE = [
    [('水族箱', 1, 3, 2, 1, '蓝色刻度旁写着「第一天长出了鳍」。'), ('标本柜', 7, 3, 3, 1, '一整排空瓶，最小的一只装着乳牙。'),
     ('实验台', 7, 5, 2, 2, '显微镜下面是一片闪亮的鳞。')],
    [('暗房', 1, 3, 2, 3, '红灯下晾着昨天的底片。'), ('相机', 4, 5, 1, 1, '取景框正对着窗外的灯塔。'),
     ('长凳', 7, 6, 3, 1, '坐垫上有两道浅浅的爪印。')],
    [('鱼篓', 1, 4, 1, 2, '篓子空了，里面还滴着水。'), ('水族箱', 6, 3, 4, 1, '一只小贝壳悄悄合上了。'),
     ('渔网', 7, 5, 3, 2, '网眼太大，小鱼都能从这儿溜走。')],
    [('烤炉', 1, 3, 3, 2, '那一炉是给灯塔留的。'), ('面包架', 8, 3, 2, 3, '最下面一层专放烤糊的小面包。'),
     ('长桌', 2, 6, 3, 1, '面粉里留着一个歪歪的小掌印。')],
    [('楼梯', 1, 3, 3, 2, '越往上，风声越响。'), ('透镜', 7, 3, 3, 3, '转动玻璃，墙上出现一排彩虹。'),
     ('海图', 1, 6, 2, 2, '红线一直通到沉船湾。')],
    [('磨盘', 1, 3, 3, 3, '麦粒从中间落下，面粉从边上流出来。'), ('谷仓', 8, 3, 2, 2, '袋口缝着面包房的名字。'),
     ('齿轮', 6, 6, 3, 2, '小齿轮一转，屋顶就吱呀一声。')],
    [('羊毛床', 1, 3, 2, 1, '毯子还是热的。'), ('草垛', 7, 3, 3, 2, '干草里藏着半个苹果。'),
     ('壁炉', 1, 5, 2, 3, '火边挂着一双小雨靴。')],
    [('花圃', 1, 3, 3, 2, '叶子背面停着一只瓢虫。'), ('花圃', 2, 6, 3, 2, '土里冒出几颗白芽。'),
     ('药柜', 8, 3, 2, 4, '小抽屉里装着晒干的甜树果。')],
    [('木箱', 1, 3, 2, 3, '箱底的邮票还没湿。'), ('破舱口', 6, 3, 4, 2, '海水一下一下拍着船底。'),
     ('铜钟', 7, 6, 2, 2, '钟舌用布紧紧包住了。')],
    [('矿晶', 1, 3, 3, 3, '这石头到夜里会发光。'), ('矿车', 6, 6, 4, 2, '车轮上全是海盐。'),
     ('镐架', 8, 3, 2, 2, '木柄上刻着工友们的名字。')],
    [('双层床', 1, 3, 2, 2, '两张床叠在一起。上铺的梯子上挂着一只小号的枕头。'), ('奖品架', 8, 3, 2, 2, '套圈摊赢来的东西都摆在这儿。'),
     ('小圆桌', 7, 6, 3, 1, '两杯热可可，杯口都搭着一片枫叶饼干。')],
    [('便当柜台', 1, 3, 3, 1, '玻璃柜里摆着两份一模一样的枫叶便当。'), ('长凳', 7, 6, 3, 1, '两个坐垫挨在一起，中间放着一副筷子。'),
     ('票价牌', 8, 3, 2, 2, '「枫桥 → 潮汐镇　末班 18:10　首班 6:10」')],
    # Chapter two: Maple station, the old signal tower, Persimmon lane no. 7.
    [('线路图', 1, 3, 2, 1, '小火车一圈四站。有人在每一站旁边画了一样好吃的。'),
     ('火车模型', 8, 3, 2, 1, '按一下红按钮，小车头就「呜」地跑一圈。'),
     ('候车长椅', 7, 6, 3, 1, '椅背做成了车厢的样子，坐上去就想晃腿。')],
    [('扳道杆', 1, 3, 3, 1, '铁杆上缠着布条。扳一下，楼下传来「咔嗒」一声。'),
     ('信号灯', 8, 3, 2, 2, '红灯、绿灯都蒙着灰，只有一盏小黄灯还亮着。'),
     ('楼梯', 1, 6, 2, 2, '楼梯通往塔顶，台阶上落着几根深蓝色的羽毛。')],
    [('饼干盒柜', 1, 3, 2, 2, '柜子上摆着一个铁皮饼干盒，盒盖上贴着一张小栗子的贴纸。'),
     ('柿子篮', 8, 3, 2, 1, '篮子里的柿子晒得软软的，最上面那颗被谁偷咬了一口。'),
     ('小饭桌', 7, 6, 2, 1, '桌上摆着两副碗筷。一副是大人的，一副小小的，碗底画着栗子。')],
    [('发掘台', 1, 3, 3, 1, '沙盘里半埋着一只陶俑的手，手指上还缠着一圈细麻绳。'),
     ('拓片架', 8, 3, 2, 3, '墙上挂满碑文拓片，同一段文字拓了七遍，每一遍都不太一样。'),
     ('工具箱', 7, 6, 3, 1, '小铲子、毛刷、放大镜，每一件都擦得发亮。')],
    [('苗圃', 1, 3, 3, 2, '一排小树苗，每盆插着木牌。最边上那盆只有土，木牌上写着「还在想」。'),
     ('树桩桌', 7, 6, 3, 1, '年轮一圈一圈，有人在最里面那圈画了个笑脸。'),
     ('雨具架', 8, 3, 2, 2, '挂着三件雨衣，最小的那件袖口磨破了。')],
    # Chapter four: the homing society, the boatyard, the harbour gym.
    [('托球柜', 1, 3, 3, 2, '一格一格的小木柜，每格放一个精灵球，柜门上贴着名字和日子。'),
     ('名册台', 8, 3, 2, 1, '摊开的名册写到一半，墨水还没干。'),
     ('长凳', 6, 7, 3, 1, '凳子底下趴着一只小海狮，尾巴拍一下地板，又拍一下。')],
    [('船台', 1, 3, 4, 2, '一条小渔船翻过来架在木台上，船底新补了几块木板。'),
     ('工具墙', 8, 3, 2, 2, '刨子、凿子、麻绳挂得整整齐齐，墙角钉着一张发黄的潮汐表。'),
     ('炉子', 1, 6, 2, 2, '铁壶在炉子上咕嘟咕嘟地响，旁边摆着两只杯子。')],
    [('钟面墙', 1, 3, 3, 1, '墙上一排钟，每一只走的时间都不一样。'),
     ('规矩牌', 8, 3, 2, 1, '「雾港规矩：伙伴不归任何人。」下面一行小字：「输赢都请好好道别。」'),
     ('雾灯', 7, 6, 3, 1, '三盏雾灯排成一排，灯罩里没有火，只有一团慢慢转的雾。')],
    # Chapter five: the gorge gym, the research station and its archive.
    [('避雷针模型', 1, 3, 2, 2, '铜丝绕成的小塔，顶上焦黑了一块。'), ('观测窗', 7, 3, 3, 1, '窗外正对着峡谷最高的那块石头。'),
     ('雨衣挂钩', 7, 6, 3, 1, '一排挂钩上挂着湿透的雨衣，地上一圈水渍。')],
    [('总闸柜', 1, 3, 2, 3, '铁门半开，里面一排大闸刀。最上面贴着褪色的字：「全院供电」。'),
     ('空笼架', 6, 3, 4, 1, '一排小笼子，门都开着。每个笼子上挂着编号牌，从01数到12，07那块是新换的。'),
     ('实验台', 7, 6, 2, 2, '台面上一圈烧焦的印子，像是什么东西坐在这儿被电了很久。')],
    [('档案柜', 1, 3, 2, 3, '抽屉一格一格拉开，全是空的。只有最底下一格卡住了。'),
     ('碎纸机', 7, 3, 2, 1, '纸屑塞满了，一根也拼不起来。'),
     ('阅览桌', 6, 6, 3, 1, '桌上压着一张寻找伙伴的启事，照片上是一只翅膀受过伤的小鸟。')],
    [('风向仪', 2, 5, 2, 2, '铜制的风向仪总朝向北边。'),
     ('备用风铃', 21, 5, 2, 2, '铃身的刻线记录着历次比赛的风速。')],
    # Ranch: the wool shed, the dog's hut and the dairy.
    [('毛线筐', 1, 3, 1, 2, '十来个毛线球按颜色排好，白的、奶白的、更白的。'), ('织布机', 7, 3, 3, 2, '踏板磨出两个浅浅的脚印。'),
     ('晾毛架', 7, 6, 3, 1, '洗干净的羊毛晾成一排，一碰就噼里啪啦冒小火花。')],
    [('狗窝', 7, 3, 3, 2, '毯子刨成一个圈，中间放着一只磨秃了的铃铛。'), ('牧杖架', 1, 3, 1, 2, '三根牧杖，最短的那根握把上全是牙印。'),
     ('饭盆', 7, 6, 2, 1, '盆底写着「大麦」。旁边的小碗写着「白糖，路过可以吃」。')],
    [('奶酪架', 7, 3, 3, 2, '圆奶酪一排排摆着，每一块都插着小旗，写着能吃的日子。'), ('奶桶', 1, 3, 1, 3, '木桶外面结着一层小水珠，凉丝丝的。'),
     ('小饭桌', 7, 6, 3, 1, '三副碗筷，一副扣着。桌角压着一沓画满风筝的纸。')],
    [], # Tide gym: its furniture is in gym_plans.py
    # The old school: shoe rack and broken stairs, storeroom, piano, and the desk of the last
    # classroom. Desks and chairs are part of PLANS.
    [('鞋柜', 1, 8, 1, 5, '最矮的一格贴着「阿影」。里面没有鞋，只有一片松针叶。'),
     ('塌掉的楼梯', 7, 8, 2, 3, '楼梯断了一截，上不去二楼。扶手被滑得亮亮的。'),
     ('体操垫', 21, 11, 2, 3, '垫子中间陷下去圆圆的一块，凉丝丝的，像是刚有谁睡过。'),
     ('旧钢琴', 31, 12, 3, 2, '按下最左边的键，隔了一会儿，远处有人跟着哼了一声。'),
     ('讲台', 42, 8, 2, 1, '粉笔盒里只剩一截紫色的粉笔，短得快捏不住了。')],
    # The Maple bakery and the four floors of Sprout Biotech, at the positions drawn in
    # web/town_rooms.js.
    [('烤炉', 1, 3, 3, 2, '炉门一开，满屋子都是枫糖味。'), ('面包架', 8, 3, 2, 3, '枫糖螺旋包摆成一座小塔，最顶上那个缺了一口。'),
     ('试吃台', 2, 6, 2, 1, '小碟子上写着「一人一块」。旁边画着一只伸过来的小爪子。')],
    [('前台', 8, 6, 5, 1, '桌上摆着一盆小苗，叶子擦得发亮。'), ('屏幕墙', 14, 3, 5, 1, '屏幕上一群伙伴在草地上打滚，一遍又一遍。'),
     ('沙发', 15, 9, 4, 1, '软得能把人整个吞进去。')],
    [('体检台', 8, 4, 3, 2, '圆台子一圈一圈地亮，踩上去有点痒。'), ('等候椅', 12, 8, 5, 1, '椅子上印着小爪印，一格坐一只。'),
     ('储物柜', 1, 4, 1, 4, '一排白柜子，门上贴着员工的名字。')],
    [('装瓶台', 7, 5, 7, 2, '机械臂夹起瓶子，放下，再夹起一个。一滴都不洒。'), ('分拣台', 15, 8, 4, 1, '红树果进红篮子，蓝树果进蓝篮子。'),
     ('试剂柜', 1, 4, 2, 1, '瓶瓶罐罐排得整整齐齐，标签全朝外。')],
    [('取餐台', 11, 3, 6, 1, '布丁只剩两个了。'), ('长餐桌', 4, 6, 4, 1, '桌上压着一张加班表，背面画满了小火车。'),
     ('长餐桌', 11, 6, 4, 1, '有人把番茄都挑到了盘子边上。')],
]


# Keep the original inspectable props in the side bays and the lobby.
for room, gym in GYM_ROOMS.items():
    i = ROOM_POS[room]
    if 'plan' in gym:
        FURNITURE[i] = gym['props']
        continue
    left, right, lobby = FURNITURE[i]
    FURNITURE[i] = [
        (left[0], 1, 3, *left[3:]),
        (right[0], gym['width']-right[3]-1, 3, *right[3:]),
        (lobby[0], gym['width']-7, gym['entry']+1-lobby[4], *lobby[3:]),
    ]


def interior(i):
    z, x, y, kind, name, item, note = ROOMS[i]
    gym = GYM_ROOMS.get(REGION_IDS[OUTDOORS+i])
    hall = HALLS.get(REGION_IDS[OUTDOORS+i])
    width = gym['width'] if gym else hall['width'] if hall else 11
    entry_y = GATES[OUTDOORS+i][0]['y']
    rows = [list(row) for row in ['#'*width]*3+['#'+'.'*(width-2)+'#']*(entry_y-3)+
            ['#####.'+'#'*(width-6), '#'*width]]
    if gym and 'plan' in gym:
        rows = [list(row) for row in gym['plan']]
    elif gym:
        for opening, row in gym['checkpoints']:
            rows[row] = ['#']*width
            rows[row][opening] = '.'
    plan = PLANS.get(REGION_IDS[OUTDOORS+i])
    if plan:
        rows = [list(row) for row in plan['rows']]
    for _, x, y, w, h, _ in FURNITURE[i]:
        for v in range(y, y+h):
            rows[v][x:x+w] = ['#']*w
    inspect = (plan['inspect'] if plan else gym.get('inspect', (3, gym['entry']-1)) if gym
               else hall.get('inspect', (5, 2)) if hall else (5, 2))
    if gym and 'plan' in gym:
        rows[inspect[1]][inspect[0]] = '#'
    # The plan is already sent as rows, and furniture texts go through FURNITURE.
    shown = {k: v for k, v in gym.items() if k not in ('plan', 'props', 'inspect')} if gym else {}
    return dict(rows=[''.join(row) for row in rows], furniture=[f[:5] for f in FURNITURE[i]],
                buildings=[], gates=GATES[OUTDOORS+i], item=item, style=kind, home=z,
                inspect=inspect, **({'gym': shown} if gym else {}),
                **({'plan': True} if plan else {}),
                **({'hall': REGION_IDS[OUTDOORS+i]} if hall else {}))


MAPS, SITES = map(list, zip(*(landscape(z) for z in range(OUTDOORS))))
# Water separates the landing from the island even when the rainbow is visible.
LAKE_SHORE = (33, 29)
LAKE_ISLAND = (39, 29)
lake_rows = MAPS[Z('starfall_lake')]['rows']
for y, start, end in ((29, 39, 45), (30, 39, 45), (31, 40, 44)):
    row = lake_rows[y]
    assert set(row[start:end]) == {'~'}
    lake_rows[y] = row[:start] + '.'*(end-start) + row[end:]
# The old village in the red rock valley (stories/valley.py): one east-west street with houses on
# both sides. The houses are not part of rows, because the same ground is sometimes a village and
# sometimes only foundations. The story decides which cells are blocked (Field.walls).
RED_ROCK = Z('red_rock_valley')
VILLAGE = dict(
    # cells of the village, both ends included; the dusk only covers this area
    rect=(5, 27, 31, 39),
    # the cell above the middle of each doorstep, from the far end to the entrance
    houses=((9, 37), (14, 31), (20, 31), (20, 37), (26, 37), (26, 31)),
    well=(16, 35), grave=(20, 29), bench=(30, 31), lamp=(31, 30), oven=(23, 35), rack=(23, 37),
    stone=(11, 33), field=(29, 28, 32, 30), track=(5, 32))
village_rows = [list(row) for row in MAPS[RED_ROCK]['rows']]
for x, y in ((18, 29), (19, 29), (20, 29), (19, 30), (20, 30), (9, 37), (11, 37)):
    village_rows[y][x] = '.'  # move some rocks so that the houses and the grave can be reached
for y, start, end in ((32, 5, 31), (33, 5, 31), (38, 18, 29)):
    village_rows[y][start:end] = '='*(end-start)
for y in range(34, 39):
    village_rows[y][17] = '='
MAPS[RED_ROCK]['rows'] = [''.join(row) for row in village_rows]
MAPS[RED_ROCK]['village'] = VILLAGE
# No wild spawns in the village: people talk at the grave, the well and in the street.
SITES[RED_ROCK][:] = [q for q in SITES[RED_ROCK]
                      if not (VILLAGE['rect'][0]-1 <= cell(q)[0] <= VILLAGE['rect'][2]+1
                              and VILLAGE['rect'][1]-1 <= cell(q)[1] <= VILLAGE['rect'][3]+1)]
# Riding at sea: join neighbouring seas and add islets that cannot be reached on foot (data in
# seas.py).
seas.carve(MAPS, REGION_INDEX)
MAPS.extend(interior(i) for i in range(len(ROOMS)))


def clear(pos, z=TOWN, blocked=()):
    # blocked: cells of field-skill obstacles (small trees, cracked rocks, boulders); see
    # skills.py.
    x, y = cell(pos)
    rows = MAPS[z]['rows']
    return (0 <= y < len(rows) and 0 <= x < len(rows[0]) and rows[y][x] in PASSABLE
            and (x, y) not in blocked)


def visible(a, b, z=TOWN, blocked=()):
    n = ceil(dist(a, b)/5)
    return all(clear([x+(y-x)*k/n for x, y in zip(a, b)], z, blocked) for k in range(1, n))


def route(a, b, z=TOWN, travel=False, blocked=()):
    """Tap-to-walk stays local. Marked exits can be reached from across the region."""
    if not clear(b, z, blocked) or (not travel and dist(a, b) > 660):
        return []
    if visible(a, b, z, blocked):
        return [b]
    origin, goal = cell(a), cell(b)
    prev = {origin: None}
    todo = deque([origin])
    while todo:
        node = todo.popleft()
        if node == goal:
            path = [b]
            while node is not None:
                path.append(center(*node))
                node = prev[node]
            return path
        for point in neighbours(*node):
            if point not in prev and clear(center(*point), z, blocked):
                prev[point] = node
                todo.append(point)
    return []


# Zone looks. The client draws ground, trees, rocks, particles and music from these properties.
# land / water / rock / boulder  colours of grass, water, rocky ground and standing stones
# crystal  crystals on the stones (colour); frost snow on the stones; pine pine trees; maple
# 'some' or 'all' maples
# roof     underground: no rain or sky, and storms sound muffled (weather.js)
# fruit    fruit on the trees; soil no small grass; lava the water is lava; coast glitter on the
# sea, Dragonite in a storm
# tufts    grass beside the road; decor town decoration (tide fences and flags, station rails and
# platform)
# particles what drifts through the air: fireflies, snow, embers, spray, leaves, petals
# scenery  permanent scenery (web/fog_art.js): bridge railing (left, right, top, bottom in cells),
# ditch, roots
# mist     mist on the ground; detail small things on the ground; pond small things on the water
# music    family and variant of the generated music (STYLES and VARIANTS in audio.js)
LOOKS = {
    'mist_pines': dict(land='#60947a', rock='#777075', boulder='#75676b', pine=True, maple='some',
                       particles='fireflies', mist=True, detail='mushroom-purple',
                       music=dict(family='forest')),
    'north_wind': dict(land='#a5bcba', rock='#82979f', boulder='#788d9a', frost=True,
                       particles='snow', detail='snow', music=dict(family='mountain')),
    'moonview_cave': dict(land='#777186', rock='#4d4a66', boulder='#524765', crystal='#ad84e0',
                          roof=True,
                          particles='fireflies', mist=True, detail='crystal',
                          music=dict(family='cave')),
    'red_rock_valley': dict(land='#c68050', water='#d64120', rock='#a44939', boulder='#864236',
                            crystal='#f87547',
                            particles='embers', detail='cracks', pond='lava',
                            music=dict(family='mountain')),
    'evergreen_wood': dict(land='#75ae5c', particles='fireflies', detail='mushroom-red',
                           music=dict(family='forest')),
    'windmill_meadow': dict(land='#acce65', particles='fireflies', detail='wheat',
                            music=dict(family='meadow')),
    'ranch': dict(land='#93bc61', maple='some', detail='daisies', music=dict(family='meadow')),
    'starfall_lake': dict(land='#76b88a', water='#317caf', particles='fireflies', pond='lily',
                          music=dict(family='sea')),
    'rocky_shore': dict(land='#b2a074', particles='spray', detail='pebbles',
                        music=dict(family='sea')),
    'tide_town': dict(land='#9cc76e', particles='spray', tufts=True, decor='tide',
                      music=dict(family='town')),
    'white_sand': dict(land='#efd08b', water='#41b7bd', particles='spray', detail='shells',
                       music=dict(family='sea')),
    'shipwreck_bay': dict(land='#dda96b', water='#226480', particles='spray', detail='driftwood',
                          music=dict(family='sea')),
    # Chapter one: autumn woods, a bright orchard, and the station town.
    'maple_wood': dict(land='#a99a5a', water='#3a8c96', boulder='#8a7458', maple='all',
                       particles='leaves',
                       mist=True, detail='leaves', music=dict(family='forest', variant='autumn')),
    'orchard_slope': dict(land='#a9d26a', fruit=True, particles='petals', detail='fruit',
                          music=dict(family='forest', variant='bright')),
    'maple_bridge': dict(land='#b9b47c', maple='some', particles='leaves', tufts=True,
                         decor='station',
                         music=dict(family='town', variant='station')),
    # Chapter two: a lane at dusk and a gravel waste beside the railway.
    # rails  map rows with railway tracks, where the client draws sleepers and rails
    'persimmon_lane': dict(land='#c2a878', boulder='#8a6a52', persimmon=True, particles='leaves',
                           tufts=True,
                           decor='lane', detail='leaves',
                           music=dict(family='town', variant='dusk')),
    'railside_waste': dict(land='#a49a7c', rock='#7d7466', boulder='#7a6e62', decor='rails',
                           rails=30,
                           detail='pebbles', particles='spray',
                           music=dict(family='mountain', variant='rails')),
    # Chapter three: deep forest, the old tree, windy ruins and an echoing gallery.
    'deepwood': dict(land='#4f8051', water='#2f6f6a', boulder='#6f6a58', pine=True,
                     particles='fireflies',
                     mist=True, detail='mushroom-purple',
                     music=dict(family='forest', variant='deep')),
    'elder_heart': dict(land='#6aa866', water='#3f8f88', particles='fireflies', mist=True,
                        detail='daisies',
                        music=dict(family='forest', variant='harp')),
    'wind_stones': dict(land='#d8bf88', rock='#b08a5a', boulder='#b9915e', particles='dust',
                        detail='pebbles',
                        music=dict(family='town', variant='ruins')),
    'sand_halls': dict(land='#a48a66', rock='#6e5843', boulder='#8a6a4a', crystal='#e7c873',
                       particles='dust',
                       mist=True, roof=True, detail='cracks',
                       music=dict(family='cave', variant='sandglass')),
    # Chapter four: the misty harbour, the clock district and the misty woods outside.
    # fog    a thin veil over the whole view, lighter than the ground mist of `mist`
    'fog_harbor': dict(land='#8fa89a', water='#3d6f7f', rock='#6f7a7c', boulder='#7c8584',
                       particles='spray', tufts=True,
                       mist=True, fog=True, decor='canals', detail='pebbles',
                       music=dict(family='town', variant='harbor')),
    'clock_district': dict(land='#a39e94', rock='#6e6a66', boulder='#7d7770', mist=True, fog=True,
                           decor='belfry',
                           detail='cracks', music=dict(family='town', variant='belfry')),
    'fog_woods': dict(land='#5f8670', water='#35675f', boulder='#6a7064', pine=True,
                      particles='fireflies',
                      mist=True, fog=True, detail='mushroom-purple',
                      music=dict(family='forest', variant='fogwood'),
                      scenery=[('bridge', 0, 6, 23, 26), ('ditch', 43, 43), ('roots', 32, 27)]),
    # Chapter five: mountains in a thunderstorm, a high wind pass, and the industrial research
    # yard.
    'thunder_gorge': dict(land='#8e8c7c', rock='#5c5866', boulder='#6c6676', particles='dust',
                          detail='pebbles',
                          music=dict(family='mountain', variant='thunder')),
    'cliff_wind': dict(land='#a6ae94', rock='#7a828e', boulder='#868e98', particles='leaves',
                       detail='pebbles',
                       music=dict(family='mountain', variant='gale')),
    'lab_yard': dict(land='#8a9282', rock='#585c66', boulder='#6c707a', particles='dust', mist=True,
                     detail='cracks',
                     music=dict(family='cave', variant='industrial')),
}


def zone_look(z):
    """Look of a zone for the client (a copy)."""
    zone = ZONES[z]
    # Zones without a look only exist in tests and get the grass of Tide town.
    look = {'water': '#3c99a6', 'rock': '#806857', 'boulder': '#8e7356',
            **LOOKS.get(zone['id'], {'land': '#9cc76e'})}
    look.update(soil=bool(zone.get('stone')), coast=bool(zone.get('coast')),
                lava=bool(zone.get('lava')), grid=list(zone_grid(z)),
                chapter=zone.get('chapter', 0), seed=zone.get('seed', z),
                **map_detail.look(zone['id']))
    return look


def zone_grid(z):
    """Cell on the world map (column, row). The twelve home zones fill 4 columns x 3 rows by
    index; newer zones set `grid`.
    """
    return tuple(ZONES[z].get('grid', (z % 4, z // 4)))


def link_bend(a, b):
    """Curve in pixels of a road on the world map. A few long home roads are arcs; the rest are
    straight.
    """
    if a < 12 and b < 12 and b-a in (2, 5):
        return -132 if a == 0 else 130
    return 0


def near_gate(z, x, y, r):
    """Whether (x, y) is within r cells (Chebyshev) of any road or door of z."""
    return any(max(abs(g['x']-x), abs(g['y']-y)) <= r for g in GATES[z])


# Signposts for fast travel: one per zone, on the grass beside the central crossroads. Region,
# column, row, name.
SIGNS = [(z, *a['sign'], a['name']+'路牌') for z, a in enumerate(ZONES)]
# Zones selected by attribute, so a new zone only needs its entry in ZONES.
STORM_ZONES = [z for z, a in enumerate(ZONES) if a.get('storm')]


def sign_landing(z):
    """Cell to stand on beside a signpost: below it, then left, right and above; on the signpost
    itself if all are blocked.
    """
    _, x, y, _ = SIGNS[z]
    for dx, dy in ((0, 1), (-1, 0), (1, 0), (0, -1)):
        if clear(center(x+dx, y+dy), z):
            return x+dx, y+dy
    return x, y


def next_gate(z, dest, passable=None):
    """Index into GATES[z] of the exit to take from z towards dest, or None when it is the same
    zone or cannot be reached.
    passable(a, b) tells whether a road is open now; without it every road counts.
    """
    if z == dest:
        return None
    first = {}
    todo = deque()
    for n, g in enumerate(GATES[z]):
        if g['to'] not in first and g['to'] != z and (passable is None or passable(z, g['to'])):
            first[g['to']] = n
            todo.append(g['to'])
    while todo:
        r = todo.popleft()
        if r == dest:
            return first[r]
        for g in GATES[r]:
            if g['to'] not in first and g['to'] != z and (passable is None or passable(r, g['to'])):
                first[g['to']] = first[r]
                todo.append(g['to'])
    return None
