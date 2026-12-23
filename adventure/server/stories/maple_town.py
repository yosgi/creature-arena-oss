"""枫桥镇《红叶列车》：会跑的小火车、八样小活动、傍晚的小节目、几段很短的小故事，和晨芽生物。

- 地形、环线在 town_map.py；车的时刻表在 town_train.py；每样活动的规则在 town_games.py。
- 这里管：镇上的地点登记，坐车、被火车轻轻推开，开局和收局，集章卡和奖励，送货，枫树林的落叶堆，
  旅馆的奖品架，车站墙上的画，晨芽生物的电梯、体检、手环。
- 没有主线，不进故事目标；共享进度放 flags，按人的进度在键名里带座位号（maple_xxx:0 / maple_xxx:1）。
- 晨芽生物的几处不对劲只由客户端画出来，这里不写任何提示、手记和目标。给后面章节用的只有两样：
  手环收没收（band_flag(i)，'yes' / 'no'，没问过就没有这一项）和电梯（LIFT）。
"""
from math import dist, hypot

from world import town_map
from world import town_train
from creatures.field_data import FORMS
from field.journey import SPOTS, TOWN_SPOTS, spot
from world.regions import GATES, Z, center, clear, route
from activities.town_games import GAMES, checkup
from world.town_map import STATIONS

TOWN, WOOD = Z('maple_bridge'), Z('maple_wood')
STATION, INN, BAKERY = Z('room.maple_station'), Z('room.homing_tent'), Z('room.maple_bakery')
FLOORS = [Z(k) for k in ('room.sprout_lobby', 'room.sprout_checkup', 'room.sprout_lab', 'room.sprout_canteen')]
LOBBY, CLINIC, LAB, CANTEEN = FLOORS
FLOOR_NAMES = ['一楼 · 大厅', '二楼 · 体检中心', '三楼 · 实验室', '四楼 · 食堂']
PLACES = {TOWN, WOOD, STATION, INN, BAKERY, *FLOORS}

# 集章卡：八样活动，顺序就是卡上的位置。
STAMPS = [('koi', '捞鲤鱼王'), ('ring', '套圈'), ('drums', '踩鼓'), ('race', '伙伴赛跑'), ('ferris', '摩天轮'),
          ('contest', '最可爱伙伴大赛'), ('delivery', '送货挑战'), ('photo', '红叶桥合影')]
STAMP_NAMES = dict(STAMPS)
CROWN_AT, CROWN = 5, 'maple_crown'
CARRIAGE = 'maple_carriage'
DAILY = 8                      # 每样活动每天第一次玩完给的金币

LIFT = 'sprout_lift'
LIFTS = (LIFT, 'sprout_lift_2', 'sprout_lift_3', 'sprout_lift_4')
PHOTO = 'sprout_photo'
GRANNY, GRANDPA, LIN = 'maple_granny', 'maple_grandpa', 'maple_lin'


def band_flag(i):
    """这位玩家收没收健康手环：flags[band_flag(i)] 是 'yes' 或 'no'。"""
    return 'maple_band:%d' % i


# ---- 地点 ----
def place(key, z, x, y, name, label, form='', **extra):
    # 「坐小火车」「踩鼓」本身就是动作，直接当按钮上的字；「看看……」由页面拆成「查看 + 对象」。
    if not label.startswith(('看看', '查看')):
        extra.setdefault('verb', label)
    spot(key, z, x, y, name, 'story', form, town=True, label=label, **extra)


for n, s in enumerate(STATIONS):
    place('stop_'+s['id'], TOWN, *s['wait'], s['name'], '坐小火车', stop=n)
place('stamp_desk', TOWN, 35, 15, '站长', '看集章卡', trainer=0, outfit='conductor')
place('town_painter', TOWN, 39, 17, '小画家', '让小画家画一张', trainer=5, outfit='baker')
place('long_train', TOWN, 33, 10, '远途列车', '去别的地方')
place('game_koi', TOWN, 11, 21, '捞鲤鱼王', '捞鲤鱼王', 'magikarp')
place('game_ring', TOWN, 19, 21, '套圈', '玩套圈')
place('town_granny', TOWN, 19, 29, '糖饼婆婆', '看看糖饼', trainer=7, outfit='granny')
place('game_photo', TOWN, 17, 25, '红叶桥拍照点', '合影')
place('game_contest', TOWN, 37, 29, '最可爱伙伴大赛', '报名参加')
place('game_drums', TOWN, 28, 39, '鼓台', '踩鼓')
place('game_ferris', TOWN, 23, 44, '摩天轮', '坐摩天轮')
place('game_race', TOWN, 46, 34, '伙伴赛跑', '去赛跑')
place('game_delivery', TOWN, 51, 31, '送货站', '帮忙送货')
place('event_lantern', TOWN, 18, 35, '灯笼夜', '放一盏灯')
place('event_fireworks', TOWN, 20, 38, '烟花', '放烟花')
place('event_concert', TOWN, 28, 21, '街头音乐会', '跟着拍手')
EVENTS = ['event_lantern', 'event_fireworks', 'event_concert']
EVENT_NAMES = ['灯笼夜', '烟花', '街头音乐会']
EVENT_HOURS = (17, 22)

