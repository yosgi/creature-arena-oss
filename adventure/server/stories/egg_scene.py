"""Plays the easter eggs of the stories (eggs.py): the scene, what is kept, what the browser gets.

- The server decides everything and tells both browsers the same, so both trainers see one scene.
- egg_hints.py says who suits and shows the hints before; egg_cast.py gathers who takes part.
- Nothing here holds a trainer. Walking away, a battle or a dialogue ends the scene; before its
  mark() it can be tried again, afterwards it counts. The friend cannot end it, and news waits.
- An egg begins only while nothing else goes on, and the news of an open road waits for its end.
"""
import logging
from contextlib import contextmanager
from math import dist
from random import SystemRandom

from field.movement import direction
from i18n import listing, say
from stories import eggs
from stories.eggs import EMOTES, FACES, MATE, PARTNER, TRAINERS
from stories.egg_cast import BEHIND, PACE, RUN, EggCast, egg_step, length
from stories.egg_hints import EggHints, egg_hush, egg_playing
from stories.episode import Episode
from world.regions import TILE, cell, center, clear, neighbours, route

LOOK = .25  # seconds between two looks around for hints
LEAVE = 10*TILE  # who walks further away than this has left
STILL = 1  # seconds of standing still for start='near'
HOME = 3.5  # seconds at most to run back to the trainer
FLY = .7  # seconds to fly up or come down
ASIDE = 8*TILE  # nobody walks further than this to make room
ASIDE_TIME = 2.5  # seconds the scene waits for them at most
BALL = .4  # seconds to go back into the ball
SUNRISE = 6  # o'clock


def reading(text):
    """Seconds a bubble stays; the words may be longer in another language."""
    return min(5.5, 1.5+.14*len(text))


