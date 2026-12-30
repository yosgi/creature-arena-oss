"""Maple town: the running train, eight small games, evening events, a few short stories and
Sprout Biotech.
- Terrain and track are in town_map.py, the timetable in town_train.py, the rules of each game in
town_games.py.
- This module registers the places and handles riding, being nudged by the train, starting and
ending games, the stamp card with its prizes, deliveries, leaf piles in the maple wood, the prize
shelf at the inn, the pictures in the station, and the lift, check-up and wristband at Sprout
Biotech.
- The main story (scenes 22 to 26: the station master, the lap, the roof, the wristband) and its goals are in
maple_story.py. Shared progress is in flags; keys with a seat
number (maple_xxx:0, maple_xxx:1) are per player.
- What seems wrong at Sprout Biotech is only drawn by the client, or slips out in what its people say
(stories/sprout.py for the upper floors); write no journal lines or cards about it. Later chapters may use two things: whether the wristband was accepted
(band_flag(i), 'yes' or 'no', missing if never asked) and the lift (LIFT).
"""
from math import dist, hypot

from activities.town_games import GAMES
from creatures.field_data import FORMS
from i18n import listing, say
from stories import maple_eggs
from stories.episode import Episode
from stories.maple_eggs import LINES_OF, TASTING, MapleEggs
from stories.maple_folk import DRIVER, HOME, PEOPLE, MapleFolk
from stories.maple_story import ASKED, BOARD, GYM, HINT, HIS_CAR, LOST, ONCE, RAILING, RAILS, ROOF, TALKS, VIEW, MapleStory
from world import town_map
from world import town_train
from world.places import SPOTS
from world.regions import GATES, OUTDOORS, Z, center, clear, neighbours, route
from world.town_map import STATIONS
from world.zones import TOWER

TOWN, WOOD = Z('maple_bridge'), Z('maple_wood')
STATION, INN, BAKERY = Z('room.maple_station'), Z('room.homing_tent'), Z('room.maple_bakery')
FLOORS = [Z(k) for k in TOWER]
LOBBY, CLINIC, LAB, CANTEEN = FLOORS[:4]
FLOOR_NAMES = ['一楼 · 大厅', '二楼 · 体检中心', '三楼 · 研发室', '四楼 · 食堂', '五楼 · 展示厅',
               '六楼 · 档案室', '七楼 · 屋顶花园']
PLACES = {TOWN, WOOD, STATION, INN, BAKERY, *FLOORS}
TOWN_HOUSES = {gate['to'] for gate in GATES[TOWN] if gate['to'] >= OUTDOORS}  # every house of the town

# The stamp card: eight games, in the order of their places on the card.
STAMPS = [('koi', '捞鲤鱼王'), ('ring', '套圈'), ('drums', '踩鼓'), ('race', '伙伴赛跑'), ('ferris', '摩天轮'),
          ('contest', '最可爱伙伴大赛'), ('delivery', '送货挑战'), ('photo', '红叶桥合影')]
STAMP_NAMES = dict(STAMPS)
CROWN_AT, CROWN = 5, 'maple_crown'
CARRIAGE = 'maple_carriage'
CLOSING = .8  # seconds after the last page of a game in which a press begins none
DAILY = 8  # coins for the first round of each game per day

LIFT = 'sprout_lift'
LIFTS = (LIFT, *('sprout_lift_%d' % (n+1) for n in range(1, len(FLOORS))))
PHOTO = 'sprout_photo'
GRANNY, GRANDPA, LIN = 'maple_granny', 'maple_grandpa', 'maple_lin'


def band_flag(i):
    """Flag key for the health wristband of this player: 'yes' or 'no'."""
    return 'maple_band:%d' % i


# Places: (arguments, properties) for places.spot, in order.
ROWS = []
# Games whose place is not called game_ plus their name.
INDOORS = {'sitting': 'town_painter', 'checkup': 'sprout_exam', 'sort': 'sprout_sort'}
# Pixels at which a game can be entered: two players fit side by side.
GAME_REACH = 50


def place(key, z, x, y, name, label, form='', **extra):
    """Note a place of the town; register() adds them all."""
    # A label that is already an action ("ride the train") is the button text itself; for "look at
    # ..." the page adds the verb.
    if not label.startswith(('看看', '查看')):
        extra.setdefault('verb', label)
    ROWS.append(((key, z, x, y, name, 'story', form), dict(extra, town=True, label=label)))


for n, s in enumerate(STATIONS):
    place('stop_'+s['id'], TOWN, *s['wait'], s['name'], '坐小火车', stop=n, reach=GAME_REACH)
place('stamp_desk', TOWN, 35, 15, '站长', '看集章卡', trainer=0, outfit='maple_master')
place(BOARD, TOWN, 28, 13, '时刻板', '看看时刻板')
place('town_painter', TOWN, 39, 17, '小画家', '让小画家画一张', trainer=5, outfit='maple_painter')
place('long_train', TOWN, 33, 10, '远途列车', '去别的地方')
place('game_koi', TOWN, 11, 21, '捞鲤鱼王', '捞鲤鱼王', 'magikarp', reach=GAME_REACH)
place('game_ring', TOWN, 19, 21, '套圈', '玩套圈', reach=GAME_REACH)
place('town_granny', TOWN, 19, 29, '糖饼婆婆', '看看糖饼', trainer=7, outfit='maple_granny')
# The photographer stands beside the bridge: both ends of the planks and the camera count.
place('game_photo', TOWN, 17, 25, '红叶桥拍照点', '合影', reach=66)
place('game_contest', TOWN, 37, 29, '最可爱伙伴大赛', '报名参加', reach=GAME_REACH)
place('game_drums', TOWN, 28, 39, '鼓台', '踩鼓', reach=GAME_REACH)
place('game_ferris', TOWN, 23, 44, '摩天轮', '坐摩天轮', reach=GAME_REACH)
place('game_race', TOWN, 46, 34, '伙伴赛跑', '去赛跑', reach=GAME_REACH)
# Beside the depot's door, so that the door can be used.
place('game_delivery', TOWN, 54, 31, '送货站', '帮忙送货')
place('event_lantern', TOWN, 18, 35, '灯笼夜', '放一盏灯')
place('event_fireworks', TOWN, 20, 38, '烟花', '放烟花')
place('event_concert', TOWN, 28, 21, '街头音乐会', '跟着拍手')
EVENTS = ['event_lantern', 'event_fireworks', 'event_concert']
EVENT_NAMES = ['灯笼夜', '烟花', '街头音乐会']
EVENT_HOURS = (17, 22)