# 镇上的人：外观、衣服、几句轮着说的话。
TALK = {
    'town_v0': (22, 25, 2, 'trainer', ['我数过了，镇上一共有九十九只猫。', '不对，刚才那只数过两遍。']),
    'town_v1': (36, 24, 4, 'rose_dress', ['我约了三个朋友，来了五个。', '多出来的两位正在吃我的冰淇淋。']),
    'town_v2': (12, 25, 1, 'fisher', ['刚钓上来的靴子，左脚的。', '右脚那只昨天钓到的，正好一双！']),
    'town_v3': (24, 34, 6, 'festival', ['我家伙伴坐摩天轮，会一直喊「哇」。', '其实喊的是我。']),
    'town_v4': (48, 24, 3, 'explorer', ['送货机器人见人就点头。', '所以我也见它就点头，已经点了一早上了。']),
    'town_v5': (53, 24, 0, 'blue_dress', ['新路灯晚上特别亮，我家窗台上天天有蛾子开会。', '它们比我们睡得还晚。']),
    'town_v6': (33, 36, 5, 'green_dress', ['赛跑那天，我的伙伴拿了第三。', '一共三只。我们庆祝了一整晚！']),
    'town_v7': (6, 30, 7, 'purple_dress', ['在这儿晾被子，会多出一股红叶味。', '小火车一过，被子还会朝你招手。']),
}
for key, (x, y, look, outfit, lines) in TALK.items():
    place(key, TOWN, x, y, '镇民', '聊两句', trainer=look, outfit=outfit)

# 枫树林的落叶堆。
LEAVES = [('leaf0', 9, 38), ('leaf1', 14, 34), ('leaf2', 28, 34), ('leaf3', 33, 21), ('leaf4', 50, 23)]
for key, x, y in LEAVES:
    place(key, WOOD, x, y, '落叶堆', '跳进去')

place('sprout_desk', LOBBY, 10, 7, '前台', '打个招呼')
for n, (key, z) in enumerate(zip(LIFTS, FLOORS)):
    place(key, z, 3, 3, '电梯', '坐电梯', floor=n)
place(PHOTO, LOBBY, 7, 3, '墙上的相框', '看看照片')
place('sprout_exam', CLINIC, 9, 6, '体检台', '给伙伴体检')
place('sprout_sort', LAB, 16, 9, '分拣台', '帮忙分拣')
place('sprout_lin', CANTEEN, 8, 8, '林知夏', '打个招呼', trainer=3, outfit='labcoat')
STAFF = {
    'sprout_s1': (CANTEEN, 14, 8, 2, ['今天又要加班。', '不过布丁也多给一个。']),
    'sprout_s2': (CANTEEN, 4, 8, 6, ['我家伙伴学会自己开冰箱了。', '现在轮到我学怎么锁冰箱。']),
    'sprout_s3': (CLINIC, 15, 4, 4, ['二楼的地板最滑，跑起来要小心。', '……我是听别人说的。']),
    'sprout_s4': (LAB, 4, 8, 1, ['这一批是薄荷味的伤药。', '上一批草莓味的，被当成果酱吃光了。']),
}
for key, (z, x, y, look, lines) in STAFF.items():
    place(key, z, x, y, '晨芽的员工', '聊两句', trainer=look, outfit='labcoat')
place('town_drawings', STATION, 5, 4, '墙上的画', '看看墙上的画')
place('town_shelf', INN, 7, 5, '奖品架', '看看奖品')

TOWN_SPOTS.update(k for k, s in SPOTS.items() if s.get('town'))
TALKERS = {**{k: v[4] for k, v in TALK.items()}, **{k: v[4] for k, v in STAFF.items()}}

# 送货：收件人、门口的格子、收到时说的话。
PARCELS = [
    ('老茶屋', 5, 14, '「是新茶壶！旧的那只，伙伴拿去当帽子了。」'),
    ('灯笼铺', 5, 21, '「红纸到了！今晚能多糊十盏灯。」'),
    ('邮局', 19, 14, '「给邮局寄包裹？……寄件人是我自己！」'),
    ('摩天轮', 23, 44, '「是新坐垫！难怪最近大家都站着下来。」'),
    ('花店', 40, 14, '「哎呀，这盆在路上开花了。」'),
]
DEPOT = (51, 31)
ROBOT_SPEED, PARCEL_TIME = 76, 200

# 给角色页用（主线程合并时并进 people.py）：都从 flags 推出来。
CARDS = {
    'lin_zhixia': dict(name='林知夏', look=(3, 'labcoat'), zone=TOWN, line='饼干要掰碎了才好分。',
                       moments=[(LIN+':0', '她把最后一块饼干掰碎，全喂给了我们的伙伴。'), (LIN+':1', '她把最后一块饼干掰碎，全喂给了我们的伙伴。')]),
    'candy_granny': dict(name='糖饼婆婆', look=(7, 'granny'), zone=TOWN, line='糖饼怎么又少了一块？',
                         moments=[(GRANNY, '围裙口袋里住着一只皮丘。婆婆说，那以后就多做一块。')]),
    'little_painter': dict(name='小画家', look=(5, 'baker'), zone=TOWN, line='站好，别动！',
                           moments=[('maple_drawing:0', '画了我们一张，贴在中央站的墙上。'), ('maple_drawing:1', '又画了一张，和上一张一样不像。')]),
    'riding_grandpa': dict(name='坐过站的爷爷', look=(0, 'grandpa'), zone=TOWN, line='我知道啊，我就是喜欢坐。',
                           moments=[(GRANDPA, '在小火车上叫醒了他。他没坐过站，他就是喜欢坐。')]),
}


