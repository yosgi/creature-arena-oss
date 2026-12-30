"""Shop goods, daily offers, item effects and outfits.
life.py calls offers (open a shop), purchase, use and view_extra; field/ calls ball_kind /
ball_bonus for a throw, repelled before an attack and boost_battle when a wild battle starts.
Every field here was added later, so saves without it load with defaults.
Effects end at a time of Field.now, which only moves forward and is saved; sleeping changes the
clock but not that. Daily offers change with the game day, counted as Field.now divided by 24 game
hours, so sleeping repeatedly neither changes an offer nor allows a second purchase.
"""
import math
from random import Random

from i18n import say
from world.regions import ROOM_POS, OUTDOORS, ZONES, SITES, REGION_IDS, TOWN, visible, cell
from world.sky import RAIN

# Same shape as life.ITEMS: (name, bag limit, text). life.py merges it with
# ITEMS.update(SHOP_ITEMS).
SHOP_ITEMS = {
    'ball_feather': ('青羽球', 15, '投球成功率 +12%。和精灵球一样，挣脱也会消耗。'),
    'ball_night': ('萤夜球', 15, '夜里（18:00–6:00）投球成功率 +20%，白天和精灵球一样。'),
    'ball_dream': ('安眠球', 15, '投向自己打趴下的伙伴时成功率 +20%。'),
    'ball_crown': ('金冠球', 15, '投球成功率 +25%。'),
    'skewer': ('海风烤串', 3, '外焦里嫩，还烫手。步速 +50%，持续 150 秒。'),
    'lunch': ('双人便当', 3, '两份一模一样的枫叶便当，身边的好友也有一份。步速 +50%，持续 240 秒。'),
    'snack': ('成长果干', 5, '给队伍里一只伙伴吃：经验像打赢一场同级对战，最多升 1 级，不超过徽章等级上限。'),
    'charm': ('驱兽香囊', 5, '180 秒内好斗的野生伙伴不会扑过来。'),
    'lure': ('月光香', 3, '在野外点燃：附近引来一只较少见的伙伴。用完要等 120 秒才能再点。'),
    'compass': ('寻踪罗盘', 3, '240 秒内本区的隐藏小路和足迹远远就会闪光。'),
    'tonic': ('斗志饭团', 5, '10 分钟内的下一场野外对战，出场伙伴生命、攻击、防御 +10%。'),
    'salve': ('晨芽伤药', 5, '10 分钟内的下一场野外对战，出场伙伴生命 +20%。'),
}
SKEWER = 150  # seconds of quick steps, as the honey bread of life.py gives for 90
# Food for both that is given and not sold: seconds of quick steps, what the one who has it says, what the friend reads.
MEALS = {'skewer': (SKEWER, '吃得嘴角都是酱，跑起来都带着香。', '{name}把海风烤串分你一半，烫得你直蹦。'),
         'lunch': (240, '打开盒盖，胡萝卜切成了枫叶。吃得一粒不剩。', '{name}递来另一份便当，和自己那份一模一样。')}
# Balls to choose from (the normal one is in life.ITEMS), in the order shown in the bag.
BALL_KINDS = ('balls', 'ball_feather', 'ball_night', 'ball_dream', 'ball_crown')
BALL_BONUS = {'ball_feather': 12, 'ball_crown': 25}
NIGHT_BONUS = 20
DREAM_BONUS = 20
# Duration of effects in seconds; for lure it is the cooldown.
DURATION = {'charm': 180, 'compass': 240, 'tonic': 600, 'salve': 600, 'lure': 120}
EFFECT_NAMES = {'charm': '驱兽香囊', 'compass': '寻踪罗盘', 'tonic': '斗志饭团', 'salve': '晨芽伤药',
                'lure': '月光香冷却'}
TONIC_RATE = 1.1
SALVE_RATE = 1.2
# Moonlight incense never overfills a zone.
LURE_CROWD = 42
# Tries for moonlight incense. One spawn has a 35% chance of rarity 2-4, eight about 97%; if none
# comes, the incense is not used up.
LURE_TRIES = 8