# The people of the street move about (maple_folk.py); this is where they are first.
for key, (name, look, outfit, *places) in PEOPLE.items():
    place(key, TOWN, *next(p for p in places if p != HOME)[0], name, '对话', trainer=look, outfit=outfit)

# Leaf piles in the maple wood.
LEAVES = [('leaf0', 9, 38), ('leaf1', 14, 34), ('leaf2', 28, 34), ('leaf3', 33, 21),
          ('leaf4', 50, 23)]
for key, x, y in LEAVES:
    place(key, WOOD, x, y, '落叶堆', '跳进去')

place('sprout_desk', LOBBY, 10, 7, '前台', '打个招呼')
for n, (key, z) in enumerate(zip(LIFTS, FLOORS)):
    place(key, z, 3, 3, '电梯', '坐电梯', floor=n)
place(PHOTO, LOBBY, 10, 3, '墙上的相框', '看看照片')
place(TASTING, GYM, 21, 14, '招试菜员', '看看那张纸')
place('sprout_exam', CLINIC, 9, 6, '体检台', '给伙伴体检')
place('sprout_sort', LAB, 16, 9, '分拣台', '帮忙分拣')
place('sprout_lin', CANTEEN, 8, 8, '林知夏', '打个招呼', trainer=3, outfit='labcoat')
STAFF = {
    'sprout_s1': (CANTEEN, 14, 8, 2, ['今天又要加班。', '不过布丁也多给一个。',
                                      '有几位同事从来不上来吃饭。……说起来，我也没见过他们下班。']),
    'sprout_s2': (CANTEEN, 4, 8, 6, ['我家伙伴学会自己开冰箱了。', '现在轮到我学怎么锁冰箱。']),
    'sprout_s3': (CLINIC, 15, 4, 4, ['二楼的地板最滑，跑起来要小心。', '……我是听别人说的。',
                                     '排队的伙伴都特别乖。今天也没有一只吵着要回家。']),
    'sprout_s4': (LAB, 4, 8, 1, ['这一批是薄荷味的伤药。', '上一批草莓味的，被当成果酱吃光了。',
                                 '营养膏的配方不归我们写，是从楼下送上来的。', '楼下？楼下是停车场呀。……对哦。']),
}
for key, (z, x, y, look, lines) in STAFF.items():
    place(key, z, x, y, '晨芽的员工', '对话', trainer=look, outfit='labcoat')
place(VIEW, ROOF, *RAILING, '北边的栏杆', '看看铁轨')
place('town_drawings', STATION, 11, 4, '墙上的画', '看看墙上的画')
place('town_shelf', INN, 7, 5, '奖品架', '看看奖品')

TOWN_SPOTS = {*(row[0] for row, _ in ROWS), *LINES_OF}
TALKERS = {k: v[4] for k, v in STAFF.items()}

# Deliveries: receiver, cell at the door, line when receiving.
PARCELS = [
    ('老茶屋', 5, 14, '「是新茶壶！旧的那只，伙伴拿去当帽子了。」'),
    ('灯笼铺', 5, 21, '「红纸到了！今晚能多糊十盏灯。」'),
    ('邮局', 19, 14, '「给邮局寄包裹？……寄件人是我自己！」'),
    ('摩天轮', 23, 44, '「是新坐垫！难怪最近大家都站着下来。」'),
    ('花店', 40, 14, '「哎呀，这盆在路上开花了。」'),
]
DEPOT = (51, 31)
ROBOT_SPEED, PARCEL_TIME = 76, 200

# Character cards (format in people.py).
CARDS = {
    'lin_zhixia': dict(name='林知夏', look=(3, 'labcoat'), zone=TOWN, line='饼干要掰碎了才好分。',
                       moments=[(LIN+':0', '她把最后一块饼干掰碎，全喂给了我们的伙伴。'),
                                (LIN+':1', '她把最后一块饼干掰碎，全喂给了我们的伙伴。')]),
    'candy_granny': dict(name='糖饼婆婆', look=(7, 'granny'), zone=TOWN, line='糖饼怎么又少了一块？',
                         moments=[(GRANNY, '围裙口袋里住着一只皮丘。婆婆说，那以后就多做一块。')]),
    'little_painter': dict(name='小画家', look=(5, 'baker'), zone=TOWN, line='站好，别动！',
                           moments=[('maple_drawing:0', '画了我们一张，贴在中央站的墙上。'),
                                    ('maple_drawing:1', '又画了一张，和上一张一样不像。')]),
    'riding_grandpa': dict(name='坐过站的爷爷', look=(0, 'grandpa'), zone=TOWN, line='我知道啊，我就是喜欢坐。',
                           moments=[(GRANDPA, '在小火车上叫醒了他。他没坐过站，他就是喜欢坐。')]),
}


def decorate(f, i, spots):
    """What the main key is for where several things are close together."""
    p = f.players[i]
    if p['region'] != TOWN:
        return
    stopped = town_train.state(f.rail_time())[1]
    for s in spots:
        near = dist(p['pos'], center(s['x'], s['y']))
        # The line about the freight train comes before the flaps of the same board.
        if s['id'] == BOARD and near <= 46:
            s['first'] = True
        # Whoever waits for the little train is not kept from it by somebody who stops beside them.
        elif s.get('stop') is not None and near <= GAME_REACH and (stopped == s['stop'] or f.town_wait[i] == s['stop']):
            s['first'] = True


def register(places):
    for row, extra in ROWS:
        places.spot(*row, **extra)
    maple_eggs.register(places)


