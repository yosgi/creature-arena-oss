"""北风山《断桥》：和怪力一起，把老木匠到孙女家的桥重新搭起来。

- 三户人家各有一种玩法，先后随意，也能两个人分头去：
  秋嫂的羊圈（赶羊 + 开关圈门）→ 绳子；铁叔的打铁铺（跟着咬过的东西找可可多拉）→ 铁钉；
  暖婆婆的茶棚（顶着一阵阵的风把毽子草领回来）→ 横梁。
- 材料齐了，在桥边分三步搭：抛绳 → 扶梁 → 钉紧。抛绳以后盔甲鸟会来抢绳子，打一场，输了可以再来。
- 然后木伯自己走过桥（全程由服务端计时，两台设备看到的是同一幕），晚上大家在茶棚喝汤，两人一起决定怪力的去留。
- 小游戏的操作只有「走路」和「按 A」：所有动作都是 inspect / 动作点（north_act），手柄、键盘、触屏、分屏、联机走同一条路。
- 只有一个人在场（单人、同伴掉线、同伴在别处）时，随行的伙伴来补第二双手。
- 小游戏的过程只在运行时有，不存档：离开、读档、掉线以后，从那一户重新开始；谈过的、拿到的、做完的步骤在 flags 里。
- 西边贴岩壁的小路一直走得通，去枫树林从来不用等桥。
地点由 journey.py 建表时调用 register() 登记（这里不在模块顶层导入 journey，免得循环导入）。
"""
from math import atan2, cos, dist, pi, sin
from random import Random

from world import north_map as nm
from battle.encounter import member
from creatures.field_data import FORMS, ROOT
from world.regions import MAPS, PASSABLE, Z, cell, center, clear

WIND = Z('north_wind')

# ---- 地点 ----
MACHAMP, MUBO, TANG = 'bridge', 'north_mubo', 'north_tang'
QIU, GATE, SHEEP = 'north_rope', 'north_gate', 'north_sheep'
TIE, ARON, DEN = 'stone', 'north_aron', 'north_den'
TRAIL = ('north_t0', 'north_t1', 'north_t2', 'north_t3')
NUAN, TUFTS, PETS = 'timber', ('north_h0', 'north_h1', 'north_h2'), 'north_hops'
BIRD, NEST, CARVE, SNOW, SOUP, ACT = 'north_bird', 'north_nest', 'north_carve', 'north_snow', 'north_soup', 'north_act'
SPOT_KEYS = {MACHAMP, MUBO, TANG, QIU, GATE, SHEEP, TIE, ARON, DEN, *TRAIL, NUAN, *TUFTS, PETS, BIRD, NEST, CARVE,
             SNOW, SOUP, ACT}
# 只弹对话、不在地图上的段落。
MEET, SNATCH, GIFT, ENDING = 'north_meet', 'north_snatch', 'north_gift', 'north_ending'
TALKS = {MEET, SNATCH, GIFT, ENDING}
STORY = SPOT_KEYS | TALKS

# ---- 共享进度（flags 的键） ----
MATERIALS = (QIU, TIE, NUAN)          # 绳子、铁钉、横梁；'stone' / 'timber' 沿用旧存档的键
NEED = {QIU: '绳子', TIE: '铁钉', NUAN: '横梁'}
STEP, CHOICE, DAY = 'north_step', 'north_choice', 'north_day'
FOUND, HOME = 'north_trail', 'north_hop'
ORDER = ('gather', 'rope', 'bird', 'beam', 'nail', 'walk', 'soup', 'done')
GO, STAY = 'go', 'stay'

LEVEL = 11                            # 盔甲鸟
POWER = 1.9                           # 雾松林过来的队伍（主力 11–13 级）单人约 64 秒；合作见 trials.COOP_TUNING
EASE = .85                            # 每输一次，盔甲鸟的体力倍率乘一次这个数
FLOOR = 1.0
MACHAMP_LEVEL = 11                    # 切磋：材料都找齐了，实际倍率是 2.6×.75；11 级以上的队伍都能赢

# ---- 手感 ----
SCARE = 84                            # 羊看见人就跑的距离（像素）
QUIET = 60                            # 站在圈门口这么近的人不吓羊
SLIP = 6                              # 圈门一直开着，这么久（秒）以后圈里的羊会溜出来
WIND_PERIOD, WIND_WARN, WIND_GUST, WIND_EASE = 11.0, 6.2, 8.9, 10.5
BLOW = 74                             # 一阵风把毽子草吹多远（像素）
SHIELD = 54                           # 站在上风处这么近，风就吹不到它
NAILS = 8
STUDS = 8
WALK_TIME = 17.0
NEARBY = 430                          # 看得见桥的距离

FIELD_MID = center(25, 17)
SLOPE_MID = center(16, 32)
SHEEP_START = ((23, 16), (27, 19), (21, 20))
TUFT_START = ((8, 29), (13, 34), (17, 31))
NOOKS = ((51, 33), (43, 30), (54, 27))
DEN_MID = center(49, 30)
SOUTH, NORTH = center(*nm.SOUTH), center(*nm.NORTH)
PEN_MID = center(14, 17)
GATE_POST = center(19, 16)
HATCH = (center(18, 17)[0], (center(18, 17)[1]+center(18, 18)[1])/2)
TEA = center(*nm.TEA)

MEET_LINES = (
    ('旁白', '怪力扛着一根木头往对岸伸。它一松手去抓绳子，木头就往下滑，只好又抱住。'),
    ('木伯', '别逞强了，老伙计。一个人搭不了桥。'),
    ('小棠', '爷爷——！我今天又堆了一个雪人——！'),
)
MEET_MORE = (
    ('木伯', '桥断了九天，她就堆了九个。'),
    ('木伯', '绳子、铁钉、横梁，山上三户人家都有。我这双手……唉，走不动，也敲不动了。'),
    ('B', '我们去借。先去哪家都行。'),
)
SNATCH_LINES = (
    ('旁白', '绳子刚绑好，一只盔甲鸟俯冲下来，叼住绳头就往回扯！'),
    ('木伯', '哎！我的绳子！'),
)
GIFT_LINES = (
    ('旁白', '桥柱顶上有个没搭完的窝，三只小鸟缩成一团。'),
    ('小棠', '它也是在修自己的家呀。'),
    ('旁白', '怪力抓抓头，把剩下的绳子全捧了上去。'),
)
SOUP_LINES = (
    ('旁白', '三户人家都来了。可可多拉躲在桌子底下，咔嚓咔嚓地啃勺子。'),
    ('木伯', '老伙计，你看人家的眼神，跟当年要跟我上山时一个样。'),
    ('木伯', '想去就去吧。想留下，每天背我过桥也行。你们问问它。'),
)
ENDINGS = {
    GO: (('旁白', '木伯解下自己的旧头巾，系在怪力胳膊上。怪力秀了秀肌肉，差点把结崩开。'),
         ('木伯', '路上冷了，就想想这碗汤。')),
    STAY: (('旁白', '怪力蹲下身，拍了拍自己的背。木伯笑着趴了上去。'),
           ('木伯', '那以后就麻烦你了，老伙计。你们也常来，汤一直热着。')),
}
LOGS = {
    MEET: '北风山的桥断了。木伯见不到对岸的孙女小棠，搭桥还缺绳子、铁钉和横梁。',
    QIU: '帮秋嫂把三只咩利羊赶回了圈里，借到了羊毛绳。',
    TIE: '可可多拉吃了铁叔一冬天的钉子，又一个嗝一个嗝地还了回来。',
    NUAN: '顶着风把三只毽子草领回茶棚，暖婆婆拆下了旧横梁。',
    'rope': '绳子抛过了山谷，却被盔甲鸟叼走了一头。',
    BIRD: '盔甲鸟只是想修好自己的窝。怪力把剩下的绳子都给了它。',
    'nail': '桥搭好了。',
    'walk': '木伯自己走过了桥，陪小棠堆第十一个雪人去了。',
    GO: '怪力和我们同行，胳膊上系着木伯的旧头巾。',
    STAY: '怪力留在桥边，每天背木伯过桥看孙女。',
}
CARVING = '桥柱上刻着一座小小的灯塔，下面有一行字：「过桥往北。风很大，灯还亮着吗？」'

