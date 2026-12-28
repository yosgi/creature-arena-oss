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