class Eggs(EggHints, EggCast):
    """Mixed into Field."""

    def init_eggs(self):
        self.egg_log = {}  # {egg: {take: {form, shiny, day}}}
        self.egg_props = {}  # {'egg.prop': [state, egg_morning() of its only day or None]}
        self.egg_days = {}  # {egg: egg_morning() when it was last seen}
        self.egg_scene = None
        self.egg_serial = SystemRandom().randrange(1 << 20)
        self.egg_hint = [None, None]  # egg the leading partner of each trainer looks at
        self.egg_ball = [None, None]  # (egg, slot) of a partner who would like to come out
        self.egg_murmur = None  # (egg, until, sentence)
        self.egg_murmured = {}  # egg -> (when, how often)
        self.egg_look = 0
        self.egg_faults = set()  # (egg, function) already in the log
        self.egg_walk = [None, None]  # egg this trainer walks to
        self.egg_still = [0, 0]  # since when each trainer stands still
        self.egg_near = [None, None]  # egg that began by itself and waits until they have left

    # ---- For the stories ----
    def egg_seen(self, egg, take=None):
        rows = self.egg_log.get(egg, {})
        return take in rows if take else bool(rows)

    def egg_morning(self):
        """Number of the day as people live it: it changes at sunrise and not at midnight, while
        somebody may stand there and look."""
        from activities.life import HOUR  # which imports the stories
        return self.life.day(self.now-SUNRISE*HOUR)

    def egg_day(self, egg):
        """Day of the first time, or None."""
        return min((row['day'] for row in self.egg_log.get(egg, {}).values()), default=None)

    # ---- What the trainers do ----
    def egg_at(self, egg, i):
        """Pixels of the place, which may move with its person, or None when it is not there."""
        if not egg.place:
            return center(*egg.at)
        spot = self.nearest(i, egg.place)
        return center(spot['x'], spot['y']) if spot else None

    def egg_label(self, egg):
        label = self.egg_ask(egg, 'label', '', self) if callable(egg.label) else egg.label
        return label if label and isinstance(label, str) else egg.name

    def egg_offer(self, egg, i):
        """'on' when it can begin now, 'other' for the ordinary reaction, or None."""
        if self.solo and i or self.players[i]['region'] != egg.z or not self.egg_open(egg):
            return None
        if self.egg_free(i) and self.egg_calm() and self.egg_actor(egg, i):
            return 'on'
        return 'other' if egg.other and not self.egg_scene and self.egg_ready(i) else None

    def egg_act(self, i, action, value):
        if action == 'egg':
            if not (self.solo and i) and isinstance(value, list) and len(value) == 2 and value[0] == 'ball':
                self.egg_call(i, value[1])
            return True
        if action in ('here', 'run', 'timingMode', 'title') or value in ([0, 0], [0, 0, 0]):
            return False
        self.egg_walk[i] = None
        if (action != 'site' or not isinstance(value, str) or self.fights[i] or self.results[i]
            or self.mate_fights(i)):
            return False
        for egg in eggs.TABLE.values():
            if egg.key == value and egg.start != 'told' and self.players[i]['region'] == egg.z:
                offer = self.egg_offer(egg, i)
                if offer == 'on' or offer and not egg.place:
                    self.egg_approach(egg, i)
                    return True
        return value.startswith('egg.')

    def egg_approach(self, egg, i):
        there = self.egg_at(egg, i)
        if not there:
            return
        p, z = self.players[i], egg.z
        self.stop(i)
        if dist(p['pos'], there) <= egg.reach-4:
            self.egg_press(egg, i)
            return self.make_room(i, there)
        walls = self.walls(i, z)
        beside = [center(*n) for n in neighbours(*cell(there)) if clear(center(*n), z, walls)]
        goals = beside or [there]
        self.paths[i] = route(p['pos'], self.own_place(i, [there], goals, reach=egg.reach-4), z, travel=True,
                              blocked=walls)
        if self.paths[i]:
            self.egg_walk[i] = egg

    def egg_press(self, egg, i):
        there = self.egg_at(egg, i)
        p = self.players[i]
        if not there or p['region'] != egg.z or dist(p['pos'], there) > egg.reach:
            return
        offer = self.egg_offer(egg, i)
        p['face'] = direction(there[0]-p['pos'][0], there[1]-p['pos'][1])
        if offer == 'on':
            seat, take = self.egg_actor(egg, i)
            with self.egg_guard(egg):
                self.egg_begin(egg, take, seat, i)
        elif offer and not egg.place:
            rows = self.egg_ask(egg, 'other', None, self, i) if callable(egg.other) else egg.other
            if rows:
                with self.egg_guard(egg):
                    for seat in self.witnesses(i):
                        self.tell(seat, rows, self.egg_label(egg), both=False)

    def egg_tell(self, name, by, seat):
        """A story begins its scene with the leading partner of `seat`, after both have chosen it.
        False when something else goes on."""
        egg = eggs.TABLE[name]
        take = self.egg_fits(egg, seat, self.players[seat]['slot'])
        if not (take and self.egg_open(egg) and self.egg_calm() and self.egg_ready(by)
                and self.egg_ready(seat) and self.egg_cast(egg, by, seat)):
            return False
        self.egg_begin(egg, take, seat, by)
        return True

    def egg_sent(self):
        """The partner of this scene has left on an errand: it does not come back with the others,
        and the next one in the party walks along from now on (`away` in episode.py)."""
        s = self.egg_scene
        seat, a = s['seat'], s['cast'][PARTNER]
        a.update(gone=True, seat=None, back=None)
        self.party[seat].remove(s['slot'])
        self.sync_lead(seat)
        s['slot'] = self.players[seat]['slot']
        self.changes[seat] += 1

    def egg_call(self, i, name):
        """One press on the wiggling ball: that partner comes to the front."""
        ball = self.egg_ball[i]
        if not ball or ball[0].id != name or ball[1] not in self.party[i] or not self.egg_free(i):
            return
        self.manage(i, ['lead', ball[1]])
        self.egg_look_around()
        self.changes[i] += 1
        self.notice(i, say('{mon}走到了前面。', mon=eggs.FORMS[self.players[i]['lead']]), 'confirm')

    # ---- The scene ----
    @contextmanager
    def egg_guard(self, egg):
        """A mistake in an egg ends its scene; the room and everything else in it go on."""
        try:
            yield
        except Exception:
            logging.exception('Easter egg %s failed', egg.id)
            s, self.egg_scene = self.egg_scene, None
            self.want_save = self.want_save or bool(s and s['marked'])
            self.egg_look, self.egg_near = self.now+1, [egg, egg]
            for seat in (0, 1):
                self.changes[seat] += 1

    def egg_begin(self, egg, take, seat, by):
        cast = self.egg_cast(egg, by, seat)
        first = self.egg_new(egg, take)
        play = egg.takes[take]
        steps = play.steps if first or not play.short else play.short
        for n in {by, seat}:
            self.stop(n)  # who still walks up to something would end it on arrival
        self.egg_serial += 1
        used = {step[1] for step in eggs.flat(steps) if len(step) > 1 and isinstance(step[1], str)}
        if (MATE in used and 1-seat in self.egg_seats(egg, seat)
            and not any(a['seat'] == 1-seat for a in cast.values())):
            cast[MATE] = self.egg_follower(1-seat, self.players[1-seat]['slot'])
        self.banter, self.speech = [], [None, None]
        self.bond_drop()
        self.egg_murmur, self.egg_hint, self.egg_ball = None, [None, None], [None, None]
        self.egg_walk = [None, None]
        self.egg_scene = dict(
            id=self.egg_serial, egg=egg, take=take, seat=seat, by=by, slot=self.players[seat]['slot'],
            first=first, marked=False, cast=cast, props={}, says=[], sounds=[],
            script='steps' if steps is play.steps else 'short', next=0,
            wait=None, home=None, gift='', hides={c.spot for c in egg.cast.values() if c.spot}, aside={})
        self.egg_make_room()
        self.tick_egg_scene(0)

    def egg_make_room(self):
        """Trainers who stand in front of it walk aside, and the scene waits for them."""
        s = self.egg_scene
        egg = s['egg']
        if not egg.front:
            return
        (left, top), (right, bottom) = center(*egg.front[:2]), center(*egg.front[2:])

        def before(pos):
            return left <= pos[0] <= right and top <= pos[1] <= bottom
        # Whoever is on the way to another place is soon gone, and keeps that way.
        here = [n for n, p in enumerate(self.players) if p['region'] == egg.z and not (
            self.egg_on_the_way(n) and (self.walk_to[n] or not before(self.paths[n][0])))]
        front = [n for n in here if before(self.players[n]['pos']) and self.egg_may_step(n)]
        if not front:
            return
        sides = [[center(*spot) for spot in side] for side in egg.sides]
        # Rather not where a resident stands or walks just now, but better there than in front.
        folk = [person.pos for person in self.life.residents if person.z == egg.z]
        sides.sort(key=lambda side: any(dist(q, at) < TILE for q in side for at in folk))
        ways = next(filter(None, (self.egg_ways(front, side, here) for side in sides)), None)
        if not ways:
            return
        for n, way in ways.items():
            self.paths[n], s['aside'][n] = way, way[0]
        for n in here:
            s['aside'].setdefault(n, self.players[n]['pos'].copy())  # stays
        s['room'], s['moved'] = self.now+ASIDE_TIME, list(ways)
        s['wait'] = ('room',)

    def egg_room_made(self):
        """Whether all of them have arrived; they turn towards it."""
        s = self.egg_scene
        there = center(*s['egg'].at)
        for n, spot in list(s['aside'].items()):
            p = self.players[n]
            if self.egg_steered(n):
                del s['aside'][n]  # goes where it likes
                self.paths[n].clear()
            elif self.paths[n] and self.paths[n][0] != spot:
                del s['aside'][n]  # has just been sent somewhere else
            elif n in s['moved'] and dist(p['pos'], spot) < 2:
                p['face'] = direction(there[0]-p['pos'][0], there[1]-p['pos'][1])
        return self.now > s['room'] or not any(self.paths[n] for n in s['aside'])

    def egg_on_the_way(self, n):
        """Whether this trainer was sent somewhere by a tap; a companion or an absent friend only follows."""
        return bool(self.paths[n]) and not self.offline[n] and not (self.solo and n)

    def egg_may_step(self, n):
        if self.offline[n]:  # nobody reads or decides anything there, so only what holds the feet counts
            p = self.players[n]
            return not (self.fights[n] or self.results[n] or p.get('battling') or p.get('ride') or self.held(n))
        return self.egg_ready(n, True) and not self.panel[n] and not self.egg_steered(n)

    def egg_steered(self, n):
        return bool(self.axis[n] and self.axis[n][2] > self.now)

    def egg_ways(self, front, spots, here):
        """{seat: path} to the places of one side, or None. Whoever already stands there moves up."""
        z = self.egg_scene['egg'].z
        pos = {n: self.players[n]['pos'] for n in here}
        group = front+[n for n in here if n not in front and any(dist(pos[n], q) < TILE for q in spots)]
        if len(group) > len(spots) or not all(map(self.egg_may_step, group)):
            return None
        # The one who is nearest to the far end goes there, so that nobody walks through the other.
        group.sort(key=lambda n: -dist(pos[n], spots[-1]))
        ways = {n: route(pos[n], q, z, True, self.walls(n, z)) for n, q in zip(group, spots)}
        fits = all(way and length(pos[n], way) <= ASIDE for n, way in ways.items())
        return ways if fits else None

    def egg_aside(self, i):
        """Whether a companion or an absent friend stays where it made room: until the other walks away."""
        s = self.egg_scene
        if not s or s['home'] is not None or i not in s['aside']:
            return False
        other, spot = self.players[1-i], s['aside'].get(1-i)
        return bool(spot and other['region'] == s['egg'].z
                    and (self.now < s['room'] or dist(other['pos'], spot) < 3*TILE))

    def tick_egg_scene(self, dt):
        s = self.egg_scene
        egg, p = s['egg'], self.players[s['seat']]
        if s['home'] is None:
            if (p['region'] != egg.z or not self.egg_ready(s['seat'], True) or self.egg_stage(egg.z)
                or p['slot'] != s['slot'] or self.solo and not self.egg_ready(0, True)):
                return self.egg_end()
            if not s.get('roams') and dist(p['pos'], center(*egg.at)) > LEAVE:
                return self.egg_return()
        elif p['region'] != egg.z or self.now > s['home'] or self.egg_stage(egg.z):
            return self.egg_end()
        for seat, q in enumerate(self.players):
            if q['region'] == egg.z:
                self.banter_from = max(self.banter_from, self.now+8)
                # Nothing wild jumps at people who are watching.
                self.grace[seat] = max(self.grace[seat], self.now+1.5)
        for a in s['cast'].values():
            # The friend has gone or leads another partner now: this one goes on by itself.
            q = a['seat'] is not None and a['seat'] != s['seat'] and self.players[a['seat']]
            if q and (q['region'] != egg.z or q['slot'] != a['slot']):
                a['seat'] = None
            egg_step(a, dt)
        s['says'] = [w for w in s['says'] if self.now < w['until']]
        if s['home'] is not None:
            return self.egg_come_back()
        for _ in range(40):  # steps without a duration follow each other at once
            if s['wait'] and not self.egg_waited(s['wait']):
                return
            steps = getattr(egg.takes[s['take']], s['script'])
            if s['next'] >= len(steps):
                self.egg_mark()
                return self.egg_return()
            step = steps[s['next']]
            s['next'] += 1
            s['wait'] = self.egg_do(step)
            if self.egg_scene is not s or s['home'] is not None:
                return  # a step of the story ended it, or it could not count

    def egg_do(self, step):
        """Begin a step. Return what it waits for (egg_waited), or None at once. The scene holds
        only data and never a function: the game is copied while it plays (rooms/rewind.py)."""
        s, (kind, *args) = self.egg_scene, step
        cast, now = s['cast'], self.now
        def after(seconds):
            return 'until', now+seconds
        if kind == 'together':
            waits = [w for w in map(self.egg_do, args) if w]
            return 'all', waits
        if kind == 'wait':
            return after(args[0])
        if kind == 'roam':
            s.update(roams=True, over=False)
            return 'roam', now+args[0], s['next']-1
        if kind == 'mark':
            return self.egg_mark()
        if kind == 'run':
            args[0](self, s)
            return None
        if kind == 'sound':
            s['sounds'] = [*s['sounds'][-3:], [self.egg_next(), args[0]]]
            return None
        if kind == 'prop':
            s['props'][args[0]] = args[1]
            return None
        who = args[0]
        if kind == 'line':
            return after(self.egg_say(who, args[1], *args[2:]))
        if who in TRAINERS:
            if self.egg_there(who):
                s['says'].append(dict(id=self.egg_next(), who=who, emote=EMOTES[args[1]], until=now+args[2]))
            return None
        a = cast.get(who)
        if not a:
            return None  # the friend is not here
        if kind == 'emote':
            a['emote'], a['emote_until'] = EMOTES[args[1]], now+args[2]
        elif kind == 'pose':
            a.update(pose=args[1], pose_id=self.egg_next(), pose_until=now+args[2])
            return after(args[2])
        elif kind == 'face':
            to = args[1]
            if to in FACES:
                a['face'] = FACES[to]
            else:
                there = self.players[TRAINERS[to]]['pos'] if to in TRAINERS else cast.get(to, a)['pos']
                a['face'] = direction(there[0]-a['pos'][0], there[1]-a['pos'][1])
        elif kind == 'hide':
            a.update(air=-1, air_at=now)
            return after(FLY)
        elif kind == 'show':
            a.update(air=1, air_at=now, pos=center(*args[1:]), path=[])
            return after(FLY)
        elif kind == 'go':
            x, y, fast, straight = args[1:]
            dest = center(x, y)
            z = s['egg'].z
            a['path'] = ([] if straight else route(a['pos'], dest, z, True, self.walls(s['seat'], z))) or [dest]
            a.update(speed=RUN if fast else PACE, up=straight)
            late = now+2+length(a['pos'], a['path'])/a['speed']*1.5
            return 'arrive', who, dest, late
        return None

    def egg_waited(self, wait):
        """Whether a step is over."""
        kind, *args = wait
        if kind == 'all':
            return all(map(self.egg_waited, args[0]))
        if kind == 'until':
            return self.now >= args[0]
        if kind == 'room':
            return self.egg_room_made()
        if kind == 'roam':
            s = self.egg_scene
            over = getattr(s['egg'].takes[s['take']], s['script'])[args[1]][2]
            s['over'] = bool(over and over(self, s))
            return s['over'] or self.now >= args[0]
        who, dest, late = args
        a = self.egg_scene['cast'][who]
        if a['path'] and self.now > late:
            a.update(pos=dest, path=[], moving=False)
        return not a['path']

    def egg_next(self):
        self.egg_serial += 1
        return self.egg_serial

    def egg_there(self, who):
        """Whether this trainer is there to say something: on this map, near and connected."""
        i, egg = TRAINERS[who], self.egg_scene['egg']
        return bool(self.players[i]['region'] == egg.z and (self.solo or not self.offline[i])
                    and (self.egg_scene.get('roams') or dist(self.players[i]['pos'], center(*egg.at)) <= LEAVE))

    def egg_say(self, who, text, either=False):
        s, stay = self.egg_scene, reading(text)
        if who in TRAINERS and not self.egg_there(who):
            who = next((other for other in TRAINERS if either and other != who and self.egg_there(other)), None)
            if not who:
                return 0  # they are somewhere else
        if who not in TRAINERS and who and who not in s['cast']:
            return 0
        s['says'].append(dict(id=self.egg_next(), who=who, text=text, until=self.now+stay))
        return stay-.2

    def egg_mark(self):
        """From here on it counts. Runs once per scene."""
        s = self.egg_scene
        if s['marked']:
            return
        if s['egg'].turns_back and s['egg'].turns_back(self, s['seat']):
            s['told'] = True
            for seat in self.witnesses(s['seat']):
                self.notice(seat, s['egg'].turns_back(self, seat))
            return self.egg_return()
        s['marked'] = True
        egg, take = s['egg'], s['egg'].takes[s['take']]
        today = self.life.day(self.now)
        self.egg_days[egg.id] = self.egg_morning()
        for name, state in take.stays.items():
            self.egg_props[egg.id+'.'+name] = [state, self.egg_morning() if take.until == 'day' else None]
        if s['first'] and not self.egg_seen(egg.id, s['take']):
            a = s['cast'][PARTNER]
            self.egg_log.setdefault(egg.id, {})[s['take']] = dict(form=a['form'], shiny=a['shiny'], day=today)
            for seat in self.team(0):
                got = listing([self.stow(seat, item, n) for item, n in take.gift])
                s['gift'] = s['gift'] or got
                self.changes[seat] += 1
            if take.done:
                take.done(self, self.team(0))
        else:
            s['first'] = False
        self.want_save = True

    def egg_return(self):
        """The partners run back to their trainers; then the scene is over."""
        s = self.egg_scene
        s.update(home=self.now+HOME, says=[], wait=None, at=0)
        for a in s['cast'].values():
            a.update(pose='', emote=0, up=False)
            if a['air'] < 0 and not a.get('gone'):
                a.update(air=1, air_at=self.now)

    def egg_come_back(self):
        s = self.egg_scene
        z, still = s['egg'].z, False
        for a in s['cast'].values():
            seat = a.get('back')
            if seat is None or self.players[seat]['region'] != z:
                a['path'] = []
                continue
            there = self.players[seat]['pos']
            if dist(a['pos'], there) <= BEHIND+8 or a['in_at']:
                a.update(path=[], moving=False)
                if a['seat'] is None:  # back into its ball
                    a['in_at'] = a['in_at'] or self.now
                    a['out'] = -1
                    still = still or self.now < a['in_at']+BALL
                continue
            still = True
            if self.now >= s['at']:
                a.update(path=route(a['pos'], list(there), z, True, self.walls(seat, z)) or [list(there)],
                         speed=RUN*1.2)
        if self.now >= s['at']:
            s['at'] = self.now+.4
        if not still:
            self.egg_end()

    def egg_end(self):
        s, self.egg_scene = self.egg_scene, None
        if s['egg'].broken_off and not s['marked'] and not s.get('told'):
            words = s['egg'].broken_off(self, self.players[s['seat']]['slot'] != s['slot'])
            for seat in {s['seat'], s['by'], *self.witnesses(s['seat'])}:
                self.notice(seat, words)
        self.egg_look = self.now+1
        self.egg_near = [s['egg'], s['egg']]
        for seat in (0, 1):
            self.changes[seat] += 1
        if s['marked'] and s['first']:
            fresh = sum(map(len, self.egg_log.values())) == 1
            for seat in self.team(0):
                self.notice(seat, say('收到了{gift}。手记里多了一张小图。', gift=s['gift']) if s['gift'] else
                            '手记里多了一页「路上的事」。' if fresh else '「路上的事」里多了一张小图。', 'pageTurn')

    # ---- Every step ----
    def tick_eggs(self, dt):
        if self.egg_scene:
            with self.egg_guard(self.egg_scene['egg']):
                self.tick_egg_scene(dt)
            return True
        for i, p in enumerate(self.players):
            if p.get('moving') or self.paths[i]:
                self.egg_still[i] = self.now
            egg = self.egg_walk[i]
            if egg and not self.paths[i]:
                self.egg_walk[i] = None
                self.egg_press(egg, i)
                if self.egg_scene:
                    return True
        if self.now >= self.egg_look:
            self.egg_look = self.now+LOOK
            self.egg_look_around()
            self.egg_by_itself()
        return False

    def egg_by_itself(self):
        for i in (0,) if self.solo else (0, 1):
            egg = self.egg_near[i]
            if egg and self.egg_far(egg, i) > egg.hint*TILE:
                self.egg_near[i] = None
            for hint in self.egg_hint:
                if (hint and hint.start == 'near' and hint is not self.egg_near[i]
                    and self.now-self.egg_still[i] >= STILL and self.egg_far(hint, i) <= hint.reach
                    and self.egg_offer(hint, i) == 'on'):
                    return self.egg_press(hint, i)

    # ---- What the browser sees ----
    def egg_view(self, i, z):
        """Entry 'eggs' of the trip part of the view."""
        out = dict(found=[[name, take, row['form'], row['shiny'], row['day']]
                          for name, takes in self.egg_log.items() if name in eggs.TABLE
                          for take, row in takes.items()
                          if take in eggs.TABLE[name].takes and row['form'] in eggs.FORMS])
        s = self.egg_scene if self.egg_scene and self.egg_scene['egg'].z == z else None
        here = [egg for egg in eggs.TABLE.values() if egg.z == z]
        if not here:
            return dict(eggs=out)
        props = []
        for egg in here:
            for name, (x, y, *flat) in egg.props.items():
                state, day = self.egg_props.get(egg.id+'.'+name, (None, None))
                if s and s['egg'] is egg:
                    state, day = s['props'].get(name, state), None
                if state and (day is None or day == self.egg_morning()):
                    props.append([egg.id+'.'+name, x, y, state, int(bool(flat))])
        offers = [] if self.solo and i else [
            [egg.key, *egg.at, self.egg_label(egg), *((egg.verb, 1) if offer == 'on' else ('看看', 0))]
            for egg in here if not egg.place and self.egg_far(egg, i) < 4*TILE
            and (offer := self.egg_offer(egg, i))]
        for key, rows in (('props', props), ('here', offers)):
            if rows:
                out[key] = rows
        if any(self.egg_hint):
            out['hint'] = [egg and egg.z == z and [*center(*egg.at), egg.id] or None
                           for egg in self.egg_hint]
        if any(ball and ball[0].z == z for ball in self.egg_ball):
            out['ball'] = [self.egg_ball_view(seat, z) for seat in (0, 1)]
        if self.egg_murmur and self.egg_murmur[0].z == z and self.egg_free(i) and (
                at := self.egg_speaker(self.egg_murmur[0])):
            egg = self.egg_murmur[0]
            out['murmur'] = [*at, self.egg_murmur[2], egg.id]
        if s:
            with self.egg_guard(s['egg']):
                out['scene'] = self.egg_picture(s)
        return dict(eggs=out)

    def egg_ball_view(self, seat, z):
        ball = self.egg_ball[seat]
        if not ball or ball[0].z != z or not self.egg_free(seat):
            return None
        mon = self.books[seat][ball[1]]
        return [ball[0].id, mon['form'], bool(mon.get('shiny'))]

    def egg_picture(self, s):
        cast = {}
        for name, a in s['cast'].items():
            row = dict(at=[round(v, 1) for v in a['pos']], face=a['face'], walk=int(a['moving']))
            row.update({k: a[k] for k in ('form', 'look', 'outfit', 'seat', 'place') if a.get(k) not in (None, '')})
            if a.get('shiny'):
                row['shiny'] = True
            if a['out']:
                row['out'] = a['out']
            if a.get('scale', 1) != 1:
                row['scale'] = a['scale']
            if a['pose'] and self.now < a['pose_until']:
                row['pose'] = [a['pose'], a['pose_id'], round(a['pose_until']-self.now, 2)]
            if a['emote'] and self.now < a['emote_until']:
                row['emote'] = a['emote']
            k = min(1, (self.now-a['air_at'])/FLY)
            if a['air'] < 0 or a['air'] and k < 1:
                row['air'] = round(k if a['air'] < 0 else 1-k, 2)
            elif a['up'] and a['moving']:
                row['up'] = 1
            cast[name] = row
        says = [[w['id'], w['who'], w.get('text', ''), w.get('emote', 0)] for w in s['says']]
        return dict(id=s['id'], cast=cast, says=says, sounds=s['sounds'], home=int(s['home'] is not None))

    def egg_decorate(self, i, spots):
        """The button of a place that starts an egg, and places whose person plays a part."""
        s = self.egg_scene
        if s and s['hides']:
            spots[:] = [q for q in spots if q['id'] not in s['hides']]
        for egg in eggs.TABLE.values():
            if egg.place and egg.start != 'told' and egg.z == self.players[i]['region']:
                spot = next((q for q in spots if q['id'] == egg.place), None)
                if spot and self.egg_offer(egg, i) == 'on':
                    spot['verb'] = egg.verb
                    if egg.label:
                        spot['label'] = self.egg_label(egg)  # what it is about now, not what one looks at else

    # ---- Saves ----
    def save_eggs(self):
        return dict(seen=self.egg_log, props=self.egg_props, days=self.egg_days)

    def load_eggs(self, value):
        """Entries this version does not know, also partners it cannot draw, are kept: they still
        count, and a later version shows them. Damaged ones are dropped."""
        value = value if isinstance(value, dict) else {}
        table = lambda key: value[key].items() if isinstance(value.get(key), dict) else ()
        good = lambda row: (isinstance(row, dict) and isinstance(row.get('form'), str)
                            and type(row.get('day')) is int)
        for name, takes in table('seen'):
            rows = {take: dict(form=row['form'], shiny=bool(row.get('shiny')), day=row['day'])
                    for take, row in takes.items() if good(row)} if isinstance(takes, dict) else {}
            if rows:
                self.egg_log[name] = rows
        self.egg_props = {k: list(v) for k, v in table('props') if isinstance(v, list) and len(v) == 2
                          and isinstance(v[0], str) and (v[1] is None or type(v[1]) is int)}
        self.egg_days = {k: v for k, v in table('days') if type(v) is int}


EPISODE = Episode(
    'eggs', Eggs,
    start=lambda f: f.init_eggs(),
    tick=lambda f, dt: f.tick_eggs(dt),
    act=lambda f, i, action, value: f.egg_act(i, action, value),
    playing=egg_playing,
    hush=egg_hush,
    view=lambda f, i, z: f.egg_view(i, z),
    decorate=lambda f, i, spots: f.egg_decorate(i, spots),
    save_key='eggs',
    save=lambda f: f.save_eggs(),
    load=lambda f, value: f.load_eggs(value))
