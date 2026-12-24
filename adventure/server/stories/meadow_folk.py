"""Three people who live from wind and grain on the windmill meadow, and what they do all day.

Grandpa Pu reads the wind, A-Duo cuts and stacks the wheat, and little Maili is paid to scare the
birds off it. Each walks from post to post with the hours; a walk waits while someone talks to them.
Nothing here is needed for the main story.
"""
from math import atan2, dist, pi

from stories.meadow_data import BIRD_TIME, MEADOW, MILL, STRAW_TIME
from stories.meadow_play import rest_cell
from world.regions import cell, center, route
from world.sky import RAIN

PU, DUO, MAILI, MAILI_BED = 'mead_pu', 'mead_duo', 'mead_maili', 'mead_maili_bed'
FOLK = {PU, DUO, MAILI, MAILI_BED}
NAMES = {PU: '蒲爷爷', DUO: '阿垛', MAILI: '麦粒', MAILI_BED: '麦粒'}
LOOKS = {PU: (0, 'grandpa'), DUO: (4, 'explorer'), MAILI: (2, 'fisher'), MAILI_BED: (2, 'fisher')}
SPEED = 34
# (from this hour, cell, what they do there). The browser draws the doing. The first entry also
# holds for the hours before it.
DAYS = {
    PU: ((6, (13, 8), 'wind'), (12, (18, 20), 'nap'), (14, (13, 8), 'wind'), (18, (33, 18), 'pipe')),
    DUO: ((6, (51, 39), 'cut'), (11, (58, 36), 'nap'), (14, (53, 40), 'cut'), (18, (29, 21), 'rest'),
          (21, (58, 36), 'nap')),
    MAILI: ((6, (12, 18), 'scare'), (11, (22, 13), 'feed'), (14, (12, 18), 'scare'), (18, (31, 20), 'rest'),
            (21, (35, 21), 'home')),
}
# The first meeting, by what they are doing. 'wet': a day in the rain; 'home': on the way to bed.
MEET = {
    PU: {
        'wind': (('蒲爷爷', '站那儿别动。……你挡着东南风了。'), ('A', '啊？对不起。'), ('蒲爷爷', '它说没关系。')),
        'nap': (('B', '嘘，这位爷爷睡着了。'), ('蒲爷爷', '没睡。'), ('B', '那您闭着眼睛干什么？'),
                ('蒲爷爷', '睁着眼，就听不清风了。')),
        'pipe': (('蒲爷爷', '坐。……别坐那儿，那儿有风坐着。'), ('A', '啊？对不起。'), ('蒲爷爷', '它说它站会儿。')),
        'walk': (('蒲爷爷', '小点儿声，我跟着一阵风呢。'), ('A', '它要去哪儿？'), ('蒲爷爷', '它没说。我也没好意思问。')),
        'wet': (('蒲爷爷', '大雨点站左边，小雨点站右边。'), ('A', '……它们听您的吗？'), ('蒲爷爷', '不听。')),
    },
    DUO: {
        'cut': (('阿垛', '麦子。'), ('B', '您好，我是……'), ('阿垛', '踩着了。'), ('旁白', '你往旁边挪了一步。她点点头，接着割。')),
        'nap': (('B', '她睡着了吧？'), ('阿垛', '没睡。'), ('B', '啊，您好，我是……'), ('阿垛', '挡太阳了。')),
        'dark': (('B', '她睡着了吧？'), ('阿垛', '没睡。'), ('B', '啊，您好，我是……'), ('阿垛', '小声。鸟睡了。')),
        'rest': (('阿垛', '坐。'), ('B', '谢谢，我是……'), ('阿垛', '坐刀上了。'), ('旁白', '你一下子弹了起来。她把镰刀往边上挪了挪。')),
        'walk': (('B', '您好，我是……'), ('旁白', '她脚下没停，抬手在你肩上掸了掸，掸下来一根麦秆。'), ('阿垛', '好了。')),
        'wet': (('阿垛', '下雨。'), ('B', '是啊，好大的……'), ('阿垛', '站过来。'), ('旁白', '她往你背后挪了一步，正好淋不着。')),
    },
    MAILI: {
        'scare': (('麦粒', '嘘！我在赶鸟！一天两个面包！'), ('B', '可它们都站在你旁边吃……'),
                  ('麦粒', '我赶过了。它们说吃完就走。')),
        'feed': (('麦粒', '排队排队！一只一粒！'), ('B', '你在喂鸟呀？'), ('麦粒', '我是赶鸟的！喂饱了，它们才飞得动嘛。')),
        'rest': (('麦粒', '你看见我的鸟了吗？四十一只！我就是专门赶它们的！'), ('B', '那它们走了，不是正好吗？'), ('麦粒', '……对哦。可我想它们了。')),
        'walk': (('麦粒', '让一让！我上班要迟到了！'), ('B', '你上什么班？'), ('麦粒', '赶鸟！它们每天都比我先到！')),
        'lunch': (('麦粒', '让一让！开饭要迟到了！'), ('B', '你饿坏了吧？'), ('麦粒', '鸟饿坏了！我请客！一只一粒！')),
        'home': (('麦粒', '下班啦！今天也没赶走！'), ('B', '没赶走什么？'), ('麦粒', '鸟呀！明天它们还来，我也还来！')),
        'wet': (('麦粒', '嘘！帽子里坐满了！'), ('B', '……谁坐满了？'), ('麦粒', '鸟呀！我是赶它们的。下雨天不赶。')),
    },
}
# By what they are doing: said in turn.
LINES = {
    PU: {
        'wind': ('老乔天天托海鸥问我，明天出不出得了船。出得了！就是颠。',
                 '毽子草往哪儿飘，信就往哪儿寄。上回那封，飘偏了二里地。'),
        'morning': ('上午这阵风年轻，走路连蹦带跳。',),
        'afternoon': ('下午的风刚吃过饭，走得慢，正好跟它说说话。',),
        'nap': ('没睡。我在听。……呼。',),
        'pipe': ('晚上的风认得路，不用我看着。', '小穗的磨盘响，我就睡得着。它一停，我倒醒了。'),
        'walk': ('别停下来，一停，风就走远了。', '这双脚走了六十年，还是没追上过一回。'),
        'wet': ('雨是风背来的。背不动了，就撒手。', '伞？风又不打伞。'),
        'gone': ('毽子草都收拢了。要下大的。',),
    },
    DUO: {
        'cut': ('左脚，右脚，一刀。', '这捆阿牧。这捆老杜。这捆，我坐。', '手别伸。刀不认人。'),
        'nap': ('草帽底下传来一句，「看得见你」。',),
        'rest': ('小穗，跑一天。我看着，都累。', '麦粒喂鸟。鸟胖了，跑不动。也算赶了。'),
        'walk': ('腿走着，说。', '刀饿了。磨刀去。'),
        'wet': ('收了。早说要下。', '麦子喝水。我歇着。'),
    },
    MAILI: {
        'scare': ('最胖的叫队长，它从来不飞，它走着来。', '我姐是麦子！面包房那个！她烤糊的都归我，我再归它们。',
                  '小豆写信说，他有风筝。我回信说，我有四十一只鸟！'),
        'feed': ('中午不算上班，中午是请客。', '你别告诉阿垛姐！……她看见了？她什么都看得见！'),
        'rest': ('今天赶走了……嗯……零只。明天努力！',),
        'walk': ('队长说那边的更好吃，我得先去看看！',),
        'home': ('困了困了。鸟也困了。一起下班！',),
        'wet': ('它们都躲在我的帽子底下。别碰，满了。', '下雨不扣面包！我问过了！'),
    },
}
# About Snorlax, once each: while it lies in the lane, and afterwards by the way it was woken.
NEWS = {
    PU: dict(asleep='那大家伙在打呼噜？难怪，我说今天的西风怎么一顿一顿的。我那支笛子要是还在……唉，丢磨坊那边了。',
             found='你兜里那支，刻着「蒲」字吧？吹给那大家伙听听。它小时候就听这个睡，也听这个醒。',
             flute='是你们吹的？……我那笛子，见了你们倒是肯响。留着吧，跟着走路比跟着我强。',
             fight='你们跟它打了一架？草都知道了，趴了一片。',
             bread='它走的时候带着一身面包味。我隔着半个草原都闻见了，风都饿了。',
             lullaby='刚才那支歌，把风也唱睡着了。……你脸上那个，挺精神。',
             gone='它跟你们走了？好。睡了那么久，也该去看看别处的风。'),
    DUO: dict(asleep='它滚来的。压了三垄。麦子，疼。', flute='回窝了。麦子扶了。', fight='打得好。没踩麦子。',
              bread='吃得多。睡得香。像样。', lullaby='胡子。画歪了。', gone='带走了？喂饱它。'),
    MAILI: dict(asleep='有四只搬到卡比兽肚子上去了！那儿又软又暖和，我……我也想去。',
                flute='它走路的时候，鸟全跟在后面！像游行！', fight='我看见了！砰！鸟都飞了！我赶了那么久都没赶动！',
                bread='它跟着面包味就走了！鸟也是这样！那它算不算一只很大的鸟？', lullaby='哈哈哈哈你的胡子！别擦！队长想看！',
                gone='它跟你们走了？那鸟以后睡哪儿呀？……我的帽子够不够大？'),
}
BED_CELL = (9, 6)
BED = ('嘘——队长在我帽子里。它也睡了。', '小穗姐说，睡在面粉袋上，会梦见下雪。')
# What the two can do with them: effect, button.
GIFTS = {PU: ('wind', '跟他一起试风向'), DUO: ('straw', '帮她接一捆麦子'), MAILI: ('bird', '跟他学吹口哨')}
CLOSED = ('knight', 'gold_armor')  # nobody sees a drawn face inside these helmets
GIFT_WHILE = {PU: ('wind', 'pipe'), DUO: ('cut',), MAILI: ('scare', 'feed', 'rest')}


