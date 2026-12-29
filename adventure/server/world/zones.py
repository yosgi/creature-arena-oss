"""Tables of every outdoor zone and room: ids, exits and roads, plus the grid they share.

Every outdoor zone and room has a stable string id (tide_town, room.lighthouse), and saves only
store ids. The integer index used at runtime follows the order of the two tables below: zones
first (0..OUTDOORS-1), then rooms (OUTDOORS+i).
Only append to these tables; never insert, delete or rename an id. A new zone shifts the index of
every room, but saves map ids back to the new index (see rooms/saves.py and test_zones.py).
"""
from world import north_map, town_map
from world.gym_plans import PLANS as GYM_PLANS
from world.rooms import ROOMS as OWN_ROOMS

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
         landmarks=north_map.HOUSES,
         wild=(5, 8), sign=(30, 24)),
    dict(id='moonview_cave', name='月见洞', seed=2, density=1.95, stone=True, shape='bands',
         wild=(5, 8), sign=(30, 22), night_rare=True),
    dict(id='red_rock_valley', name='赤岩谷', seed=3, density=2.05, stone=True, shape='lava',
         wild=(5, 8), sign=(29, 23), lava=True),
    dict(id='evergreen_wood', name='常青林', seed=4, density=1.85, shape='river', river_x=23,
         wild=(2, 5), sign=(32, 21), ambusher='scyther'),
    dict(id='windmill_meadow', name='风车草原', seed=5, density=3.05, shape='river', river_x=44,
         wild=(2, 5), sign=(32, 27), storm=True),
    dict(id='ranch', name='牧场', seed=6, density=3.12, shape='hedges',
         wild=(2, 5), sign=(36, 19), storm=True),
    dict(id='starfall_lake', name='星落湖', seed=7, density=2.55, shape='lake',
         wild=(2, 5), sign=(28, 39), storm=True),
    dict(id='rocky_shore', name='岩岸', seed=8, density=2.1, stone=True, coast=True, shape='pond',
         wild=(2, 5), sign=(32, 21)),
    dict(id='tide_town', name='潮汐镇', seed=9, density=2.38, coast=True,
         wild=(1, 4), sign=(33, 21), rain_pichu=(35, 5)),
    dict(id='white_sand', name='白沙滩', seed=10, density=3.4, stone=True, coast=True,
         wild=(2, 5), sign=(32, 21)),
    dict(id='shipwreck_bay', name='沉船湾', seed=11, density=2.77, stone=True, coast=True,
         shape='inlet',
         wild=(2, 5), sign=(32, 21), night_rare=True, layout='village'),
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
    # Of the rebuilt woods 276 cells are open to wild partners, a quarter of what it was: ten for each (test_spread).
    dict(id='fog_woods', name='城外雾林', seed=42, density=1.7, shape='river', river_x=40, population=27,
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
    ('room.lab', 'tide_town', 26, 12, 'tide_lab', '海风研究所', '观察手册', '咩利羊喜欢树下的甜果。它吃东西时，你可以再走近一点。'),
    ('room.photo_studio', 'tide_town', 46, 21, 'tide_photo', '旧照相馆', '底片', '照片上有两个小孩，把脸贴在灯塔的窗户上。'),
    ('room.tackle_shop', 'tide_town', 17, 28, 'tide_tackle', '渔具铺', '潮汐表', '涨潮那一栏画着一条笑的鱼，退潮那一栏画着一条发愁的。'),
    ('room.bakery', 'tide_town', 41, 28, 'tide_bakery', '面包房', '纸袋', '袋子上写着「给电龙的，别放葡萄干」。'),
    ('room.lighthouse', 'tide_town', 21, 33, 'tide_light', '旧灯塔', '救援日志', '最后一页只有一行字。\n「灯还亮着，船就找得到家。」'),
    ('room.windmill', 'windmill_meadow', 36, 19, 'meadow_mill', '风车磨坊', '磨坊账本', '十年前的秋天，磨坊给海边送了整整六车面粉。'),
    ('room.herder_hut', 'ranch', 27, 20, 'ranch_herder', '牧人小屋', '羊铃', '铃铛里塞了棉花，旁边的纸条写着「小家伙刚睡着」。'),
    ('room.herbalist', 'ranch', 37, 27, 'ranch_herbs', '草药房', '压花簿', '夹着一片来自雾松林的叶子。翻面能看见小小的脚印。'),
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
    ('room.maple_station', 'maple_bridge', 32, 13, 'town_station', '中央站', '线路图',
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
    ('room.wind_gym', 'ranch', 23, 10, 'gym_wind', '牧风道馆', '风铃铭牌',
     '穿过练习区的两扇门，就能到主擂台。听见风铃时，记得稳住脚步。'),
    # Three huts on the ranch (ranch_life.py).
    ('room.wool_shed', 'ranch', 9, 20, 'ranch_wool', '羊毛棚', '织布机', '织了一半的毯子绷在架子上。边上用粉笔画了十二道杠，划掉了九道。'),
    ('room.dog_house', 'ranch', 54, 20, 'ranch_dog', '牧犬小屋', '旧奖牌', '「牧场接力，第二名。」背面刻着一行小字：「第一名是风，不算数。」'),
    ('room.cheese_house', 'ranch', 42, 12, 'ranch_cheese', '奶酪坊', '身高刻度',
     '门框上一道一道的刻痕，最高的那道旁边写着：「爸爸，出海前量的。」'),
    # The Tide gym hall, east of the lighthouse (gym_plans.py).
    ('room.tide_gym', 'tide_town', 46, 36, 'gym_tide', '潮汐道馆', '潮位表',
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
    ('room.sprout_lab', 'maple_bridge', 50, 20, 'sprout_floor', '三楼研发室', '育苗盆',
     '一排小苗，每一盆都插着名牌：大壮、二壮、还是大壮。'),
    ('room.sprout_canteen', 'maple_bridge', 50, 20, 'sprout_floor', '四楼食堂', '今日菜单',
     '「番茄炖饭、蘑菇浓汤、布丁（每人限一个，伙伴也算人）。」'),
    # The other houses of Maple town (stories/town_homes.py).
    ('room.maple_tea', 'maple_bridge', 5, 13, 'town_tea', '老茶屋', '挂画',
     '画上是两只杯子。旁边写着：「一只会凉得很快。」'),
    ('room.maple_candy', 'maple_bridge', 11, 13, 'town_candy', '糖果屋', '糖果时刻表',
     '「三点：熬糖。四点：拉糖。五点：谁也别进来，我在试吃。」'),
    ('room.maple_post', 'maple_bridge', 19, 13, 'town_post', '邮局', '邮票墙',
     '每一张都是手画的。最贵的那张画着一片云，面值写着「看心情」。'),
    ('room.maple_florist', 'maple_bridge', 40, 13, 'town_flower', '花店', '花语小黑板',
     '「向日葵：你好呀。铃兰：回来啦。仙人掌：抱是可以抱，轻一点。」'),
    ('room.maple_stars', 'maple_bridge', 46, 13, 'town_star', '观星台', '星图',
     '有几颗星星是用铅笔添上去的，旁边写着：「今晚应该会来。」'),
    ('room.maple_flats', 'maple_bridge', 58, 13, 'town_flats', '枫桥公寓', '信箱',
     '一格一户。203 的信箱里没有信，只有一只袜子和一张纸条：「楼下捡的。」'),
    ('room.maple_lanterns', 'maple_bridge', 5, 20, 'town_lantern', '灯笼铺', '灯笼图样',
     '一百种花样画了九十九种。最后一格写着：「留给你们画。」'),
    ('room.maple_clock', 'maple_bridge', 27, 30, 'town_clock', '钟楼', '上弦记录',
     '每天早上一个勾，画了整整三本。只有一天写着：「睡过了。全镇也睡过了。」'),
    ('room.maple_toys', 'maple_bridge', 45, 30, 'town_toy', '玩具店', '修理单',
     '「小鼓手，敲不响。已修好。附注：只是想让人再抱抱它。」'),
    ('room.maple_depot', 'maple_bridge', 51, 30, 'town_depot', '送货站', '送货地图',
     '图钉扎满了整个镇子，每一条线都绕过了糖饼摊。旁边写着：「顺路，不算偷懒。」'),
    ('room.maple_greenhouse', 'maple_bridge', 59, 20, 'town_green', '玻璃温室', '植物名牌',
     '「请勿触摸。」下面被人添了一行：「请多说话，它们爱听。」'),
    # The fishing village in Shipwreck Bay: each hut opens once it is repaired
    # (stories/bay_homes.py).
    ('room.bay_gate', 'shipwreck_bay', 45, 28, 'bay_hut', '村口的木屋', '菜谱',
     '「鱼汤：水要多，姜要多，碗也要多。来的人总比说好的多。」'),
    ('room.bay_street', 'shipwreck_bay', 51, 28, 'bay_hut', '街边的木屋', '渔网样子',
     '每一种结都打了一个小样，最后一个打成了蝴蝶结。'),
    ('room.bay_east', 'shipwreck_bay', 57, 28, 'bay_hut', '东头的木屋', '新房梁',
     '房梁上刻着全村人的名字。最下面还空着一块，是留给你们的。'),
    ('room.bay_inlet', 'shipwreck_bay', 43, 35, 'bay_hut', '湾边的木屋', '贝壳收藏',
     '按声音排的：叮、咚、呼噜噜。'),
    ('room.bay_shore', 'shipwreck_bay', 59, 34, 'bay_hut', '帆顶的木屋', '老照片',
     '一条小船，船边探出一个很大的脑袋。背面写着：「又帮我们推船，谢谢你。」'),
    # The upper half of the Sprout Biotech tower (stories/sprout.py).
    ('room.sprout_showroom', 'maple_bridge', 50, 20, 'sprout_floor', '五楼展示厅', '留言墙',
     '「长大以后想当什么？」下面贴满了小纸条。最底下那张写得歪歪扭扭：「想当现在的我。」'),
    ('room.sprout_archive', 'maple_bridge', 50, 20, 'sprout_floor', '六楼档案室', '编号表',
     '一位伙伴一个号码。名字那一栏全空着，只有 0417 旁边，有人用铅笔写了「小圆」。'),
    ('room.sprout_roof', 'maple_bridge', 50, 20, 'sprout_floor', '七楼屋顶花园', '风向标',
     '箭头指着湖的方向。底座上刻着一行小字：「顺着风，就能找到这里。」'),
    # The house of Uncle Dowell under a turned boat (stories/tide_folk.py).
    ('room.boat_home', 'tide_town', 24, 28, 'tide_boat', '船底屋', '铜舷窗', '玻璃上贴着一只纸剪的小船。从屋里看，它正好漂在海面上。'),
    # The cabin beside the halt of the little train (rooms/fog_woods.py).
    ('room.fog_halt', 'fog_woods', 23, 5, 'fog_cabin', '候车小屋', '小站的本子',
     '每一页都记着几点起雾、几点点灯。今天那一行写着：「好像有人要来，水多烧一壶。」'),
    # Auntie Sedge's hut (rooms/starfall_lake.py).
    ('room.reed_hut', 'starfall_lake', 4, 19, 'lake_hut', '芦苇屋', '窗台上的草鸭子',
     '苇子编的，十一只，排成一队。一年一只，从那两个老头不说话的那年编起。最后那只的嘴还没编完。'),
    # Old Mubo's workshop and the house of his daughter, one on each side of the gorge (rooms/north_wind.py).
    ('room.north_shed', 'north_wind', 39, 18, 'north_shed', '木工棚', '一架子的小动物',
     '一年一只，都是给小棠的。最早那只看不出是什么，底下刻着：「狗，或者羊」。'),
    ('room.north_home', 'north_wind', 41, 5, 'north_home', '小棠家', '窗台上的纸爷爷',
     '纸剪的，每个都拄着拐杖，手拉手站成一排。桥断几天，就剪了几个。'),
]
# The floors of Sprout Biotech from the ground up. One staircase joins each floor with the next:
# up through the doorway beside the lift, down through the exit in the lower wall. Upper floors have
# no door or cell in the town.
TOWER = ('room.sprout_lobby', 'room.sprout_checkup', 'room.sprout_lab', 'room.sprout_canteen',
         'room.sprout_showroom', 'room.sprout_archive', 'room.sprout_roof')
FLOOR_SIGNS = ('1F 大厅', '2F 体检中心', '3F 研发室', '4F 食堂', '5F 展示厅', '6F 档案室',
               '7F 屋顶花园')
STAIRS = (7, 2)  # the doorway to the next floor, the same on every floor
# Rooms upstairs: the room below and the cell you land on going down.
UPSTAIRS = {k: (below, (STAIRS[0], STAIRS[1]+1)) for below, k in zip(TOWER, TOWER[1:])}
# Rooms larger than the normal 11x9 hut: width and row of the exit; the exit is always in column
# 5.
HALLS = {
    'room.sprout_lobby': dict(width=21, entry=12, inspect=(12, 2)),
    'room.sprout_checkup': dict(width=19, entry=11, inspect=(10, 2)),
    'room.sprout_lab': dict(width=21, entry=11, inspect=(10, 2)),
    'room.sprout_canteen': dict(width=19, entry=11, inspect=(9, 2)),
    'room.sprout_showroom': dict(width=19, entry=11, inspect=(16, 2)),
    'room.sprout_archive': dict(width=19, entry=11, inspect=(10, 2)),
    'room.sprout_roof': dict(width=19, entry=11, inspect=(10, 2)),
    # Small enough to be shown whole, one row deeper than a hut.
    'room.maple_tea': dict(width=11, entry=8),
    'room.maple_candy': dict(width=11, entry=8),
    'room.maple_post': dict(width=11, entry=8),
    'room.maple_florist': dict(width=11, entry=8),
    'room.maple_stars': dict(width=11, entry=8),
    'room.maple_flats': dict(width=11, entry=8),
    'room.maple_lanterns': dict(width=11, entry=8),
    'room.maple_clock': dict(width=9, entry=8),
    'room.maple_toys': dict(width=11, entry=8),
    'room.maple_depot': dict(width=11, entry=8),
    'room.maple_greenhouse': dict(width=11, entry=8),
    'room.bay_gate': dict(width=11, entry=8),
    'room.bay_street': dict(width=10, entry=8),
    'room.bay_east': dict(width=11, entry=8),
    'room.bay_inlet': dict(width=10, entry=8),
    'room.bay_shore': dict(width=9, entry=8),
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
    ('tide_town', 'shipwreck_bay', '潮汐渡口', (37, 39), (25, 37)),
    ('tide_town', 'evergreen_wood', '护林小径', (19, 13), (48, 35)),
    ('mist_pines', 'moonview_cave', '旧矿道', (45, 12), (17, 12)),
    ('windmill_meadow', 'starfall_lake', '湖上渡船', (47, 33), (16, 33)),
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


def cell(pos):
    return tuple(int(v // TILE) for v in pos)


def center(x, y):
    return [x*TILE+12, y*TILE+12]


HOME = center(32, 24)  # Town centre, also the fallback for old saves
START = center(43, 11)


def neighbours(x, y):
    yield x+1, y
    yield x-1, y
    yield x, y+1
    yield x, y-1


# Where a road goes on beyond the cell people arrive on: the cell that leaves the map, at the gate or the
# last tree one sees, so that nobody stands beside a road that is still in the picture. (zone, road).
ROAD_ENDS = {('ranch', '芦苇径'): (61, 24), ('ranch', '牧场井道'): (32, 3), ('ranch', '牧羊道'): (32, 43),
             ('starfall_lake', '芦苇径'): (2, 24), ('starfall_lake', '温泉坡'): (32, 3),  # i18n: skip
             ('starfall_lake', '泄洪渠'): (32, 43), ('starfall_lake', '湖东雾桥'): (61, 24),  # i18n: skip
             ('maple_bridge', '车站坡道'): (32, 45), ('maple_bridge', '柿子巷口'): (61, 24)}  # i18n: skip


# Gates drawn as a jetty with a boat.
FERRIES = {'潮汐渡口', '湖上渡船'}  # i18n: skip

# Where the signpost of a road stands, in world pixels, when its usual place is behind something.
POSTS = {(Z('windmill_meadow'), Z('ranch')): (58*TILE+18, 25*TILE+21),  # north of the road runs a wall
         # Over the lake, so that a longer name (English) covers nobody at the bridge head.
         (Z('fog_woods'), Z('starfall_lake')): (3*TILE+6, 23*TILE-1),
         (Z('shipwreck_bay'), Z('white_sand')): (7*TILE+12, 25*TILE+21),  # further up the buttons of the page cover it
         (Z('starfall_lake'), Z('windmill_meadow')): (14*TILE+4, 37*TILE+16)}  # ashore, not on the landing stage


def gates():
    result = [[] for _ in NAMES]
    for a, b, name, *ends in LINKS:
        if len(ends) == 1:
            ends = list(ends[0])
        for source, dest, (x, y), landing in [(a, b, *ends), (b, a, *ends[::-1])]:
            x, y = ROAD_ENDS.get((REGION_IDS[source], name), (x, y))
            result[source].append(dict(x=x, y=y, to=dest, landing=landing, name=name, kind='gate',
                                       ferry=name in FERRIES))
            if (source, dest) in POSTS:
                result[source][-1]['post'] = POSTS[source, dest]
    for i, (z, x, y, kind, name, *_) in enumerate(ROOMS):
        rid = REGION_IDS[OUTDOORS+i]
        plan = (GYM_ROOMS | PLANS | HALLS | OWN_ROOMS).get(rid, {})
        entry_y, door = plan.get('entry', 7), plan.get('door', 5)
        if rid in UPSTAIRS:
            up, landing = UPSTAIRS[rid]
            result.append([dict(x=door, y=entry_y+1, to=Z(up), landing=landing, name='楼梯',
                                kind='exit', stairs='down', sign=FLOOR_SIGNS[TOWER.index(up)])])
            continue
        result[z].append(dict(x=x, y=y+1, to=i+OUTDOORS, landing=(door, entry_y), name=name,
                              kind='door'))
        result.append([dict(x=door, y=entry_y+1, to=z, landing=(x, y+1), name='出门', kind='exit')])
    for rid, (below, _) in UPSTAIRS.items():
        result[Z(below)].append(dict(x=STAIRS[0], y=STAIRS[1], to=Z(rid), name='楼梯',
                                     landing=(5, HALLS[rid]['entry']), kind='stairs', stairs='up',
                                     sign=FLOOR_SIGNS[TOWER.index(rid)]))
    return result


GATES = gates()