# Outfits are bought once and can be changed freely. The client's art.js draws the look by its
# key.
OUTFITS = {
    'trainer': ('远行训练装', 60, '红白相间的训练家外套，配一顶硬檐帽。'),
    'fisher': ('赶海雨衣', 60, '黄色防水雨衣和圆边渔夫帽，下雨也不怕。'),
    'baker': ('面包师围裙', 45, '雪白的高帽和围裙，口袋里总有面粉。'),
    'wizard': ('星纹法袍', 120, '深紫长袍和尖顶星星帽，走起来叮当响。'),
    'explorer': ('林野探险装', 90, '卡其色探险服和遮阳盔，适合钻林子。'),
    'knight': ('铁卫铠甲', 160, '银色胸甲、护肩和红羽头盔，看起来很能打。'),
    'festival': ('灯会浴衣', 100, '靛蓝浴衣配一朵花簪。只在每日特价里偶尔出现。'),
}
# Accessories share the list of owned items with outfits but are worn separately and can be
# combined.
ACCESSORY_SLOTS = {
    'silver_sword': 'hand', 'star_wand': 'hand',
    'round_shield': 'offhand', 'crest_shield': 'offhand',
    'fairy_wings': 'back', 'angel_wings': 'back', 'bat_wings': 'back', 'red_cape': 'back',
    'gold_crown': 'head', 'flower_crown': 'head', 'heart_glasses': 'head',
    'maple_crown': 'head',
    'shadow_dagger': 'hand', 'flame_sword': 'hand', 'long_bow': 'hand', 'crystal_staff': 'hand',
    'candy_hammer': 'hand', 'bouquet': 'hand', 'petal_parasol': 'hand',
    'petal_shield': 'offhand', 'spell_book': 'offhand', 'firefly_lantern': 'offhand',
    'star_cape': 'back', 'quiver': 'back', 'bear_pack': 'back', 'leaf_wings': 'back',
    'dragon_wings': 'back',
    'star_pins': 'head', 'fox_ears': 'head', 'sailor_hat': 'head', 'antlers': 'head',
    'angel_halo': 'head',
}
OUTFITS.update({
    'rose_dress': ('蔷薇蓬蓬裙', 45, '粉红裙摆与奶油色花边。'),
    'blue_dress': ('星蓝礼服裙', 60, '蓝色长裙与银白腰带。'),
    'green_dress': ('林间精灵裙', 55, '嫩绿色叶片裙摆。'),
    'purple_dress': ('月影蕾丝裙', 65, '紫色裙摆与深色镶边。'),
    'gold_armor': ('金辉盔甲', 100, '金色胸甲和护肩，头盔插着紫色羽饰。'),
    'silver_sword': ('银辉剑', 55, '宽宽的银色剑身，金色护手嵌着红宝石。'),
    'star_wand': ('星星仙女棒', 35, '顶端是一颗金色星星。'),
    'round_shield': ('橡木圆盾', 30, '木纹圆盾与铁质边缘。'),
    'crest_shield': ('纹章盾牌', 55, '蓝白纹章与金边。'),
    'fairy_wings': ('蝴蝶仙翼', 60, '粉紫渐变的蝴蝶翅膀。'),
    'angel_wings': ('白羽翅膀', 70, '奶白色羽翼。'),
    'bat_wings': ('暗夜蝠翼', 65, '深紫色蝙蝠翅膀。'),
    'red_cape': ('红绒披风', 40, '红色披风与金色扣饰。'),
    'gold_crown': ('金色皇冠', 40, '金冠与红宝石。'),
    'flower_crown': ('春日花环', 25, '粉色花朵与绿叶。'),
    'heart_glasses': ('爱心眼镜', 25, '粉红爱心镜框。'),
    'maple_crown': ('红叶头饰', 0, '枫桥镇集章卡盖满五个章的纪念。'),
})
# Costumes that change the whole figure, and what goes with them. Only for looks.
OUTFITS.update({
    'cat_hoodie': ('猫耳连帽衫', 70, '灰蓝色连帽衫，帽子上两只猫耳，后面还有一条尾巴。'),
    'frog': ('呱呱雨衣', 70, '帽子上鼓着两只大眼睛的青蛙雨衣，配黄色小雨靴。'),
    'rabbit': ('月兔绒装', 80, '雪白的兔耳帽和圆圆的尾巴，摸起来软乎乎的。'),
    'elf': ('森语精灵装', 90, '尖尖的耳朵、叶子发环和嫩绿短披肩。'),
    'pirate': ('海风船长服', 90, '插着红羽毛的三角帽，金边外套敞着穿。'),
    'assassin': ('夜行刺客装', 100, '压低的兜帽和蒙面，只露一双眼睛，红腰带跟着步子飘。'),
    'snow': ('雪绒斗篷', 100, '一圈白绒毛的冰蓝斗篷，帽尖坠着毛球。'),
    'fox': ('狐铃和装', 110, '狐狸耳朵、蓬松的大尾巴和红色裙裤，发边挂着小铃铛。'),
    'robot': ('小铁罐机甲', 110, '圆脑袋上顶着天线，屏幕里亮着一双眼睛。'),
    'priest': ('晨光祭司袍', 120, '白底金边的长袍，头冠后面垂着轻纱。'),
    'dragon': ('小火龙绒装', 120, '一对小角、一排背刺和一条甩来甩去的尾巴。'),
    'prince': ('白金礼服', 130, '白色礼服配金色肩章和小王冠。'),
    'peach_robe': ('桃枝襦裙', 140, '薄荷绿长裙，桃花发簪，两条飘带绕在手臂上。'),
    'star_gown': ('星河长裙', 160, '撒着星光的蓝色大裙摆，背后系着金色蝴蝶结。'),
    'shadow_dagger': ('影牙短刃', 40, '泛着紫光的短刃，握柄缠着红绳。'),
    'long_bow': ('青叶长弓', 50, '用嫩枝弯成的长弓，两头镶着金片。'),
    'bouquet': ('野花束', 25, '路边采来的一大把野花，系着红丝带。'),
    'candy_hammer': ('糖果锤', 45, '粉白条纹的大棒棒糖，看着很沉，其实很轻。'),
    'petal_parasol': ('樱花伞', 50, '樱粉色的纸伞，撑在头顶。'),
    'crystal_staff': ('霜晶法杖', 60, '金色枝托里嵌着一块冰蓝水晶。'),
    'flame_sword': ('焰纹大剑', 75, '剑刃像火苗一样起伏，剑身是金红色的。'),
    'petal_shield': ('花瓣圆盾', 45, '一朵盛开的樱花做成的盾。'),
    'spell_book': ('星图魔法书', 45, '紫色封面上印着一颗金星。'),
    'firefly_lantern': ('萤火灯笼', 40, '木框小灯笼，里面是暖黄色的光。'),
    'quiver': ('青羽箭袋', 30, '插着三支彩羽箭的箭袋。'),
    'bear_pack': ('小熊背包', 45, '一张小熊脸的背包，从背后看最可爱。'),
    'star_cape': ('星夜披风', 60, '深蓝披风上缀着点点星光。'),
    'leaf_wings': ('新叶之翼', 65, '两对叶子形状的翅膀，叶脉透着光。'),
    'dragon_wings': ('赤焰龙翼', 75, '橙红色的翼膜，翼尖长着小爪。'),
    'star_pins': ('星星发夹', 20, '一大一小两颗金色星星。'),
    'fox_ears': ('狐耳发箍', 30, '毛茸茸的橙色狐狸耳朵。'),
    'sailor_hat': ('水手帽', 25, '白色软帽，蓝色帽檐。'),
    'antlers': ('小鹿角', 30, '一对浅棕色的小鹿角。'),
    'angel_halo': ('天使光环', 50, '一圈浮在头顶的金色光环。'),
})
assert not set(OUTFITS) & set(SHOP_ITEMS)
# Gear no longer sold: removed from the wardrobe on loading and refunded at its price
# (clean_save).
RETIRED = {'wood_sword': 25, 'moon_wand': 45, 'cat_ears': 25}
assert not set(OUTFITS) & set(RETIRED)