def register(places):
    for key, day in DAYS.items():
        places.spot(key, MEADOW, *day[0][1], NAMES[key], 'story', verb='对话')
    places.spot(MAILI_BED, MILL, *BED_CELL, NAMES[MAILI], 'story', verb='对话')


def plan(key, hour):
    """(cell, doing) of this person at this hour."""
    day = DAYS[key]
    return next((row[1:] for row in reversed(day) if hour >= row[0]), day[-1][1:])


class MeadowFolk:
    """Mixed into Field."""

    def init_folk(self):
        self.mead_folk = {}  # key -> dict(pos, goal, path, doing, face, moving)
        self.mead_turn = {}  # (seat, key) -> lines heard, so that nobody repeats at once
        self.mead_talk = {}  # ('mill', seat) -> (None, rows): what Xiaosui says
        self.mead_head = [None, None]  # [what sits on the head, until when]
        self.mead_gust = -99
        self.mead_bed = False  # whether Maili lay in it a tick ago

    def folk_of(self, key):
        hour = self.life.hour(self.now)
        goal, doing = plan(key, hour)
        if key not in self.mead_folk:
            self.mead_folk[key] = dict(pos=center(*self.folk_cell(goal)), goal=goal, path=[], face=0,
                                       doing=doing, moving=False)
        return self.mead_folk[key]

    def folk_cell(self, goal):
        """The planned cell, or the nearest one people can stand on."""
        from activities.life import rest_spot
        return rest_spot(MEADOW, *goal)

    def folk_held(self, key):
        """Someone talks to this person or is on the way to them."""
        return any(p and p[0] == key for p in self.panel) or any(
            w and w[1] == ('spot', key) for w in self.walk_to)

    def tick_folk(self, dt):
        from activities.life import stroll_route
        hour = self.life.hour(self.now)
        seen = any(p['region'] == MEADOW and not self.offline[i] for i, p in enumerate(self.players))
        for key in DAYS:
            goal, doing = plan(key, hour)
            who = self.folk_of(key)
            who['moving'] = False
            if goal != who['goal']:
                who['goal'], who['path'] = goal, None
            if who['path'] is None:
                x, y = self.folk_cell(goal)
                # With nobody on the map they are simply there.
                who['path'] = self.way_around(who['pos'], stroll_route(who['pos'], x, y, MEADOW) or []) if seen else []
                if not who['path']:
                    who['pos'] = center(x, y)
            if not who['path']:
                who['doing'] = doing
                continue
            who['doing'] = 'walk'
            if self.folk_held(key):
                continue
            left = SPEED*dt
            while who['path'] and left > 0:
                u, v = who['path'][-1]
                x, y = who['pos']
                far = dist((x, y), (u, v))
                if far:
                    who['face'], who['moving'] = round(atan2(x-u, v-y)*4/pi) % 8, True
                if far <= left:
                    who['pos'] = who['path'].pop()
                    left -= far
                else:
                    who['pos'] = [x+(u-x)*left/far, y+(v-y)*left/far]
                    left = 0

    def folk_walls(self, z):
        """The bed in the mill, while Maili lies in it."""
        # Only looked up: his day begins with the first tick, not while a save is still loading.
        who = self.mead_folk.get(MAILI)
        return (BED_CELL,) if z == MILL and who and who['doing'] == 'home' else ()

    def clear_bed(self):
        """Whoever stands on the bed when he lies down, or wakes up there, steps beside it."""
        closed = self.folk_walls(MILL)
        lies_down, self.mead_bed = bool(closed) and not self.mead_bed, bool(closed)
        for i, p in enumerate(self.players):
            if not closed or p['region'] != MILL:
                continue
            walls = self.walls(i, MILL)
            if cell(p['pos']) in closed:
                p['pos'] = center(*rest_cell(BED_CELL[0], BED_CELL[1]+1, MILL, walls))
            if lies_down and self.paths[i]:
                # The errand stays, only the way leads around him. path[0] is where it ends.
                self.paths[i] = route(p['pos'], self.paths[i][0], MILL, travel=True, blocked=walls)
                if not self.paths[i]:
                    self.stop(i)

    def folk_visible(self, key):
        away = self.folk_of(MAILI)['doing'] == 'home'
        return key != MAILI or not away if key != MAILI_BED else away

    def folk_point(self, point):
        key = point['id']
        look, outfit = LOOKS[key]
        point.update(trainer=look, outfit=outfit, mead=key)
        if key == MAILI_BED:
            return dict(point, doing='bed')
        who = self.folk_of(key)
        x, y = cell(who['pos'])
        point.update(x=x, y=y, px=round(who['pos'][0], 1), py=round(who['pos'][1], 1), face=who['face'],
                     moving=who['moving'], doing=self.folk_doing(key))
        return point

    def folk_doing(self, key):
        """What one sees this person do: by day the rain interrupts the work and the naps outside."""
        doing = self.folk_of(key)['doing']
        # Maili's birds sit under his hat in the evening rain too.
        wet = self.sky in RAIN and (not self.life.night(self.now) or key == MAILI and doing == 'rest')
        return 'wet' if wet and doing in ('cut', 'nap', 'scare', 'feed', 'rest') else doing

    def folk_rows(self, i, key):
        """What this person says now. The words are chosen once for each time someone comes."""
        if key == MAILI_BED:
            n = self.folk_next(i, key)
            return ((NAMES[key], BED[n % len(BED)]),)
        met = 'mead_met:'+key
        if met not in self.flags:
            self.flags[met] = '1'
            self.want_save = True
            return self.mead_cast(i, MEET[key][self.folk_moment(key, MEET[key])])
        now = 'asleep' if 'road' not in self.flags else self.road_way()
        if self.shared_story_claimed('road'):
            now = 'gone'  # it travels with the team
        if key == PU and now == 'asleep' and 'flute' in self.flags:
            now = 'found'
        told = f'mead_news:{key}:{now}'
        # About the drawn faces only while they can still be seen.
        fits = now != 'lullaby' or self.hair(i) and self.players[i].get('outfit') not in CLOSED
        if self.tide_story['active'] and fits and told not in self.flags and 'meadow_met' in self.flags:
            self.flags[told] = '1'
            self.want_save = True
            return ((NAMES[key], NEWS[key][now]),)
        words, doing = LINES[key], self.folk_moment(key, LINES[key])
        lines = words[doing]
        if self.sky in RAIN and doing in ('wind', 'pipe', 'rest') and self.folk_next(i, key+':rain') % 2 == 0:
            lines = words['wet']
        if lines is words['wet'] and self.sky == '雷雨':
            lines = words.get('gone', lines)
        elif doing == 'wind' and lines is not words['wet']:
            lines = words['morning' if self.life.hour(self.now) < 12 else 'afternoon']+lines
        line = lines[self.folk_next(i, key) % len(lines)]
        # What comes from under A-Duo's hat is told, not said.
        return (('旁白' if key == DUO and doing == 'nap' else NAMES[key], line),)

    def folk_moment(self, key, words):
        """Which of these words fit what the person does now."""
        doing = self.folk_doing(key)
        # From 18:00 on every walk leads away from the work.
        off = doing == 'walk' and plan(key, self.life.hour(self.now))[1] in ('home', 'rest')
        lunch = doing == 'walk' and plan(key, self.life.hour(self.now))[1] == 'feed'
        special = 'home' if off else 'lunch' if lunch else (
            'dark' if doing == 'nap' and self.life.night(self.now) else doing)
        return special if special in words else doing

    def folk_next(self, i, key):
        n = self.mead_turn.get((i, key), 0)
        self.mead_turn[i, key] = n+1
        return n

    def folk_gift(self, key):
        """Whether they can show the two something now. It has to fit what one sees and hears: no
        sheaf from somebody who has stopped cutting, no bird on a head while all hide under a hat."""
        if key not in GIFT_WHILE:  # asleep in the mill
            return False
        return self.folk_doing(key) in GIFT_WHILE[key] and not (key == MAILI and self.sky in RAIN)

    def folk_panel(self, i, key, ticket):
        rows, gift = self.page(ticket, lambda: (self.folk_rows(i, key), self.folk_gift(key)))
        buttons = [['together', GIFTS[key][1]], ['bye', '不打扰了']] if gift else []
        return self.story_panel(dict(ticket=ticket, id=key, title=NAMES[key], buttons=buttons, form='', level=0,
                                     text=self.tide_lines(rows)))

    def folk_resolve(self, i, key, cmd):
        if cmd != 'together' or key not in GIFTS:
            return
        kind = GIFTS[key][0]
        seats = [0, 1] if self.solo else self.witnesses(i)
        flag = 'mead_did:'+kind
        if flag not in self.flags:
            self.flags[flag] = '1'
            self.want_save = True
        self.mead_effect(kind, i, key)
        if kind == 'wind':
            self.mead_gust = self.now
            self.mead_say(key, '来了。')
        elif kind == 'straw':
            self.mead_wear(seats, 'straw', STRAW_TIME)
            self.mead_say(key, '接住。……接一半。')
        else:
            self.mead_wear(seats, 'bird', BIRD_TIME)
            self.mead_say(key, '哈哈！队长看上你的头发了！')

    def mead_wear(self, seats, what, seconds):
        for seat in seats:
            self.mead_head[seat] = [what, self.now+seconds]


CARDS = {
    PU: dict(name='蒲爷爷', look=LOOKS[PU], zone=MEADOW, line='你挡着东南风了。', moments=[
        ('mead_met:'+PU, '在风向袋底下看风。他说每一阵风脾气都不一样。'),
        ('mead_did:wind', '教我们舔湿手指试风向。风真的来了。'),
        ('mead_news:%s:flute' % PU, '把刻着「蒲」字的竹笛送给了我们。'),
    ]),
    DUO: dict(name='阿垛', look=LOOKS[DUO], zone=MEADOW, line='踩着了。', moments=[
        ('mead_met:'+DUO, '一个人割一整片麦子，一句话最多四个字。'),
        ('mead_did:straw', '扔过来一捆麦子，我们接住了一半。'),
    ]),
    MAILI: dict(name='麦粒', look=LOOKS[MAILI], zone=MEADOW, line='它们说吃完就走。', moments=[
        ('mead_met:'+MAILI, '麦子的弟弟，负责赶鸟，把鸟全喂胖了。'),
        ('mead_did:bird', '教我们吹口哨。最胖的队长落在了头顶上。'),
    ]),
}
