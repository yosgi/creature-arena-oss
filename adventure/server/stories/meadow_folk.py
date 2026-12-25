"""Four people who live from wind and grain on the windmill meadow, and what they do all day.

Grandpa Pu reads the wind, A-Duo cuts and stacks the wheat, and little Maili is paid to scare the
birds off it. Xiaoshu lives from neither: he spins against the windmill, and loses. Each walks from post to post with the hours; a walk waits while someone talks to them.
Nothing here is needed for the main story.
"""
from math import atan2, dist, pi

from field.movement import direction
from stories.meadow_data import BIRD_TIME, MEADOW, MILL, STRAW_TIME, swapped
from stories.meadow_play import rest_cell
from world.regions import TILE, cell, center, clear, route
from world.sky import RAIN

PU, DUO, MAILI, MAILI_BED = 'mead_pu', 'mead_duo', 'mead_maili', 'mead_maili_bed'
SHU, SHU_MILL = 'road_trainer_xiaoshu', 'mead_shu_mill'  # the key is older than this file: saves know it
FOLK = {PU, DUO, MAILI, MAILI_BED, SHU, SHU_MILL}
# Who goes into the mill, and as which spot they are found there.
INSIDE = {MAILI: MAILI_BED, SHU: SHU_MILL}
NAMES = {PU: '蒲爷爷', DUO: '阿垛', MAILI: '麦粒', MAILI_BED: '麦粒', SHU: '小树', SHU_MILL: '小树'}
LOOKS = {PU: (0, 'grandpa'), DUO: (4, 'explorer'), MAILI: (2, 'fisher'), MAILI_BED: (2, 'fisher'),
         SHU: (6, ''), SHU_MILL: (6, '')}