# 手记的人物页：每个人哪些时刻值得记一笔，按 flags 点亮（(flag, 文字) 或 (flag, 值, 文字)）。
CARDS = {
    'mubo': dict(name='木伯', look=6, zone='north_wind', line='「我自己走。」', moments=[
        ('north_met', '桥断以后，每天都在桥边搓着手等。'),
        ('bridge', '拄着拐杖，一步一步自己走过了新桥。'),
        (CHOICE, GO, '把旧头巾系在了怪力胳膊上。'),
        (CHOICE, STAY, '怪力每天背着他过桥。')]),
    'tang': dict(name='小棠', look=[3, 'rose_dress'], zone='north_wind', line='「爷爷！你看，十个了！」', moments=[
        ('north_met', '桥断几天，她就堆了几个雪人。'),
        ('bridge', '在桥中间接到了爷爷。')]),
    'qiu': dict(name='秋嫂', look=[7, 'green_dress'], zone='north_wind', line='「羊毛搓的，结实。」', moments=[
        (QIU, '三只咩利羊都回了圈，她给了一捆羊毛绳。')]),
    'tie': dict(name='铁叔', look=[6, 'knight'], zone='north_wind', line='「正好帮我试铁。」', moments=[
        (TIE, '收留了吃掉他一冬天钉子的可可多拉。')]),
    'nuan': dict(name='暖婆婆', look=13, zone='north_wind', line='「桥又不会跑。」', moments=[
        (NUAN, '拆下茶棚的旧横梁，送给了桥。')]),
    'machamp': dict(name='怪力', look='machamp', zone='north_wind', line='高兴了秀肌肉，着急了四只手乱挥。', moments=[
        ('north_met', '一个人扛着木头，一遍遍往对岸伸。'),
        (CHOICE, GO, '系着旧头巾，和我们一起上路。'),
        (CHOICE, STAY, '留在桥边，做木伯的腿。')]),
    'skarmory': dict(name='盔甲鸟', look='skarmory', zone='north_wind', line='它也在修自己的家。', moments=[
        ('north_nest', '绳子搭完了窝，三只小鸟睡得很暖。')]),
}


def register(j):
    """登记地点。小游戏里一时出现的都是 transient：不算进路牌上的调查进度。"""
    spot = j.spot
    spot(MACHAMP, WIND, 30, 15, '怪力', 'boss', 'machamp', MACHAMP_LEVEL, terrain='sand', ally='machoke', power=2.6)
    spot(MUBO, WIND, 36, 16, '木伯', 'story')
    spot(TANG, WIND, 36, 8, '小棠', 'story')
    spot(QIU, WIND, 20, 20, '秋嫂', 'story')
    spot(TIE, WIND, 55, 18, '铁叔', 'story')
    spot(NUAN, WIND, 28, 31, '暖婆婆', 'story')
    spot(CARVE, WIND, 30, 8, '桥柱上的刻痕', 'story')
    spot(BIRD, WIND, 32, 19, '盔甲鸟', 'boss', 'skarmory', LEVEL, terrain='neutral', power=POWER,
         no_catch=True, rec=LEVEL, transient=True)
    for key, x, y, name in ((GATE, 19, 16, '羊圈的门'), (SHEEP, 15, 21, '圈里的咩利羊'),
                            (TRAIL[0], 46, 20, '一排小脚印'), (TRAIL[1], 49, 24, '半个马蹄铁'),
                            (TRAIL[2], 45, 27, '缺了口的铁锅'), (TRAIL[3], 49, 29, '只剩柄的铲子'),
                            (DEN, *NOOKS[0], '岩石堆里的动静'), (ARON, 49, 18, '可可多拉'),
                            *((k, *at, '毽子草') for k, at in zip(TUFTS, TUFT_START)),
                            (PETS, 22, 34, '茶棚的毽子草'), (NEST, 33, 15, '柱顶的窝'), (SNOW, 46, 8, '一排雪人'),
                            (SOUP, 25, 35, '热汤'), (ACT, 36, 20, '')):
        spot(key, WIND, x, y, name, 'story', transient=True)


def step(pos, angle, length):
    return [pos[0]+cos(angle)*length, pos[1]+sin(angle)*length]


def toward(a, b):
    return atan2(b[1]-a[1], b[0]-a[0])


def face(dx, dy):
    """八方向朝向，和 wild.direction 的编号一致。"""
    return round(atan2(-dx, dy)*4/pi) % 8


