"""The lullaby on the windmill meadow (easter egg 2, docs/story_easter_eggs.md): a singing partner
puts everybody to sleep except Snorlax, and is so offended that it draws on their faces.

While Snorlax lies in the lane this is a way of waking it. Later, when it naps on the meadow, the
partner can sing again; then only the faces are drawn on.

Only a friend who stands near by with free hands falls asleep. Whoever is on another map, far away,
in a battle, riding or reading goes on undisturbed and gets no moustache.
"""
from math import atan2, cos, dist, inf, sin

from i18n import say
from stories import eggs
from stories.eggs import Cast, Egg, Picture, Take
from stories.meadow_data import MEADOW, MIDDLE, NAPS
from stories.scenes import watches
from world.regions import center, route

SONG = 3.2  # seconds of singing before the first one falls asleep
BEDS = ((50, 23), (52, 23))  # where the two lie: north of the road, all four in one picture
STAGE = (52, 24)  # the middle of the scene in front of Snorlax
TURNS = (0, .9, -.9, 1.7, -1.7)
SING = 'mead_sing'
SINGING = '嘘，正唱着呢。'  # to who wants something else meanwhile (scenes.py)
HAIR = 'mead_hair'  # '<day it was drawn>:<how it is drawn>:<on whom, 0, 1 and x for Xiaosui>'
DRAWN = {'small': 'whiskers', 'middle': 'moustache', 'big': 'curls'}
SINGERS = eggs.family('igglybuff', *DRAWN)
HOME = (9, 27)  # an Igglybuff hums among the tulips


def song(f, scene):
    f.mead_song = f.now
    f.mead_effect('song')
    scene['listeners'] = f.lullaby_ears(scene['by'])
    for i in scene['listeners']:
        if f.reads_own(i):
            continue
        f.stop(i)
        f.egg_way_to_bed(i)


def asleep(who, words):
    def fall(f, scene):
        if who in (0, 1) and not f.falls_asleep(who, scene):
            return
        f.sleep_down(who)
        if who in scene['cast']:
            scene['cast'][who].update(pose='sleep', pose_id=f.egg_next(), pose_until=f.now+60)
        names = {k: f.players[i]['name'] for i, k in enumerate('ab')}
        f.egg_say('', say(words, **{k: v for k, v in names.items() if '{%s}' % k in words}))
    return fall


def draw_faces(f, scene):
    f.draw_faces(scene['take'], [who for who in (0, 1) if f.dozing(who)]+['x'])


def wake(f, scene):
    f.lullaby_wakes()
    scene['cast']['xiaosui']['pose_until'] = f.now+2.6  # together with the two


def take(note, hum, sulk):
    p = 'partner'
    steps = (
        eggs.go(p, 52, 25), eggs.face(p, 'east'), eggs.pose(p, 'puff', .8), eggs.run(song),
        eggs.line(p, hum), eggs.pose(p, 'lean', 1),
        eggs.run(asleep('xiaosui', '小穗睡着了。')), eggs.emote('xiaosui', 'sleep'),
        eggs.pose(p, 'nod', 1.3), eggs.wait(.7),
        eggs.run(asleep(0, '{a}睡着了。')), eggs.pose(p, 'nod', 1.3), eggs.wait(.7),
        eggs.run(asleep(1, '{b}也睡着了。')), eggs.pose(p, 'lean', 1.4), eggs.wait(1),
        eggs.face(p, 'south'), eggs.emote(p, 'question'), eggs.wait(1.2),
        eggs.pose(p, 'puff', 1.1), eggs.line(p, sulk),
        eggs.go(p, 51, 23, run=True), eggs.pose(p, 'shake', .9), eggs.run(draw_faces),
        eggs.sound('pageTurn'), eggs.pose(p, 'hop', .7),
        eggs.go(p, 50, 26, run=True), eggs.face(p, 'east'), eggs.mark(), eggs.run(wake),
        eggs.line('', '卡比兽醒了。'), eggs.pose(p, 'puff', 2), eggs.emote(p, 'note'),
        eggs.wait(1.5))
    return Take(steps, note, picture=Picture(
        ground='grass', cast=(('xiaosui', 40, 86, 'south'),), partner=(122, 88, 'west')))


def ready(f):
    # After a song that was cut short they get up first; whoever sleeps presses in vain.
    return (f.road_asleep() and f.road_xiaosui_here() and not f.mead_react_now()
            and not f.dozing(0) and not f.dozing(1))


