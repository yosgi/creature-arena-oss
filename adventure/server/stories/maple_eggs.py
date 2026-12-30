"""Easter eggs of Maple Town (eggs.py): a Fighting partner and the two who do not want to pay for their sugar cakes,
and an Electric one on the evening when the little train stands on the bridge without light. Both keep to a few
simple gestures. maple_town.py hands them over.
"""
from math import dist

from creatures.field_data import LINES
from stories import eggs
from stories.eggs import Cast, Egg, Picture, Take
from world import town_train
from world.regions import TILE, Z, center

TOWN = Z('maple_bridge')
ROGUES, DARK = 'maple_rogues', 'maple_dark_train'
TASTER, NOSE, GLOVE = 'maple_taster', 'sprout_nose', 'sprout_glove'
# The notice at the end of the conveyor, and the flag that says it was read: from then on the meadow has a Snorlax
# until somebody has caught one (meadow.py).
TASTING, WANTED = 'maple_tasting', 'maple_taster_wanted'
SLANT, SULK, STALL = 'maple_slant', 'maple_sulk', 'town_granny'
CARRIES = ('maple_carries0', 'maple_carries1')
# Places of the two: (cell, name, line said in turn). They stand before the stall, and carry flour from the day after.
PAIR = {
    SLANT: ((21, 29), 'maple_slant', 7, ('这条街归我们管。……大概吧。', '看什么看，没见过人买糖饼啊？')),
    SULK: ((23, 30), 'maple_sulk', 1, ('记账！都记账！', '……其实我们没有账本。'))}
AFTER = {
    CARRIES[0]: ((17, 30), 'maple_slant', 7, ('扛面粉？顺路。真的是顺路。', '婆婆说，扛一袋，给一块。')),
    CARRIES[1]: ((21, 30), 'maple_sulk', 1, ('别告诉别人，我们现在归婆婆管。', '糖饼两块五一个。我背得可熟了。'))}
THERE, HELPING = (10, 16), (9, 11)
NIGHT = (21, 24)
STANDS = (14.5, 15.1)  # columns of the bridge in which the engine is stopped
MOST = 75  # seconds the train stands at most
STEP_DOWN = ((19, 33), (20, 33))
# Small round ones charm the two instead of frightening them.
CUTE = {form for root in ('marill', 'togepi', 'pichu', 'eevee', 'jigglypuff', 'cleffa', 'chikorita', 'mareep') if root in LINES
        for form in LINES[root][:2]}


def says(text):
    """The grandpa speaks out of his carriage, not on the map."""
    return eggs.run(lambda f, scene: f.town_say('grandpa', text))


ROGUE_STEPS = (
    eggs.line('slant', '老太太，这条街归我们管。懂不懂规矩？'),
    eggs.go('partner', 20, 30), eggs.face('partner', 'slant'), eggs.wait(.5),
    eggs.pose('partner', 'puff', 1), eggs.line('', '它掰了掰手指头。咔，咔。'),
    eggs.together(eggs.emote('slant', 'alert'), eggs.emote('sulk', 'alert'),
                  eggs.go('slant', 22, 29), eggs.go('sulk', 24, 30)),
    eggs.together(eggs.face('slant', 'partner'), eggs.face('sulk', 'partner')),
    eggs.line('slant', '……我、我们就是想问问多少钱。'),
    eggs.line('granny', '两块五。昨天的也没给，一共十块。'),
    eggs.go('sulk', 21, 29), eggs.face('sulk', 'west'), eggs.sound('coin'), eggs.prop('money', 'on'),
    eggs.go('sulk', 24, 30), eggs.together(eggs.face('sulk', 'west'), eggs.face('slant', 'west')),
    eggs.mark(),
    eggs.together(eggs.pose('slant', 'nod', .9), eggs.pose('sulk', 'nod', .9)),
    eggs.line('', '两个人鞠了一躬，倒退着走了。'),
    eggs.together(eggs.go('slant', 26, 31, run=True), eggs.go('sulk', 27, 31, run=True)),
    eggs.face('granny', 'partner'), eggs.emote('granny', 'heart'), eggs.pose('partner', 'hop', .8))


DARK_STEPS = (
    eggs.wait(1), eggs.line('', '广播：「电路故障，请稍等。」'),
    eggs.emote('partner', 'question', 1.2), eggs.go('partner', 17, 33), eggs.face('partner', 'west'),
    eggs.pose('partner', 'lean', 1), eggs.line('', '它把脸贴在车头上，脸颊噼啪响。'),
    eggs.pose('partner', 'puff', 1), eggs.sound('confirm'), eggs.prop('lamp', 'on'), eggs.wait(1.4),
    eggs.line('', '灯没有全亮，只亮了车顶那一盏，很小，暖黄色的。'), eggs.pose('partner', 'gaze', 1.6),
    eggs.line('', '外面的星星，一下子全看得见了。'), eggs.mark(),
    says('「开了三十年车，头一回在桥上停下来。」'), eggs.wait(5.2), says('「……不急着修。」'),
    eggs.pose('partner', 'gaze', 3), eggs.emote('partner', 'heart'), eggs.wait(3))