def public():
    return dict(train=town_train.public(), zone=TOWN, wood=WOOD, station=STATION, inn=INN, bakery=BAKERY, floors=FLOORS,
                stalls=[list(s) for s in town_map.STALLS], fountain=list(town_map.FOUNTAIN), dock=[list(d) for d in town_map.DOCK],
                race=town_map.RACE, lagoon=list(town_map.LAGOON), stamps=[list(s) for s in STAMPS],
                parcels=[list(p[:3]) for p in PARCELS], depot=list(DEPOT), leaves=[k for k, *_ in LEAVES], lifts=list(LIFTS))


class MapleTown:
    def init_town(self):
        self.town_ride = [None, None]       # dict(car=第几节)
        self.town_wait = [None, None]       # 在哪一站等车
        self.town_off = [False, False]      # 到站就下
        self.town_play = [None, None]       # 正在玩的那一局
        self.town_job = None                # 正在送的包裹
        self.town_bubbles = {}              # 地点 -> [时刻, 话]
        self.town_fx = []                   # [编号, 种类, x, y, 时刻, 座位, 数]
        self.town_serial = 0
        self.town_toot = -9
        self.town_wave = [0, 0]
        self.town_shy = [None, None]
        self.town_push = [0, 0]
        self.town_was = [None, None]
        self.town_turn = {}

    # ---- 小工具 ----
    def town_seats(self, i):
        return [0, 1] if self.solo else [i]

    def town_friend(self, i):
        """能一起玩的另一位真人：在线、同一张图、没在打。"""
        j = 1-i
        if self.solo or self.offline[j] or self.fights[j] or self.results[j]:
            return None
        return j if self.players[j]['region'] == self.players[i]['region'] else None

    def town_say(self, key, text):
        self.town_bubbles[key] = [self.now, text]

    def town_effect(self, kind, x, y, i, n=1):
        self.town_serial += 1
        self.town_fx = self.town_fx[-15:]+[[self.town_serial, kind, round(x), round(y), round(self.now, 2), i, n]]

    def town_flag(self, name, i):
        return self.flags.get('%s:%d' % (name, i))

    def town_set(self, name, i, value='1'):
        self.flags['%s:%d' % (name, i)] = value
        self.want_save = True

    def town_event(self):
        """今天傍晚的小节目：(第几种, 开没开始)。"""
        hour = self.life.hour(self.now)
        return self.life.day(self.now) % len(EVENTS), EVENT_HOURS[0] <= hour < EVENT_HOURS[1]

    def town_visible(self, key):
        if key in EVENTS:
            n, on = self.town_event()
            return on and EVENTS[n] == key
        return True

    def town_drawing(self, i):
        text = self.town_flag('maple_drawing', i)
        if not isinstance(text, str) or text.count('|') != 3:
            return None
        form, look, outfit, seed = text.split('|')
        return dict(form=form, look=int(look), outfit=outfit, seed=int(seed)) if form in FORMS and look.isdigit() and seed.isdigit() else None

    # ---- 走过去按 A ----
    def town_touch(self, i, key):
        # 走近看过就不再被「四处找找」当成新动静；不写手记。
        self.seen[i].setdefault(key, SPOTS[key]['name'])
        p = self.players[i]
        x, y = center(SPOTS[key]['x'], SPOTS[key]['y'])
        if hypot(x-p['pos'][0], y-p['pos'][1]) > 6:
            dx, dy = x-p['pos'][0], y-p['pos'][1]
            p['face'] = (6 if dx > 0 else 2) if abs(dx) > abs(dy) else 0 if dy > 0 else 4
        if key.startswith('stop_'):
            return self.town_board(i, SPOTS[key]['stop'])
        if key.startswith('game_'):
            kind = key[5:]
            return self.town_deliver(i) if kind == 'delivery' else self.town_begin(i, kind)
        if key in EVENTS:
            return self.town_party(i, key)
        if key.startswith('leaf'):
            return self.town_jump(i, key)
        if key in TALKERS:
            n = self.town_turn.get((i, key), 0)
            self.town_turn[i, key] = n+1
            lines = TALKERS[key]
            return self.town_say(key, lines[n % len(lines)])
        if key == 'stamp_desk':
            if not self.town_flag('maple_card', i):
                self.town_set('maple_card', i)
                self.town_say(key, '「这张集章卡送你！玩一样，盖一个章。」')
            else:
                n = self.town_count(i)
                self.town_say(key, '「八个章都齐了！看见最后那节车厢了吗？」' if n == len(STAMPS) else
                              '「%d 个章了，盖得真漂亮。」' % n if n else '「不着急，慢慢玩。」')
            return self.town_begin(i, 'card')
        if key == 'town_painter':
            return self.town_begin(i, 'sitting')
        if key == 'town_granny':
            return self.town_granny(i)
        if key == 'sprout_exam':
            return self.town_begin(i, 'checkup')
        if key == 'sprout_sort':
            return self.town_begin(i, 'sort')
        if key == 'sprout_lin':
            first = not self.town_flag(LIN, i)
            self.town_say(key, '「你的伙伴一直看着我的饼干……来，掰碎了吃，别噎着。」' if first else '「又来啦？饼干给你留着呢。」')
            self.town_effect('crumbs', x, y, i)
            if first:
                self.town_set(LIN, i)
            return
        if key == 'sprout_desk':
            return self.town_say(key, '「欢迎来到晨芽生物！让每一位伙伴，都长成最好的样子。」')
        if key == 'long_train':
            return          # 客户端直接打开大地图（warp 认得这个站台）。
        self.ticket += 1
        self.panel[i] = (key, self.ticket)

    def town_granny(self, i):
        x, y = center(SPOTS['town_granny']['x'], SPOTS['town_granny']['y'])
        if GRANNY in self.flags:
            return self.town_say('town_granny', '「一块给你，一块给它。这回数目对了。」')
        n = self.town_turn.get('granny', 0)
        self.town_turn['granny'] = n+1
        if not n:
            return self.town_say('town_granny', '「一、二、三……咦，糖饼怎么又少了一块？」')
        self.flags[GRANNY] = '1'
        self.want_save = True
        self.town_effect('pocket', x, y, i)
        self.town_say('town_granny', '「原来是你呀！那以后，我多做一块。」')
        for seat in ([0] if self.solo else [0, 1]):
            if self.players[seat]['region'] == TOWN:
                self.notice(seat, '围裙口袋里钻出一只皮丘，嘴边全是糖渣。\n糖饼婆婆送了你'+self.stow(seat, 'bread', 1))

    # ---- 面板：电梯、相框、墙上的画、奖品架、手环 ----
    def town_panel(self, i, key, ticket):
        text, buttons = '', []
        title = SPOTS[key]['name'] if key in SPOTS else '前台'
        if key in LIFTS:
            here = LIFTS.index(key)
            text = '去几楼？'
            buttons = [['floor%d' % n, FLOOR_NAMES[n]] for n in range(3, -1, -1) if n != here]+[['b1', '地下一层 · 停车场']]
        elif key == PHOTO:
            text = '年轻的创始人抱着一只菊草叶，两个都笑得很开心。相框擦得很干净。'
        elif key == 'town_drawings':
            text = '小画家的画，一张都不像，一张都没舍得摘。' if any(self.town_drawing(n) for n in (0, 1)) else \
                '贴着好多张画。最下面留了两个空位，铅笔写着「给下两位」。'
        elif key == 'town_shelf':
            mine = sum(k.startswith('maple_prize:') for k in self.flags)
            text = '套圈赢来的 %d 样东西，一样一样摆好了。' % mine if mine else '架子空着。套圈摊赢来的东西，老板会送到这儿来。'
        elif key == 'sprout_band':
            text = '「今天谢谢你们来参观！这只健康手环送给你的伙伴，会数步子，也会数心跳。」'
            buttons = [['yes', '收下'], ['no', '不用了，谢谢']]
        return self.story_panel(dict(ticket=ticket, id=key, title=title, text=text, buttons=buttons, form='', level=0))

    def town_resolve(self, i, key, cmd):
        if key == 'sprout_band':
            self.town_set('maple_band', i, 'yes' if cmd == 'yes' else 'no')
            self.town_say('sprout_desk', '「戴上真好看！路上小心。」' if cmd == 'yes' else '「好的，下次再来玩！」')
            return self.town_out(i)
        if key in LIFTS and dist(center(SPOTS[key]['x'], SPOTS[key]['y']), self.players[i]['pos']) <= 60:
            if cmd == 'b1':
                return self.notice(i, '滴——地下一层要刷员工卡。')
            self.town_lift(i, int(cmd[-1]))

    def town_lift(self, i, floor):
        z = FLOORS[floor]
        x, y = SPOTS[LIFTS[floor]]['x'], SPOTS[LIFTS[floor]]['y']
        for seat in self.town_seats(i):
            self.stop(seat)
            pos = center(x, y+1)
            self.players[seat].update(region=z, pos=self.companion_landing(pos, z, seat) if seat != i else pos, face=0, moving=False)
            self.events[seat] = self.notices[seat] = None
            self.changes[seat] += 1
            if z not in self.visited[seat]:
                self.visited[seat].append(z)
        if floor and not self.town_flag('maple_tour', i):
            self.town_set('maple_tour', i)
        self.notice(i, '叮！'+FLOOR_NAMES[floor])

    def town_leaving(self, i, obj):
        """逛过楼上的人第一次出门，前台送手环。返回 True 表示先不出门。"""
        if (self.players[i]['region'] != LOBBY or obj['to'] != TOWN or band_flag(i) in self.flags
                or not self.town_flag('maple_tour', i) or getattr(self, 'town_exit', None) == i):
            return False
        self.stop(i)
        self.ticket += 1
        self.panel[i] = ('sprout_band', self.ticket)
        self.changes[i] += 1
        return True

    def town_out(self, i):
        self.town_exit = i
        try:
            self.cross(i, GATES[LOBBY][0])
        finally:
            self.town_exit = None

    # ---- 活动 ----
    def town_begin(self, i, kind):
        friend = self.town_friend(i)
        other = self.town_play[friend] if friend is not None else None
        if other and other.kind == kind:
            self.stop(i)      # 先停下再加入：join 里会安排这个人走到场地上，之后再停就不走了
            if other.join(i):
                self.town_play[i] = other
                self.notice(friend, (self.players[i].get('name') or '好友')+'来一起玩了！')
                return
            if kind in ('race', 'contest', 'checkup', 'sitting'):
                # 这几样在镇上的场地里进行，一次一场；先看着好友玩。
                return self.notice(i, '好友正在玩，先给它加个油吧！')
        self.stop(i)
        self.town_serial += 1
        self.town_wait[i] = None
        self.town_play[i] = GAMES[kind](self, i, self.rng.randrange(1 << 30))

    def town_leave(self, i):
        play = self.town_play[i]
        self.town_play[i] = None
        if play:
            play.quit(i)

    def town_stand(self, i, where):
        """赛跑时站到场子中间去看。"""
        z = self.players[i]['region']
        self.paths[i] = route(self.players[i]['pos'], center(int(where[0]), int(where[1])), z, travel=True, blocked=self.walls(i, z))

    def town_count(self, i):
        return sum('maple_stamp:%d:%s' % (i, k) in self.flags for k, _ in STAMPS)

    def town_stamp(self, i, kind):
        """盖章、当天第一次的零花钱、五个和八个的大奖。AI 同伴不盖章。"""
        if self.solo and i:
            return
        self.want_save = True
        today = str(self.life.day(self.now))
        lines = []
        if self.flags.get('maple_day:%d:%s' % (i, kind)) != today:
            self.flags['maple_day:%d:%s' % (i, kind)] = today
            self.life.coins[i] += DAILY
            lines.append('金币 +%d' % DAILY)
        key = 'maple_stamp:%d:%s' % (i, kind)
        if key not in self.flags:
            self.flags[key] = '1'
            self.town_set('maple_card', i)
            n = self.town_count(i)
            lines.insert(0, '集章卡盖上了「%s」 %d / %d' % (STAMP_NAMES[kind], n, len(STAMPS)))
            self.town_effect('stamp', *self.players[i]['pos'], i, n)
            if n >= CROWN_AT and CROWN not in self.life.wardrobe[i]:
                self.life.wardrobe[i].append(CROWN)
                self.players[i].setdefault('accessories', {})['head'] = CROWN
                lines.append('五个章！红叶头饰戴上了')
            if n == len(STAMPS) and CARRIAGE not in self.flags:
                self.flags[CARRIAGE] = '1'
                text = '小火车多挂了一节新车厢，上面写着我们俩的名字。'
                for seat in ([0] if self.solo else [0, 1]):
                    self.record(seat, text)
                    self.keep(seat, 'maple_carriage', '我们的车厢', text)
                    if seat != i:
                        self.notice(seat, text)
                lines.append(text)
        if lines:
            self.notice(i, '\n'.join(lines))

    def town_finished(self, i, play):
        if play.stamp:
            self.town_stamp(i, play.kind)
        if play.kind == 'photo' and play.snap:
            names = [self.players[n].get('name') or '好友' for n in ([0, 1] if self.solo else play.seats)]
            self.keep(i, 'maple_photo', '红叶桥合影', '、'.join(names)+'，还有伙伴们，在红叶老桥上。', snap=play.snap)
        elif play.kind == 'checkup':
            card = checkup(self.players[i]['lead'])
            name = FORMS[self.players[i]['lead']]
            self.keep(i, 'maple_checkup', name+'的体检卡', '，'.join('%s：%s' % (a, b) for a, b in card['rows'])+'。医嘱：'+card['advice']+'。')
            today = str(self.life.day(self.now))
            if self.flags.get('maple_day:%d:checkup' % i) != today:
                self.flags['maple_day:%d:checkup' % i] = today
                self.notice(i, '体检卡收进了手记\n送你'+self.stow(i, 'salve', 1))
            self.want_save = True
        elif play.kind == 'sitting':
            p = self.players[i]
            self.town_set('maple_drawing', i, '|'.join([p['lead'], str(p['look']), str(p.get('outfit', '')), str(self.rng.randrange(1000))]))
            self.town_say('town_painter', '「贴到车站墙上去！」')

    def town_prize(self, i, kind):
        self.flags['maple_prize:%d:%s' % (i, kind)] = '1'
        self.want_save = True

    # ---- 傍晚的小节目、落叶堆 ----
    def town_party(self, i, key):
        x, y = self.players[i]['pos']
        kind = key[6:]
        if any(q[1] == kind and q[5] == i and self.now-q[4] < .7 for q in self.town_fx):
            return
        self.town_effect(kind, x, y, i, self.rng.randrange(6))

    def town_jump(self, i, key):
        x, y = center(SPOTS[key]['x'], SPOTS[key]['y'])
        mine = [q for q in self.town_fx if q[1] == key and self.now-q[4] < 1.6]
        if any(q[5] == i for q in mine):
            return
        # 好友刚跳过（或 AI 同伴就在旁边）：两个人的叶子飞得更高。
        both = bool(mine) or self.solo and dist(self.players[1]['pos'], (x, y)) < 110
        self.town_effect(key, x, y, i, 2 if both else 1)

    # ---- 送货 ----
    def town_deliver(self, i):
        job = self.town_job
        if job and not job.get('end'):
            if i not in job['seats']:
                job['seats'].append(i)
                return self.notice(i, '一起送！包裹是给'+PARCELS[job['to']][0]+'的。')
            return self.notice(i, '包裹在你手上呢！去'+PARCELS[job['to']][0]+'吧。')
        last = job['to'] if job else -1
        to = self.rng.choice([n for n in range(len(PARCELS)) if n != last])
        name, x, y, _ = PARCELS[to]
        start = center(DEPOT[0]+1, DEPOT[1])
        self.town_job = dict(to=to, seats=[i], start=self.now, robot=list(start), face=0, robotDone=0, end=0, won=None,
                             path=route(start, center(x, y), TOWN, travel=True, blocked=set()))
        self.notice(i, '把包裹送到'+name+'！\n小机器人也领了一个，看看谁先到。')

    def tick_job(self, dt):
        job = self.town_job
        if not job:
            return
        name, x, y, thanks = PARCELS[job['to']]
        goal = center(x, y)
        if job['path'] and self.now-job['start'] > 1.2:
            cars = [town_train.car(self.now, n) for n in range(self.town_cars())]
            u, v = job['path'][-1]
            px, py = job['robot']
            far = hypot(u-px, v-py)
            # 小机器人很守规矩：火车没过去，就在道口前面等着。
            ahead = (px+(u-px)/max(1, far)*20, py+(v-py)/max(1, far)*20)
            near = any(dist(ahead, c[:2]) < 44 and dist(ahead, c[:2]) < dist((px, py), c[:2])+6 for c in cars)
            if not near:
                k = min(1, ROBOT_SPEED*dt/max(.01, far))
                job['robot'] = [px+(u-px)*k, py+(v-py)*k]
                job['face'] = (6 if u > px else 2) if abs(u-px) > abs(v-py) else 0 if v > py else 4
                if k == 1:
                    job['path'].pop()
            if not job['path']:
                job['robotDone'] = self.now
                if not job['end']:
                    for i in job['seats']:
                        self.notice(i, '小机器人先到了，它在门口等着你。')
        if job['end']:
            if self.now-job['end'] > (6 if job['robotDone'] else 45):
                self.town_job = None
            return
        carriers = [i for i in job['seats'] if not self.offline[i] and self.players[i]['region'] in PLACES]
        if not carriers or self.now-job['start'] > PARCEL_TIME:
            for i in job['seats']:
                self.notice(i, '小机器人把包裹捎过去了，还朝你挥了挥手。')
            self.town_job = None
            return
        if any(self.players[i]['region'] == TOWN and not self.town_ride[i] and dist(self.players[i]['pos'], goal) < 34 for i in carriers):
            job['end'] = self.now
            job['won'] = not job['robotDone']
            line = '比小机器人先到！' if job['won'] else '也送到了！小机器人和你碰了碰拳。'
            for i in job['seats']:
                self.town_stamp(i, 'delivery')
                old = self.notices[i][1] if self.notices[i] and self.notices[i][0] == self.now else ''
                self.notice(i, line+'\n'+thanks+('\n'+old if old else ''))
            self.town_effect('parcel', *goal, job['seats'][0])

    # ---- 小火车 ----
    def town_platform(self, i):
        """站在中央站的远途站台上：可以打开大地图，坐车去已经点亮路牌的地方（signs.warp）。"""
        s = SPOTS['long_train']
        return self.players[i]['region'] == TOWN and dist(self.players[i]['pos'], center(s['x'], s['y'])) <= 60

    def town_cars(self):
        return town_train.CARS+(CARRIAGE in self.flags)

    def town_board(self, i, n):
        _, stop, _, left = town_train.state(self.now)
        self.stop(i)
        if stop == n and left > .5:
            return self.town_hop(i)
        self.town_wait[i] = n
        self.notice(i, '小火车还有 %d 秒到%s，在这儿等一等。' % (round(town_train.eta(self.now, n)), STATIONS[n]['name']))

    def town_hop(self, i):
        friend = self.town_friend(i)
        car = self.town_ride[friend]['car'] if friend is not None and self.town_ride[friend] else 1
        for seat in self.town_seats(i):
            self.stop(seat)
            self.town_ride[seat] = dict(car=car, since=self.now)
            self.town_wait[seat], self.town_off[seat] = None, False
            self.players[seat]['moving'] = False
        if friend is not None and self.town_ride[friend]:
            self.notice(friend, (self.players[i].get('name') or '好友')+'坐到你旁边了。')

    def town_station(self, i):
        """现在下车该站在哪儿：停着就是这一站，路上就是最近的一站。"""
        d, stop, _, _ = town_train.state(self.now)
        if stop is None:
            gap = lambda n: min((d-town_map.STOPS[n]) % town_map.LENGTH, (town_map.STOPS[n]-d) % town_map.LENGTH)
            stop = min(range(len(STATIONS)), key=gap)
        return stop, center(*STATIONS[stop]['land'])

    def town_alight(self, i, quiet=False):
        if not self.town_ride[i]:
            return
        n, pos = self.town_station(i)
        for seat in self.town_seats(i):
            self.town_ride[seat] = None
            self.town_off[seat] = False
            if self.players[seat]['region'] == TOWN:
                self.players[seat].update(pos=pos.copy() if seat == i else self.companion_landing(pos, TOWN, seat), face=0, moving=False)
            self.paths[seat].clear()
        self.refresh = 0
        if not quiet:
            self.notice(i, STATIONS[n]['name']+'到了。')

    def town_saved(self):
        """存档用的玩家：还坐在车上的，记成站在最近的车站。"""
        out = []
        for i, p in enumerate(self.players):
            out.append(dict(p, pos=self.town_station(i)[1]) if self.town_ride[i] and p['region'] == TOWN else p)
        return out

    def town_ride_key(self, i, k):
        ride = self.town_ride[i]
        _, stop, following, left = town_train.state(self.now)
        if k == 'a':
            if ride['car'] == 0:
                if self.now-self.town_toot > 1.2:
                    self.town_toot = self.now
            else:
                self.town_wave[i] = self.now
        elif k == 'x':
            for seat in self.town_seats(i):
                self.town_ride[seat]['car'] = (self.town_ride[seat]['car']+1) % self.town_cars()
        elif k == 'y' and ride['car'] == 2:
            n = self.town_turn.get(('grandpa', i), 0)
            self.town_turn['grandpa', i] = n+1
            self.town_say('grandpa', '「我知道啊，我就是喜欢坐。」' if n % 2 else '「嗯……到哪儿了？」')
            if n % 2 and GRANDPA not in self.flags:
                self.flags[GRANDPA] = '1'
                self.want_save = True
        elif k == 'b':
            if stop is not None:
                return self.town_alight(i)
            self.town_off[i] = not self.town_off[i]
            self.notice(i, '下一站'+STATIONS[following]['name']+'下车。' if self.town_off[i] else '不下了，再坐一会儿。')

    def tick_ride(self):
        _, stop, _, left = town_train.state(self.now)
        for i, p in enumerate(self.players):
            if self.solo and i:
                break
            ride, wait = self.town_ride[i], self.town_wait[i]
            if ride:
                if p['region'] != TOWN:
                    for seat in self.town_seats(i):
                        self.town_ride[seat] = None
                elif self.offline[i] or self.fights[i] or self.results[i] or self.town_off[i] and stop is not None:
                    self.town_alight(i, quiet=self.offline[i])
                continue
            if wait is None:
                continue
            here = center(*STATIONS[wait]['wait'])
            if p['region'] != TOWN or self.offline[i] or self.fights[i] or dist(p['pos'], here) > 76:
                self.town_wait[i] = None
            elif stop == wait and left > .5 and not self.panel[i]:
                self.town_hop(i)
        for i, ride in enumerate(self.town_ride):
            if ride:
                x, y, _ = town_train.car(self.now, ride['car'])
                self.players[i].update(pos=[x, y], moving=False)

    def tick_nudge(self, dt):
        """站在铁轨上的人和伙伴，被车头轻轻让到一边。"""
        for z in {p['region'] for p in self.players} & {TOWN, WOOD}:
            cars = [town_train.car(self.now, n) for n in range(self.town_cars())] if z == TOWN else town_train.wood_cars(self.now)
            if not cars:
                continue
            for i, p in enumerate(self.players):
                if p['region'] != z or self.town_ride[i] or self.fights[i]:
                    continue
                walls = self.walls(i, z)
                to = town_train.nudge(p['pos'], cars, lambda q: clear(q, z, walls), 260*dt)
                if to:
                    p['pos'] = to
                    self.refresh = 0
                    if self.now-self.town_push[i] > 6 and not self.town_play[i]:
                        self.notice(i, '呜——车头轻轻把你让到了一边。')
                    self.town_push[i] = self.now
            walls = self.wild_walls(z)
            for m in self.local[z].values():
                to = town_train.nudge(m['pos'], cars, lambda q: clear(q, z, walls), 260*dt)
                if to:
                    m['pos'] = to

    # ---- 主循环、按键、视图 ----
    def tick_town(self, dt):
        for i, p in enumerate(self.players):
            z = p['region']
            if z != self.town_was[i]:
                # 走进一楼大厅、领头的正好是拉普拉斯：客户端照这个时刻画那位研究员（不说破）。
                self.town_shy[i] = round(self.now, 2) if z == LOBBY and p['lead'] == 'lapras' and self.town_was[i] not in FLOORS else \
                    self.town_shy[i] if z in FLOORS else None
                self.town_was[i] = z
            play = self.town_play[i]
            if play and (self.fights[i] or self.results[i] or self.offline[i] or z not in PLACES):
                self.town_leave(i)
        for play in dict.fromkeys(p for p in self.town_play if p):
            play.tick(dt)
            if play.phase == 'play':
                # 手里有活动时画面跟得紧一点。
                self.refresh = min(self.refresh, self.last_refresh+.05)
        if any(p['region'] in (TOWN, WOOD) for p in self.players):
            self.tick_ride()
            self.tick_nudge(dt)
        elif any(self.town_ride):
            self.town_ride = [None, None]
        self.tick_job(dt)
        if self.town_fx and self.now-self.town_fx[0][4] > 9:
            self.town_fx.pop(0)

    def town_hold(self, i):
        """坐在车上、正在玩：不走路（赛跑开场自己走到场边除外）。"""
        return bool(self.town_ride[i] or self.town_play[i] and not self.paths[i])

    def town_busy(self, i):
        return bool(self.town_ride[i] or self.town_play[i])

    HELD = ('axis', 'move', 'approach', 'interact', 'site', 'warp', 'fly', 'sign', 'challenge', 'throw', 'fish', 'reel', 'skill',
            'shortcut', 'search', 'meet', 'sneak', 'duel', 'joinWild', 'rest', 'buy')

    def town_act(self, i, action, value):
        """返回 True 表示这个动作由镇子处理完了。"""
        play, ride = self.town_play[i], self.town_ride[i]
        if action == 'town':
            if self.fights[i] or self.results[i]:
                return True
            k = value[0] if isinstance(value, list) and value and isinstance(value[0], str) else value if isinstance(value, str) else None
            if k == 'hit' and play and play.kind == 'drums' and len(value) == 2:
                if value[1] in ('left', 'right'):
                    play.key(i, value[1])
            elif k in ('a', 'b', 'x', 'y', 'left', 'right'):
                if play:
                    if k == 'b' and play.kind != 'card':
                        self.town_leave(i)
                    else:
                        play.key(i, k)
                elif ride:
                    self.town_ride_key(i, k)
                elif k == 'b':
                    self.town_wait[i] = None
            return True
        if action == 'dismiss' and self.panel[i] and self.panel[i][0] == 'sprout_band':
            # 没选就走：这次不问了，下回出门再送。
            self.panel[i] = None
            self.town_out(i)
            return True
        if not play and not ride or action not in self.HELD:
            return False
        if action == 'axis' and play and isinstance(value, list) and len(value) in (2, 3) and \
                all(type(n) in (int, float) and -1 <= n <= 1 for n in value[:2]):
            play.axis(i, value[0], value[1])
        return True

    def town_view(self, i):
        z = self.players[i]['region']
        if z not in PLACES:
            return None
        n, on = self.town_event()
        play = self.town_play[i]
        other = self.town_play[1-i]
        out = dict(t=round(self.now, 3), cars=self.town_cars(), event=EVENTS[n][6:], eventOn=on, eventName=EVENT_NAMES[n],
                   rides=[None if not r else dict(car=r['car'], wave=round(self.town_wave[k], 2)) for k, r in enumerate(self.town_ride)],
                   off=self.town_off[i], toot=round(self.town_toot, 2),
                   says=[[k, v[1]] for k, v in self.town_bubbles.items() if self.now-v[0] < 5],
                   fx=[q for q in self.town_fx if self.now-q[4] < 9],
                   stamps=[k for k, _ in STAMPS if 'maple_stamp:%d:%s' % (i, k) in self.flags],
                   card=bool(self.town_flag('maple_card', i)))
        if CARRIAGE in self.flags:
            out['names'] = [p.get('name') or '' for p in self.players]
        if self.town_wait[i] is not None:
            out['wait'] = [self.town_wait[i], round(town_train.eta(self.now, self.town_wait[i]), 1)]
        if GRANNY in self.flags:
            out['granny'] = True
        if play:
            out['play'] = play.view(i)
        if other and other is not play and self.players[1-i]['region'] == z and other.kind != 'card':
            out['other'] = dict(kind=other.kind, phase=other.phase, seats=list(other.seats), t=round(other.t, 2), **other.state())
        job = self.town_job
        if job and z == TOWN:
            name, x, y, _ = PARCELS[job['to']]
            out['job'] = dict(name=name, x=x, y=y, robot=[round(v) for v in job['robot']], face=job['face'], arrived=bool(job['robotDone']),
                              mine=i in job['seats'], done=bool(job['end']), seats=job['seats'])
        if z == LOBBY and self.town_shy[i] is not None:
            out['shy'] = self.town_shy[i]
        if z in (STATION, TOWN):
            out['drawings'] = [d for d in (self.town_drawing(n) for n in (0, 1)) if d]
        if z == INN:
            out['prizes'] = [k.split(':')[1:] for k in self.flags if k.startswith('maple_prize:')]
        return out