GEAR_EFFECTS = {
    'explorer': ('speed', 1.10, '普通步行和跑步速度 +10%'),
    'red_cape': ('speed', 1.15, '普通步行和跑步速度 +15%'),
    'silver_sword': ('cut', True, '可以砍开挡路的小树'),
    'angel_wings': ('fly', True, '在户外打开地图，飞往已解锁的石碑'),
    'fisher': ('save_bait', True, '使用香饵钓鱼时保留香饵'),
    'star_wand': ('catch', 8, '投球成功率 +8 个百分点'),
    'heart_glasses': ('catch', 5, '投球成功率 +5 个百分点'),
}
for key, (_, _, effect_label) in GEAR_EFFECTS.items():
    name, price, description = OUTFITS[key]
    OUTFITS[key] = (name, price, say('{description} {effect}。', description=description,
                                     effect=effect_label))


def equipped(f, i, effect, default=0):
    p = f.players[i]
    worn = (p.get('outfit'), *p.get('accessories', {}).values())
    values = [GEAR_EFFECTS[k][1] for k in worn if k in GEAR_EFFECTS and k in f.life.wardrobe[i]
              and GEAR_EFFECTS[k][0] == effect]
    return max(values, default=default)


# Goods: (item or outfit, count, price, badges needed). The rows of life.GOODS come first and
# these follow.
BALLS = [('balls', 1, 5), ('balls', 5, 22)]
EXTRA = {
    # The four shops of Tide town each have their own focus.
    'room.lab': [('ball_feather', 1, 12, 1), ('ball_night', 1, 9, 0)],
    'room.photo_studio': [(key, 1, price, 0) for key, (_, price, _) in OUTFITS.items()
                          if key not in ('festival', 'wizard', 'explorer', 'knight',
                                         'maple_crown')],
    'room.tackle_shop': [('compass', 1, 20, 1)],
    'room.bakery': [('snack', 1, 24, 1), ('tonic', 1, 16, 2)],
    # Herbalist: sachets, spices and dream balls.
    'room.herbalist': [('charm', 1, 14, 0), ('ball_dream', 1, 8, 0), ('lure', 1, 28, 2),
                       ('wizard', 1, 120, 2)],
    # Maple town: the bakery.
    'room.maple_bakery': [('snack', 1, 23, 1)],
    # Mist Harbour, homing society: many kinds of balls, but none on a held day.
    'room.homing_hall': [('ball_feather', 1, 11, 0), ('ball_night', 1, 8, 0),
                         ('ball_dream', 1, 7, 0),
                         ('ball_crown', 1, 25, 6), ('charm', 1, 12, 0)],
    # Mist Harbour, boatyard: gear for long trips. The harbour can be reached without badges, so
    # growth items and the compass need as many badges here as in other shops; only the price is a
    # little lower.
    'room.shipwright': [('compass', 1, 18, 1), ('tonic', 1, 15, 2), ('snack', 1, 22, 1),
                        ('lure', 1, 26, 5),
                        ('explorer', 1, 90, 5), ('knight', 1, 160, 6)],
}
# Self-service counters in rooms without a resident: the basic rows.
COUNTERS = {'room.homing_hall': BALLS, 'room.shipwright': [],
            'room.maple_bakery': [('bread', 1, 9)]}