# Snorlax at the end of the conveyor. What comes along is drawn as the props `carrot`, `rice` and `leaf`.
TASTER_STEPS = (
    eggs.together(eggs.go('mai', 19, 11), eggs.go('sui', 17, 11), eggs.go('partner', 22, 13)),
    eggs.together(eggs.face('mai', 'south'), eggs.face('sui', 'south')), eggs.face('partner', 'west'), eggs.pose('partner', 'gaze', .8),
    eggs.line('', '它在传送带的尽头站好，张开了嘴。'),
    eggs.prop('food', 'carrot'), eggs.wait(1.5), eggs.pose('partner', 'nod', .6), eggs.line('', '胡萝卜，进去了。'),
    eggs.prop('food', 'rice'), eggs.wait(1.5), eggs.pose('partner', 'nod', .6), eggs.line('', '饭团，进去了。'),
    eggs.prop('food', 'leaf'), eggs.wait(1.5), eggs.pose('partner', 'puff', 1),
    eggs.line('', '混进来一片落叶。它嚼了嚼，吐了出来。'), eggs.prop('food', ''), eggs.pose('partner', 'shake', .8), eggs.prop('note', ''), eggs.mark(),
    eggs.line('mai', '它比我会挑！'), eggs.line('sui', '装盒！你们倒是装盒啊！'),
    eggs.run(lambda f, scene: f.maple_taste()), eggs.face('partner', 'south'), eggs.prop('belly', 'on'), eggs.sound('confirm'),
    eggs.line('', '它肚子上多了一张纸：「试菜员，明天九点」。'), eggs.emote('partner', 'heart'),
    eggs.together(eggs.go('mai', 16, 9), eggs.go('sui', 15, 9)))
TASTER_AGAIN = (
    eggs.together(eggs.go('mai', 19, 11), eggs.go('sui', 17, 11), eggs.go('partner', 22, 13)),
    eggs.together(eggs.face('mai', 'south'), eggs.face('sui', 'south')), eggs.face('partner', 'west'), eggs.line('', '九点。它准时站在传送带的尽头。'),
    eggs.prop('food', 'carrot'), eggs.wait(1.5), eggs.pose('partner', 'nod', .6), eggs.prop('food', ''), eggs.mark(),
    eggs.run(lambda f, scene: f.maple_taste()), eggs.line('mai', '今天也合格！'), eggs.emote('partner', 'heart'),
    eggs.together(eggs.go('mai', 16, 9), eggs.go('sui', 15, 9)))

# The photo on the ground floor of Sprout Biotech. The lady of the desk is drawn by the room itself.
NOSE_STEPS = (
    eggs.go('partner', 10, 3), eggs.face('partner', 'north'), eggs.pose('partner', 'gaze', 1.6),
    eggs.line('', '它看着相框里那只菊草叶，看了好一会儿。'),
    eggs.pose('partner', 'lean', 1.4), eggs.line('', '它伸长脖子，跟它碰了碰鼻子。'), eggs.prop('mark', 'on'), eggs.mark(),
    eggs.line('', '前台：「欢迎来到晨芽……」'), eggs.wait(1.6),
    eggs.line('', '她话说了一半，看着它，笑容忘了收，也忘了接着说。'),
    eggs.face('partner', 'south'), eggs.emote('partner', 'heart'), eggs.wait(1))
CHIN_STEPS = (
    eggs.go('partner', 10, 3), eggs.face('partner', 'north'), eggs.pose('partner', 'gaze', 2),
    eggs.pose('partner', 'lean', 1.6), eggs.line('', '它低下头，下巴搁在相框边上，看了照片很久。'), eggs.prop('mark', 'on'), eggs.mark(),
    eggs.pose('partner', 'gaze', 2), eggs.line('', '前台：「……您这只，养了多久啦？」'),
    eggs.line('A', '没多久。就是一路走过来的。', True), eggs.wait(1.2),
    eggs.face('partner', 'south'), eggs.emote('partner', 'heart'), eggs.wait(1))
GLOVE_STEPS = (
    eggs.go('partner', 12, 6), eggs.face('partner', 'gardener'), eggs.face('gardener', 'partner'),
    eggs.pose('partner', 'gaze', 1), eggs.line('', '老花匠摘下手套，摸了摸它头上的叶子。'),
    eggs.pose('partner', 'nod', .9), eggs.mark(), eggs.line('gardener', '好久没在这儿见过菊草叶喽。'),
    eggs.emote('partner', 'heart'), eggs.pose('partner', 'gaze', 1.6))


