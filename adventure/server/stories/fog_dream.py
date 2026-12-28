"""Easter egg 6 (docs/story_easter_eggs.md): Celebi brings one evening of the misty woods back for a while.

After the long way round, the fox waits at the bridge beside the comb. That evening comes back: one trainer
walks as the fox, whose eyes are bad, through white mist, the other knocks on the comb as the old woman, and
the fox finds her. Whoever walked straight through can stand in front once as the smallest of the little ones,
with Weezing behind them. Nothing of what happened later changes.

egg_scene.py runs the scenes; `fog_dream` is only what it adds: who is drawn as whom, how far it has come, and
where everybody stood before. When the scene ends early for any reason, tick_fog_dream puts them back. The
loops go through data alone (scene['next']), because the game is copied while it plays (rooms/rewind.py).
"""
from math import dist

from field.awake import waits_for
from stories import eggs, scenes
from stories.fog_apart import BLINK
from stories.eggs import Cast, Egg, Picture, Take
from stories.fog_data import (
    AGAIN, BRIDGE, DETOUR, END, EVENING, FRONT, KEEPER_LOOK, KNOCK, LEAD, LEAF, LEAF_LEFT, NOW_YOU, STAY, STRAIGHT, WOODS)
from world.places import SPOTS
from world.regions import TILE, center, route

LOST = (15, 24)  # where the fox comes out of the wood, that evening
KNEES = (8, 22)
REAR, REAR_MATE = (30, 15), (28, 15)  # the smallest starts behind all the others
AHEAD, PLACE = (31, 20), (30, 20)  # where it stops at first, and where it should be
SIDE = (28, 20)  # the place of the second one, on the left
TARDY = 6  # seconds the first one in place stands there before the second goes by itself
IDLE = 25  # seconds without a step after which the fox or the little one walks on by itself
LONGEST = 80  # seconds after which it does in any case
LAST = 100  # and after which it simply is there, whatever kept it
STRAY_FAR = {EVENING: 8.5*TILE, FRONT: 5.5*TILE}  # and as soon as it is about to walk out of the scene
HERS = 3*TILE  # so near the fox knows where she is
BESIDE = 1.7*TILE
SELF_KNOCK = 2.6  # seconds between two knocks of hers when nobody knocks for her
ASKING = 4  # seconds in which the scene has to begin after the choice
ALLOWED = {'axis', 'move', 'run', 'here', 'title', 'timingMode', 'mark', 'share', 'heard', 'ok', 'dismiss', 'resolve', 'pledge'}

scenes.OWN.add(KNOCK)


# ---- Steps of the scenes ----
def unseen(*names):
    """These of the cast are not there yet."""
    def step(f, scene):
        for name in names:
            scene['cast'][name].update(air=-1, air_at=f.now-9)
    return step


def appear(name):
    def step(f, scene):
        scene['cast'][name].update(air=0)
    return step


def back(kind):
    def step(f, scene):
        f.fog_dream_begin(kind, scene)
    return step


def phase(name):
    def step(f, scene):
        f.fog_dream.update(phase=name, at=f.now)
    return step


def placed(f, scene):
    f.fog_dream_place()


def told(f, scene):
    """What each of them is now, and what to do."""
    for n, role in f.fog_dream['seats'].items():
        f.notice(n, NOW_YOU[role], 'step')


def until(there):
    """Repeat the wait before this step until they have arrived."""
    def step(f, scene):
        if not f.fog_dream_arrived(there):
            scene['next'] -= 2
    return step


def home_again(f, scene):
    f.fog_dream_over()


