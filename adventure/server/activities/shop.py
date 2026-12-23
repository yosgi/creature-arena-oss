"""商店货架、每日特价、道具效果和服装（衣柜）。

life.py 只在几个入口调用这里：开店面板（offers）、购买（purchase）、使用（use）、视图（view_extra）。
wild.py 在投球（ball_kind / ball_bonus）、好斗伙伴扑人（repelled）、野外对战开打（boost_battle）时调用。
所有字段都是追加的：旧存档没有这些字段时按默认值读，旧服务端读到新字段也只是原样带着，不会用到。

时间：效果的到期时刻用 Field.now（单调、随存档保存），不受休息改钟点影响。
每日特价按「游戏日」轮换：Field.now 走过的总时长 ÷ 24 个游戏小时。休息只拨钟点、不推进 Field.now，
所以反复睡觉既不会换特价、也不能重复买；天数也只增不减（评审 S1、S2）。
"""
import math
from random import Random

from world.regions import ROOM_POS, OUTDOORS, ZONES, SITES, REGION_IDS, TOWN, visible, cell

# ---- 道具目录 ----
# 与 life.ITEMS 同形：(名字, 背包上限, 说明)。life.py 用 ITEMS.update(SHOP_ITEMS) 并进去。
SHOP_ITEMS = {
    'ball_feather': ('青羽球', 15, '投球成功率 +12%。和精灵球一样，挣脱也会消耗。'),
    'ball_night': ('萤夜球', 15, '夜里（18:00–6:00）投球成功率 +20%，白天和精灵球一样。'),
    'ball_dream': ('安眠球', 15, '投向自己打趴下的伙伴时成功率 +20%。'),
    'ball_crown': ('金冠球', 15, '投球成功率 +25%。'),
    'snack': ('成长果干', 5, '给队伍里一只伙伴吃：经验像打赢一场同级对战，最多升 1 级，不超过徽章等级上限。'),
    'charm': ('驱兽香囊', 5, '180 秒内好斗的野生伙伴不会扑过来。'),
    'lure': ('月光香', 3, '在野外点燃：附近引来一只较少见的伙伴。用完要等 120 秒才能再点。'),
    'compass': ('寻踪罗盘', 3, '240 秒内本区的隐藏小路和足迹远远就会闪光。'),
    'tonic': ('斗志饭团', 5, '10 分钟内的下一场野外对战，出场伙伴生命、攻击、防御 +10%。'),
    'salve': ('晨芽伤药', 5, '10 分钟内的下一场野外对战，出场伙伴生命 +20%。'),
}
# 投球时可选的球（精灵球在 life.ITEMS 里）。顺序 = 背包里的显示顺序。
BALL_KINDS = ('balls', 'ball_feather', 'ball_night', 'ball_dream', 'ball_crown')
BALL_BONUS = {'ball_feather': 12, 'ball_crown': 25}
NIGHT_BONUS = 20
DREAM_BONUS = 20
# 持续效果（秒）。lure 记的是冷却。
DURATION = {'charm': 180, 'compass': 240, 'tonic': 600, 'salve': 600, 'lure': 120}
EFFECT_NAMES = {'charm': '驱兽香囊', 'compass': '寻踪罗盘', 'tonic': '斗志饭团', 'salve': '晨芽伤药', 'lure': '月光香冷却'}
TONIC_RATE = 1.1
SALVE_RATE = 1.2
# 月光香不会让一片野外挤得太满。
LURE_CROWD = 42
# 月光香最多抽几次（每次 spawn 抽到稀有档 2–4 的机会约 35%，8 次约 97%；抽不到就不耗香，评审 N2）。
LURE_TRIES = 8
# 下雨的天气（和 wild.py 判断雨天皮丘的写法一致）。
RAIN = ('小雨', '阵雨', '雷雨')