# Daily offers: each shop picks one item from its pool per game day, 25% off, once per player and
# day.
SPECIALS = {
    'room.lab': [('balls', 10, 50), ('ball_feather', 3, 36), ('ball_night', 3, 27)],
    'room.photo_studio': [('trainer', 1, 60), ('fisher', 1, 60), ('baker', 1, 45),
                          ('festival', 1, 100)],
    'room.tackle_shop': [('bait', 3, 18), ('compass', 1, 20)],
    'room.bakery': [('bread', 2, 18), ('snack', 1, 24), ('tonic', 2, 32)],
    'room.herbalist': [('charm', 2, 28), ('ball_dream', 3, 24), ('lure', 1, 28), ('bread', 1, 9)],
    'room.maple_bakery': [('bread', 2, 18), ('snack', 1, 24), ('tonic', 2, 32)],
    'room.homing_hall': [('balls', 10, 50), ('ball_feather', 3, 33), ('ball_crown', 1, 25),
                         ('festival', 1, 100)],
    'room.shipwright': [('compass', 1, 18), ('tonic', 2, 30), ('snack', 2, 44), ('lure', 1, 26)],
}
SPECIAL_RATE = .75
# Badges needed for an offer that is not on the shop's own shelf (otherwise that row decides). It
# has to match the normal shelves, so that an offer never bypasses a badge.
SPECIAL_NEED = {'ball_crown': 6, 'lure': 2, 'snack': 1, 'tonic': 2, 'compass': 1}