SPEED = 34
# (from this hour, cell, what they do there). The browser draws the doing. The first entry also
# holds for the hours before it.
DAYS = {
    PU: ((6, (13, 8), 'wind'), (12, (18, 20), 'nap'), (14, (13, 8), 'wind'), (18, (33, 18), 'pipe')),
    DUO: ((6, (51, 39), 'cut'), (11, (60, 36), 'nap'), (14, (53, 40), 'cut'), (18, (29, 21), 'rest'),
          (21, (60, 36), 'nap')),
    MAILI: ((6, (12, 18), 'scare'), (11, (16, 13), 'feed'), (14, (12, 18), 'scare'), (18, (31, 20), 'rest'),
            (21, (35, 21), 'home')),
    SHU: ((6, (36, 30), 'spin'), (11, (36, 21), 'home'), (14, (54, 9), 'old'), (18, (34, 37), 'rest'),
          (21, (36, 21), 'home')),
}
# What the crown of the great oak hides, from above the river up to its top: nobody has a post there, nor
# walks through on the way from one to the next, since who talks to them could not be seen either.
BEHIND_OAK = frozenset((x, y) for x in range(18, 27) for y in range(12, 17))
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
        'rest': (('阿垛', '坐。'), ('B', '谢谢，我是……'), ('阿垛', '有刀。'), ('旁白', '你刚要往下坐，低头一看，身边果然横着一把镰刀。')),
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
    SHU: {
        'spin': (('小树', '八，九，十……停！现在是你在转，还是我在转？'), ('B', '……是你。'), ('小树', '哦。那又是风车赢了。')),
        'old': (('小树', '嘘，别告诉大的那只。这只，我赢了。'), ('A', '它是不是很久不转了？'), ('小树', '赢了就是赢了。')),
        'rest': (('小树', '先赢这些小的，再去赢大的。'), ('A', '赢了几只啦？'), ('小树', '小的都赢了我一遍。')),
        'walk': (('小树', '你看，我走的是直线吧？'), ('B', '……不太是。'), ('小树', '那是路在转。')),
        'home': (('小树', '让让，让让，地还在晃！'), ('B', '你要去哪儿？'), ('小树', '磨坊。小穗说，转晕了的人得吃口热的。')),
        'wet': (('小树', '下雨它也转！'), ('B', '你怎么不躲躲呀？'), ('小树', '它不躲，我也不躲。……阿嚏！')),
        'mill': (('小树', '你看这块磨盘。它转了一整天，一点儿都不晕。'), ('A', '你在跟它学吗？'), ('小树', '嘘，我在找它的诀窍。')),
    },
}
# By what they are doing: said in turn.
LINES = {
    PU: {
        'wind': ('老乔天天托海鸥问我，明天出不出得了船。出得了！就是颠。',
                 '毽子草往哪儿飘，信就往哪儿寄。上回那封，飘偏了二里地。'),
        'morning': ('上午这阵风年轻，走路连蹦带跳。',),
        'afternoon': ('下午的风刚吃过饭，走得慢，正好跟它说说话。',),
        'nap': ('没睡。我在听。……呼。', '这阵风里有麦子味，还有……谁家的午饭。'),
        'pipe': ('晚上的风认得路，不用我看着。', '小穗的磨盘响，我就睡得着。它一停，我倒醒了。'),
        'walk': ('别停下来，一停，风就走远了。', '这双脚走了六十年，还是没追上过一回。'),
        'wet': ('雨是风背来的。背不动了，就撒手。', '伞是小穗塞给我的。风又不打伞，我倒有点不好意思。'),
        'gone': ('毽子草都收拢了。要下大的。', '风的脾气上来了。我不劝，它这会儿听不进去。'),
    },
    DUO: {
        'cut': ('左脚，右脚，一刀。', '这捆阿牧。这捆老杜。这捆，我坐。', '手别伸。刀不认人。'),
        'nap': ('草帽底下传来一句，「看得见你」。', '草帽动了一下，「还没走啊」。'),
        'rest': ('小穗，跑一天。我看着，都累。', '麦粒喂鸟。鸟胖了，跑不动。也算赶了。'),
        'walk': ('腿走着，说。', '刀饿了。磨刀去。'),
        'wet': ('收了。早说要下。', '麦子喝水。我歇着。'),
    },
    MAILI: {
        'scare': ('最胖的叫队长，它从来不飞，它走着来。', '我姐是麦子！面包房那个！她烤糊的都归我，我再归它们。',
                  '小豆写信说，他有风筝。我回信说，我有四十一只鸟！'),
        'feed': ('中午不算上班，中午是请客。', '你别告诉阿垛姐！……她看见了？她什么都看得见！'),
        'rest': ('今天赶走了……嗯……零只。明天努力！', '我数了三遍，四十一只！……有一只好像是树叶。'),
        'walk': ('队长说那边的更好吃，我得先去看看！', '等等我呀！它们有翅膀，我只有鞋！'),
        'home': ('困了困了。鸟也困了。一起下班！', '小穗姐说，再不回来，我那碗就归队长了！'),
        'wet': ('它们都躲在我的帽子底下。别碰，满了。', '下雨不扣面包！我问过了！'),
    },
    SHU: {
        'spin': ('我跟风车比谁先转晕。输了三次，还是没学会它那招。', '它有四片帆，我才两只胳膊。这不公平，对吧？',
                 '左转十圈，右转十圈，就不晕了。……谁教的？我刚想的。'),
        'old': ('我转给它看。它以前，肯定也转得可快了。', '有一回刮大风，它吱呀了一声。我就当它想再比一场。'),
        'rest': ('小风车起得最快，停得也最快。跟我一样。', '大的那只，晚上也不歇。它都不用吃晚饭的吗？'),
        'walk': ('等会儿再说，地还没停。', '你往左点儿。……哦，是我往右了。'),
        'home': ('小穗管饭！她说，转晕的人得坐下吃。', '我闻见汤味了！……是哪边来着？'),
        'wet': ('下雨天风大，它今天厉害。我让它一天。', '我转起来，雨就甩出去了！……都甩你身上了？'),
        'mill': ('磨盘只往一边转，从来不回头。这就是诀窍？', '小穗的汤里有面疙瘩。她说那是磨盘的心意。'),
    },
}
FOUND_AGAIN = '我那支笛子，还带着吧？吹给那大家伙听听。它小时候就听这个睡，也听这个醒。'  # after his
# About Snorlax, once each: while it lies in the lane, and afterwards by the way it was woken.
NEWS = {
    PU: dict(asleep='那大家伙在打呼噜？难怪，我说今天的西风怎么一顿一顿的。我那支笛子要是还在……唉，丢磨坊那边了。',
             his='尾巴上那个「蒲」字，是我刻的。找了好几天，原来它跟你们玩去了。……先替我带着吧，它喜欢走路。',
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
    SHU: dict(asleep='路上那只，我请它跟我比转圈，它躺着不动。……它是不是早就转晕了？',
              flute='笛子一响，它摇摇晃晃就起来了！那个走法我熟，那是刚转完！', fight='你们打的那场我数了，它转了半圈！半圈也算！',
              bread='它闻着面包就走了？……等等，我也闻见了。', lullaby='那支歌我听到一半，站着就睡着了。头一回没转也晕。',
              gone='它跟你们走了？帮我问问，它会不会转圈。'),
}
# {name of a long talk: whether this team has asked for it}, for saves that know no such talks.
FOLK_TOLD = {name: lambda f, i, flag=flag: flag in f.flags for name, flag in (
    *(('mead_meet:'+key, 'mead_met:'+key) for key in NEWS),
    *((f'mead_news:{key}:{now}',)*2 for key, rows in NEWS.items() for now in rows))}
BED_CELL = (9, 6)
SHU_CELL = (3, 9)
BED = {MAILI_BED: ('嘘——队长在我帽子里。它也睡了。', '小穗姐说，睡在面粉袋上，会梦见下雪。'),
       SHU_MILL: ('……十一，十二……我在梦里赢了……', '别关磨盘……它一停，我就醒……')}
# What the two can do with them: effect, button.
GIFTS = {PU: ('wind', '跟他一起试风向'), DUO: ('straw', '让她扔一捆过来'), MAILI: ('bird', '跟他学吹口哨'),
         SHU: ('spin', '跟他一起转')}
CLOSED = ('knight', 'gold_armor')  # nobody sees a drawn face inside these helmets
GIFT_WHILE = {PU: ('wind', 'pipe'), DUO: ('cut',), MAILI: ('scare', 'feed', 'rest'), SHU: ('spin', 'old')}


def register(places):
    for key, day in DAYS.items():
        places.spot(key, MEADOW, *day[0][1], NAMES[key], 'story', verb='对话')
    places.spot(MAILI_BED, MILL, *BED_CELL, NAMES[MAILI], 'story', verb='对话')
    places.spot(SHU_MILL, MILL, *SHU_CELL, NAMES[SHU], 'story', verb='对话')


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
        self.mead_bed = ()  # the beds in which somebody lay a tick ago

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
        keys = (key, INSIDE.get(key))
        return any(p and p[0] in keys for p in self.panel) or any(
            w and w[1][0] == 'spot' and w[1][1] in keys for w in self.walk_to)

    def tick_folk(self, dt):
        from activities.life import stroll_route
        hour = self.life.hour(self.now)
        seen = any(p['region'] == MEADOW and not self.offline[i] for i, p in enumerate(self.players))
        for key in DAYS:
            goal, doing = plan(key, hour)
            who = self.folk_of(key)
            who['moving'] = False
            if who['doing'] == 'home' and doing != 'home' and self.folk_held(key):
                continue  # nobody walks out of the mill in the middle of a word
            if goal != who['goal']:
                who['goal'], who['path'] = goal, None
            if who['path'] is None:
                x, y = self.folk_cell(goal)
                # With nobody on the map they are simply there.
                who['path'] = self.way_around(who['pos'], stroll_route(who['pos'], x, y, MEADOW) or [], BEHIND_OAK) if seen else []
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
        """The beds in the mill, while somebody lies in them."""
        # Only looked up: their day begins with the first tick, not while a save is still loading.
        lies = {k for k, who in self.mead_folk.items() if who['doing'] == 'home'} if z == MILL else ()
        return tuple(at for k, at in ((MAILI, BED_CELL), (SHU, SHU_CELL)) if k in lies)

    def folk_stand(self, z):
        """Where one of them stands or lies now: nobody walks through them (field/somebody.py)."""
        if z == MILL:
            return [center(*at) for at in self.folk_walls(MILL)]
        return [who['pos'] for who in self.mead_folk.values()
                if who['doing'] != 'home' and not who['moving']] if z == MEADOW else ()

    def clear_bed(self):
        """Whoever stands on the bed when he lies down, or wakes up there, steps beside it."""
        closed = self.folk_walls(MILL)
        lies_down, self.mead_bed = bool(set(closed)-set(self.mead_bed)), closed
        for i, p in enumerate(self.players):
            if not closed or p['region'] != MILL:
                continue
            walls = self.walls(i, MILL)
            if cell(p['pos']) in closed:
                x, y = cell(p['pos'])
                p['pos'] = center(*rest_cell(x, y+(1 if (x, y) == BED_CELL else -1), MILL, walls))
            if lies_down and self.paths[i]:
                # The errand stays, only the way leads around him. path[0] is where it ends.
                self.paths[i] = route(p['pos'], self.paths[i][0], MILL, travel=True, blocked=walls)
                if not self.paths[i]:
                    self.stop(i)

    def folk_face(self, i, key):
        """Whoever talks to one of them looks at them, and does not stand right before or behind
        them: from the south one covers them, and Maili's birds, for the whole talk; from the north the
        mark over their head covers one's face."""
        from field.placing import REACH, length, way_to  # they import the stories
        from field.somebody import WIDE
        p, at = self.players[i], self.folk_of(next((k for k, spot in INSIDE.items() if spot == key), key))['pos']
        if p['region'] != MEADOW or p.get('ride') or self.paths[i] or self.held(i):
            return
        p['face'] = direction(at[0]-p['pos'][0], at[1]-p['pos'][1])
        if abs(p['pos'][0]-at[0]) >= WIDE or abs(p['pos'][1]-at[1]) >= REACH:
            return
        x, y = cell(at)
        walls = self.walls(i, MEADOW)
        friend = self.players[1-i]['pos'] if self.players[1-i]['region'] == MEADOW else None
        sides = [center(x+d, y) for d in (-1, 1)]
        for spot in sorted(sides, key=lambda q: dist(q, p['pos'])):
            if clear(spot, MEADOW, walls) and not (friend and not self.solo and dist(spot, friend) < WIDE):
                way = way_to(p['pos'], spot, MEADOW, walls)
                if way and length(p['pos'], way) < 4*TILE:
                    return self.turn_aside(i, way, at)

    def folk_heed(self, key):
        """Which way this person looks at whoever talks to them, or None."""
        at = self.folk_of(key)['pos']
        who = next((p for i, p in enumerate(self.players) if self.panel[i] and self.panel[i][0] == key
                    and p['region'] == MEADOW), None)
        return who and direction(who['pos'][0]-at[0], who['pos'][1]-at[1])

    def folk_visible(self, key):
        who = next((k for k, spot in INSIDE.items() if spot == key), key)
        return who not in INSIDE or (self.folk_of(who)['doing'] == 'home') == (key != who)

    def folk_point(self, point):
        key = point['id']
        look, outfit = LOOKS[key]
        point.update(trainer=look, outfit=outfit, mead=key)
        if key == MAILI_BED:
            return dict(point, doing='bed')
        if key == SHU_MILL:
            return dict(point, doing='bed' if self.life.night(self.now) else 'mill', face=5)
        who = self.folk_of(key)
        x, y = cell(who['pos'])
        point.update(x=x, y=y, px=round(who['pos'][0], 1), py=round(who['pos'][1], 1), face=who['face'],
                     moving=who['moving'], doing=self.folk_doing(key))
        if (heed := self.folk_heed(key)) is not None:
            point['heed'] = heed
        return point

    def folk_doing(self, key):
        """What one sees this person do: by day the rain interrupts the work and the naps outside."""
        doing = self.folk_of(key)['doing']
        # Maili's birds sit under his hat in the evening rain too.
        wet = self.sky in RAIN and (not self.life.night(self.now) or key == MAILI and doing == 'rest')
        return 'wet' if wet and doing in ('cut', 'nap', 'scare', 'feed', 'rest', 'spin', 'old') else doing

    def folk_part(self, i, key, ticket):
        """Which part of what this person has to say this talk is: ('meet', ''), ('news', what about)
        or ('', '') for the small talk. Each trainer is told the first two once, to the last page."""
        if self.page(ticket, lambda: key == MAILI_BED or key == SHU_MILL and self.life.night(self.now), 'dozes'):
            return '', ''
        key = SHU if key == SHU_MILL else key
        if self.untold(i, ticket, 'mead_meet:'+key):
            return 'meet', ''
        now = self.page(ticket, lambda: self.folk_news(i, key), 'news')
        return ('news', now) if now and self.untold(i, ticket, f'mead_news:{key}:{now}') else ('', '')

    def folk_news(self, i, key):
        """What there is to say about Snorlax now, or ''."""
        now = 'asleep' if 'road' not in self.flags else self.road_way()
        if self.shared_story_claimed('road'):
            now = 'gone'  # it travels with the team
        if key == PU and now == 'asleep' and 'flute' in self.flags:
            # He knows his own flute, also before anybody has met Snorlax.
            now = 'found' if 'meadow_met' in self.flags else 'his'
        # About the drawn faces only while they can still be seen.
        fits = now != 'lullaby' or self.hair(i) and self.players[i].get('outfit') not in CLOSED
        return now if self.tide_story['active'] and fits and ('meadow_met' in self.flags or now == 'his') else ''

    def folk_flag(self, flag):
        """For the cards and the journal of the two."""
        if flag not in self.flags:
            self.flags[flag] = '1'
            self.want_save = True

    def folk_rows(self, i, key, part='', now=''):
        """What this person says now. The words are chosen once for each time someone comes."""
        dozes = key == MAILI_BED or key == SHU_MILL and self.life.night(self.now)
        if dozes:
            return ((NAMES[key], BED[key][self.folk_next(i, key) % len(BED[key])]),)
        inside, key = key == SHU_MILL, SHU if key == SHU_MILL else key
        if part == 'meet':
            self.folk_flag('mead_met:'+key)
            rows = MEET[key]['mill' if inside else self.folk_moment(key, MEET[key])]
            # Whoever came up to them is the one they answer.
            who = {name for name, _ in rows} & {'A', 'B'}
            if not self.solo and who == {'AB'[1-i]}:
                rows = swapped(rows)
            return self.mead_cast(i, rows)
        if part == 'news':
            self.folk_flag(f'mead_news:{key}:{now}')
            if now == 'found' and f'mead_news:{key}:his' in self.flags:
                return ((NAMES[key], FOUND_AGAIN),)
            return ((NAMES[key], NEWS[key][now]),)
        words, doing = LINES[key], 'mill' if inside else self.folk_moment(key, LINES[key])
        lines = words[doing]
        if self.sky in RAIN and doing in ('wind', 'pipe', 'rest') and self.folk_next(i, key+':rain') % 2 == 0:
            lines = words['wet']
        if lines is words['wet'] and self.sky == '雷雨':
            lines = words.get('gone', lines)
        elif doing == 'wind' and lines is not words['wet']:
            lines = words['morning' if self.life.hour(self.now) < 12 else 'afternoon']+lines
        # The words for rain have their own turn: they come every other time, and the same half otherwise.
        line = lines[self.folk_next(i, key+':wet' if lines in (words['wet'], words.get('gone')) else key) % len(lines)]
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
        part = self.folk_part(i, key, ticket)
        rows = self.page(ticket, lambda: self.folk_rows(i, key, *part), part)
        gift = self.page(ticket, lambda: self.folk_gift(key), 'gift')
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
        elif kind == 'spin':
            self.mead_say(key, '预备……转！')
            self.mead_say(key, '停！……谁在动？地在动！', 2.4)
        elif kind == 'straw':
            self.mead_wear(seats, 'straw', STRAW_TIME)
            self.mead_say(key, '来了。……洒了一半。')
        else:
            self.mead_wear(seats, 'bird', BIRD_TIME)
            self.mead_say(key, '哈哈！队长看上你的头发了！')

    def mead_wear(self, seats, what, seconds):
        for seat in seats:
            self.mead_head[seat] = [what, self.now+seconds]


CARDS = {
    PU: dict(name='蒲爷爷', look=LOOKS[PU], zone=MEADOW, line='你挡着东南风了。', moments=[
        ('mead_met:'+PU, '在风向袋底下看风。他说每一阵风脾气都不一样。'),
        ('mead_did:wind', '教我们站着不动，等风。风真的来了。'),
        ('mead_news:%s:flute' % PU, '把刻着「蒲」字的竹笛送给了我们。'),
    ]),
    DUO: dict(name='阿垛', look=LOOKS[DUO], zone=MEADOW, line='踩着了。', moments=[
        ('mead_met:'+DUO, '一个人割一整片麦子，一句话最多四个字。'),
        ('mead_did:straw', '扔过来一捆麦子，一半洒在了我们头上。'),
    ]),
    MAILI: dict(name='麦粒', look=LOOKS[MAILI], zone=MEADOW, line='它们说吃完就走。', moments=[
        ('mead_met:'+MAILI, '麦子的弟弟，负责赶鸟，把鸟全喂胖了。'),
        ('mead_did:bird', '教我们吹口哨。最胖的队长落在了头顶上。'),
    ]),
    SHU: dict(name='小树', look=LOOKS[SHU], zone=MEADOW, line='它有四片帆，我才两只胳膊。', moments=[
        ('mead_met:'+SHU, '天天跟风车比谁先转晕，一次也没赢过。'),
        ('mead_did:spin', '带我们一起转圈。转完了，地还在动。'),
    ]),
}