def reaction(f, i):
    """What the two say to a partner that does not frighten them. It settles nothing: they come again."""
    if f.players[i]['lead'] in CUTE:
        return (('旁白', '它使劲瞪着那两个人。'), ('流氓', '好可爱啊。'), ('旁白', '两个人掏钱买了两块糖饼，都给了它。'))
    return (('旁白', '它也瞪着那两个人。'), ('流氓', '看、看什么看！我们……我们待会儿就给钱！'))


EGGS = (
    Egg(ROGUES, '赶走流氓', 'maple_bridge', at=(21, 30), who=eggs.of_type('fighting'), place=SLANT, verb='让它去说说',
        when=lambda f: f.town_visible(SLANT), grows=False,
        cast={'slant': Cast(spot=SLANT, face='west'), 'sulk': Cast(spot=SULK, face='west'),
              'granny': Cast(spot=STALL, face='east')},
        props={'money': (20, 28, 'flat')},
        takes={'any': Take(steps=ROGUE_STEPS, note='它什么也没说，只掰了掰手指头。', gift=(('bread', 1),),
                           picture=Picture(ground='stone', cast=(('slant', 112, 74, 'west'), ('sulk', 132, 80, 'west')),
                                           partner=(62, 78, 'east')))}),
    Egg(DARK, '桥上的五分钟', 'maple_bridge', at=(16, 33), who=eggs.of_type('electric'), start='told', grows=False,
        props={'lamp': (14, 32)},
        takes={'any': Take(steps=DARK_STEPS, note='灯灭了，它只点亮了最小的那一盏。',
                           picture=Picture(ground='stone', sky='night', partner=(80, 74, 'south')))}),
    Egg(TASTER, '试菜员', 'room.maple_gym', at=(21, 14), who=eggs.forms('snorlax'), place=TASTING, label='传送带的尽头', verb='让它试试菜',
        again='day', grows=False, props={'food': (20, 13, 'flat'), 'note': (21, 13, 'flat'), 'belly': (22, 14)},
        front=(21, 14, 23, 16), sides=[[(20, 14), (19, 14)], [(19, 16), (18, 16)]],
        cast={'mai': Cast(at=(16, 9), look=11), 'sui': Cast(at=(15, 9), look=17)},
        takes={'any': Take(steps=TASTER_STEPS, short=TASTER_AGAIN, note='落叶它自己吐出来了。', stays={'note': 'on'}, until='day',
                           gift=(('lunch', 1),), picture=Picture(ground='wood', partner=(80, 78, 'west')))}),
    Egg(NOSE, '照片里的那一只', 'room.sprout_lobby', at=(10, 3), who=eggs.family('chikorita', 'small', 'small', 'big'),
        place='sprout_photo', verb='让它看看', front=(9, 3, 11, 4), sides=[[(12, 3), (12, 4)], [(8, 3), (8, 4)]], props={'mark': (10, 3, 'flat')},
        takes={'small': Take(steps=NOSE_STEPS, note='它跟相框里的那一只，碰了碰鼻子。', stays={'mark': 'on'},
                             picture=Picture(ground='stone', partner=(80, 78, 'north'))),
               'big': Take(steps=CHIN_STEPS, note='它把下巴搁在相框边上，看了很久。', stays={'mark': 'on'},
                           picture=Picture(ground='stone', partner=(80, 78, 'north')))}),
    Egg(GLOVE, '花匠的手套', 'room.sprout_roof', at=(13, 6), who=eggs.family('chikorita', 'any'), place='sprout_gardener',
        verb='带它过去', when=lambda f: f.egg_seen(NOSE), grows=False, cast={'gardener': Cast(spot='sprout_gardener', face='south')},
        front=(11, 5, 14, 8), sides=[[(15, 6), (16, 6)], [(11, 8), (10, 8)]],
        takes={'any': Take(steps=GLOVE_STEPS, note='他说，好久没在这儿见过菊草叶喽。',
                           picture=Picture(ground='grass', cast=(('gardener', 100, 76, 'west'),), partner=(66, 78, 'east')))}),
)


def register(places):
    for key, (at, outfit, look, _) in {**PAIR, **AFTER}.items():
        places.spot(key, TOWN, *at, '流氓', 'story', verb='对话', town=True, label='对话', trainer=look, outfit=outfit)


LINES_OF = {key: row[3] for key, row in {**PAIR, **AFTER}.items()}