EGGS = (Egg(
    'lullaby', '摇篮曲', 'windmill_meadow', at=(53, 24), place='road',
    who=SINGERS, when=ready, verb='唱首歌', grows=False, hush=SINGING,
    local=('小穗', '哈——欠——。谁要是会唱歌就好了，我都两天没睡了。', '我数到第九百个呼噜了。它都不累的吗？',
           '我给它唱过一段。它翻了个身，鸟全跑了。', '要是来只嗓子好的宝可梦……哈——欠——。'), local_at=(48, 24),
    cast={'xiaosui': Cast(look=18, at=(48, 22))},
    takes={
        'small': take('宝宝丁唱到第二句，全场都睡着了。它给每人画了三根胡须。', '啦……啦啦……', '……哼！'),
        'middle': take('胖丁唱完了，没有一个人在听。它掏出了笔。', '噗噜噜……噗噜……', '噗！'),
        'big': take('胖可丁唱得最好听，所以它最生气。胡子也画得最好看。', '胖噜……胖噜噜……', '胖！！')}),)


class MeadowLullaby:
    """Mixed into Field."""

    def init_lullaby(self):
        self.mead_song = None  # when somebody began to sing
        self.mead_doze = {}  # who -> (since, until): 'xiaosui' or the seat of a trainer
        self.mead_later = []  # (time, seat who falls asleep, or how the faces are drawn on)
        self.mead_again_at = 0
        self.mead_hum = -1  # day on which the Igglybuff of the tulips came

    def lullaby_on(self):
        return bool(self.egg_scene and self.egg_scene['egg'].id == 'lullaby')

    def mead_egg(self):
        """Whether an easter egg goes on here. One on another map changes nothing on the meadow."""
        return bool(self.egg_scene and self.egg_scene['egg'].z == MEADOW)

    # ---- Who listens ----
    def mead_hushed(self, i):
        """Whether this trainer sleeps, or stands near those a scene of the meadow is about, wherever
        they are by now: the singer beside the napping Snorlax, Snorlax being woken and leaving the
        lane, the cart. The egg speaks for itself (Egg.hush); a friend elsewhere goes on."""
        p = self.players[i]
        here = p['region'] == MEADOW and not self.offline[i]

        def near(name, start, at):
            far = dist(p['pos'], at) if here and at is not None else inf
            return watches(self, 'meadow:'+name, start, i, far)
        # Asks about every scene, as each remembers who watches it.
        song = near('song', self.mead_later and self.mead_later[-1][0],
                    center(*NAPS[self.road_way()]) if self.mead_later else None)
        waking = near('waking', self.road_move and self.road_move['start'], self.mead_waking())
        cart = near('cart', self.mead_cart, self.cart_point())
        if here and (self.dozing(i) or song):
            return SINGING
        return waking or cart

    def mead_waking(self):
        """Where Snorlax is while it is woken and leaves the lane, or None. The result of a battle, still
        open, is no scene yet."""
        if not self.road_move or self.road_move['phase'] == 'wait':
            return None
        at = self.mead_walk and self.mead_walk_point()
        return at[0] if at else center(*MIDDLE)

    def clear_stage(self):
        """Wild partners walk away from the singer and the sleepers, as far as their home allows."""
        if not (self.lullaby_on() or self.mead_later):
            return
        x, y = center(*(STAGE if self.lullaby_on() else NAPS[self.road_way()]))
        for m in self.local[MEADOW].values():
            u, v = m['pos']
            if dist((x, y), (u, v)) < 7*24 and m['down'] < self.now and not m.get('hooked') and not m.get('water'):
                # Straight away, or round what stood in the way of the last step.
                turn = m['song_turn'] = (m.get('song_turn', 0) + (not any(m['velocity']))) % len(TURNS)
                a = atan2(v-y, u-x)+TURNS[turn]
                self.run(m, cos(a), sin(a), 70)
                m.update(emote=0, until=self.now+.5, next=self.now+.5)

    def lullaby_ears(self, i):
        """Trainer i and a friend close enough to hear it, without anything else to do. An open page
        is no reason to leave somebody out: it is asked about when their turn to fall asleep comes."""
        return [seat for seat in ((0, 1) if self.solo else self.witnesses(i)) if self.free_to_doze(seat)]

    def last_page(self, i):
        """Whether trainer i still has the page open that the friend, who read it along, closed already."""
        return bool(self.panel[i] and self.listen[i] is not None and self.panel[i] == self.mirror[i]
                    and self.panel[1-i] != self.panel[i])

    def reads_own(self, i):
        """Whether trainer i reads something of their own."""
        return bool(self.panel[i] and not self.last_page(i))

    def free_to_doze(self, i):
        p = self.players[i]
        return bool(p['region'] == MEADOW and not self.offline[i] and not self.fights[i]
                    and not self.results[i] and not p.get('ride')
                    and not self.life.talk[i])

    def falls_asleep(self, i, scene):
        """Asked when it is this trainer's turn: they may have left or begun something meanwhile."""
        return (i in scene.get('listeners', ()) and self.free_to_doze(i) and not self.reads_own(i)
                and dist(self.players[i]['pos'], center(*BEDS[i])) < 8*24)

    # ---- Faces ----
    def hair_day(self):
        """Number of the day, counted from six in the morning."""
        from activities.life import HOUR  # life imports the stories
        return int((self.life.offset+self.now)/HOUR-6)//24

    def draw_faces(self, how, whom):
        on = {str(who) for who in whom} | {who for who in '01x' if self.hair(who)}
        self.flags[HAIR] = f'{self.hair_day()}:{DRAWN[how]}:{"".join(sorted(on))}'
        self.want_save = True
        self.mead_effect('draw')

    def hair(self, who=None):
        """What is drawn on this face (0, 1, 'x') or on any, until the next morning."""
        day, how, on = (self.flags.get(HAIR, '')+'::').split(':')[:3]
        return how if day == str(self.hair_day()) and (who is None or str(who) in on) else ''

    # ---- Sleep ----
    def egg_way_to_bed(self, i):
        self.paths[i] = route(self.players[i]['pos'], center(*BEDS[i]), MEADOW,
                              blocked=self.walls(i, MEADOW))

    def sleep_down(self, who):
        """Down they go; without a scene that wakes them they get up by themselves."""
        self.mead_doze[who] = (self.now, self.now+20)
        self.mead_effect('doze', who if who in (0, 1) else 0)
        if who in (0, 1) and self.players[who]['region'] == MEADOW:
            p = self.players[who]
            if self.last_page(who):
                self.hush(who)  # what was not read to the end is told again
            self.stop(who)
            if self.road_asleep() and dist(p['pos'], center(*BEDS[who])) < 30:
                p['pos'] = center(*BEDS[who])
            p.update(face=0, moving=False)
            self.changes[who] += 1

    def dozing(self, who):
        since, until = self.mead_doze.get(who, (0, 0))
        if who in (0, 1) and (self.players[who]['region'] != MEADOW or self.fights[who]):
            return None
        return since if self.now < until else None

    def lullaby_wakes(self):
        """The only one awake is Snorlax. Everybody else gets up when it stands."""
        if 'road' in self.flags or self.road_move:
            return  # it was woken another way meanwhile
        self.flags['road'] = '卡比兽醒了，让开了路。'
        self.flags['road_method'] = 'lullaby'
        self.want_save = True
        self.road_journal()
        slept = [i for i in self.tide_seats() if self.dozing(i)]
        move = self.start_road_move('lullaby', slept or [self.egg_scene['by']], 'show')
        move['at'] = self.now
        self.mead_effect('show')
        self.mead_doze = {who: (since, self.now+2.6) for who, (since, _) in self.mead_doze.items()}

    def road_way_now(self):
        return self.road_move and self.road_move['method']

    def can_lull(self, i):
        """Whether the button of the lane begins the lullaby for this trainer."""
        return self.egg_offer(EGGS[0], i) == 'on'

    # ---- Singing again beside the napping Snorlax ----
    def can_sing(self, i):
        return (self.road_napping() and SINGERS.get(self.players[i]['lead'])
                and not self.mead_egg() and self.mead_again_at < self.now)

    def sing(self, i):
        if not self.can_sing(i):
            return
        self.mead_song, self.mead_again_at = self.now, self.now+20
        self.mead_effect('song', i)
        self.mead_later = [(self.now+SONG+n*1.1, seat) for n, seat in enumerate(
            self.lullaby_ears(i))]
        self.mead_later.append((self.now+SONG+3.6, SINGERS[self.players[i]['lead']]))

    def tick_lullaby(self):
        self.clear_stage()
        for row in [r for r in self.mead_later if r[0] <= self.now]:
            self.mead_later.remove(row)
            if row[1] in DRAWN:
                slept = [seat for seat in (0, 1) if self.dozing(seat)]
                if not slept:
                    continue  # nobody is left to draw on
                self.draw_faces(row[1], slept)
                self.mead_doze = {k: (a, self.now+2) for k, (a, _) in self.mead_doze.items()}
                self.mead_say('AB'[slept[-1]], '……我脸上怎么凉凉的。', 2.6)
                if len(slept) == 2:
                    self.mead_say('A', '噗。你先别照镜子。', 4.6)
            elif self.free_to_doze(row[1]) and not self.reads_own(row[1]):
                self.sleep_down(row[1])
        if not self.mead_later and not self.lullaby_on() and self.road_way_now() != 'lullaby':
            # The song was cut short: nobody has to lie there any longer.
            self.mead_doze = {k: (a, min(b, self.now+2)) for k, (a, b) in self.mead_doze.items() if b > self.now}
        if self.mead_song and self.now-self.mead_song > 20:
            self.mead_song = None
        day = self.life.day(self.now)
        if self.mead_hum != day and self.mead_here() and not self.life.night(self.now):
            self.mead_hum = day
            if not any(m['key'] == 'igglybuff' for m in self.local[MEADOW].values()):
                self.spawn(MEADOW, center(*HOME), 'igglybuff')

