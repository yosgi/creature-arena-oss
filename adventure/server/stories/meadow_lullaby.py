"""The lullaby on the windmill meadow (easter egg 2, docs/story_easter_eggs.md): a singing partner
puts everybody to sleep except Snorlax, and is so offended that it draws on their faces.

While Snorlax lies in the lane this is a way of waking it. Later, when it naps on the meadow, the
partner can sing again; then only the faces are drawn on.
"""
from math import dist

from i18n import say
from stories import eggs
from stories.eggs import Cast, Egg, Picture, Take
from stories.meadow_data import MEADOW
from world.regions import center, route

SONG = 3.2  # seconds of singing before the first one falls asleep
BEDS = ((50, 23), (52, 23))  # where the two lie: north of the road, all four in one picture
SING = 'mead_sing'
HAIR = 'mead_hair'  # '<morning until which it stays>:<how it is drawn>'
DRAWN = {'small': 'whiskers', 'middle': 'moustache', 'big': 'curls'}
SINGERS = eggs.family('igglybuff', *DRAWN)
HOME = (9, 27)  # an Igglybuff hums among the tulips


def song(f, scene):
    f.mead_song = f.now
    f.mead_effect('song')
    for i in f.mead_here():
        f.stop(i)
        f.egg_way_to_bed(i)


def asleep(who, words):
    def fall(f, scene):
        f.sleep_down(who)
        if who in scene['cast']:
            scene['cast'][who].update(pose='sleep', pose_id=f.egg_next(), pose_until=f.now+60)
        names = {k: f.players[i]['name'] for i, k in enumerate('ab')}
        f.egg_say('', say(words, **{k: v for k, v in names.items() if '{%s}' % k in words}))
    return fall


def draw_faces(f, scene):
    f.draw_faces(scene['take'])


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
    return f.road_asleep() and f.road_xiaosui_here() and not f.mead_react_now()


EGGS = (Egg(
    'lullaby', '摇篮曲', 'windmill_meadow', at=(53, 24), place='road',
    who=SINGERS, when=ready, verb='唱首歌', grows=False,
    local=('小穗', '哈——欠——。谁要是会唱歌就好了，我都两天没睡了。'), local_at=(48, 24),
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

    # ---- Faces ----
    def hair_day(self):
        """Number of the day, counted from six in the morning."""
        return int((self.life.offset+self.now)/20-6)//24

    def draw_faces(self, how):
        self.flags[HAIR] = f'{self.hair_day()}:{DRAWN[how]}'
        self.want_save = True
        self.mead_effect('draw')

    def hair(self):
        """What is drawn on the faces, until the next morning."""
        day, _, how = self.flags.get(HAIR, '').partition(':')
        return how if day == str(self.hair_day()) else ''

    # ---- Sleep ----
    def egg_way_to_bed(self, i):
        for seat in (0, 1) if self.solo else (i,):
            self.paths[seat] = route(self.players[seat]['pos'], center(*BEDS[seat]), MEADOW,
                                     blocked=self.walls(seat, MEADOW))

    def sleep_down(self, who):
        """Down they go; without a scene that wakes them they get up by themselves."""
        self.mead_doze[who] = (self.now, self.now+20)
        self.mead_effect('doze', who if who in (0, 1) else 0)
        if who in (0, 1) and self.players[who]['region'] == MEADOW:
            p = self.players[who]
            self.stop(who)
            if self.road_asleep() and dist(p['pos'], center(*BEDS[who])) < 9*24:
                p['pos'] = center(*BEDS[who])
            p.update(face=0, moving=False)
            self.changes[who] += 1

    def dozing(self, who):
        since, until = self.mead_doze.get(who, (0, 0))
        return since if self.now < until else None

    def lullaby_wakes(self):
        """The only one awake is Snorlax. Everybody else gets up when it stands."""
        self.flags['road'] = '卡比兽醒了，让开了路。'
        self.flags['road_method'] = 'lullaby'
        self.want_save = True
        move = self.start_road_move('lullaby', self.mead_here(), 'show')
        move['at'] = self.now
        self.mead_effect('show')
        self.mead_doze = {who: (since, self.now+2.6) for who, (since, _) in self.mead_doze.items()}

    def can_lull(self, i):
        """Whether the button of the lane begins the lullaby for this trainer."""
        return self.egg_offer(EGGS[0], i) == 'on'

    # ---- Singing again beside the napping Snorlax ----
    def can_sing(self, i):
        return (self.road_napping() and SINGERS.get(self.players[i]['lead'])
                and not self.egg_scene and self.mead_again_at < self.now)

    def sing(self, i):
        if not self.can_sing(i):
            return
        self.mead_song, self.mead_again_at = self.now, self.now+20
        self.mead_effect('song', i)
        self.mead_later = [(self.now+SONG+n*1.1, seat) for n, seat in enumerate(
            (0, 1) if self.solo else self.witnesses(i))]
        self.mead_later.append((self.now+SONG+3.6, SINGERS[self.players[i]['lead']]))

    def tick_lullaby(self):
        for row in [r for r in self.mead_later if r[0] <= self.now]:
            self.mead_later.remove(row)
            if row[1] in DRAWN:
                self.draw_faces(row[1])
                self.mead_doze = {k: (a, self.now+2) for k, (a, _) in self.mead_doze.items()}
                self.mead_say('B', '……我脸上怎么凉凉的。', 2.6)
                self.mead_say('A', '噗。你先别照镜子。', 4.6)
            elif not self.fights[row[1]] and self.players[row[1]]['region'] == MEADOW:
                self.sleep_down(row[1])
        if self.mead_song and self.now-self.mead_song > 20:
            self.mead_song = None
        day = self.life.day(self.now)
        if self.mead_hum != day and self.mead_here() and not self.life.night(self.now):
            self.mead_hum = day
            if not any(m['key'] == 'igglybuff' for m in self.local[MEADOW].values()):
                self.spawn(MEADOW, center(*HOME), 'igglybuff')