P, M = eggs.PARTNER, eggs.MATE
EVENING_STEPS = (
    eggs.run(unseen('fox')), eggs.go(P, 9, 21), eggs.face(P, 'west'), eggs.pose(P, 'spin', 1), eggs.sound('legendIntro'),
    eggs.run(back(EVENING)), eggs.wait(1.7), eggs.together(eggs.hide(P), eggs.hide(M)), eggs.run(placed), eggs.wait(.4),
    eggs.run(phase('walk')), eggs.run(told), eggs.wait(.2), eggs.run(until(KNEES)),
    eggs.run(phase('home')), eggs.wait(.8), eggs.line('granny', '……是你的脚步声。'), eggs.wait(.4),
    eggs.line('granny', '走了好远吧。来，不用赶路了。'), eggs.run(phase('comb')), eggs.wait(6.5),
    eggs.run(phase('dawn')), eggs.wait(1.8), eggs.line('', '天亮的时候，她走了。它一直在。'), eggs.wait(1),
    eggs.mark(), eggs.run(phase('forth')), eggs.wait(1.5), eggs.run(home_again),
    eggs.together(eggs.show('fox', 8, 23), eggs.show(P, 9, 21), eggs.show(M, 11, 24)), eggs.wait(1.2),
    eggs.face('fox', 'east'), eggs.pose('fox', 'puff', 1.2), eggs.prop('comb', 'only'), eggs.sound('step'), eggs.wait(.5),
    eggs.face('fox', 'south'), eggs.wait(.8), eggs.go('fox', 27, 24), eggs.wait(.2))
FRONT_STEPS = (
    eggs.run(unseen('weezing')), eggs.go(P, 31, 21), eggs.face(P, 'north'), eggs.pose(P, 'spin', 1), eggs.sound('legendIntro'),
    eggs.run(back(FRONT)), eggs.wait(.9), eggs.together(eggs.hide(P), eggs.hide(M)), eggs.run(placed),
    eggs.run(appear('weezing')), eggs.wait(.3),
    eggs.run(phase('walk')), eggs.run(told), eggs.wait(.2), eggs.run(until(AHEAD)),
    eggs.line('weezing', '挡歪了。——往左一点。'), eggs.run(phase('left')), eggs.wait(.2), eggs.run(until(PLACE)),
    eggs.wait(.1), eggs.run(until(SIDE)),
    eggs.run(phase('home')), eggs.line('weezing', '对，就这儿。'), eggs.wait(1.8), eggs.mark(),
    eggs.run(phase('forth')), eggs.wait(1.5), eggs.run(unseen('weezing')), eggs.run(home_again),
    eggs.together(eggs.show(P, 31, 21), eggs.show(M, 33, 20)), eggs.emote(P, 'heart'), eggs.wait(1.2))


def asks(f):
    return f.flags.get(END) == DETOUR and not f.fog_stay


def brave(f):
    return f.flags.get(END) == STRAIGHT and not f.fog_stay


# granny: only her words are needed, at the place where fog_art.js draws her sitting; so she is drawn too small
# to be seen.
EGGS = (
    Egg(EVENING, '时光倒流', 'fog_woods', at=(10, 23), place=BRIDGE, who=eggs.forms('celebi'), start='told', when=asks,
        grows=False, hush='嘘。听，有敲梳背的声音。', props={'comb': (7, 22, 'flat')},
        cast={'fox': Cast(form='hazefox', at=(8, 23)), 'granny': Cast(look=KEEPER_LOOK, at=(7, 22), scale=.001)},
        takes={'any': Take(EVENING_STEPS, '那天傍晚，它没有走岔。', stays={'comb': 'only'}, picture=Picture(
            ground='wood', sky='dusk', cast=(('fox', 66, 74, 'east'),), partner=(104, 56, 'west')))}),
    Egg(FRONT, '时光倒流', 'fog_woods', at=(30, 19), place=LEAD, who=eggs.forms('celebi'), verb='陪陪它', when=brave,
        grows=False, hush='嘘，它正学着呢。', cast={'weezing': Cast(form='weezing', at=(30, 18), scale=1.35)},
        takes={'any': Take(FRONT_STEPS, '最小的那只，挡在了最前面。', picture=Picture(
            ground='grass', sky='day', cast=(('weezing', 62, 66, 'south'),), partner=(108, 60, 'west')))}))