# ---- 服装 ----
# 买一次永久拥有，换装免费。外观（配色、帽子）由客户端 art.js 按键名画。
OUTFITS = {
    'trainer': ('远行训练装', 60, '红白相间的训练家外套，配一顶硬檐帽。'),
    'fisher': ('赶海雨衣', 60, '黄色防水雨衣和圆边渔夫帽，下雨也不怕。'),
    'baker': ('面包师围裙', 45, '雪白的高帽和围裙，口袋里总有面粉。'),
    'wizard': ('星纹法袍', 120, '深紫长袍和尖顶星星帽，走起来叮当响。'),
    'explorer': ('林野探险装', 90, '卡其色探险服和遮阳盔，适合钻林子。'),
    'knight': ('铁卫铠甲', 160, '银色胸甲、护肩和红羽头盔，看起来很能打。'),
    'festival': ('灯会浴衣', 100, '靛蓝浴衣配一朵花簪。只在每日特价里偶尔出现。'),
}
# 饰品与服装共用拥有清单，但各自独立穿戴，可以混搭。
ACCESSORY_SLOTS = {
    'silver_sword': 'hand', 'star_wand': 'hand',
    'round_shield': 'offhand', 'crest_shield': 'offhand',
    'fairy_wings': 'back', 'angel_wings': 'back', 'bat_wings': 'back', 'red_cape': 'back',
    'gold_crown': 'head', 'flower_crown': 'head', 'heart_glasses': 'head',
    'maple_crown': 'head',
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
assert not set(OUTFITS) & set(SHOP_ITEMS)
# 不再卖的装备：读档时从衣柜里拿走，按原价退金币（clean_save）。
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
    OUTFITS[key] = (name, price, description + ' ' + effect_label + '。')


def equipped(f, i, effect, default=0):
    p=f.players[i]
    worn=(p.get('outfit'), *p.get('accessories', {}).values())
    values=[GEAR_EFFECTS[k][1] for k in worn if k in GEAR_EFFECTS and k in f.life.wardrobe[i] and GEAR_EFFECTS[k][0]==effect]
    return max(values, default=default)


# ---- 货架 ----
# 每行 (道具或服装, 数量, 价格, 需要的徽章数)。life.GOODS 里原有的几行排在最前面，这里的追加在后面。
BALLS = [('balls', 1, 5), ('balls', 5, 22)]
EXTRA = {
    # 潮汐镇的四家店各有分工。
    'room.lab': [('ball_feather', 1, 12, 1), ('ball_night', 1, 9, 0)],
    'room.photo_studio': [(key, 1, price, 0) for key, (_, price, _) in OUTFITS.items() if key not in ('festival', 'wizard', 'explorer', 'knight', 'maple_crown')],
    'room.tackle_shop': [('compass', 1, 20, 1)],
    'room.bakery': [('snack', 1, 24, 1), ('tonic', 1, 16, 2)],
    # 草药房：香囊、香料和安眠球。
    'room.herbalist': [('charm', 1, 14, 0), ('ball_dream', 1, 8, 0), ('lure', 1, 28, 2), ('wizard', 1, 120, 2)],
    # 枫桥镇 · 枫糖面包店。
    'room.maple_bakery': [('snack', 1, 23, 1)],
    # 雾港 · 归巢会会馆：各种球（托球日照样不卖球）。
    'room.homing_hall': [('ball_feather', 1, 11, 0), ('ball_night', 1, 8, 0), ('ball_dream', 1, 7, 0),
                         ('ball_crown', 1, 25, 6), ('charm', 1, 12, 0)],
    # 雾港 · 修船坊：远行的装备。雾港不用徽章也走得到（test_chapter4_world.test_reachable_without_other_chapters），
    # 所以经验点心、强身剂、罗盘的徽章要求和别家最低的一样（评审 E4），只是便宜一点。
    'room.shipwright': [('compass', 1, 18, 1), ('tonic', 1, 15, 2), ('snack', 1, 22, 1), ('lure', 1, 26, 5),
                        ('explorer', 1, 90, 5), ('knight', 1, 160, 6)],
}
# 新开的自助柜台（这些屋子里没有住户）：基础几行。
COUNTERS = {'room.homing_hall': BALLS, 'room.shipwright': [], 'room.maple_bakery': [('bread', 1, 9)]}
# 每日特价：每家店从自己的池子里按游戏日抽一样，打七五折，每人每天限买一次。
SPECIALS = {
    'room.lab': [('balls', 10, 50), ('ball_feather', 3, 36), ('ball_night', 3, 27)],
    'room.photo_studio': [('trainer', 1, 60), ('fisher', 1, 60), ('baker', 1, 45), ('festival', 1, 100)],
    'room.tackle_shop': [('bait', 3, 18), ('compass', 1, 20)],
    'room.bakery': [('bread', 2, 18), ('snack', 1, 24), ('tonic', 2, 32)],
    'room.herbalist': [('charm', 2, 28), ('ball_dream', 3, 24), ('lure', 1, 28), ('bread', 1, 9)],
    'room.maple_bakery': [('bread', 2, 18), ('snack', 1, 24), ('tonic', 2, 32)],
    'room.homing_hall': [('balls', 10, 50), ('ball_feather', 3, 33), ('ball_crown', 1, 25), ('festival', 1, 100)],
    'room.shipwright': [('compass', 1, 18), ('tonic', 2, 30), ('snack', 2, 44), ('lure', 1, 26)],
}
SPECIAL_RATE = .75
# 店里自己货架上没有这一样时，每日特价按这里的徽章要求（有的话按自己货架那一行）。
# 经验、强身类道具和罗盘也要和常规货架一致，不能靠特价绕过徽章（评审 E4：研究所的点心特价原来 0 徽章）。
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


# ---- 状态 ----
def init_life(life):
    life.effects = [{}, {}]
    life.wardrobe = [[], []]
    life.deals = [{}, {}]


def day(life, now):
    """第几个游戏日：只看 Field.now（单调递增），休息拨钟点不算。life 参数留着，调用方不用改。"""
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
    """面板里的货架：[道具, 数量, 价格, 标签, 需要的徽章]。标签：'' 普通，'special' 今日特价。
    需要的徽章 > 已有徽章时客户端显示「需要 N 枚徽章」并禁用，服务端买的时候再查一次。"""
    room = REGION_IDS[OUTDOORS+n]
    rows = [[item, qty, cost, '', 0] for item, qty, cost in base]
    rows += [[item, qty, cost, '', need] for item, qty, cost, need in EXTRA.get(room, ())]
    deal = special(room, day(life, f.now))
    if deal:
        item, qty, cost = deal
        rows.append([item, qty, cost, 'special', need_of(room, item)])
    return rows


def purchase(life, f, i, n, row):
    """检查并完成一行购买，返回面板上的提示。row 来自服务端自己存的面板，不是客户端给的。"""
    item, qty, cost, tag, need = row
    room = REGION_IDS[OUTDOORS+n]
    bag = life.bags[i]
    d = day(life, f.now)
    if tag == 'special' and special(room, d) != (item, qty, cost):
        return '特价换了，重新看看货架吧。'
    if badges(f, i) < need:
        return '要 %d 枚徽章才卖给你。' % need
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
        return '换上了%s　金币 −%d' % (OUTFITS[item][0], cost)
    name, limit = name_of(item), limit_of(item)
    if life.coins[i] < cost:
        return '零钱不够了。'
    if bag.get(item, 0)+qty > limit:
        return f'{name}最多带 {limit} 个。'
    life.coins[i] -= cost
    bag[item] = bag.get(item, 0)+qty
    if tag == 'special':
        life.deals[i][room] = d
    return f'{name} +{qty}　金币 −{cost}'


# ---- 球 ----
def ball_kind(life, i):
    """选中的球用完后，按球的排列顺序自动寻找下一种有库存的球。"""
    bag = life.bags[i]
    pick = bag.get('ballPick', 'balls')
    start = BALL_KINDS.index(pick) if pick in BALL_KINDS else 0
    order = BALL_KINDS[start:] + BALL_KINDS[:start]
    return next((kind for kind in order if bag.get(kind, 0) > 0), 'balls')


def ball_bonus(f, i, down):
    """选中的球加的成功率（百分点）。只是加在原来的公式上，原来的上下限照旧。"""
    kind = ball_kind(f.life, i)
    if kind == 'ball_night':
        bonus = NIGHT_BONUS if f.life.night(f.now) else 0
    elif kind == 'ball_dream':
        bonus = DREAM_BONUS if down else 0
    else:
        bonus = BALL_BONUS.get(kind, 0)
    return bonus + equipped(f,i,'catch')


# ---- 效果 ----
def repelled(f, i):
    return active(f.life, i, 'charm', f.now)


def boost_battle(f, i, fight):
    """斗志饭团：这场野外对战里自己一方的属性倍率 ×1.1；晨芽伤药：生命 ×1.2。用掉效果。"""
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
    """月光香：在玩家附近的空地上引来一只本区较少见的伙伴（稀有档 2–4，不会是稀有或传说）。"""
    from creatures.field_data import POOLS
    from field.spacing import open_spot
    p = f.players[i]
    z = p['region']
    if z >= OUTDOORS or z == TOWN or ZONES[z].get('town'):
        return False, '月光香要在野外点。'
    if len(f.local[z]) >= LURE_CROWD:
        return False, '这里的伙伴已经够多了。'
    # 对战地点（spacing.battle_cells，含会挪到的格子）CLEAR 格以内不引伙伴过来，和平时刷新一样。
    from field.spacing import battle_cells, CLEAR
    fights = battle_cells(z)
    sites = [q for q in SITES[z] if 72 <= math.dist(q, p['pos']) <= 210 and visible(p['pos'], q, z)
             and all(max(abs(cell(q)[0]-a), abs(cell(q)[1]-b)) > CLEAR for a, b in fights)]
    if not sites:
        return False, '这里太窄了，香味散不开。'
    # 物种走和平时补位一样的 spawn（夜行 / 黄昏的重抽、栖木规则都照旧），只留稀有档 2–4、离玩家够近的那一只，
    # 其余抽到的当场收回（评审 S5）。
    # 不引伏击种（常青林的飞天螳螂，平时藏着等人路过）；下雨时也不引皮丘：雨里的皮丘会跑去
    # 本区的避雨点聚着（wild.wander 的 rain_pichu），引过来也留不住（评审 N1）。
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
    # 引来的不进补位队列：被收服或爬起来跑掉以后不会原地再刷一只（评审 S4，见 wild.requeue）。
    m['lured'] = True
    dx, dy = p['pos'][0]-m['pos'][0], p['pos'][1]-m['pos'][1]
    m.update(face=round(math.atan2(-dx, dy)*4/math.pi) % 8, next=f.now+4, until=0)
    from creatures.field_data import FORMS
    return True, FORMS[m['key']]+'循着香味过来了。'


def snack(f, i, n):
    """成长果干：经验像打赢一场同级、稀有档 2 的对战，走 grow（一次最多 1 级，不超过徽章上限，会照常进化）。"""
    from creatures.field_data import FORMS
    if type(n) is not int or n not in f.party[i] or not 0 <= n < len(f.books[i]):
        return None
    mon = f.books[i][n]
    if mon.get('next') is None:
        return FORMS[mon['form']]+'已经到等级上限了，拿到新徽章再喂吧。'
    after = f.grow(i, n, dict(key='', level=mon['level'], rank=2))
    gained = after['xp']-mon['xp']
    if gained <= 0:
        return FORMS[mon['form']]+'吃不下了。'
    f.life.bags[i]['snack'] -= 1
    f.want_save = True
    return '%s吃了成长果干 · 经验 +%d%s' % (FORMS[after['form']], gained,
                                         ' · 升到 Lv.%d' % after['level'] if after['level'] > mon['level'] else '')


def use(life, f, i, value):
    """背包里的新用法。认得的返回 True（不管成没成），认不得的交回 life.use。"""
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
        if key == '' or (isinstance(key, str) and key in OUTFITS and key not in ACCESSORY_SLOTS and key in life.wardrobe[i]):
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
    # 先确认是字符串再查表：列表、字典不能拿去查 dict（评审 S3）。
    if verb != 'use' or len(value) not in (2, 3) or not isinstance(value[1], str) or value[1] not in SHOP_ITEMS:
        return verb == 'use'
    key = value[1]
    if bag.get(key, 0) <= 0:
        return True
    if key == 'snack':
        text = snack(f, i, value[2] if len(value) == 3 else None)
        if text:
            f.notice(i, text)
        return True
    if len(value) != 2 or key not in DURATION:
        return True
    if active(life, i, key, f.now):
        f.notice(i, '月光香的味道还没散。' if key == 'lure' else EFFECT_NAMES[key]+'还在起效。')
        return True
    if key == 'lure':
        ok, text = lure(f, i)
        f.notice(i, text)
        if not ok:
            return True
    else:
        f.notice(i, {'charm': '香囊的味道散开了。好斗的伙伴会躲着你。',
                     'compass': '罗盘的指针转了起来。隐藏的小路和足迹在闪光。',
                     'tonic': '吃饱了！下一场野外对战全队 +10%。',
                     'salve': '凉丝丝的，伙伴舒服地抖了抖毛。下一场野外对战全队生命 +20%。'}[key])
    bag[key] -= 1
    life.effects[i][key] = f.now+DURATION[key]
    return True


def view_extra(life, f, i, out):
    """在 Life.view 的结果里追加：效果剩余秒数、衣柜、罗盘的闪光。"""
    now = f.now
    out['effects'] = [[k, math.ceil(life.effects[i][k]-now)] for k in DURATION if active(life, i, k, now)]
    out['wardrobe'] = list(life.wardrobe[i])
    out['ball'] = ball_kind(life, i)
    out['badges'] = badges(f, i)
    out['outfit'] = f.players[i].get('outfit', '')
    out['accessories'] = dict(f.players[i].get('accessories', {}))
    out['canFly'] = bool(equipped(f,i,'fly'))
    out['compass'] = []
    if active(life, i, 'compass', now):
        from activities.life import PASSAGES
        z = f.players[i]['region']
        night = life.night(now)
        for n, (_, a, b, dark) in enumerate(PASSAGES):
            # 夜光矿道这类要天黑才看得见的入口，罗盘也只在夜里指出来（和平时发现的条件一样，评审 S8）。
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


# ---- 存档 ----
def clean_save(f):
    """读档后把商店相关的字段理一遍：旧存档没有的补默认值，坏数据丢掉，衣服必须是自己有的。"""
    from activities.life import ITEMS
    life = f.life

    def rows(v, make):
        v = v if isinstance(v, list) else []
        return [make(v[k] if k < len(v) else None) for k in range(2)]

    life.effects = rows(getattr(life, 'effects', None), lambda e: {
        k: float(t) for k, t in (e.items() if isinstance(e, dict) else ())
        # 先比大小再转 float：存档里的超大整数转 float 会溢出；NaN、无穷比较都是 False（评审 S6）。
        if k in DURATION and type(t) in (int, float) and abs(t) < 1e15})
    # 金币坏了也要能读档：不是数的当 0。
    life.coins = rows(getattr(life, 'coins', None), lambda c: c if type(c) is int else int(c) if type(c) is float and abs(c) < 1e15 else 0)
    # 退钱和从衣柜拿走在同一次读档里做完，再存一次就没有这件了，不会退第二遍。
    for i, back in enumerate(rows(getattr(life, 'wardrobe', None), lambda w: sum(
            RETIRED[k] for k in {k for k in (w if isinstance(w, list) else ()) if isinstance(k, str) and k in RETIRED}))):
        life.coins[i] += back
    life.wardrobe = rows(getattr(life, 'wardrobe', None), lambda w: list(dict.fromkeys(
        k for k in (w if isinstance(w, list) else ()) if isinstance(k, str) and k in OUTFITS)))
    life.deals = rows(getattr(life, 'deals', None), lambda d: {
        k: t for k, t in (d.items() if isinstance(d, dict) else ()) if k in SPECIALS and type(t) is int})
    for bag in life.bags:
        for k in SHOP_ITEMS:
            if k in bag:
                v = bag[k]
                bag[k] = max(0, min(ITEMS[k][1], v)) if type(v) is int else 0
        if bag.get('ballPick', 'balls') not in BALL_KINDS:
            bag.pop('ballPick', None)
    for i, p in enumerate(f.players[:2]):
        # 没换过装的存档没有这个字段，就让它没有（客户端按原本的样子画）。
        if 'outfit' in p and (p['outfit'] not in life.wardrobe[i] or p['outfit'] in ACCESSORY_SLOTS):
            p.pop('outfit')
        if 'accessories' in p:
            raw = p['accessories']
            p['accessories'] = {slot: key for slot, key in (raw.items() if isinstance(raw, dict) else ())
                                if isinstance(key, str) and ACCESSORY_SLOTS.get(key) == slot and key in life.wardrobe[i]}