def wind_at(now, calm=False):
    """这一刻的风：(阶段, 往哪边吹 dx, dy, 强弱 0–1, 这一阵从多久前开始)。

    只由时间决定，服务端判断和两边画面用的是同一阵风。calm：桥搭好以后只剩微风，不再有阵风。"""
    n = int(now//WIND_PERIOD)
    t = now-n*WIND_PERIOD
    angle = (pi/2, pi*.32, pi*.68, pi*.42, pi*.6)[n % 5]     # 从北边来，偏东偏西轮着变
    dx, dy = cos(angle), sin(angle)
    if calm:
        return 'calm', dx, dy, .12, t
    if t < WIND_WARN:
        return 'calm', dx, dy, .25, t
    if t < WIND_GUST:
        return 'warn', dx, dy, .55, t-WIND_WARN
    if t < WIND_EASE:
        return 'gust', dx, dy, 1, t-WIND_GUST
    return 'calm', dx, dy, .35, t-WIND_EASE


class NorthStory:
    @property
    def n_losses(self):
        """输给盔甲鸟几次；和别的首领一起记在 tries 里，跟着存档。"""
        return self.tries.get(BIRD, 0)

    @n_losses.setter
    def n_losses(self, n):
        self.tries[BIRD] = n

    def init_north(self):
        """只在运行时用的东西，都不存档。"""
        self.n_rng = Random(20)
        self.n_fx = []                # 一闪而过的小动作：[编号, 种类, x, y, 时刻]
        self.n_fx_id = 0
        self.n_send = False           # 两个人都在这边时，让随行的伙伴去对岸
        self.n_away = 0
        self.n_votes = {}
        self.north_reset()

    def north_reset(self):
        self.north_sheep_reset()
        self.north_den_reset()
        self.n_tufts = [dict(pos=center(*at), mode='roam', seat=None, t=0, turn=0, face=0, home=center(*at))
                        for at in TUFT_START]
        self.n_rope = dict(mode='ready', t=self.now, miss=0, good=False)
        self.n_beam = dict(tilt=.7, grow=0, t=self.now, help=0)
        self.n_nail = dict(done=0, t=self.now, bonk=0)
        self.n_walk = 0

    def north_sheep_reset(self):
        self.n_gate = False
        self.n_gate_at = self.now
        self.n_sheep = [dict(pos=center(*at), face=2, turn=0, aim=None, moving=False, slip=False) for at in SHEEP_START]

    def north_den_reset(self):
        self.n_aron = dict(mode='hide', nook=0, pos=center(*NOOKS[0]), t=self.now, face=0, moving=False)
        self.n_pot = None
        self.n_loot = []
        self.n_got = 0

    # ---- 状态 ----
    def north_seats(self):
        return [0] if self.solo else [0, 1]

    def north_step(self):
        at = self.flags.get(STEP)
        return at if at in ORDER else 'gather'

    def north_past(self, name):
        return ORDER.index(self.north_step()) >= ORDER.index(name)

    def north_missing(self):
        return [k for k in MATERIALS if k not in self.flags]

    def north_crew(self, at=None, reach=0):
        """在北风山、没掉线、手上没有对战的人；给了 at 就只算这附近的。"""
        return [i for i in self.north_seats()
                if self.players[i]['region'] == WIND and not self.offline[i] and not self.fights[i] and not self.results[i]
                and (at is None or dist(self.players[i]['pos'], at) <= reach)]

    def north_gone(self):
        """怪力已经和谁一起上路了。"""
        return self.flags.get(CHOICE) == GO or self.shared_story_claimed(MACHAMP)

    def north_scarf(self):
        """怪力胳膊上系着木伯的旧头巾（走到哪张地图都画）。"""
        return self.flags.get(CHOICE) == GO

    def north_days(self):
        since = self.flags.get(DAY)
        return max(0, self.life.day(self.now)-since) if type(since) is int else 0

    def north_snowmen(self):
        return 9 if not self.north_past('walk') else 10 if self.north_step() != 'done' else 11+self.north_days()

    def north_trail(self):
        """0 没开始，1–4 找到第几处，5 到了岩石堆，6 钉子捡齐、它跟着走，7 住进铁匠铺。"""
        n = self.flags.get(FOUND)
        return 7 if TIE in self.flags else n if type(n) is int and 0 <= n <= 6 else 0

    def north_homed(self):
        got = self.flags.get(HOME)
        return {int(c) for c in got if c in '012'} if isinstance(got, str) else set()

    def north_record(self, text):
        for i in self.north_seats():
            self.record(i, text)
        self.want_save = True

    def north_go(self, name):
        self.flags[STEP] = name
        self.want_save = True
        for i in range(2):
            self.changes[i] += 1

    def north_pop(self, kind, pos):
        self.n_fx_id += 1
        self.n_fx = [e for e in self.n_fx if self.now-e[4] < 3][-11:]+[
            [self.n_fx_id, kind, round(pos[0]), round(pos[1]), self.now]]

    def north_free(self, i):
        return self.players[i]['region'] == WIND and not self.busy(i, False)

    def north_tell(self, i, key):
        self.stop(i)
        self.tide_open(i, key)

    def north_load(self):
        """读档以后：旧存档接到对应的阶段，站在山谷、桥面、羊圈里的人挪到安全的地方。"""
        flags = self.flags
        if STEP not in flags and (MACHAMP in flags or self.shared_story_claimed(MACHAMP)):
            flags.setdefault(MACHAMP, '山脊石桥已连通。')
            flags.update({k: flags.get(k, NEED[k]+'已经用在桥上了。') for k in MATERIALS})
            flags.update({STEP: 'done', 'north_met': 1, 'north_nest': 1, HOME: '012',
                          CHOICE: GO if self.shared_story_claimed(MACHAMP) else STAY, DAY: self.life.day(self.now)})
        elif self.build_at:
            # 旧版本正在铺最后几块木板：三样材料都算齐了，回到桥边接着搭。
            flags.update({k: flags.get(k, NEED[k]+'已经备齐了。') for k in MATERIALS})
            flags['north_met'] = 1
        elif any(k in flags for k in MATERIALS):
            flags.setdefault('north_met', 1)
        self.build_at = 0
        if self.north_step() == 'done' and flags.get(CHOICE) not in (GO, STAY):
            flags[CHOICE] = GO if self.shared_story_claimed(MACHAMP) else STAY
        self.north_reset()
        blocked = self.north_walls(WIND)
        x0, y0, x1, y1 = nm.PEN
        for p in self.players:
            if p['region'] != WIND:
                continue
            x, y = cell(p['pos'])
            if (x, y) in blocked or x0 <= x <= x1 and y0 <= y <= y1:
                p['pos'] = center(32, 16) if (x, y) in nm.BRIDGE else center(19, 18)

    # ---- 挡路的格子 ----
    def north_walls(self, z):
        if z != WIND:
            return ()
        gate = set(nm.PEN_GATE)       # 羊钻的矮门，人过不去
        return gate if self.north_past('soup') else gate | nm.BRIDGE

    def wild_walls(self, z):
        walls = super().wild_walls(z)
        return set(walls) | set(nm.PEN_GATE) | nm.BRIDGE if z == WIND else walls

    # ---- 地图上有什么 ----
    def north_visible(self, k):
        at, trail = self.north_step(), self.north_trail()
        done = at == 'done'
        if k == ACT:
            return False              # 按人给，见 north_acts
        if k == MACHAMP:
            return at in ('gather', 'rope', 'bird', 'beam', 'nail') or done and not self.north_gone()
        if k in (MUBO, TANG):
            return at not in ('walk', 'soup')
        if k == GATE:
            return QIU not in self.flags
        if k == SHEEP:
            return QIU in self.flags
        if k in (QIU, TIE, NUAN):
            return at != 'soup'
        if k in TRAIL:
            n = TRAIL.index(k)
            return n <= max(0, trail-1) if trail < 5 else False
        if k == DEN:
            return trail == 5 and self.n_aron['mode'] == 'hide'
        if k == ARON:
            return trail == 7 and at != 'soup'
        if k in TUFTS:
            n = TUFTS.index(k)
            return NUAN not in self.flags and n not in self.north_homed() and self.n_tufts[n]['mode'] == 'roam'
        if k == PETS:
            return NUAN in self.flags and at != 'soup'
        if k == BIRD:
            return at == 'bird'
        if k == NEST:
            return self.north_past('beam') and at != 'walk'
        if k == SOUP:
            return at == 'soup'
        return True

    def north_point(self, point):
        k = point['id']
        done = self.north_step() == 'done'
        point['north'] = True
        if k == MACHAMP and not done:
            point.update(kind='story')
        elif k == MUBO and done:
            point.update(x=39, y=8)
        elif k == DEN:
            x, y = self.n_aron['pos']
            point.update(x=(x-12)/24, y=(y-12)/24)
        elif k in TUFTS:
            x, y = self.n_tufts[TUFTS.index(k)]['pos']
            point.update(x=(x-12)/24, y=(y-12)/24)
        return point

    def north_acts(self, i, z):
        """这位训练家此刻能按的动作键：就放在自己脚下，走到哪儿按到哪儿。"""
        verb = self.north_verb(i) if z == WIND else ''
        if not verb:
            return []
        from field.journey import SPOTS
        x, y = self.players[i]['pos']
        return [dict(SPOTS[ACT], x=(x-12)/24, y=(y-12)/24, name=verb, label=verb, north=True, hidden=True)]

    NORTH_LABELS = {MACHAMP: '看看怪力', MUBO: '和木伯说话', TANG: '和小棠说话', QIU: '和秋嫂说话', TIE: '和铁叔说话',
              NUAN: '和暖婆婆说话', SHEEP: '摸摸咩利羊', DEN: '抓住它', ARON: '看看可可多拉', PETS: '摸摸毽子草',
              BIRD: '拿回绳子', NEST: '看看鸟窝', CARVE: '看看桥柱', SNOW: '看看雪人', SOUP: '坐下喝汤',
              TRAIL[0]: '看看脚印', TRAIL[1]: '捡起来看看', TRAIL[2]: '拿起铁锅', TRAIL[3]: '看看铲子'}

    def north_decorate(self, i, spots):
        for s in spots:
            k = s['id']
            if k not in SPOT_KEYS:
                continue
            s['quiet'] = True
            s['done'] = True          # 头上不冒普通的调查标记；要找谁由 call 的感叹号来说
            s['call'] = self.north_calling(k)
            s['label'] = ('关门' if self.n_gate else '开门') if k == GATE else '跟我走' if k in TUFTS else \
                s.get('label') if k == ACT else self.NORTH_LABELS.get(k)
            if k == ACT or k == DEN:
                s['offer'] = dict(verb=s['label'], front=True, **({'d': 0} if k == ACT else {}))

    def north_calling(self, k):
        at = self.north_step()
        if k == MUBO:
            return at == 'gather' and 'north_met' not in self.flags
        if k == MACHAMP:
            return at == 'gather' and not self.north_missing() or at in ('rope', 'beam', 'nail') and self.north_stuck()
        if k in (QIU, NUAN):
            return at == 'gather' and k not in self.flags and k+'_met' not in self.flags
        if k == TIE:
            return k not in self.flags and self.north_trail() in (0, 6)
        return k in (BIRD, SOUP)

    # ---- 动作键 ----
    def north_verb(self, i):
        """这位训练家脚下的动作键写什么；没有就是空。"""
        if i not in self.north_crew() or self.panel[i]:
            return ''
        pos = self.players[i]['pos']
        at = self.north_step()
        if QIU not in self.flags and self.north_shouter() == i:
            return '喊关门' if self.n_gate else '喊开门'
        if self.north_trail() == 5 and dist(pos, DEN_MID) < 250:
            mode = self.n_aron['mode']
            if self.n_pot and mode in ('hide', 'dash') and dist(pos, self.n_pot) < 40:
                return '拿起铁锅'
            if not self.n_pot and mode == 'hide' and dist(pos, self.n_aron['pos']) > 46:
                return '放下铁锅'
        side = self.north_side(i)
        if side is None or not self.north_ready():
            return ''
        if at == 'rope':
            mode = self.n_rope['mode']
            if side == 0:
                return '抛绳' if mode == 'ready' else ''
            return '接住' if mode in ('fly', 'catch') else ''
        if at == 'beam':
            return '扶一把'
        if at == 'nail':
            return '敲一下'
        return ''

    def north_touch(self, i, key):
        """走到跟前按一下就成的事，不弹面板。处理了就返回 True。"""
        if key == ACT:
            verb = self.north_verb(i)
            if verb in ('喊开门', '喊关门'):
                self.north_gate()
            elif verb == '放下铁锅':
                self.n_pot = list(self.players[i]['pos'])
                self.north_pop('clank', self.n_pot)
                self.notice(i, '铁锅放好了。退远一点，等它自己过来。')
            elif verb == '拿起铁锅':
                self.n_pot = None
            elif verb:
                self.north_press(i)
            return True
        if key == GATE:
            self.north_gate()
            return True
        if key in TUFTS:
            t = self.n_tufts[TUFTS.index(key)]
            for other in self.n_tufts:
                if other['seat'] == i and other['mode'] in ('follow', 'cling'):
                    other.update(mode='roam', seat=None)
            t.update(mode='follow', seat=i, t=self.now)
            self.north_pop('twirl', t['pos'])
            return True
        if key == DEN:
            self.north_dash()
            self.notice(i, '它嗖的一下跑了！硬抓不行。它好像一直在闻你手里的铁锅。')
            return True
        if key in TRAIL:
            n = TRAIL.index(key)
            if self.north_trail() <= n+1:
                self.flags[FOUND] = 5 if n == 3 else n+2
                self.north_record(('脚印从铁匠铺出来，往南去了。', '半个马蹄铁，剩下的半个……被吃了？',
                                   '缺了口的铁锅，上面全是小牙印。先带上。', '铲子只剩个柄。岩石堆里有动静！')[n])
                self.north_den_reset()
            for j in self.north_crew(center(48, 25), 420):
                self.notice(j, ('一排小脚印，往南去了。', '半个马蹄铁，断口上全是小牙印。脚印接着往西南走。',
                                '缺了口的铁锅，还能用。先带上吧。', '铲子只剩个柄。岩石堆里，有什么打了个嗝。')[n])
            return True
        return False

    # ---- 羊圈 ----
    def north_shouter(self):
        """只有一个人在赶羊时，圈门交给他的伙伴，他喊一声就开关。"""
        if QIU in self.flags:
            return None
        crew = self.north_crew(FIELD_MID, 330)
        if len(crew) != 1 or dist(self.players[crew[0]]['pos'], GATE_POST) <= 42:
            return None
        return crew[0]

    def north_gate(self):
        if QIU in self.flags:
            return
        self.n_gate = not self.n_gate
        self.n_gate_at = self.now
        self.north_pop('gate', HATCH)

    def north_penned(self, pos):
        x, y = cell(pos)
        return nm.PEN[0] < x < nm.PEN[2] and nm.PEN[1] < y < nm.PEN[3]

    def north_grass(self, pos):
        x, y = cell(pos)
        if (x, y) in nm.PEN_GATE:
            return self.n_gate
        a0, b0, a1, b1 = nm.FIELD
        if not (self.north_penned(pos) or a0 <= x <= a1 and b0 <= y <= b1):
            return False
        return MAPS[WIND]['rows'][y][x] in PASSABLE

    def north_step_sheep(self, s, angle, length):
        """往 angle 走一步；挡住了就往两边试，像真的羊一样贴着边绕。"""
        for turn in (0, .45, -.45, .9, -.9, 1.4, -1.4, 1.9, -1.9, 2.4, -2.4):
            ahead = step(s['pos'], angle+turn, 13)
            if self.north_grass(ahead):
                s['pos'] = step(s['pos'], angle+turn, length)
                s.update(moving=True, face=face(cos(angle+turn), sin(angle+turn)))
                return
        s['moving'] = False

    def tick_north_sheep(self, dt):
        crew = self.north_crew(FIELD_MID, 420)
        if not crew:
            return
        threats = [self.players[i]['pos'] for i in crew if dist(self.players[i]['pos'], GATE_POST) > QUIET]
        inside = [s for s in self.n_sheep if self.north_penned(s['pos'])]
        leak = self.n_gate and self.now-self.n_gate_at > SLIP
        for s in self.n_sheep:
            s['moving'] = False
            here = s in inside or cell(s['pos']) in nm.PEN_GATE
            near = min(threats, key=lambda q: dist(q, s['pos']), default=None)
            if here and not s['slip']:
                if cell(s['pos']) in nm.PEN_GATE or s['pos'][0] > PEN_MID[0]+30 and self.now-s['turn'] < 1.5:
                    # 钻进来以后先往里走几步，别堵在门口。
                    self.north_step_sheep(s, toward(s['pos'], PEN_MID), 46*dt)
                elif leak and s is min(inside, key=lambda q: dist(q['pos'], HATCH), default=None) and not any(
                        q['slip'] for q in self.n_sheep):
                    s.update(slip=True, turn=self.now)
                else:
                    self.north_graze(s, dt)
                continue
            if s['slip']:
                # 门开久了，圈里的羊慢悠悠地溜出来。
                out = [HATCH[0]+64, HATCH[1]+8]
                goal = out if s['pos'][0] > HATCH[0]-10 else HATCH
                if not self.n_gate and s in inside or dist(s['pos'], out) < 14:
                    s.update(slip=False, turn=self.now)
                    continue
                self.north_step_sheep(s, toward(s['pos'], goal), 40*dt)
                continue
            far = dist(near, s['pos']) if near else 999
            if far < SCARE:
                away = toward(near, s['pos'])
                ax, ay = cos(away), sin(away)
                door = dist(s['pos'], HATCH)
                # 门开着的时候，离门越近越想往家里跑。
                pull = .3 if door > 150 else .9 if self.n_gate else .1
                goal = HATCH if s['pos'][0] < HATCH[0]+30 or abs(s['pos'][1]-HATCH[1]) < 14 else [HATCH[0]+34, HATCH[1]]
                to = toward(s['pos'], goal)
                angle = atan2(ay+sin(to)*pull, ax+cos(to)*pull)
                self.north_step_sheep(s, angle, (78 if far < 50 else 60)*dt)
                if cell(s['pos']) in nm.PEN_GATE or self.north_penned(s['pos']):
                    s['turn'] = self.now
                s['aim'] = None
            else:
                self.north_graze(s, dt)
        if not self.n_gate:
            # 门关上的时候正好钻在门洞里的，算进了圈。
            for s in self.n_sheep:
                if cell(s['pos']) in nm.PEN_GATE:
                    s.update(pos=[HATCH[0]-22, HATCH[1]], slip=False, turn=self.now)
            if all(self.north_penned(s['pos']) for s in self.n_sheep):
                self.north_give(QIU, FIELD_MID, 420)

    def north_graze(self, s, dt):
        if s['aim'] is None or self.now > s['aim'][2]:
            goal = [s['pos'][0]+self.n_rng.uniform(-50, 50), s['pos'][1]+self.n_rng.uniform(-40, 40)]
            s['aim'] = [*goal, self.now+self.n_rng.uniform(1.5, 4)]
        if dist(s['pos'], s['aim'][:2]) > 8 and self.n_rng.random() < .97:
            angle = toward(s['pos'], s['aim'])
            if self.north_grass(step(s['pos'], angle, 13)):
                self.north_step_sheep(s, angle, 13*dt)

    def north_give(self, key, at, reach):
        """一户人家的事办完了：材料到手，在场的人听主人说两句。"""
        if key in self.flags:
            return
        self.flags[key] = LOGS[key]
        self.north_record(LOGS[key])
        for i in self.north_seats():
            if i in self.north_crew(at, reach) and self.north_free(i):
                self.north_tell(i, key)
            else:
                self.notice(i, LOGS[key])

    # ---- 可可多拉 ----
    def north_dash(self):
        a = self.n_aron
        a.update(mode='dash', nook=(a['nook']+1) % len(NOOKS), t=self.now)
        self.north_pop('dash', a['pos'])

    def tick_north_den(self, dt):
        if self.north_trail() != 5:
            return
        crew = self.north_crew(DEN_MID, 420)
        a = self.n_aron
        if not crew:
            return
        people = [self.players[i]['pos'] for i in crew]
        a['moving'] = False

        def go(dest, speed):
            """往 dest 走；岩石堆里窄，走不过去的地方就从石头缝里钻过去。"""
            gap = dist(a['pos'], dest)
            length = min(gap, speed*dt)
            angle = toward(a['pos'], dest)
            a.update(pos=step(a['pos'], angle, length), face=face(cos(angle), sin(angle)), moving=True)
            return gap <= length+1

        mode = a['mode']
        if mode == 'dash':
            if go(center(*NOOKS[a['nook']]), 170):
                a.update(mode='hide', t=self.now)
        elif mode == 'hide':
            if self.n_pot and self.now-a['t'] > 1 and all(dist(q, self.n_pot) > 58 for q in people):
                a.update(mode='sneak', t=self.now)
        elif mode == 'sneak':
            if any(dist(q, a['pos']) < 40 for q in people):
                self.north_dash()
                for i in crew:
                    self.notice(i, '靠太近，又把它吓跑了。离铁锅远一点。')
            elif self.n_pot is None:
                self.north_dash()
            elif go([self.n_pot[0]+15, self.n_pot[1]], 42):
                a.update(mode='eat', t=self.now, face=2)
        elif mode == 'eat':
            n = int((self.now-a['t']-1.2)//.55)+1
            while len(self.n_loot)+self.n_got < min(NAILS, max(0, n)):
                self.north_burp()
            if n > NAILS+1:
                a.update(mode='full', t=self.now)
        for q in people:
            for nail in [n for n in self.n_loot if self.now-n[2] > .5 and dist(q, n[:2]) < 26]:
                self.n_loot.remove(nail)
                self.n_got += 1
                self.north_pop('nail', nail)
        if self.n_got >= NAILS and a['mode'] == 'full':
            self.flags[FOUND] = 6
            self.north_record('钉子都捡齐了。可可多拉吃饱了，摇摇摆摆地跟了上来。')
            for i in crew:
                self.notice(i, '钉子齐了！可可多拉摇摇摆摆地跟了上来，带它去见铁叔吧。')

    def north_burp(self):
        """打一个嗝，掉一颗钉子：落在铁锅周围走得到的地方。"""
        n = len(self.n_loot)+self.n_got
        for k in range(12):
            at = step(self.n_pot, n*2.4+k*.9, 34+(n*13+k*7) % 34)
            if clear(at, WIND, self.walls(0, WIND)):
                break
        else:
            at = list(self.n_pot)
        self.n_loot.append([*at, self.now])
        self.north_pop('burp', self.n_aron['pos'])

    def north_follow(self):
        """钉子齐了以后可可多拉跟着谁。"""
        if self.north_trail() != 6:
            return None
        crew = self.north_crew()
        return crew[0] if crew else None

    # ---- 毽子草 ----
    def north_wind(self):
        return wind_at(self.now, self.north_past('soup'))

    def north_shielded(self, pos, dx, dy, people):
        """有人站在上风处替它挡着。"""
        for q in people:
            u, v = q[0]-pos[0], q[1]-pos[1]
            ahead = -(u*dx+v*dy)
            if 4 <= ahead <= SHIELD and abs(u*dy-v*dx) <= 24:
                return True
        return False

    def tick_north_tufts(self, dt):
        if NUAN in self.flags:
            return
        crew = self.north_crew(SLOPE_MID, 620)
        if not crew:
            return
        phase, dx, dy, _, since = self.north_wind()
        homed = self.north_homed()
        people = [self.players[i]['pos'] for i in crew]
        helped = len(crew) < 2
        walls = self.walls(crew[0], WIND)
        x0, y0, x1, y1 = nm.SLOPE

        def drift(t, length, ux, uy):
            for turn in (0, .5, -.5, 1, -1):
                c, n = cos(turn), sin(turn)
                ahead = [t['pos'][0]+(ux*c-uy*n)*length, t['pos'][1]+(ux*n+uy*c)*length]
                x, y = cell(ahead)
                if x0 <= x <= x1 and y0 <= y <= y1 and clear(ahead, WIND, walls):
                    t['pos'] = ahead
                    return

        for n, t in enumerate(self.n_tufts):
            if n in homed:
                continue
            mode, seat = t['mode'], t['seat']
            if seat is not None and seat not in crew:
                t.update(mode='roam', seat=None)
                mode = 'roam'
            if phase == 'warn' and mode == 'follow':
                t.update(mode='cling', held=False)
            elif phase == 'gust':
                if mode in ('cling', 'follow', 'blown'):
                    if mode != 'blown' and self.north_shielded(t['pos'], dx, dy, people):
                        t['held'] = True
                        continue
                    if mode != 'blown' and t.get('held') and since > .5:
                        continue      # 顶住了大半阵，后面就不再计较站得准不准
                    t['mode'] = 'blown'
                    drift(t, BLOW*(.5 if helped else 1)*dt/(WIND_EASE-WIND_GUST), dx, dy)
            elif phase == 'calm' and mode in ('cling', 'blown'):
                # 有随行的伙伴追着，吹得不远，还会自己蹦回来；两个人时要再去领一次。
                back = mode == 'cling' or helped
                if mode == 'cling' and t.get('held'):
                    self.north_pop('heart', t['pos'])
                t.update(mode='follow' if back else 'roam', seat=seat if back else None, held=False)
            elif mode == 'follow':
                lead = self.players[seat]['pos']
                gap = dist(lead, t['pos'])
                if gap > 26:
                    dest = step(t['pos'], toward(t['pos'], lead), min(gap-24, (108 if gap > 70 else 84)*dt))
                    t['pos'] = dest if gap < 260 else list(lead)
                if dist(t['pos'], TEA) < 60 or dist(t['pos'], center(28, 32)) < 60:
                    self.flags[HOME] = ''.join(sorted(self.flags.get(HOME, '')+str(n)))
                    t.update(mode='home', seat=None, t=self.now)
                    self.want_save = True
                    self.north_pop('home', center(28, 31))
                    for i in crew:
                        self.notice(i, ('一只到家了，在暖婆婆头上转了一圈。', '两只到家了。还剩最后一只！',
                                        '三只都到家了！')[len(self.north_homed())-1])
        if len(self.north_homed()) == 3 and self.now-max(t['t'] for t in self.n_tufts) > 3.2:
            self.north_give(NUAN, center(26, 32), 420)

    # ---- 搭桥 ----
    def north_side(self, i):
        """这个人在桥的哪一头：0 南，1 北，都不在就是 None。"""
        pos = self.players[i]['pos']
        if self.players[i]['region'] != WIND:
            return None
        return 0 if dist(pos, SOUTH) < 130 and pos[1] > SOUTH[1]-14 else 1 if dist(pos, NORTH) < 130 and pos[1] < NORTH[1]+14 \
            else None

    def north_hands(self):
        """桥两头各由谁来：座位列表，空的一头由谁补（怪力守南边，随行的伙伴跑去对岸）。"""
        crew = self.north_crew()
        return [[i for i in crew if self.north_side(i) == n] for n in (0, 1)]

    def north_ready(self):
        """两头都有人（或有伙伴）了，可以接着搭。"""
        south, north = self.north_hands()
        return bool(north or south and (len(self.north_crew()) < 2 or self.n_send))

    def north_stuck(self):
        south, north = self.north_hands()
        return bool(south) and not north and not self.north_ready()

    def north_press(self, i):
        at, side = self.north_step(), self.north_side(i)
        if at == 'rope':
            r = self.n_rope
            if side == 0 and r['mode'] == 'ready':
                mark = self.north_mark()
                r.update(good=r['miss'] >= 2 or .28 <= mark <= .72, mode='fly', t=self.now)
            elif side == 1 and r['mode'] in ('fly', 'catch') and r['good'] and self.now-r['t'] > .35:
                self.north_caught()
        elif at == 'beam':
            self.n_beam['tilt'] += .38 if side else -.38
            self.north_pop('push', NORTH if side else SOUTH)
        elif at == 'nail':
            self.north_hammer(side)

    def north_mark(self):
        """抛绳的力道条：0–1 来回摆，中间一段最好。"""
        t = (self.now-self.n_rope['t'])/1.5 % 2
        return t if t < 1 else 2-t

    def north_caught(self):
        self.n_rope.update(mode='done', t=self.now)
        self.north_pop('catch', NORTH)
        self.north_go('bird')
        self.north_record(LOGS['rope'])
        for i in self.north_crew(SOUTH, NEARBY):
            if self.north_free(i):
                self.north_tell(i, SNATCH)

    def north_hammer(self, side):
        n = self.n_nail
        if self.now-n['t'] < .25:
            return
        if side == n['done'] % 2:
            n.update(done=n['done']+1, t=self.now)
            self.north_pop('clang', NORTH if side else SOUTH)
        elif self.now-n['bonk'] > .8:
            # 抢了对方那一锤：敲到怪力手指上，它甩甩手，不碍事。
            n['bonk'] = self.now
            self.north_pop('bonk', NORTH if side else SOUTH)

    def tick_north_build(self, dt):
        at = self.north_step()
        if at not in ('rope', 'beam', 'nail') or not self.north_ready():
            if at == 'rope' and self.n_rope['mode'] != 'ready':
                self.n_rope.update(mode='ready', t=self.now)
            return
        south, north = self.north_hands()
        if at == 'rope':
            r, t = self.n_rope, self.now-self.n_rope['t']
            if r['mode'] == 'ready' and not south and t > 1.8:
                r.update(good=True, mode='fly', t=self.now)       # 南边没人时怪力来抛
            elif r['mode'] == 'fly' and t > 1:
                r.update(mode='catch' if r['good'] else 'back', t=self.now)
                if not r['good']:
                    r['miss'] += 1
                    self.north_pop('plop', center(32, 11))
            elif r['mode'] == 'catch' and (not north and t > .3 or north and r['miss'] >= 2 and t > 1):
                self.north_caught()
            elif r['mode'] == 'catch' and t > 1.5:
                r.update(mode='back', t=self.now, miss=r['miss']+1)
                self.north_pop('plop', center(32, 11))
            elif r['mode'] == 'back' and t > 1:
                r.update(mode='ready', t=self.now)
        elif at == 'beam':
            b = self.n_beam
            age = self.now-b['t']
            b['tilt'] += (.5*sin(age*1.3)+.35*sin(age*2.9+1))*dt*1.5
            if self.now-b['help'] > .7 and (not north and b['tilt'] < -.3 or not south and b['tilt'] > .3):
                b['help'] = self.now
                b['tilt'] += -.3 if b['tilt'] > 0 else .3
                self.north_pop('push', NORTH if not north else SOUTH)
            b['tilt'] = max(-1, min(1, b['tilt']))
            b['grow'] += dt/(6.5 if abs(b['tilt']) < .5 else 26)  # 歪着也在往前挪，只是慢，不会卡住
            if b['grow'] >= 1:
                self.n_nail = dict(done=0, t=self.now, bonk=0)
                self.north_go('nail')
                self.north_pop('flex', center(30, 15))
                for i in self.north_crew(SOUTH, NEARBY):
                    self.notice(i, '横梁架稳了！最后一步：你一锤，我一锤，轮着敲。')
        else:
            n = self.n_nail
            turn = n['done'] % 2
            # 没人的一头由伙伴来敲；有人的一头等久了，怪力替他敲一下，免得卡住。
            wait = .6 if not (south, north)[turn] else 6
            if self.now-n['t'] > wait:
                self.north_hammer(turn)
            if n['done'] >= STUDS:
                self.n_walk = 0
                self.north_go('walk')
                self.north_record(LOGS['nail'])

    def tick_north_walk(self, dt):
        """木伯过桥。有人看着才演，走开了就从头来，不会错过。"""
        if self.north_step() != 'walk':
            return
        crew = self.north_crew(center(*nm.SOUTH), NEARBY)
        if not crew:
            self.n_walk = 0
            return
        if self.n_walk == 0 and any(self.panel[i] for i in crew):
            return
        self.n_walk += dt
        for i in crew:
            self.grace[i] = max(self.grace[i], self.now+3)
        if self.n_walk < WALK_TIME:
            return
        self.n_walk = 0
        self.flags[MACHAMP] = '山脊石桥搭好了，往赤岩谷的路也通了。'
        self.north_go('soup')
        self.north_record(LOGS['walk'])
        for i in self.north_seats():
            self.notice(i, '桥通了，去赤岩谷的山脊石桥也能走了。暖婆婆的茶棚里煮好了热汤，去坐坐吧。')

    # ---- 对战 ----
    def north_site(self, site):
        """盔甲鸟每赢一次就放松一点，多试几次总能过去。"""
        if site.get('id') != BIRD or not self.n_losses:
            return site
        return dict(site, power=max(FLOOR, round(POWER*EASE**self.n_losses, 2)))

    def north_after_trial(self, trial, outcome):
        key = trial.site.get('id')
        if key != BIRD or outcome in ('retreat', 'error'):
            return
        if outcome != 'A':
            self.n_losses += 1
            return
        if self.north_step() == 'bird':
            self.n_beam = dict(tilt=.7, grow=0, t=self.now, help=0)
            self.flags['north_nest'] = 1
            self.north_go('beam')
            self.north_record(LOGS[BIRD])
            self.north_pop('gift', center(33, 14))
        for i in trial.seats:
            if self.results[i]:
                self.results[i]['northStory'] = GIFT
        for i in self.north_seats():
            if i not in trial.seats:
                if self.north_free(i):
                    self.north_tell(i, GIFT)
                else:
                    self.notice(i, LOGS[BIRD])

    # ---- 对话 ----
    def north_panel(self, i, key, ticket):
        from field.journey import SPOTS
        title, rows, buttons, form = SPOTS[key]['name'] if key in SPOTS else '北风山', (), [], ''
        at, done, mate = self.north_step(), self.north_step() == 'done', self.partner_name(i)
        gone, days = self.north_gone(), self.north_days()
        said = self.seen[i].get('north_more') == [key, at]
        more = lambda *extra: extra if said else ()

        def ask():
            if not said:
                buttons.append(['more', '再聊聊'])
        if key == MEET:
            title, rows = '断桥', MEET_LINES
        elif key == SNATCH:
            title, rows, form = '盔甲鸟', SNATCH_LINES, 'skarmory'
        elif key == GIFT:
            title, rows, form = '柱顶的窝', GIFT_LINES, 'skarmory'
        elif key == ENDING:
            title, rows = '暖婆婆的茶棚', ENDINGS[self.flags.get(CHOICE, STAY)]
            form = 'machamp'
        elif key == MUBO:
            if at == 'gather':
                left = [NEED[k] for k in self.north_missing()]
                if left and said:
                    rows = MEET_MORE
                elif left:
                    rows = (('木伯', '还差'+'、'.join(left)+'。羊圈在西边，打铁铺在东边，茶棚在南边。'),)
                else:
                    rows = (('木伯', '都借来啦？快，老伙计等不及了。'),)
                buttons.append(['warm', '帮他搓搓手'])
                if left:
                    ask()
            elif done:
                rows = ((('木伯', '老伙计，胳膊上的头巾还系着呢。路上没淘气吧？'),) if gone and self.north_owner() == i else
                        (('木伯', '怪力跟着你们，我放心。今天是第%d个雪人。' % self.north_snowmen()),) if gone else
                        (('木伯', '每天一早，怪力就在桥那头等我。你们来得正好，雪人缺个鼻子。'),))
                if said:
                    rows = (('木伯', '大风之前过来过一个人，背着个旅行包。'),
                            ('木伯', '他说有个伙伴在海边等他。在桥柱上刻完字，站了很久。'))
                else:
                    ask()
            else:
                rows = {'rope': (('木伯', '看准了力道再抛，别急。嘿——哟——'),),
                        'bird': (('木伯', '那只大鸟，叼着绳头不肯松。你们去看看吧。'),),
                        'beam': (('木伯', '左边高啦——右边高啦——稳住，稳住！'),),
                        'nail': (('木伯', '你一锤，我一锤。年轻的时候，我和她爸就是这么敲的。'),)}.get(at, ())
        elif key == TANG:
            if done:
                rows = (('小棠', '你们回来啦！我给你们俩也各堆了一个，头发一模一样！' if days else
                         '第十一个最大，是爷爷滚的身子，我滚的头！'),)
                buttons.append(['ball', '一起堆雪人'])
            elif at == 'gather':
                rows = (('小棠', '你们是从那边绕过来的？那条路好陡，爷爷走不了的。'),)
                if 'north_ball' not in self.seen[i]:
                    rows += (('小棠', '这个给你！捏得最圆的一个。'),)
                    buttons.append(['ball', '接过雪球'])
                else:
                    rows += (('小棠', '你帮我跟爷爷说，我不冷。'),)
            else:
                rows = (('小棠', '我来接绳子！我力气可大了！' if at == 'rope' else '爷爷——！桥要好了——！'),)
        elif key == QIU:
            if QIU in self.flags:
                rows = ((('秋嫂', '三只都回来啦？绳子拿去，这是羊毛搓的，结实。'),) if at == 'gather' else
                        (('秋嫂', '桥上那根绳子还结实吧？它们仨现在一听见你的脚步声，就挤到栅栏边上来。'),))
            else:
                rows = (('秋嫂', '风把栅栏吹倒了，三只羊都跑进了雪地里。'),
                        ('秋嫂', '人一走近，它们就往反方向跑。你在后头赶，'
                         + ('让%s守着圈门开关。' % (FORMS[self.players[i]['lead']] if len(self.north_crew()) < 2 else mate))),
                        ('秋嫂', '门别开太久，里头的会溜出来。'))
        elif key == TIE:
            if TIE in self.flags:
                rows = ((('铁叔', '好家伙，吃了我一冬天的钉子！……算了，留下来吧，正好帮我试铁。'),
                         ('铁叔', '钉子你们拿去，还热乎着呢。')) if at == 'gather' else
                        (('铁叔', '它啃过的铁，都是好铁。没啃的，我得回炉。'),))
            elif self.north_trail() == 6:
                form = 'aron'
                rows = (('旁白', '可可多拉从你身后探出头，打了个嗝，又掉出一颗钉子。'), ('铁叔', '……就是你啊？'))
                buttons.append(['back', '钉子都在这儿了'])
            elif self.north_trail() > 1:
                rows = (('铁叔', '顺着它啃过的东西找。能啃铁锅的，牙口可不小。'),)
            else:
                rows = (('铁叔', '一夜之间，钉子全没了！连勺子都给啃了。'), ('铁叔', '地上就剩一排小脚印，往南边去了。'))
        elif key == NUAN:
            if NUAN in self.flags:
                rows = ((('暖婆婆', '冻坏了吧？先喝口热的再走，桥又不会跑。'),
                         ('旁白', '暖婆婆拆下茶棚的旧横梁。三只毽子草挤在茶壶旁边，打起了瞌睡。')) if at == 'gather' else
                        (('暖婆婆', '今天的汤里有你们爱吃的。坐，坐。'),))
            else:
                left = 3-len(self.north_homed())
                rows = (('暖婆婆', '横梁拆给你们没问题。可我那%s毽子草给风吹到西边坡上去了。' % ('几只' if left == 3 else '%d只' % left)),
                        ('暖婆婆', '雪一斜着飘，就是要起风了。站到它前头，替它挡一挡。'))
        elif key == MACHAMP:
            form = 'machamp'
            if at == 'gather':
                left = [NEED[k] for k in self.north_missing()]
                if left:
                    rows = (('旁白', '怪力抱着木头，冲你点点头。材料还差'+'、'.join(left)+'。'),)
                    buttons.append(['pat', '拍拍它的胳膊'])
                else:
                    rows = (('旁白', '绳子、铁钉、横梁都齐了。怪力高兴得秀了秀肌肉。'),
                            ('木伯', '一个在这边抛绳，一个去对岸接。'))
                    buttons.append(['begin', '开始搭桥'])
                    if len(self.north_crew()) > 1:
                        buttons.append(['send', '让伙伴去对岸'])
            elif not done:
                rows = (('旁白', {'rope': '怪力攥着绳子的另一头，朝对岸看。', 'bird': '怪力指指雪地上的盔甲鸟，急得四只手乱挥。',
                                'beam': '怪力扛着横梁，等着两边的人。', 'nail': '怪力扶着木板，把手指小心地挪开了一点。'}[at]),)
                if self.north_stuck():
                    rows += (('木伯', '对岸还没有人。沿西边的小路绕过去，或者让伙伴跑一趟。'),)
                    buttons.append(['send', '让伙伴去对岸'])
            else:
                rows = (('旁白', '怪力背着空椅子，正要去接木伯。看见你，四只手一起挥了起来。'),)
                buttons.append(['pat', '拍拍它的胳膊'])
                if MACHAMP not in self.busy_sites:
                    buttons.append(['fight', '比比力气'])
                    buttons.append(['coop', '两个人一起上' if not (self.solo or self.offline[1-i]) else '和同伴一起上'])
                    buttons.append(['join', '邀请它一起走'])
        elif key == BIRD:
            form = 'skarmory'
            if key in self.busy_sites:
                rows = (('旁白', mate+'正在和盔甲鸟抢绳子。'),)
            else:
                rows = (('旁白', '盔甲鸟踩着绳头，张开翅膀，不让人靠近。'),)
                if self.n_losses:
                    rows += (('旁白', '它也喘着气，翅膀垂下来了一点。'),)
                buttons = [['fight', '自己上'], ['coop', '和同伴一起上' if self.solo or self.offline[1-i] else '邀请好友一起上']]
                if len(self.kept(i)) > 1 and self.party[i] != self.suggested(i, key):
                    buttons.append(['recommend', '推荐编队'])
        elif key == NEST:
            form = 'skarmory'
            rows = (('旁白', '三只小鸟张着嘴。盔甲鸟落下来，挨个喂了一口，朝你点了点头。'),)
        elif key == CARVE:
            title, rows = '桥柱上的灯塔', (('旁白', CARVING),)
        elif key == SNOW:
            rows = (('旁白', '一排雪人，一共%d个。%s' % (self.north_snowmen(), '最边上两个，戴着你们俩的头发和帽子。' if done and days else
                                             '每一个都朝着山谷对面。' if not done else '最大的那个，围着木伯的围巾。')),)
        elif key == SHEEP:
            form, rows = 'mareep', (('旁白', '三只咩利羊挤到栅栏边，把脑袋往你手底下拱。'),)
            buttons.append(['pet', '摸摸它'])
        elif key == ARON:
            form, rows = 'aron', (('旁白', '可可多拉趴在铁砧旁边，盯着你的口袋。'),)
            buttons.append(['spoon', '喂它一把铁勺'])
        elif key == PETS:
            form, rows = 'hoppip', (('旁白', '毽子草在茶壶的热气里一上一下地飘。'),)
            buttons.append(['twirl', '轻轻托一下'])
        elif key == SOUP:
            title, rows, form = '暖婆婆的茶棚', SOUP_LINES, 'machamp'
            vote = self.n_votes.get(1-i) if self.north_pair() else None
            if vote:
                rows = (('旁白', mate+'想'+('带怪力一起走。' if vote == GO else '让怪力留下来陪木伯。')),)
            buttons = [[GO, '一起走'], [STAY, '留下来陪木伯']]
        return self.story_panel(dict(ticket=ticket, id=key, title=title, text=self.tide_lines(rows),
                                     buttons=buttons, form=form, level=0))

    def north_pair(self):
        """两个人都在线，去留要一起定。"""
        return not self.solo and not any(self.offline)

    def north_owner(self):
        return next((i for i in range(2) if self.story_claimed(i, MACHAMP)), None)

    def north_resolve(self, i, key, cmd):
        from field.journey import SPOTS
        p = self.players[i]
        if key not in SPOT_KEYS or p['region'] != WIND or not self.north_visible(key):
            return
        s = self.north_point(dict(SPOTS[key]))
        if dist(p['pos'], center(s['x'], s['y'])) > 60:
            return
        at = self.north_step()
        here = center(s['x'], s['y'])
        if cmd == 'more':
            self.seen[i]['north_more'] = [key, at]
            self.tide_open(i, key)
        elif cmd == 'warm':
            self.north_pop('heart', here)
            self.notice(i, '木伯的手暖和了一点。他朝对岸看了看，把背挺直了。')
        elif cmd == 'pat':
            self.north_pop('flex', here)
        elif cmd == 'ball':
            self.north_pop('snow', here)
            if 'north_ball' not in self.seen[i]:
                self.seen[i]['north_ball'] = 1
                self.keep(i, 'north_ball', '小棠的雪球', '捏得圆圆的，一直没舍得扔。她说，等桥好了再打雪仗。')
                self.notice(i, '收下了小棠的雪球，夹进了纪念册。')
        elif cmd in ('pet', 'twirl', 'spoon'):
            self.north_pop({'pet': 'baa', 'twirl': 'spin', 'spoon': 'burp2'}[cmd], here)
            if cmd == 'spoon':
                self.notice(i, '咔嚓，咔嚓。嗝——掉出来一颗钉子。铁叔捡起来，放回了盒子里。')
        elif cmd == 'back' and key == TIE and self.north_trail() == 6:
            self.north_give(TIE, here, 420)
        elif cmd in ('begin', 'send') and key == MACHAMP:
            if at == 'gather' and self.north_missing() or at not in ('gather', 'rope', 'beam', 'nail'):
                return
            self.n_send = cmd == 'send'
            if at == 'gather':
                self.n_rope = dict(mode='ready', t=self.now, miss=0, good=False)
                self.north_go('rope')
            for j in self.north_crew(SOUTH, NEARBY):
                self.notice(j, '伙伴顺着小路跑去对岸了。站在桥头，看准力道抛绳！' if self.north_ready() else
                            '一个人留在桥头，另一个人沿西边的小路绕去对岸。')
        elif cmd in ('fight', 'coop') and key in (BIRD, MACHAMP):
            if key == MACHAMP and (at != 'done' or self.north_gone()):
                return
            self.request(i, key, cmd == 'coop')
        elif cmd == 'recommend' and key == BIRD:
            team = self.suggested(i, key)
            self.party[i][:] = team
            self.manage(i, ['lead', team[0]])
            self.notice(i, '已调整编队，首发'+FORMS[p['lead']]+'。')
            self.inspect(i, key)
        elif cmd == 'join' and key == MACHAMP and at == 'done':
            self.north_join(i)
        elif cmd in (GO, STAY) and key == SOUP:
            self.north_vote(i, cmd)

    def north_vote(self, i, cmd):
        first = next(iter(self.n_votes), i)
        self.n_votes[i] = cmd
        if self.north_pair() and self.n_votes.get(1-i) != cmd:
            self.notice(1-i, self.partner_name(1-i)+'想'+('带怪力一起走' if cmd == GO else '让怪力留下来')+'，去茶棚商量一下吧。')
            return self.notice(i, '等同伴也选一样的才算数，之前都可以改主意。')
        self.n_votes = {}
        self.flags[CHOICE] = cmd
        self.flags[DAY] = self.life.day(self.now)
        self.north_go('done')
        if cmd == GO:
            self.north_join(first if self.north_pair() else i, False)
        self.north_record(LOGS[cmd])
        for j in self.north_seats():
            if self.north_free(j) and j in self.north_crew(TEA, 420):
                self.north_tell(j, ENDING)
            else:
                self.notice(j, LOGS[cmd])

    def north_join(self, i, tell=True):
        """怪力入队，全房间只有这一只。"""
        if self.shared_story_claimed(MACHAMP):
            return
        self.flags[CHOICE] = GO
        self.seen[i]['caught:'+MACHAMP] = True
        self.add_mon(i, dict(member(ROOT['machamp'], MACHAMP_LEVEL, WIND), form='machamp', bond=MACHAMP),
                     source='gift', rare=True)
        self.keep(i, 'north_scarf', '木伯的旧头巾', '系在怪力胳膊上。洗得发白了，还带着一点木屑的味道。')
        self.want_save = True
        if tell:
            self.north_record(LOGS[GO])
            self.north_tell(i, ENDING)

    # ---- 路牌目标 ----
    def north_goal(self, i, home):
        """人在北风山时，先指这里的下一步。"""
        at = self.north_step()
        if home != WIND or at == 'done' or MACHAMP in self.flags and at != 'soup':
            return None
        if at == 'gather':
            if 'north_met' not in self.flags:
                return MUBO
            left = self.north_missing()
            if not left:
                return MACHAMP
            here = self.players[i]['pos']
            from field.journey import SPOTS
            k = min(left, key=lambda k: dist(here, center(SPOTS[k]['x'], SPOTS[k]['y'])))
            n = self.north_trail()
            return TRAIL[n-1] if k == TIE and 1 <= n <= 4 else DEN if k == TIE and n == 5 else k
        return {'bird': BIRD, 'soup': SOUP}.get(at, MACHAMP)

    # ---- 每帧 ----
    def tick_north(self, dt):
        crew = self.north_crew()
        if not crew:
            if any(self.players[i]['region'] == WIND and not self.offline[i] for i in self.north_seats()):
                return                # 人还在这儿，只是在对战或看结算：先停着，打完接着玩
            self.n_away += dt
            if self.n_away > 10:
                self.n_away = -1e9    # 都走了：小游戏从头摆好，只做一次
                self.n_send = False
                self.north_reset()
            return
        self.n_away = 0
        at = self.north_step()
        if at != 'done':
            for i in crew:
                # 赶羊、护送、搭桥的时候，好斗的野生伙伴先不扑人；自己走过去照样能打。
                self.grace[i] = max(self.grace[i], self.now+1)
        if at == 'gather':
            for i in crew:
                pos = self.players[i]['pos']
                if MEET not in self.seen[i] and dist(pos, center(32, 16)) < 150 and self.north_free(i):
                    self.seen[i][MEET] = 1
                    if 'north_met' not in self.flags:
                        self.flags['north_met'] = 1
                        self.north_record(LOGS[MEET])
                    self.north_tell(i, MEET)
        if QIU not in self.flags:
            self.tick_north_sheep(dt)
        self.tick_north_den(dt)
        self.tick_north_tufts(dt)
        self.tick_north_build(dt)
        self.tick_north_walk(dt)

    def north_inspected(self, i, key):
        """打开面板以后：见过谁，感叹号就不再冒。"""
        if key in (QIU, NUAN) and key+'_met' not in self.flags:
            self.flags[key+'_met'] = 1
            self.want_save = True
        if key == TIE and not self.north_trail():
            self.flags[FOUND] = 1
            self.want_save = True

    # ---- 给客户端 ----
    def north_helper(self):
        """补第二双手的伙伴在哪儿、在做什么：(座位, 形态, x, y, 动作)。"""
        shout = self.north_shouter()
        if shout is not None:
            return shout, center(19, 19), 'gate'
        south, north = self.north_hands()
        if self.north_step() in ('rope', 'beam', 'nail') and self.north_ready() and not north:
            return south[0], center(33, 8), 'build'
        return None

    def north_view(self, i):
        if self.players[i]['region'] != WIND:
            return {}
        at = self.north_step()
        phase, dx, dy, force, since = self.north_wind()
        out = dict(step=at, mats=[k for k in MATERIALS if k in self.flags], day=self.north_days(),
                   snowmen=self.north_snowmen(), choice=self.flags.get(CHOICE) if at == 'done' else None,
                   gone=at == 'done' and self.north_gone(), nest=self.north_past('beam'), met='north_met' in self.flags,
                   wind=[phase, round(dx, 3), round(dy, 3), force, round(since, 2)],
                   trail=self.north_trail(), homed=sorted(self.north_homed()) if NUAN not in self.flags else [0, 1, 2],
                   fx=[[n, k, x, y, round(self.now-t, 2)] for n, k, x, y, t in self.n_fx if self.now-t < 3])
        near = lambda at, reach: dist(self.players[i]['pos'], at) < reach
        if QIU not in self.flags and near(FIELD_MID, 620):
            out['sheep'] = [[round(s['pos'][0]), round(s['pos'][1]), s['face'], int(s['moving']),
                             int(self.north_penned(s['pos']))] for s in self.n_sheep]
            out['gate'] = self.n_gate
        if NUAN not in self.flags and near(SLOPE_MID, 760):
            out['tufts'] = [[round(t['pos'][0]), round(t['pos'][1]), t['mode'], round(self.now-t['t'], 2)]
                            for t in self.n_tufts]
        if self.north_trail() == 5 and near(DEN_MID, 620):
            a = self.n_aron
            out['aron'] = [round(a['pos'][0]), round(a['pos'][1]), a['mode'], a['face'], int(a['moving'])]
            out['pot'] = self.n_pot and [round(v) for v in self.n_pot]
            out['nails'] = [[round(x), round(y), round(self.now-t, 2)] for x, y, t in self.n_loot]
            out['got'] = self.n_got
        if at in ('rope', 'beam', 'nail'):
            out['ready'] = self.north_ready()
            out['side'] = self.north_side(i)
        if at == 'rope':
            r = self.n_rope
            out['rope'] = [r['mode'], round(self.now-r['t'], 2), round(self.north_mark(), 2), int(r['good'])]
        elif at == 'beam':
            out['beam'] = [round(self.n_beam['tilt'], 2), round(min(1, self.n_beam['grow']), 2)]
        elif at == 'nail':
            out['studs'] = self.n_nail['done']
        elif at == 'walk':
            out['walk'] = round(self.n_walk, 2)
        # 正在哪户人家玩：配乐换成俏皮的。
        if QIU not in self.flags and near(FIELD_MID, 260) or NUAN not in self.flags and near(SLOPE_MID, 260) \
                or TIE not in self.flags and self.north_trail() == 5 and near(DEN_MID, 220):
            out['play'] = True
        helper = self.north_helper()
        if helper:
            seat, pos, act = helper
            out['helper'] = [seat, self.players[seat]['lead'], *map(round, pos), act]
        return dict(north=out)