class MapleEggs:
    """Mixed into Field with MapleTown: when the two are there, and the train that stops."""

    def init_maple_eggs(self):
        self.rail_lag = 0  # seconds the little train is behind its timetable; it only looks at the clock
        self.rail_halt = None  # dict(at, riders): it stands on the bridge without light

    def taster_owned(self):
        """Whether one of the two has a Snorlax."""
        return any(b['key'] == 'snorlax' for i in ((0,) if self.solo else (0, 1)) for b in self.books[i])

    def taster_wanted(self):
        """The notice was read and nobody has a Snorlax yet."""
        return WANTED in self.flags and not self.taster_owned()

    def taster_read(self, i):
        if WANTED not in self.flags:
            self.flags[WANTED] = '1'
            self.want_save = True
            for seat in (0,) if self.solo else (0, 1):
                self.record(seat, '枫桥道馆在找试菜员。风车草原上有只小卡比兽，什么都想尝一口。')

    def taster_notice(self):
        """What hangs there. The big Snorlax of the meadow stays where it is: the notice is about a smaller one."""
        if self.egg_seen(TASTER):
            return '「试菜员，明天九点」。下面多了一行小字，「饭团多做一份，它要打包。」'
        return ('菜单牌背面钉着一张纸，写着「招试菜员一名，胃口要好。阿穗」\n'
                + ('你们身边不是就有一只卡比兽吗？让它走在最前面，带来这儿试试。' if self.taster_owned() else
                   '底下有人用铅笔添了一行，「风车草原上有只小卡比兽，见谁的饭都想尝一口。阿麦」'))

    def maple_taste(self):
        """The twins cook twice as much today, if they still cook (activities/gym_puzzles.py)."""
        room = self.gym_rooms.get(Z('room.maple_gym'))
        if room:
            room.taste()

    def rail_time(self):
        """The time by which the little train goes."""
        return (self.rail_halt['at'] if self.rail_halt else self.now)-self.rail_lag

    def maple_pair_there(self, key):
        hour, seen = self.life.hour(self.now), self.egg_seen(ROGUES)
        if key in PAIR:
            return not seen and THERE[0] <= hour < THERE[1]
        return bool(seen and self.egg_day_passed(ROGUES) and HELPING[0] <= hour < HELPING[1])

    def egg_day_passed(self, name):
        day = self.egg_day(name)
        return day is not None and self.life.day(self.now) > day

    def maple_pair_talk(self, i, key):
        if key == SULK and self.egg_offer(eggs.TABLE[ROGUES], i) == 'on':
            return self.egg_approach(eggs.TABLE[ROGUES], i)  # it does not matter which of the two one speaks to
        if key in PAIR and self.players[i]['lead'] in CUTE and not self.town_turn.get((i, key)):
            self.town_turn[i, key] = 1
            for seat in self.witnesses(i):
                self.tell(seat, reaction(self, i), '流氓', both=False)
            return
        n = self.town_turn.get((i, key), 0)
        self.town_turn[i, key] = n+1
        self.town_say(key, LINES_OF[key][n % 2])

    # ---- The dark train ----
    def tick_dark_train(self):
        if self.rail_halt:
            scene = self.egg_scene
            if scene and scene['egg'].id == DARK and scene['home'] is None and self.now-self.rail_halt['at'] < MOST:
                return
            halt, self.rail_halt = self.rail_halt, None
            self.rail_lag += self.now-halt['at']
            for i in halt['riders']:
                p = self.players[i]
                if (p['region'] == TOWN and not self.offline[i] and not self.paths[i] and not self.panel[i]
                        and dist(p['pos'], center(*STEP_DOWN[0])) < 3*TILE):
                    self.town_ride[i] = dict(car=2, since=self.now)
            return
        if self.egg_seen(DARK) or not NIGHT[0] <= self.life.hour(self.now) < NIGHT[1]:
            return
        x, y, _ = town_train.car(self.rail_time(), 0)
        if not (STANDS[0]*TILE <= x <= STANDS[1]*TILE and y > 31*TILE):
            return
        for i in range(1 if self.solo else 2):
            p = self.players[i]
            if p['region'] != TOWN or self.offline[i] or not self.egg_fits(eggs.TABLE[DARK], i, p['slot']):
                continue
            riders = [n for n in (0, 1) if self.town_ride[n]]
            if i not in riders and dist(p['pos'], center(16, 33)) > 7*TILE:
                continue
            # The doors open and whoever rides steps down onto the bank, where one sees it all.
            rides, self.town_ride = self.town_ride, [None, None]
            places = [list(q['pos']) for q in self.players]
            for n in riders:
                self.players[n].update(pos=center(*STEP_DOWN[n]), face=2, moving=False)
            if self.egg_tell(DARK, i, i):
                self.rail_halt = dict(at=self.now, riders=riders)
                self.refresh = 0
                return
            self.town_ride = rides
            for n in riders:
                self.players[n]['pos'] = places[n]