LABELS = {ROOM_POS[room]: name for room, name in {
    'room.lab': '精灵球补给', 'room.photo_studio': '服饰柜台',
    'room.tackle_shop': '钓具与道具', 'room.bakery': '食品补给', 'room.maple_bakery': '枫糖面包柜台',
}.items()}
COUNTER_POS = {ROOM_POS[k]: v for k, v in COUNTERS.items()}


def limit_of(item):
    from activities.life import ITEMS
    return ITEMS[item][1]


def name_of(item):
    if item in OUTFITS:
        return OUTFITS[item][0]
    from activities.life import ITEMS
    return ITEMS[item][0]


def need_of(room, item):
    for row in EXTRA.get(room, ()):
        if row[0] == item:
            return row[3]
    return SPECIAL_NEED.get(item, 0)


def init_life(life):
    life.effects = [{}, {}]
    life.wardrobe = [[], []]
    life.deals = [{}, {}]


def day(life, now):
    """Number of the game day, from Field.now only, so sleeping does not count. life is unused but
    kept for the callers.
    """
    from activities.life import HOUR
    return int(now//(24*HOUR))


def badges(f, i):
    try:
        return f.badge_count(i)
    except Exception:
        return 0


def active(life, i, key, now):
    until = life.effects[i].get(key, 0)
    return until > now


def special(room, d):
    pool = SPECIALS.get(room)
    if not pool:
        return None
    item, qty, cost = Random('%s:%d' % (room, d)).choice(pool)
    return (item, qty, max(1, round(cost*SPECIAL_RATE)))


def offers(life, f, i, n, base):
    """Rows of the panel: [item, count, price, label, badges needed]. label is '' or 'special' for
    today's offer.
    The client disables rows that need more badges, and the server checks again when buying.
    """
    room = REGION_IDS[OUTDOORS+n]
    rows = [[item, qty, cost, '', 0] for item, qty, cost in base]
    deal, today = special(room, day(life, f.now)), life.deals[i].get(room)
    # The very same thing is not listed at both prices, unless today's cheap one is gone.
    rows += [[item, qty, cost, '', need] for item, qty, cost, need in EXTRA.get(room, ())
             if not deal or (item, qty) != deal[:2] or today == day(life, f.now)]
    if deal:
        item, qty, cost = deal
        rows.append([item, qty, cost, 'special', need_of(room, item)])
    return rows


def purchase(life, f, i, n, row):
    """Check and carry out one purchase and return the message for the panel. row comes from the
    panel stored on the server, not from the client.
    """
    item, qty, cost, tag, need = row
    room = REGION_IDS[OUTDOORS+n]
    bag = life.bags[i]
    d = day(life, f.now)
    if tag == 'special' and special(room, d) != (item, qty, cost):
        return '特价换了，重新看看货架吧。'
    if badges(f, i) < need:
        return say('要 {need} 枚徽章才卖给你。', need=need)
    if tag == 'special' and life.deals[i].get(room) == d:
        return '今天的特价已经买过了，明天再来。'
    if item in OUTFITS:
        if item in life.wardrobe[i]:
            return '这套衣服已经在衣柜里了。'
        if life.coins[i] < cost:
            return '零钱不够了。'
        life.coins[i] -= cost
        life.wardrobe[i].append(item)
        if item in ACCESSORY_SLOTS:
            f.players[i].setdefault('accessories', {})[ACCESSORY_SLOTS[item]] = item
        else:
            f.players[i]['outfit'] = item
        if tag == 'special':
            life.deals[i][room] = d
        return say('换上了{outfit}\u3000金币 −{cost}', outfit=OUTFITS[item][0], cost=cost)
    name, limit = name_of(item), limit_of(item)
    if life.coins[i] < cost:
        return '零钱不够了。'
    if bag.get(item, 0)+qty > limit:
        return say('{name}最多带 {limit} 个。', name=name, limit=limit)
    life.coins[i] -= cost
    bag[item] = bag.get(item, 0)+qty
    if tag == 'special':
        life.deals[i][room] = d
    return say('{name} +{qty}\u3000金币 −{cost}', name=name, qty=qty, cost=cost)


def ball_kind(life, i):
    """The ball the next throw uses. When the selected kind has run out, the next kind in stock."""
    bag = life.bags[i]
    pick = bag.get('ballPick', 'balls')
    start = BALL_KINDS.index(pick) if pick in BALL_KINDS else 0
    order = BALL_KINDS[start:] + BALL_KINDS[:start]
    return next((kind for kind in order if bag.get(kind, 0) > 0), 'balls')


def ball_bonus(f, i, down):
    """Bonus of the selected ball in percentage points. It is added to the normal formula, whose
    limits still apply.
    """
    kind = ball_kind(f.life, i)
    if kind == 'ball_night':
        bonus = NIGHT_BONUS if f.life.night(f.now) else 0
    elif kind == 'ball_dream':
        bonus = DREAM_BONUS if down else 0
    else:
        bonus = BALL_BONUS.get(kind, 0)
    return bonus + equipped(f, i, 'catch')


def repelled(f, i):
    return active(f.life, i, 'charm', f.now)


def boost_battle(f, i, fight):
    """Use up battle effects: a fighting snack multiplies the attributes of one's own side by 1.1
    for this wild battle, a salve its health by 1.2.
    """
    tonic, salve = (active(f.life, i, k, f.now) for k in ('tonic', 'salve'))
    if not tonic and not salve:
        return False
    spec = fight.game.spec
    for unit in list(spec.get('field', [])[:1])+list(spec.get('parties', [[]])[0]):
        if tonic:
            unit['mult'] = round(unit.get('mult', 1)*TONIC_RATE, 6)
        if salve:
            unit['health'] = round(unit.get('health', 1)*SALVE_RATE, 6)
    lines = []
    if tonic:
        del f.life.effects[i]['tonic']
        fight.tonic = True
        lines.append('斗志饭团生效：这一场全队 +10%')
    if salve:
        del f.life.effects[i]['salve']
        lines.append('晨芽伤药生效：这一场全队生命 +20%')
    f.notice(i, '\n'.join(lines))
    return True


def lure(f, i):
    """Moonlight incense: bring a less common local partner (rarity 2-4, never rarer) to open
    ground near the player.
    """
    from field.spacing import open_spot
    p = f.players[i]
    z = p['region']
    if z >= OUTDOORS or z == TOWN or ZONES[z].get('town'):
        return False, '月光香要在野外点。'
    if len(f.local[z]) >= LURE_CROWD:
        return False, '这里的伙伴已经够多了。'
    # Not within CLEAR cells of a battle place (including the cells it can move to), as with
    # normal spawns.
    from field.spacing import battle_cells, CLEAR
    fights = battle_cells(z)
    sites = [q for q in SITES[z] if 72 <= math.dist(q, p['pos']) <= 210 and visible(p['pos'], q, z)
             and all(max(abs(cell(q)[0]-a), abs(cell(q)[1]-b)) > CLEAR for a, b in fights)]
    if not sites:
        return False, '这里太窄了，香味散不开。'
    # Use the normal spawn, so that nocturnal, dusk and perch rules apply, and keep only one of
    # rarity 2-4 close enough to the player; take back the others at once.
    # Never lure the ambush species, which waits hidden, nor Pichu in the rain, which would leave
    # for its shelter (rain_pichu).
    zone = ZONES[z]
    banned = {zone.get('ambusher')} - {None}
    if zone.get('rain_pichu') and getattr(f, 'sky', None) in RAIN:
        banned.add('pichu')
    for _ in range(LURE_TRIES):
        spot = open_spot(z, [m['pos'] for m in f.local[z].values()], f.rng, sites=sites)
        m = f.spawn(z, spot)
        if 2 <= m['rank'] <= 4 and m['key'] not in banned and math.dist(m['pos'], p['pos']) <= 230:
            break
        f.take(m)
    else:
        return False, '等了一会儿，什么也没来。月光香还留着。'
    # A lured partner is not replaced after it is caught or runs away.
    m['lured'] = True
    dx, dy = p['pos'][0]-m['pos'][0], p['pos'][1]-m['pos'][1]
    m.update(face=round(math.atan2(-dx, dy)*4/math.pi) % 8, next=f.now+4, until=0)
    from creatures.field_data import FORMS
    return True, say('{mon}循着香味过来了。', mon=FORMS[m['key']])


def snack(f, i, n):
    """Growth snack: experience as for beating a partner of the same level and rarity 2. It uses
    `grow`, so at most one level, within the badge cap, and evolution works as usual.
    """
    from creatures.field_data import FORMS
    if type(n) is not int or n not in f.party[i] or not 0 <= n < len(f.books[i]):
        return None
    mon = f.books[i][n]
    if mon.get('next') is None:
        return say('{mon}已经到等级上限了，拿到新徽章再喂吧。', mon=FORMS[mon['form']])
    after = f.grow(i, n, dict(key='', level=mon['level'], rank=2))
    gained = after['xp']-mon['xp']
    if gained <= 0:
        return say('{mon}吃不下了。', mon=FORMS[mon['form']])
    f.life.bags[i]['snack'] -= 1
    f.want_save = True
    return say('{mon}吃了成长果干 · 经验 +{gained} · 升到 Lv.{level}' if after['level'] > mon['level']
               else '{mon}吃了成长果干 · 经验 +{gained}', mon=FORMS[after['form']], gained=gained,
               level=after['level'])


def sharing(f, i):
    """Who feels a treat from trainer i's bag: also the friend on the same map."""
    j = f.company(i)
    return [i] if j is None else [i, j]


def use(life, f, i, value):
    """Newer uses of the bag. Return True when recognised, successful or not; anything else goes
    back to life.use.
    """
    if not isinstance(value, list) or not value or not isinstance(value[0], str):
        return False
    verb = value[0]
    bag = life.bags[i]
    if verb == 'ball' and len(value) == 2:
        if isinstance(value[1], str) and value[1] in BALL_KINDS:
            if bag.get('ballPick') != value[1]:
                bag['ballPick'] = value[1]
                f.want_save = True
        return True
    if verb == 'outfit' and len(value) == 2:
        key = value[1]
        if (key == ''
            or (isinstance(key, str) and key in OUTFITS and key not in ACCESSORY_SLOTS
                and key in life.wardrobe[i])):
            f.players[i]['outfit'] = key
            f.want_save = True
        return True
    if verb == 'accessory' and len(value) == 3:
        slot, key = value[1:]
        if isinstance(slot, str) and slot in ACCESSORY_SLOTS.values() and isinstance(key, str):
            if key == '' or (ACCESSORY_SLOTS.get(key) == slot and key in life.wardrobe[i]):
                equipped = f.players[i].setdefault('accessories', {})
                if key:
                    equipped[slot] = key
                else:
                    equipped.pop(slot, None)
                f.want_save = True
        return True
    # Check for a string first: a list or dict from the client cannot be looked up in a dict.
    if (verb != 'use' or len(value) not in (2, 3) or not isinstance(value[1], str)
        or value[1] not in SHOP_ITEMS):
        return verb == 'use'
    key = value[1]
    if bag.get(key, 0) <= 0:
        return True
    if key == 'snack':
        text = snack(f, i, value[2] if len(value) == 3 else None)
        if text:
            f.notice(i, text)
        return True
    if key in MEALS and len(value) == 2:
        seats = sharing(f, i)
        if all(life.sprint[seat] > f.now for seat in seats):
            f.notice(i, '还不饿，脚步正快着呢。')
            return True
        bag[key] -= 1
        quick, own, shared = MEALS[key]
        for seat in seats:
            life.sprint[seat] = max(life.sprint[seat], f.now+quick)
            f.notice(seat, own if seat == i else say(shared, name=f.partner_name(seat)))
        return True
    if len(value) != 2 or key not in DURATION:
        return True
    # Moonlight incense calls a partner to where its user stands; the rest works for both.
    seats = [i] if key == 'lure' else sharing(f, i)
    if all(active(life, seat, key, f.now) for seat in seats):
        f.notice(i, '月光香的味道还没散。' if key == 'lure' else say('{item}还在起效。', item=EFFECT_NAMES[key]))
        return True
    if key == 'lure':
        ok, text = lure(f, i)
        f.notice(i, text)
        if not ok:
            return True
    else:
        for seat in seats[1:]:
            f.notice(seat, say('{name}用了{item}，你也沾到了光。', name=f.partner_name(seat),
                               item=EFFECT_NAMES[key]))
        f.notice(i, {'charm': '香囊的味道散开了。好斗的伙伴会躲着你。',
                     'compass': '罗盘的指针转了起来。隐藏的小路和足迹在闪光。',
                     'tonic': '吃饱了！下一场野外对战全队 +10%。',
                     'salve': '凉丝丝的，伙伴舒服地抖了抖毛。下一场野外对战全队生命 +20%。'}[key])
    bag[key] -= 1
    for seat in seats:
        life.effects[seat][key] = f.now+DURATION[key]
    return True


def view_extra(life, f, i, out):
    """Add to the result of Life.view: seconds left of effects, the wardrobe and the compass
    glints.
    """
    now = f.now
    out['effects'] = [[k, math.ceil(life.effects[i][k]-now)] for k in DURATION
                      if active(life, i, k, now)]
    out['wardrobe'] = list(life.wardrobe[i])
    out['ball'] = ball_kind(life, i)
    out['badges'] = badges(f, i)
    out['outfit'] = f.players[i].get('outfit', '')
    out['accessories'] = dict(f.players[i].get('accessories', {}))
    out['canFly'] = bool(equipped(f, i, 'fly'))
    out['compass'] = []
    if active(life, i, 'compass', now):
        from activities.life import PASSAGES
        z = f.players[i]['region']
        night = life.night(now)
        for n, (_, a, b, dark) in enumerate(PASSAGES):
            # The compass shows night-only entrances only at night, the same condition as for
            # finding them.
            if n in life.found or (dark and not night):
                continue
            for end in (a, b):
                if end[0] == z and list(end[1:]) not in out['glints']:
                    out['compass'].append(list(end[1:]))
        try:
            spots = f.spots_for(i, z) if z < OUTDOORS else []
        except Exception:
            spots = []
        for s in spots:
            if s.get('kind') == 'elite' and s.get('stage', 4) < 4:
                out['compass'].append([s['x'], s['y']])
    return out


def clean_save(f):
    """Clean the shop fields after loading: defaults for old saves, no bad data, and only outfits
    the player owns.
    """
    from activities.life import ITEMS
    life = f.life

    def rows(v, make):
        v = v if isinstance(v, list) else []
        return [make(v[k] if k < len(v) else None) for k in range(2)]

    life.effects = rows(getattr(life, 'effects', None), lambda e: {
        k: float(t) for k, t in (e.items() if isinstance(e, dict) else ())
        # Compare before converting: a huge integer in a save overflows float(), and comparisons
        # with NaN or infinity are False.
        if k in DURATION and type(t) in (int, float) and abs(t) < 1e15})
    # A save with broken coins still loads; anything that is not a number counts as 0.
    life.coins = rows(getattr(life, 'coins', None),
                      lambda c: c if type(c) is int else int(c) if type(c) is float
                      and abs(c) < 1e15 else 0)
    # Refund and removal happen in the same load, so the refund cannot be paid twice.
    for i, back in enumerate(rows(getattr(life, 'wardrobe', None), lambda w: sum(
            RETIRED[k]
            for k in {k for k in (w if isinstance(w, list) else ()) if isinstance(k, str)
                      and k in RETIRED}))):
        life.coins[i] += back
    life.wardrobe = rows(getattr(life, 'wardrobe', None), lambda w: list(dict.fromkeys(
        k for k in (w if isinstance(w, list) else ()) if isinstance(k, str) and k in OUTFITS)))
    life.deals = rows(getattr(life, 'deals', None), lambda d: {
        k: t for k, t in (d.items() if isinstance(d, dict) else ()) if k in SPECIALS
        and type(t) is int})
    for bag in life.bags:
        for k in SHOP_ITEMS:
            if k in bag:
                v = bag[k]
                bag[k] = max(0, min(ITEMS[k][1], v)) if type(v) is int else 0
        if bag.get('ballPick', 'balls') not in BALL_KINDS:
            bag.pop('ballPick', None)
    for i, p in enumerate(f.players[:2]):
        # Saves without a changed outfit do not have the field; leave it out so the client draws
        # the original look.
        if ('outfit' in p
            and (p['outfit'] not in life.wardrobe[i] or p['outfit'] in ACCESSORY_SLOTS)):
            p.pop('outfit')
        if 'accessories' in p:
            raw = p['accessories']
            p['accessories'] = {slot: key
                                for slot, key in (raw.items() if isinstance(raw, dict) else ())
                                if isinstance(key, str) and ACCESSORY_SLOTS.get(key) == slot
                                and key in life.wardrobe[i]}