def street_people(field, z):
    if z != TOWN:
        return ()
    out = [*field.maple_folk_stand(), *(center(x, y) for x, y, *_ in town_map.SITTERS)]
    for key, (dx, dy) in town_map.KEEPERS.items():
        x, y = center(SPOTS[key]['x'], SPOTS[key]['y'])
        out.append([x+dx, y+dy])
    return out


def public():
    wheel = SPOTS['game_ferris']
    # sights: large things without a door that somebody is sent to, for the map page.
    return dict(train=town_train.public(), sights=[dict(name=wheel['name'], x=wheel['x'], y=wheel['y'])], zone=TOWN, wood=WOOD, station=STATION, inn=INN,
                bakery=BAKERY, floors=FLOORS, stalls=[list(s) for s in town_map.STALLS],
                sitters=[list(s) for s in town_map.SITTERS],
                fountain=list(town_map.FOUNTAIN), dock=[list(d) for d in town_map.DOCK],
                race=town_map.RACE, lagoon=list(town_map.LAGOON), stamps=[list(s) for s in STAMPS],
                parcels=[list(p[:3]) for p in PARCELS], depot=list(DEPOT),
                leaves=[k for k, *_ in LEAVES], lifts=list(LIFTS))


class MapleTown(MapleStory, MapleEggs, MapleFolk):
    def init_town(self):
        self.init_maple_story()
        self.init_maple_eggs()
        self.init_maple_folk()
        self.town_ride = [None, None]  # dict(car=number of the car)
        self.town_wait = [None, None]  # the stop where one waits for the train
        self.town_off = [False, False]  # get off at the next stop
        self.town_play = [None, None]  # the round being played
        self.town_job = None  # the parcel being delivered
        self.town_bubbles = {}  # place -> [time, line]
        self.town_fx = []  # [number, kind, x, y, time, seat, value]
        self.town_serial = 0
        self.town_toot = -9
        self.town_wave = [0, 0]
        self.town_shy = [None, None]
        self.town_push = [0, 0]
        self.town_shut = [(-9, None), (-9, None)]  # when each closed the last page of which game; '*': no game begins
        self.town_was = [None, None]
        self.town_turn = {}

    def town_seats(self, i):
        return [0, 1] if self.solo else [i]

    def town_friend(self, i):
        """Another human who can join: online, on the same map and not in a battle."""
        j = 1-i
        if self.solo or self.offline[j] or self.fights[j] or self.results[j]:
            return None
        return j if self.players[j]['region'] == self.players[i]['region'] else None

    def town_say(self, key, text):
        self.town_bubbles[key] = [self.now, text]

    def town_effect(self, kind, x, y, i, n=1):
        self.town_serial += 1
        self.town_fx = self.town_fx[-15:]+[[self.town_serial, kind, round(x), round(y),
                                            round(self.now, 2), i, n]]

    def town_flag(self, name, i):
        return self.flags.get('%s:%d' % (name, i))

    def town_set(self, name, i, value='1'):
        self.flags['%s:%d' % (name, i)] = value
        self.want_save = True

    def town_event(self):
        """This evening's event: (which one, has it started)."""
        hour = self.life.hour(self.now)
        return self.life.day(self.now) % len(EVENTS), EVENT_HOURS[0] <= hour < EVENT_HOURS[1]

    def town_visible(self, key):
        if key in EVENTS:
            n, on = self.town_event()
            return on and EVENTS[n] == key
        if key in LINES_OF:
            return self.maple_pair_there(key)
        if key in PEOPLE:
            return self.maple_folk_there(key)
        return True

    def town_drawing(self, i):
        text = self.town_flag('maple_drawing', i)
        if not isinstance(text, str) or text.count('|') != 3:
            return None
        form, look, outfit, seed = text.split('|')
        return (dict(form=form, look=int(look), outfit=outfit, seed=int(seed)) if form in FORMS
                and look.isdigit() and seed.isdigit() else None)

    def town_touch(self, i, key):
        # A place someone walked up to is no longer news for "look around"; no journal line.
        self.seen[i].setdefault(key, SPOTS[key]['name'])
        p = self.players[i]
        x, y = self.maple_folk_of(key)['pos'] if key in PEOPLE else center(SPOTS[key]['x'], SPOTS[key]['y'])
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
        if key in LINES_OF:
            return self.maple_pair_talk(i, key)
        if key in TALKERS or key in PEOPLE:
            n = self.town_turn.get((i, key), 0)
            self.town_turn[i, key] = n+1
            lines = TALKERS.get(key) or self.maple_folk_lines(i, key)
            return self.town_say(key, lines[n % len(lines)])
        if key == BOARD:
            return self.town_say(key, '往北的货车那一行还空着。站长说，一排上就来叫我们。' if self.has_read(i, LOST) else
                                 '往北的货车那一行还空着，没写几点开。')
        if key == VIEW:
            if self.maple_wants(i) == RAILS:
                return self.tide_open(i, RAILS)
            return self.town_say(key, '铁轨穿过树林，一直往北，看不到头。')
        if key == 'stamp_desk':
            if self.maple_master(i):
                return
            if not self.town_flag('maple_card', i):
                self.town_set('maple_card', i)
                self.town_say(key, '「这张集章卡送你！玩一样，盖一个章。」')
            else:
                n = self.town_count(i)
                self.town_say(key, '「八个章都齐了！看见最后那节车厢了吗？」' if n == len(STAMPS) else
                              say('「{n} 个章了，盖得真漂亮。」', n=n) if n else '「不着急，慢慢玩。」')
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
            return  # the client opens the world map itself (warp knows this platform)
        if key == TASTING:
            self.taster_read(i)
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
            self.big(seat, say('围裙口袋里钻出一只皮丘，嘴边全是糖渣。\n糖饼婆婆送了你{item}',
                               item=self.stow(seat, 'bread', 1)))

    @staticmethod
    def town_floors():
        return FLOORS

    # Panels: lift, picture frames, wall pictures, prize shelf, wristband.
    def town_panel(self, i, key, ticket):
        if key in TALKS:
            return self.maple_panel(i, key, ticket)
        text, buttons = '', []
        title = SPOTS[key]['name'] if key in SPOTS else '前台'
        if key in LIFTS:
            here = LIFTS.index(key)
            text = '去几楼？'
            buttons = [['floor%d' % n, FLOOR_NAMES[n]] for n in range(len(FLOORS)-1, -1, -1)
                       if n != here]+[['b1', '地下一层 · 停车场']]
        elif key == PHOTO:
            text = '年轻的创始人抱着一只菊草叶，两个都笑得很开心。相框擦得很干净。'
        elif key == TASTING:
            text = self.taster_notice()
        elif key == 'town_drawings':
            text = ('小画家的画，一张都不像，一张都没舍得摘。' if any(self.town_drawing(n) for n in (0, 1))
                    else '贴着好多张画。最下面留了两个空位，铅笔写着「给下两位」。')
        elif key == 'town_shelf':
            mine = sum(k.startswith('maple_prize:') for k in self.flags)
            text = say('套圈赢来的 {n} 样东西，一样一样摆好了。', n=mine) if mine else '架子空着。套圈摊赢来的东西，老板会送到这儿来。'
        elif key == 'sprout_band':
            text = '「今天谢谢你们来参观！这只健康手环送给你的伙伴，会数步子，也会数心跳。」'
            buttons = [['yes', '收下'], ['no', '不用了，谢谢']]
        point = self.story_panel(dict(ticket=ticket, id=key, title=title, text=text, buttons=buttons,
                                      form='', level=0))
        if key == 'sprout_band':
            point['photo'] = 'band'  # shown above the words (showPhoto in web/field/dialogue.js)
        return point

    def town_resolve(self, i, key, cmd):
        if key == 'sprout_band':
            return self.band_answer(i, cmd)
        if (key in LIFTS
            and dist(center(SPOTS[key]['x'], SPOTS[key]['y']), self.players[i]['pos']) <= 60):
            if cmd == 'b1':
                return self.notice(i, '滴——地下一层要刷员工卡。')
            # Whoever chose the floor goes there as well, also when the friend had called the lift.
            chose = self.pressing is not None and self.pressing != i
            self.following = i if chose else None
            try:
                self.town_lift(i, int(cmd[-1]))
            finally:
                self.following = None

    def town_lift(self, i, floor):
        z = FLOORS[floor]
        x, y = SPOTS[LIFTS[floor]]['x'], SPOTS[LIFTS[floor]]['y']
        seats = self.leaving(i, z, ('town_lift', i, floor))
        if seats is None:
            return
        for seat in seats:
            self.stop(seat)
            pos = center(x, y+1)
            self.players[seat].update(region=z, pos=self.companion_landing(pos, z, seat)
                                      if seat != i else pos, face=0, moving=False)
            self.arrived[seat], self.brought_from[seat] = -9, None
            self.events[seat] = self.notices[seat] = None
            self.changes[seat] += 1
            self.reach(seat, z)
        self.set_out(i, seats)
        self.town_upstairs(i, z)
        self.notice(i, say('叮！{floor}', floor=FLOOR_NAMES[floor]))

    def town_upstairs(self, i, z):
        if z in FLOORS[1:] and not self.town_flag('maple_tour', i):
            self.town_set('maple_tour', i)

    def town_leaving(self, i, obj):
        """The first time someone who visited the upper floors leaves, the front desk offers the
        wristband. Return True to keep them inside for now.
        """
        if self.players[i]['region'] != LOBBY or obj['to'] != TOWN or getattr(self, 'town_exit', None) == i:
            return False
        return self.band_bars(i)

    def town_out(self, i):
        self.town_exit = i
        try:
            self.cross(i, GATES[LOBBY][0])
        finally:
            self.town_exit = None

    def town_begin(self, i, kind, asked=False):
        other = self.town_play[1-i] if not self.solo else None
        game = GAMES[kind]
        if not asked:
            self.tick_job(0)  # a parcel for this place is handed over first
        shut, what = self.town_shut[i]
        if not asked and self.now-shut < CLOSING and what in (kind, '*'):
            # One press more on "OK" does not begin the next round: only after a short pause.
            self.town_shut[i] = (self.now, what)
            return
        if not asked and not other and not game.solo_only:
            if self.ask_together(i, game.title, ('town_answered', (i, kind))):
                return
        if other and other.kind == kind and self.town_together():
            if self.town_join(i, other):
                return
            if kind in ('race', 'contest', 'checkup', 'sitting') and other.phase != 'end':
                # These take place on a field in the town, one round at a time; watch the friend
                # first.
                return self.notice(i, '好友正在玩，先给它加个油吧！')
        self.stop(i)
        self.town_wait[i] = None
        self.town_play[i] = game(self, i, self.rng.randrange(1 << 30))

    def town_answered(self, i, kind, joined):
        """The friend was asked to play along and said so, or not."""
        self.town_begin(i, kind, asked=True)
        play = self.town_play[i]
        if joined and play:
            self.town_invited(1-i, play.id)
        elif play:
            play.wait = play.ready_time  # they said so: nobody to wait for

    def town_together(self):
        return self.players[0]['region'] == self.players[1]['region']

    def town_open(self, i):
        """The friend's round that this player could join right now, or None."""
        play = self.town_play[1-i]
        if (not play or self.solo or self.town_play[i] or self.town_ride[i]
                or not self.town_together() or not play.open() or self.busy(i, include_walk=False)):
            return None
        return play

    def town_join(self, i, play, told=True):
        # stop before joining: join lets this player walk to the field, and stopping afterwards
        # would cancel that
        if not play.open():
            return False
        self.stop(i)
        play.join(i)
        self.town_wait[i] = None
        self.town_play[i] = play
        if told:
            self.notice(1-i, say('{name}来一起玩了！', name=self.players[i].get('name') or '好友'))
        return True

    def town_invited(self, i, number):
        """Join the friend's round from anywhere in the same place, and walk over to it."""
        job = self.town_parcel(i)
        if job and job['id'] == number:
            return self.town_deliver(i)
        play = self.town_open(i)
        if not play or play.id != number:
            return
        self.town_join(i, play)
        spot = SPOTS.get(INDOORS.get(play.kind, 'game_'+play.kind))
        if not spot or self.paths[i]:
            return
        z, pos, goal = self.players[i]['region'], self.players[i]['pos'], (spot['x'], spot['y'])
        if spot['z'] == z and dist(pos, center(*goal)) > GAME_REACH:
            walls = self.walls(i, z)
            beside = [center(*q) for q in neighbours(*goal) if clear(center(*q), z, walls)]
            if beside:
                self.paths[i] = route(pos, self.own_place(i, [center(*goal)], beside), z, travel=True,
                                      blocked=walls)

    def town_parcel(self, i):
        """The friend's delivery that this player could help with from where they are, or None."""
        job = self.town_job
        if (not job or job['end'] or i in job['goals'] or self.solo or self.town_play[i]
                or self.town_ride[i] or self.now-job['start'] > PARCEL_TIME/2
                or not all(p['region'] == TOWN for p in self.players)
                or self.busy(i, include_walk=False)):
            return None
        return job

    def town_again(self, play):
        """Another round of the same game for everybody still on the closing page."""
        seats = play.next_seats([i for i in play.seats if self.town_play[i] is play])
        for i in seats:
            self.town_play[i] = None
        self.town_begin(seats[0], play.kind, asked=True)
        for i in seats[1:]:
            self.town_join(i, self.town_play[seats[0]], told=False)

    def town_leave(self, i):
        play = self.town_play[i]
        self.town_play[i] = None
        if play:
            play.quit(i)

    def town_stand(self, i, where):
        """Stand in the middle of the field to watch the race."""
        z = self.players[i]['region']
        self.paths[i] = route(self.players[i]['pos'], center(int(where[0]), int(where[1])), z,
                              travel=True, blocked=self.walls(i, z))

    def town_count(self, i):
        return sum('maple_stamp:%d:%s' % (i, k) in self.flags for k, _ in STAMPS)

    def town_stamp(self, i, kind):
        """Stamp, coins for the first round of the day, and prizes for five and eight stamps. The
        AI companion gets no stamps.
        """
        if self.solo and i:
            return
        self.want_save = True
        today = str(self.life.day(self.now))
        lines = []
        if self.flags.get('maple_day:%d:%s' % (i, kind)) != today:
            self.flags['maple_day:%d:%s' % (i, kind)] = today
            self.life.coins[i] += DAILY
            lines.append(say('金币 +{qty}', qty=DAILY))
        key = 'maple_stamp:%d:%s' % (i, kind)
        if key not in self.flags:
            self.flags[key] = '1'
            self.town_set('maple_card', i)
            n = self.town_count(i)
            lines.insert(0,
                         say('集章卡盖上了「{stamp}」 {n} / {count}', stamp=STAMP_NAMES[kind], n=n,
                             count=len(STAMPS)))
            self.town_effect('stamp', *self.players[i]['pos'], i, n)
            if n >= CROWN_AT and CROWN not in self.life.wardrobe[i]:
                self.life.wardrobe[i].append(CROWN)
                # What the trainer chose to wear stays on.
                lines.append('五个章！红叶头饰放进了衣柜，想戴随时能换')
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
            self.notice(i, listing(lines, '\n'))

    def town_finished(self, i, play):
        if play.stamp:
            self.town_stamp(i, play.kind)
        if play.kind == 'photo' and play.snap:
            names = [self.players[n].get('name') or '好友'
                     for n in ([0, 1] if self.solo else play.seats)]
            self.keep(i, 'maple_photo', '红叶桥合影',
                      say('{names}，还有伙伴们，在红叶老桥上。', names=listing(names)), snap=play.snap)
        elif play.kind == 'checkup' and i == play.patient:
            card = play.card
            name = FORMS[self.players[i]['lead']]
            self.keep(i, 'maple_checkup', say('{name}的体检卡', name=name),
                      say('{names}。医嘱：{advice}。',
                          names=listing((say('{what}：{result}', what=a, result=b)
                                         for a, b in card['rows']), '，'), advice=card['advice']))
            today = str(self.life.day(self.now))
            if self.flags.get('maple_day:%d:checkup' % i) != today:
                self.flags['maple_day:%d:checkup' % i] = today
                self.big(i, say('体检卡收进了手记\n送你{item}', item=self.stow(i, 'salve', 1)))
            self.want_save = True
        elif play.kind == 'sitting':
            p = self.players[i]
            self.town_set('maple_drawing', i,
                          '|'.join([p['lead'], str(p['look']), str(p.get('outfit', '')),
                                    str(self.rng.randrange(1000))]))
            self.town_say('town_painter', '「贴到车站墙上去！」')

    def town_prize(self, i, kind):
        self.flags['maple_prize:%d:%s' % (i, kind)] = '1'
        self.want_save = True

    # Evening events and leaf piles.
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
        # The friend has just jumped (or the AI companion is near): the leaves fly higher for
        # both.
        both = bool(mine) or self.solo and dist(self.players[1]['pos'], (x, y)) < 110
        self.town_effect(key, x, y, i, 2 if both else 1)

    def town_deliver(self, i):
        job = self.town_job
        if job and not job.get('end'):
            if i not in job['goals']:
                # The friend takes a parcel of their own to another address.
                job['goals'][i] = self.rng.choice([n for n in range(len(PARCELS)) if n != job['to']])
                job['until'] = self.now+PARCEL_TIME
                self.want_save = True
                self.notice(1-i, say('{name}来一起送了！每人一个包裹。',
                                     name=self.players[i].get('name') or '好友'))
                return self.notice(i, say('一起送！你的包裹是给{name}的。',
                                          name=PARCELS[job['goals'][i]][0]))
            if i in job['done']:
                return self.notice(i, '你的已经送到了！等等好友吧。')
            return self.notice(i, say('包裹在你手上呢！去{name}吧。', name=PARCELS[job['goals'][i]][0]))
        last = job['to'] if job else -1
        to = self.rng.choice([n for n in range(len(PARCELS)) if n != last])
        name, x, y, _ = PARCELS[to]
        start = center(DEPOT[0]+1, DEPOT[1])
        self.town_job = dict(id=self.rng.randrange(1 << 30), to=to, goals={i: to}, done=set(),
                             start=self.now, until=self.now+PARCEL_TIME, robot=list(start), face=0,
                             robotDone=0, end=0, won=None,
                             path=route(start, center(x, y), TOWN, travel=True, blocked=set()))
        self.want_save = True  # who carries one is told when the game was closed meanwhile
        self.notice(i, say('把包裹送到{name}！\n小机器人也领了一个，看看谁先到。', name=name))

    def town_parcels(self):
        """Who carries a parcel. The race with the robot itself is not saved."""
        job = self.town_job
        return sorted(job['goals'].keys()-job['done']) if job and not job['end'] else []

    def town_parcels_back(self, value):
        """After a restart nobody carries one any more, and they are told."""
        for i in value if isinstance(value, list) else ():
            if type(i) is int and i in (0, 1) and not (self.solo and i):
                self.big(i, '包裹先送回送货站了。还想送的话，去那儿再领一个。')

    def tick_job(self, dt):
        job = self.town_job
        if not job:
            return
        if job['path'] and self.now-job['start'] > 1.2:
            cars = [town_train.car(self.rail_time(), n) for n in range(self.town_cars())]
            u, v = job['path'][-1]
            px, py = job['robot']
            far = hypot(u-px, v-py)
            # The small robot obeys the rules and waits at the crossing until the train has
            # passed.
            ahead = (px+(u-px)/max(1, far)*20, py+(v-py)/max(1, far)*20)
            near = any(dist(ahead, c[:2]) < 44 and dist(ahead, c[:2]) < dist((px, py), c[:2])+6
                       for c in cars)
            if not near:
                k = min(1, ROBOT_SPEED*dt/max(.01, far))
                job['robot'] = [px+(u-px)*k, py+(v-py)*k]
                job['face'] = (6 if u > px else 2) if abs(u-px) > abs(v-py) else 0 if v > py else 4
                if k == 1:
                    job['path'].pop()
            if not job['path']:
                job['robotDone'] = self.now
                if not job['end']:
                    for i in job['goals'].keys()-job['done']:
                        if job['goals'][i] == job['to']:  # the friend goes to another house
                            self.notice(i, '小机器人先到了，它在门口等着你。')
        if job['end']:
            if self.now-job['end'] > (6 if job['robotDone'] else 45):
                self.town_job = None
            return
        waiting = [i for i in job['goals'] if i not in job['done']]
        carriers = [i for i in waiting if not self.offline[i]
                    and self.players[i]['region'] in PLACES | TOWN_HOUSES]
        if not carriers or self.now > job['until']:
            self.want_save = True
            for i in waiting:
                self.notice(i, '小机器人把包裹捎过去了，还朝你挥了挥手。')
            if job['done']:
                job['end'] = self.now
            else:
                self.town_job = None
            return
        for i in carriers:
            _, x, y, thanks = PARCELS[job['goals'][i]]
            goal = center(x, y)
            if (self.players[i]['region'] != TOWN or self.town_ride[i]
                    or dist(self.players[i]['pos'], goal) > GAME_REACH):
                continue  # as far as the button of what stands there: the parcel comes first
            job['done'].add(i)
            self.town_shut[i] = (self.now, '*')  # beside the wheel the press meant for the parcel begins no ride
            if job['won'] is None:
                job['won'] = not job['robotDone']
            if len(job['done']) == len(job['goals']):
                job['end'] = self.now
            line = ('两个包裹都送到了！' if job['end'] and len(job['goals']) > 1 else
                    '比小机器人先到！' if not job['robotDone'] else
                    '也送到了！小机器人和你碰了碰拳。' if job['goals'][i] == job['to'] else '也送到了！')
            self.town_stamp(i, 'delivery')
            old = self.notices[i][1] if self.notices[i] and self.notices[i][0] == self.now else ''
            self.notice(i, line+'\n'+thanks+('\n'+old if old else ''))
            if job['end']:
                for n in job['done']-{i}:
                    self.notice(n, line)
            self.town_effect('parcel', *goal, i)

    # The train.
    def town_platform(self, i):
        """Standing on the long-distance platform of Central, where the world map can be opened to
        travel to unlocked signposts (signs.warp).
        """
        s = SPOTS['long_train']
        return (self.players[i]['region'] == TOWN
                and dist(self.players[i]['pos'], center(s['x'], s['y'])) <= 60)

    def town_cars(self):
        return town_train.CARS+(CARRIAGE in self.flags)

    def town_board(self, i, n):
        _, stop, _, left = town_train.state(self.rail_time())
        self.stop(i)
        if stop == n and left > .5:
            return self.town_hop(i)
        self.town_wait[i] = n
        self.notice(i,
                    say('小火车还有 {eta} 秒到{name}，在这儿等一等。', eta=round(town_train.eta(self.rail_time(), n)),
                        name=STATIONS[n]['name']))

    def town_hop(self, i):
        friend = self.town_friend(i)
        car = self.town_ride[friend]['car'] if friend is not None and self.town_ride[friend] else 1
        for seat in self.town_seats(i):
            self.stop(seat)
            self.town_ride[seat] = dict(car=car, since=self.now)
            self.town_wait[seat], self.town_off[seat] = None, False
            self.players[seat]['moving'] = False
        if friend is not None and self.town_ride[friend]:
            self.notice(friend, say('{name}坐到你旁边了。', name=self.players[i].get('name') or '好友'))

    def town_station(self, i):
        """Where to stand when getting off now: this stop, or the nearest one on the way."""
        d, stop, _, _ = town_train.state(self.rail_time())
        if stop is None:
            gap = lambda n: min((d-town_map.STOPS[n]) % town_map.LENGTH,
                                (town_map.STOPS[n]-d) % town_map.LENGTH)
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
                self.players[seat].update(pos=pos.copy() if seat == i
                                          else self.companion_landing(pos, TOWN, seat), face=0,
                                          moving=False)
            self.paths[seat].clear()
        self.refresh = 0
        if not quiet:
            self.notice(i, say('{name}到了。', name=STATIONS[n]['name']))

    def town_saved(self):
        """Players as saved: someone on the train is stored as standing at the nearest stop."""
        out = []
        for i, p in enumerate(self.players):
            out.append(dict(p, pos=self.town_station(i)[1]) if self.town_ride[i]
                       and p['region'] == TOWN else p)
        return out

    def town_ride_key(self, i, k):
        ride = self.town_ride[i]
        _, stop, following, left = town_train.state(self.rail_time())
        if k == 'a':
            if ride['car'] == 0:
                if self.now-self.town_toot > 1.2:
                    self.town_toot = self.now
            else:
                self.town_wave[i] = self.now
        elif k == 'x':
            for seat in self.town_seats(i):
                self.town_ride[seat]['car'] = (self.town_ride[seat]['car']+1) % self.town_cars()
        elif k == 'y' and ride['car'] == HIS_CAR and not self.maple_folk_there(DRIVER):
            self.maple_wake(i)
        elif k == 'b':
            if stop is not None:
                return self.town_alight(i)
            self.town_off[i] = not self.town_off[i]
            self.notice(i, say('下一站{name}下车。', name=STATIONS[following]['name'])
                        if self.town_off[i]
                        else '不下了，再坐一会儿。')

    def tick_ride(self):
        _, stop, _, left = town_train.state(self.rail_time())
        for i, p in enumerate(self.players):
            if self.solo and i:
                break
            ride, wait = self.town_ride[i], self.town_wait[i]
            if ride:
                if p['region'] != TOWN:
                    for seat in self.town_seats(i):
                        self.town_ride[seat] = None
                elif (self.offline[i] or self.fights[i] or self.results[i] or self.town_off[i]
                      and stop is not None):
                    self.town_alight(i, quiet=self.offline[i])
                continue
            if wait is None:
                continue
            here = center(*STATIONS[wait]['wait'])
            if (p['region'] != TOWN or self.offline[i] or self.fights[i]
                or dist(p['pos'], here) > 76):
                self.town_wait[i] = None
            elif stop == wait and left > .5 and not self.panel[i]:
                self.town_hop(i)
        for i, ride in enumerate(self.town_ride):
            if ride:
                x, y, _ = town_train.car(self.rail_time(), ride['car'])
                self.players[i].update(pos=[x, y], moving=False)

    def tick_nudge(self, dt):
        """People and partners on the rails are pushed gently aside by the engine."""
        for z in {p['region'] for p in self.players} & {TOWN, WOOD}:
            cars = ([town_train.car(self.rail_time(), n) for n in range(self.town_cars())] if z == TOWN
                    else town_train.wood_cars(self.now))
            if not cars:
                continue
            for i, p in enumerate(self.players):
                if p['region'] != z or self.town_ride[i] or self.fights[i]:
                    continue
                walls = self.walls(i, z)
                to = town_train.nudge(p['pos'], cars, lambda q: clear(q, z, walls), 260*dt)
                if to:
                    self.set_place(i, to)
                    self.refresh = 0
                    if self.now-self.town_push[i] > 6 and not self.town_play[i]:
                        self.notice(i, '呜——车头轻轻把你让到了一边。')
                    self.town_push[i] = self.now
            walls = self.wild_walls(z)
            for m in self.local[z].values():
                to = town_train.nudge(m['pos'], cars, lambda q: clear(q, z, walls), 260*dt)
                if to:
                    m['pos'] = to

    def tick_town(self, dt):
        for i, p in enumerate(self.players):
            z = p['region']
            if z != self.town_was[i]:
                # Entering the lobby with Lapras in the lead: the client draws the researcher by
                # this time (without explaining it).
                self.town_shy[i] = (round(self.now, 2) if z == LOBBY and p['lead'] == 'lapras'
                                    and self.town_was[i] not in FLOORS else self.town_shy[i]
                                    if z in FLOORS else None)
                self.town_was[i] = z
            play = self.town_play[i]
            if play and (self.fights[i] or self.results[i] or self.offline[i] or z not in PLACES):
                self.town_leave(i)
        for play in dict.fromkeys(p for p in self.town_play if p):
            play.tick(dt)
            if play.phase == 'play':
                # Update the view more often during a game.
                self.refresh = min(self.refresh, self.last_refresh+.05)
        if any(p['region'] in (TOWN, WOOD) for p in self.players):
            self.tick_ride()
            self.tick_nudge(dt)
        elif any(self.town_ride):
            self.town_ride = [None, None]
        self.tick_dark_train()
        self.tick_maple_ride()
        self.tick_maple_talks()
        self.tick_band()
        self.tick_job(dt)
        if self.tick_maple_folk(dt):
            self.refresh = min(self.refresh, self.last_refresh+.1)
        if self.town_fx and self.now-self.town_fx[0][4] > 9:
            self.town_fx.pop(0)

    def town_hold(self, i):
        """On the train or in a game: no walking, except on the way to the start of the race."""
        return bool(self.town_ride[i] or self.town_play[i] and not self.paths[i])

    def town_busy(self, i):
        return bool(self.town_ride[i] or self.town_play[i])

    HELD = ('axis', 'move', 'approach', 'interact', 'site', 'warp', 'fly', 'sign', 'challenge',
            'throw', 'fish', 'reel', 'skill', 'shortcut', 'search', 'meet', 'sneak', 'duel',
            'joinWild', 'rest', 'buy')

    def town_act(self, i, action, value):
        """Return True when the town handled this action."""
        play, ride = self.town_play[i], self.town_ride[i]
        if action == 'town':
            if self.fights[i] or self.results[i]:
                return True
            k = (value[0] if isinstance(value, list) and value and isinstance(value[0], str)
                 else value if isinstance(value, str) else None)
            if k == 'hit' and play and len(value) in (2, 3):
                # One press of a direction, sent by games where every press counts.
                if value[1] in ('left', 'right'):
                    play.key(i, value[1], value[2] if len(value) == 3 else None)
            elif k == 'join' and len(value) == 2:
                self.town_invited(i, value[1])
            elif k in ('a', 'b', 'x', 'y', 'left', 'right'):
                if play:
                    if k == 'b' and play.kind != 'card':
                        self.town_leave(i)
                    else:
                        play.key(i, k, value[1] if isinstance(value, list) and len(value) == 2
                                 else None)
                elif ride:
                    self.town_ride_key(i, k)
                elif k == 'b':
                    self.town_wait[i] = None
            return True
        if action == 'dismiss' and self.panel[i] and self.panel[i][0] == 'sprout_band':
            if type(value) is int and value != self.panel[i][1]:
                return True  # meant for an earlier page
            # Leaving without choosing: do not ask now, but again the next time they leave.
            self.band_leave(i)
            return True
        if not play and not ride or action not in self.HELD:
            return False
        if (action == 'axis' and play and isinstance(value, list) and len(value) in (2, 3)
            and all(type(n) in (int, float) and -1 <= n <= 1 for n in value[:2])):
            play.axis(i, value[0], value[1])
        return True

    def town_view(self, i):
        z = self.players[i]['region']
        if z not in PLACES:
            return None
        n, on = self.town_event()
        play = self.town_play[i]
        other = self.town_play[1-i]
        out = dict(t=round(self.now, 3), rail=[round(self.rail_lag, 3), self.rail_halt and round(self.rail_halt['at'], 3)], cars=self.town_cars(), event=EVENTS[n][6:], eventOn=on,
                   eventName=EVENT_NAMES[n],
                   rides=[None if not r else dict(car=r['car'], wave=round(self.town_wave[k], 2))
                          for k, r in enumerate(self.town_ride)], off=self.town_off[i],
                   toot=round(self.town_toot, 2),
                   says=[[k, v[1]] for k, v in self.town_bubbles.items() if self.now-v[0] < 5],
                   fx=[q for q in self.town_fx if self.now-q[4] < 9],
                   stamps=[k for k, _ in STAMPS if 'maple_stamp:%d:%s' % (i, k) in self.flags],
                   card=bool(self.town_flag('maple_card', i)))
        if self.town_tale:
            out['awake'] = True  # the grandpa tells something, also between two lines
        if self.maple_folk_there(DRIVER):
            out['away'] = True  # he sits beside the old engine
        if CARRIAGE in self.flags:
            out['names'] = [p.get('name') or '' for p in self.players]
        if self.town_wait[i] is not None:
            out['wait'] = [self.town_wait[i], round(town_train.eta(self.rail_time(), self.town_wait[i]), 1)]
        if GRANNY in self.flags:
            out['granny'] = True
        if play:
            out['play'] = play.view(i)
        invite = self.town_open(i)
        if invite:
            out['invite'] = dict(id=invite.id, kind=invite.kind, title=invite.title,
                                 name=self.players[1-i].get('name') or '好友')
        elif self.town_parcel(i):
            out['invite'] = dict(id=self.town_job['id'], kind='delivery', title='送货挑战',
                                 name=self.players[1-i].get('name') or '好友')
        if (other and other is not play and self.players[1-i]['region'] == z
            and other.kind != 'card'):
            out['other'] = dict(kind=other.kind, phase=other.phase, seats=list(other.seats),
                                t=round(other.t, 2), **other.state())
        job = self.town_job
        if job and z == TOWN:
            name, x, y, _ = PARCELS[job['goals'].get(i, job['to'])]
            seats = [n for n in job['goals'] if n not in job['done']]
            out['job'] = dict(name=name, x=x, y=y, robot=[round(v) for v in job['robot']],
                              face=job['face'], arrived=bool(job['robotDone']),
                              there=bool(job['robotDone']) and job['goals'].get(i, job['to']) == job['to'],
                              mine=i in seats, done=bool(job['end']), seats=seats)
        if z == LOBBY and self.town_shy[i] is not None:
            out['shy'] = self.town_shy[i]
        if z == LOBBY and self.town_offer:
            out['offer'] = [None if at is None else round(at, 2) for at in self.town_offer]
        if z in (STATION, TOWN):
            out['drawings'] = [d for d in (self.town_drawing(n) for n in (0, 1)) if d]
        if z == INN:
            out['prizes'] = [k.split(':')[1:] for k in self.flags if k.startswith('maple_prize:')]
        return out