class FogDream:
    """Mixed into FogStory."""

    def init_fog_dream(self):
        self.fog_dream = None
        self.fog_asked = None  # [seat who chose, until when] while the scene has yet to begin
        self.fog_asks = {}  # ticket -> whether the question is in this panel

    def fog_dreamt(self):
        return self.egg_seen(EVENING)

    # ---- The question at the bridge ----
    def fog_celebi(self, i):
        """The seat whose Celebi leads, at hand for trainer i, or None."""
        near = [n for n in (i, 1-i) if n == i or self.fog_near_bridge(n) and not self.offline[n]]
        return next((n for n in near if self.players[n]['lead'] == 'celebi'), None)

    def fog_can_dream(self, i, ticket):
        """Settled when the panel is first read, so that its words stay."""
        if ticket not in self.fog_asks:
            self.fog_asks = dict(list(self.fog_asks.items())[-7:])
            self.fog_asks[ticket] = asks(self) and not self.fog_dreamt() and self.fog_celebi(i) is not None
        return self.fog_asks[ticket]

    def fog_dream_chosen(self, i, cmd):
        if cmd == STAY:
            self.flags[LEAF] = '1'
            self.want_save = True
            self.fog_act('sit')
            for j in self.witnesses(i):
                self.notice(j, LEAF_LEFT, 'rustle')
        elif not self.fog_dream:
            self.fog_asked = [i, self.now+ASKING]

    def fog_ask_egg(self):
        i, late = self.fog_asked
        seat = self.fog_celebi(i)
        reads = any(page and (n in (i, seat) or self.players[n]['region'] == WOODS and waits_for(self, n))
                    for n, page in enumerate(self.panel))
        if seat is not None and not reads and self.egg_tell(EVENING, i, seat):
            self.fog_asked = None
        elif self.now > late:
            self.fog_asked = None
            self.notice(i, '时拉比歪了歪头。等大家都闲下来，再请它一次吧。')

    # ---- The time that came back ----
    def fog_dream_begin(self, kind, scene):
        by = scene['by']
        j = 1-by
        joins = (self.solo or not self.offline[j] and self.players[j]['region'] == WOODS and self.egg_ready(j)
                 and dist(self.players[j]['pos'], self.players[by]['pos']) <= 300)
        if kind == EVENING:
            # Whoever met the old woman plays her; alone, one is the fox and she knocks herself.
            comb = 1 if self.solo else self.fog_cast()[1]
            seats = {1-comb: 'fox', comb: 'granny'} if joins else {by: 'fox'}
        else:
            seats = {by: 'little', **({j: 'second'} if joins else {})}
        self.fog_dream = dict(kind=kind, phase='back', at=self.now, seats=seats, id=scene['id'], back={}, knock=-9, knocks=0,
                              hers=self.now, since=self.now, step={n: self.now for n in seats},
                              led={n: 0 for n in seats}, there=[])
        for n in seats:
            self.stop(n)

    def fog_dream_place(self):
        """Under the white, everybody goes to where they were on that evening."""
        d = self.fog_dream
        spots = dict(fox=LOST, granny=(7, 22), little=REAR, second=SIDE if self.solo else REAR_MATE)
        for n, role in d['seats'].items():
            p = self.players[n]
            self.stop(n)
            d['back'][n] = [*p['pos'], p.get('face', 0)]
            self.seen[n]['fog_back'] = [*map(round, p['pos'])]  # for a restart in the middle
            p.update(pos=center(*spots[role]), face={'fox': 2, 'granny': 6}.get(role, 0), moving=False)
        if self.solo and d['kind'] == FRONT:
            d.update(there=[1], placed_at=self.now)  # playing alone, the companion is in place already
        d.update(since=self.now, step={n: self.now for n in d['seats']}, hers=self.now)

    def fog_dream_over(self):
        d, self.fog_dream = self.fog_dream, None
        for n, (x, y, face) in d['back'].items():
            self.seen[n].pop('fog_back', None)
            p = self.players[n]
            if p['region'] == WOODS and not self.fights[n]:
                self.stop(n)
                p.update(pos=[x, y], face=face, moving=False)
            self.changes[n] += 1
        if d['kind'] == EVENING and self.fog_dreamt():
            self.flags[LEAF] = '1'

    def fog_dream_seat(self, there):
        """The seat that has to arrive at this place, or None."""
        roles = ('second',) if there == SIDE else ('fox', 'little')
        return next((n for n, role in self.fog_dream['seats'].items() if role in roles), None)

    def fog_gone(self, n):
        """Without a connection, and not only for the moment in which a page loads again."""
        return not self.solo and self.offline[n] and (self.fog_blinked is None or self.now-self.fog_blinked >= BLINK)

    def fog_dream_arrived(self, there):
        d, n = self.fog_dream, self.fog_dream_seat(there)
        if n is None or there == SIDE and n in d['there']:
            return True
        p, goal = self.players[n], center(*there)
        if self.now-d['since'] > LAST or self.fog_gone(n):
            self.stop(n)
            p.update(pos=list(goal), moving=False)  # nobody waits for a friend who is not there
        if p['moving'] and not d['led'][n]:
            d['step'][n] = self.now
        far = dist(p['pos'], goal)
        if far <= (26 if there == KNEES else 13) or p['region'] != WOODS:
            self.stop(n)
            if there == KNEES:
                p['face'] = 2
            elif there != AHEAD:
                p['face'] = 0
                d['there'].append(n)
                d.setdefault('placed_at', self.now)
            d['step'][n], d['led'][n] = self.now, 0
            return True
        lost = far > STRAY_FAR[d['kind']]
        # Close to her the fox walks the last steps by itself; and so does a little one that has moved and stopped
        # beside its place.
        found = far <= HERS if there == KNEES else far <= BESIDE and not p['moving'] and d['step'][n] > d['at']+.2
        tardy = there == SIDE and d['there'] and self.now-max(d['step'][n], d['placed_at']) > TARDY
        if lost or found or tardy or self.now-d['step'][n] > IDLE or self.now-d['since'] > LONGEST:
            d['led'][n] = self.now+(1.2 if lost else 60)
        elif self.now > d['led'][n]:
            d['led'][n] = 0
        if d['led'][n]:
            self.axis[n] = None
            if not self.paths[n]:
                self.paths[n] = route(p['pos'], goal, WOODS, True, self.walls(n, WOODS))
        return False

    def fog_knock(self, i=None):
        d = self.fog_dream
        if self.now-d['knock'] < .5:
            return
        d.update(knock=self.now, knocks=d['knocks']+1)
        if i is not None:
            d['hers'] = self.now
        self.egg_do(eggs.sound('bump'))

    def tick_fog_dream(self, dt):
        if self.fog_asked:
            self.fog_ask_egg()
        d = self.fog_dream
        if not d:
            for n in (0, 1):
                at = self.seen[n].pop('fog_back', None)
                if at and self.players[n]['region'] == WOODS:
                    self.players[n].update(pos=at, moving=False)  # the evening was cut off by a restart
            return False
        s = self.egg_scene
        if not s or s['id'] != d['id'] or s['home'] is not None:
            self.fog_dream_over()  # it ended early
            return True
        if d['kind'] == FRONT and d['phase'] in ('walk', 'left'):
            self.fog_dream_arrived(SIDE)  # the two may take their places in any order
        if d['kind'] == EVENING and d['phase'] == 'walk':
            hers = next((n for n, role in d['seats'].items() if role == 'granny'), None)
            alone = self.solo or hers is None or self.now-d['hers'] > 5
            if alone and self.now-d['knock'] > SELF_KNOCK:
                self.fog_knock()
        return True

    # ---- What they can do meanwhile ----
    def fog_dream_role(self, i):
        return self.fog_dream and self.fog_dream['seats'].get(i)

    def fog_dream_still(self, i):
        """Sits as the old woman, or only watches."""
        role, d = self.fog_dream_role(i), self.fog_dream
        return bool(role and (role == 'granny' or i in d['there'] or d['phase'] not in ('walk', 'left')))

    def fog_dream_buttons(self, i, z):
        if z != WOODS or self.fog_dream_role(i) != 'granny' or self.solo or self.fog_dream['phase'] != 'walk':
            return []
        x, y = self.players[i]['pos']
        return [dict(SPOTS[KNOCK], x=(x-12)/24, y=(y-12)/24, name='梳子', label='敲一下梳背', hidden=True, own=True)]

    def fog_dream_act(self, i, action, value):
        """True when the scene has used up this input."""
        if not self.fog_dream_role(i):
            return False
        if action == 'site' and value == KNOCK:
            if self.fog_dream_buttons(i, WOODS):
                self.fog_knock(i)
            return True
        if action in ('axis', 'move') and self.fog_dream['led'][i]:
            return True
        return action not in ALLOWED

    def fog_dream_view(self):
        d = self.fog_dream
        return dict(kind=d['kind'], phase=d['phase'], at=round(d['at'], 2), knock=round(d['knock'], 2), solo=self.solo,
                    seats={str(n): role for n, role in d['seats'].items()}, placed=bool(d['back']),
                    there=list(d['there']), walks=[n for n in d['seats'] if not self.fog_dream_still(n)])