def touch(field, i, key):
    field.town_touch(i, key)
    return True


EPISODE = Episode(
    'maple_town', MapleTown,
    register=register,
    places=frozenset(TOWN_SPOTS),
    # The front desk offers the wristband in a panel without a place.
    talks=frozenset({*TOWN_SPOTS, 'sprout_band', *TALKS}),
    panels={LOST: TOWN, ASKED: GYM, HINT: GYM, RAILS: ROOF},
    once=ONCE,
    again={
        'sprout_band': 'the front desk asks until it is answered',
    },
    visible=lambda f, key: f.town_visible(key),
    save_key='maple_town',
    save=lambda f: f.town_parcels(),
    load=lambda f, value: f.town_parcels_back(value),
    decorate=decorate,
    touch=touch,
    panel=lambda f, i, key, ticket: f.town_panel(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.town_resolve(i, key, cmd),
    start=lambda f: f.init_town(),
    tick=lambda f, dt: f.tick_town(dt),
    act=lambda f, i, action, value: f.town_act(i, action, value),
    goal=lambda f, i, home: f.maple_goal(i, home),
    later_goal=lambda f, i: f.maple_later(i),
    goal_location=lambda f, i, key: f.maple_goal_location(i, key),
    attends=lambda f, i: f.maple_attends(i),
    people=street_people,
    seated=lambda f, i: f.town_hold(i),
    busy=lambda f, i: f.town_busy(i),
    bars=lambda f, i, gate: f.town_leaving(i, gate),
    crossed=lambda f, i, origin, z: f.town_upstairs(i, z),
    point=lambda f, point: f.maple_folk_point(point),
    view=lambda f, i, z: dict(town=f.town_view(i)),
    eggs=maple_eggs.EGGS,
    cards=CARDS)
