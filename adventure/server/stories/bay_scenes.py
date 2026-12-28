"""What happens in shipwreck bay over time: the arrival, Gyarados and its beam, pushing the boat, the
rain and the farewell.

Every scene carries a server time, and the browser draws by the same clock, so both trainers and
anyone who reconnects see the same moment.
"""
from collections import deque
from math import dist

from field.awake import awake, waits_for
from stories.bay_data import (AUNT, ASK, BACK, BAY, BYE, CHARGE, COOL, DOWN, FAREWELL, GATHER,
                              GUARD_BEAM, GUARD_CHARGE, GUARD_SWEEP, GYARADOS, HIT, HOLD, HOME, HOMECOMING,
                              INTRO, INTRO_BEAM, LANES, MET, NIGHT_IN, NORTH, NORTHWARD, PARTING, PIER_HEAD, PIER_PLACES, PUSH_REST,
                              PUSH_TIME, RAIN, RAINED, RAIN_FALL, REST, SAFE, SCENES, SENT, SLEPT, SWEEP, TO_PIER,
                              WAIT_AT, WALK_MOST, WITHIN)
from field.movement import direction
from world.boxes import creature, person
from world.regions import TILE, cell, center, clear, near_gate, neighbours, route, visible

def off_lane(p, a, b):
    """Distance in pixels from a point to the lane."""
    dx, dy = b[0]-a[0], b[1]-a[1]
    t = max(0, min(1, ((p[0]-a[0])*dx+(p[1]-a[1])*dy)/(dx*dx+dy*dy)))
    return dist(p, (a[0]+dx*t, a[1]+dy*t))


# Where Gyarados is while somebody reads one of these pages or a scene begins (pose() in web/bay.js),
# how high it is drawn there (it raises its head in the shallows), and whether the smallest Magikarp beside the pier belongs to it.
STANDS = {GYARADOS: ((51.4, 38), 110, False), DOWN: ((51.6, 36.3), 100, False), 'rain': ((51.6, 36.3), 100, False),
          RAINED: ((51.6, 38.4), 110, False),
          'plank': ((50.1, 38.4), 110, False), PARTING: ((50.1, 38.4), 110, True), 'part': ((50.1, 38.4), 110, True),
          FAREWELL: ((51.7, 38.4), 110, True), 'pet': ((50.2, 40.9), 110, False)}


def bay_hush(f, i):
    """While a scene runs, and between two of them while somebody still reads the page about it.
    Whoever is out on the water, or waits for a friend who has put the controller down, goes on."""
    if i not in f.bay_here():
        return False
    return bool(f.bay_scene or not f.players[i].get('ride') and any(
        f.panel[n] and f.panel[n][0] in (DOWN, RAINED, PARTING, FAREWELL) and awake(f, n)
        for n in f.bay_here()))


class BayScenes:
    """Mixed into BayStory."""

    def bay_start(self, kind, seats):
        if self.solo:
            seats = [0, 1]
        for i in seats:
            self.stop(i)
            self.bay_push[i] = None
            self.players[i]['moving'] = False
            self.grace[i] = max(self.grace[i], self.now+SCENES[kind]+4)
            self.changes[i] += 1
        self.bay_scene = dict(kind=kind, at=self.now, seats=seats, span=SCENES[kind])
        if kind == 'home':
            self.bay_to_pier(seats)
        if kind == 'intro':
            self.bay_beam_start('house0', self.now+INTRO_BEAM)
        elif kind == 'rain':
            self.bay_beam = None
            self.bay_shower = self.now+1e9
        elif kind == 'guard':
            self.bay_beam_start('pier', self.now+GUARD_BEAM, guard=True)

    def bay_cast(self, key):
        """The boxes of all who have to be seen in this talk or scene, for field/staging.py."""
        at, high, little = STANDS[key]
        boxes = [creature(*at, 110, high), *([creature(*WAIT_AT, 30, 30)] if little else [])]
        aunt = self.bay_pair[AUNT].goal if key == RAINED else None
        if aunt and aunt[1] >= 34:  # who speaks first; further up she does not fit in with those on the pier
            boxes.append(person(*aunt))
        return boxes

    def bay_stage(self, i):
        scene = self.bay_scene
        return self.bay_cast(scene['kind']) if scene and scene['kind'] in ('plank', 'part') and i in scene['seats'] else None

    def bay_tell(self, key):
        """Open this page for everyone here with free hands who has not read it."""
        free = lambda j: not self.bay_occupied(j)
        for i in self.bay_here():
            if free(i) and key not in self.seen[i]:
                self.tell_team(i, key, free, self.tide_open)

    def tick_bay(self, dt=0):
        self.tick_bay_push()
        self.tick_bay_walk(dt)
        for key, at in self.bay_leave.items():
            # He only walks off once he has finished and the player closed the dialogue.
            if (at is None
                and not any(self.fights[i] or waits_for(self, i) and (
                    self.attends(i, key) or (self.results[i] or {}).get('bayStory') == key) for i in self.bay_seats())):
                self.bay_leave[key] = self.now
        for i in self.bay_seats():
            if BYE in self.flags or self.bay_legacy():
                if self.players[i]['region'] not in WITHIN:
                    self.bay_away[i] = True
                elif self.bay_away[i] and BACK not in self.seen[i]:
                    self.seen[i][BACK] = 1
        self.tick_bay_home()
        self.tick_bay_north()
        if self.bay_scene:
            self.tick_bay_scene()
        if self.bay_scene:
            return
        # In the very tick in which a scene ends the houses follow and the next talk opens: no picture
        # in between shows the huts burning again after the rain.
        here = self.bay_here()
        if not here:
            # Nobody is in the bay: the beam stops and the houses follow the progress, so the next
            # visit shows the right state.
            self.bay_beam = self.bay_houses = None
            return
        phase = self.bay_phase()
        if phase == 'before':
            seats = [i for i in here if not self.bay_occupied(i)]
            if any(self.bay_in_village(i) for i in seats):
                self.bay_start('intro', seats)
            return
        if phase == 'burn':
            return self.tick_bay_beam(here)
        self.bay_beam = None
        for n, state in enumerate(self.bay_target()):
            self.bay_set_house(n, state)
        if phase == 'rain':
            self.tick_bay_after(here)
        elif phase == 'calm':
            if self.bay_offer():
                self.tick_bay_wait(here)
            elif not self.bay_legacy() and SENT not in self.flags and HOME not in self.flags:
                self.tick_bay_sendoff(here)

    def tick_bay_north(self):
        """Down in the hold, once the page with the photo is closed: where to go next. Not told again in
        a save that found the photo before these words existed."""
        if NORTHWARD not in self.flags:
            return
        free = lambda j: not self.bay_occupied(j)
        for i in self.bay_seats():
            if (self.players[i]['region'] == HOLD and not self.offline[i] and free(i)
                    and NORTH not in self.seen[i]):
                self.tell_team(i, NORTH, free, self.tide_open)

    def tick_bay_home(self):
        """After the farewell, once every connected player was on another map and someone returns:
        Gyarados waits by the pier. The rooms of the bay are no other map (WITHIN); a night in them,
        NIGHT_IN hours at least, brings Gyarados to the pier, too. How the village looks is told by
        bay_works alone. A save solved under the older story without catching it counts on entering.
        """
        if (HOME in self.flags and SLEPT not in self.flags or self.bay_phase() != 'calm'
                or self.shared_story_claimed(GYARADOS)):
            return
        at = [self.players[i]['region'] for i in self.bay_seats() if not self.offline[i]]
        from activities.life import HOUR  # which imports the stories
        today, hours = self.egg_morning(), (self.life.offset+self.now)/HOUR
        if BAY not in at:
            if at and not WITHIN.intersection(at):
                self.bay_empty = 'away'
            elif at and self.bay_seen_on and today != self.bay_seen_on[0] and hours-self.bay_seen_on[1] >= NIGHT_IN:
                self.bay_empty = self.bay_empty or 'slept'
            return
        empty, self.bay_empty, self.bay_seen_on = self.bay_empty, '', (today, hours)
        if empty == 'away' or self.bay_legacy():
            self.flags.pop(SLEPT, None)
            self.flags[HOME] = '回到沉船湾，暴鲤龙早早等在栈桥边。'
        elif empty and HOME not in self.flags:
            self.flags[SLEPT] = '1'
            self.flags[HOME] = '在沉船湾住了一晚。暴鲤龙早早等在栈桥边。'
        else:
            return
        self.bay_note(self.flags[HOME])

    def tick_bay_wait(self, here):
        """Once the trainers are back in the village they walk to the pier, where Gyarados waits: both, in one
        picture. The first one there waits for a friend who is still on the way through the bay, for GATHER
        seconds and never for one who has put the controller down (waits_for).
        """
        seats = [i for i in here if not self.bay_occupied(i) and HOMECOMING not in self.seen[i]]
        there = [i for i in seats if self.bay_in_village(i)]
        if not there:
            self.bay_gather = None
            return
        self.bay_gather = self.now if self.bay_gather is None else self.bay_gather
        late = [i for i in here if i not in there and HOMECOMING not in self.seen[i] and waits_for(self, i)]
        if not late or self.now-self.bay_gather > GATHER:
            self.bay_gather = None
            self.bay_start('home', there)

    def bay_to_pier(self, seats):
        """Everybody walks to their place on the pier; the scene lasts until the last one is there."""
        order = sorted(seats, key=lambda i: dist(self.players[i]['pos'], center(*PIER_PLACES[0])))
        for i, at in zip(order, PIER_PLACES):
            p = self.players[i]
            way = route(p['pos'], center(*at), BAY, travel=True, blocked=self.walls(i, BAY))
            if not way:
                continue
            far = sum(dist(a, b) for a, b in zip([p['pos'], *way[::-1]], way[::-1]))
            self.bay_walk[i] = [way, max(TO_PIER, far/WALK_MOST)]
            self.bay_scene['span'] = max(self.bay_scene['span'], far/self.bay_walk[i][1]+.6)

    def tick_bay_walk(self, dt):
        for i, walk in enumerate(self.bay_walk):
            if not walk:
                continue
            p, (way, pace), left = self.players[i], walk, 0
            if self.fights[i] or p['region'] != BAY or not self.bay_scene:
                self.bay_walk[i] = None
                continue
            left = pace*dt
            while way and left > 0:
                q, gap = way[-1], dist(p['pos'], way[-1])
                p.update(face=direction(q[0]-p['pos'][0], q[1]-p['pos'][1]) if gap else p['face'], moving=True)
                if gap <= left:
                    p['pos'], left = list(way.pop()), left-gap
                else:
                    p['pos'], left = [a+(b-a)*left/gap for a, b in zip(p['pos'], q)], 0
            if not way:
                self.bay_walk[i] = None
                p.update(moving=False, face=direction(1, 0))

    def bay_in_village(self, i):
        x, y = cell(self.players[i]['pos'])
        return x > 40 and 25 <= y <= 40

    def tick_bay_scene(self):
        scene = self.bay_scene
        kind, age = scene['kind'], self.now-scene['at']
        if kind == 'intro' and MET not in self.flags and age >= INTRO_BEAM+CHARGE+SWEEP*.85:
            self.bay_state(0)
            self.flags[MET] = '暴鲤龙在烧沉船湾的渔村。'
            self.bay_note(self.flags[MET])
            for n, state in enumerate(self.bay_target()):
                self.bay_set_house(n, state)
        if age < scene['span']:
            return
        self.bay_scene = None
        self.bay_since = self.now
        for i in scene['seats']:
            self.changes[i] += 1
        if kind == 'intro':
            self.bay_tell(INTRO)
            # After the first talk is closed, everybody watches the second beam hit in front of the
            # pier, and then the next talk follows.
            self.bay_ask = -1
        elif kind == 'guard':
            self.bay_tell(ASK)
        elif kind == 'rain':
            self.flags[RAIN] = '暴鲤龙叫来了一场大雨，屋子上的火都灭了。'
            self.bay_note(self.flags[RAIN])
            self.bay_step = 1
        elif kind == 'plank':
            self.bay_step = 2
        elif kind == 'part':
            self.bay_step = 3
        elif kind == 'home':
            self.bay_tell(HOMECOMING)

    def tick_bay_after(self, here):
        """The steps after the win: it lies exhausted, heavy rain, the villagers come out, the
        plank, it wants to come along, it clears the water, farewell.
        Each step waits until those present have read the talk before the next scene. After a
        disconnect, a load or an absence it continues at the unfinished step.
        """
        if self.bay_since is None:
            self.bay_since = self.now
        if self.bay_step is None:
            self.bay_step = 1 if RAIN in self.flags else 0
        idle = [i for i in here if not self.bay_occupied(i)]
        if not idle:
            return
        if self.bay_step == 3:
            if not any(self.panel[i] and self.panel[i][0] == FAREWELL and waits_for(self, i) for i in here):
                if all(self.has_read(i, FAREWELL) for i in here):
                    return self.bay_farewell(idle[0], 'later')  # nobody is asked twice, and the story goes on
                for i in idle:
                    self.tide_open(i, FAREWELL)
            return
        page, scene = ((DOWN, 'rain'), (RAINED, 'plank'), (PARTING, 'part'))[self.bay_step]
        if any(page not in self.seen[i] for i in idle):
            return self.bay_tell(page)
        # A friend who is far off or still reads a result is waited for and comes along: everybody sees it.
        seats = self.gather_scene('bay_'+scene, BAY, self.bay_cast(scene))
        if seats:
            self.bay_start(scene, list(seats))

    def tick_bay_sendoff(self, here):
        """Leaving the village for the first time: Gyarados watches from beyond the pier."""
        if self.shared_story_claimed(GYARADOS):
            return
        for i in here:
            x, y = cell(self.players[i]['pos'])
            # Not beside the hatch and not on deck: that is the way into the hold.
            if 30 < x < 36 and 24 < y < 41 and not 30 <= y <= 33 and not self.bay_occupied(i):
                self.flags[SENT] = '离开海湾时，暴鲤龙在栈桥外抬起头，一直看着你们。'
                self.bay_note(self.flags[SENT])
                return self.bay_start('sendoff', [j for j in here if not self.bay_occupied(j)])

    def bay_beam_start(self, name, at=None, guard=False):
        last = self.bay_beam
        self.bay_beams += 1
        self.bay_beam = dict(n=self.bay_beams, at=self.now if at is None else at, lane=name,
                             charge=GUARD_CHARGE if guard else CHARGE,
                             sweep=GUARD_SWEEP if guard else SWEEP,
                             px=LANES[last['lane']]['gx'] if last else 51.4)

    def bay_beam_point(self, now):
        """Where the beam hits now (pixels), or None before the sweep or after the end."""
        beam = self.bay_beam
        t = (now-beam['at']-beam['charge'])/beam['sweep']
        if not 0 <= t <= 1:
            return None
        lane = LANES[beam['lane']]
        return [(a+(b-a)*t)*TILE+TILE/2 for a, b in zip(lane['a'], lane['b'])]

    def tick_bay_beam(self, here):
        beam = self.bay_beam
        if self.bay_ask is None:
            # A save from between the first talk and the second beam goes on there.
            missed = any(INTRO in self.seen[i] and ASK not in self.seen[i] for i in here)
            self.bay_ask = -1 if missed and not self.bay_rescued() else 0
        if self.bay_ask == -1:
            # The first talk is still open: wait for it.
            if any(self.panel[i] and self.panel[i][0] == INTRO and waits_for(self, i) for i in here):
                return
            idle = [i for i in here if not self.bay_occupied(i)]
            if idle:
                self.bay_ask = 0
                self.bay_start('guard', idle)
            return
        near = [i for i in here if not self.bay_occupied(i) and
                dist(self.players[i]['pos'], center(*PIER_HEAD)) < 40]
        if beam:
            end = beam['at']+beam['charge']+beam['sweep']
            house = LANES[beam['lane']]['house']
            if house is not None and self.now >= end-beam['sweep']*.2:
                self.bay_set_house(house, self.bay_target()[house])
            if self.now < end+COOL:
                return self.bay_strike(here)
            # Near the pier another beam follows; further away it rests as usual.
            if not near and self.now < end+COOL+REST:
                return
        if near:
            self.bay_beam_start('pier', guard=True)
            for i in near:
                if self.now >= self.bay_guarded[i]:
                    self.bay_guarded[i] = self.now+12
                    self.notice(i, '死光打在栈桥前面，过不去。先把小鲤鱼王救出来吧。')
            return
        target = self.bay_target()
        todo = [n for n in range(5) if self.bay_state(n) != target[n]]
        choices = ['house%d' % n for n in todo] or [
            k for k in LANES if k != 'pier' and not (beam and k == beam['lane'])
            and not self.bay_saved(LANES[k]['house'])]
        self.bay_beam_start(choices[self.bay_beams % len(choices)])

    def bay_strike(self, here):
        spot = self.bay_beam_point(self.now)
        if not spot:
            return
        for i in [0, 1] if self.solo else here:
            p = self.players[i]
            if (self.now < self.bay_safe[i] or self.bay_push[i] or p['region'] != BAY
                or self.bay_occupied(i) or dist(p['pos'], spot) > HIT):
                continue
            self.bay_safe[i] = self.now+PUSH_TIME+PUSH_REST
            dest = self.bay_escape(i)
            if dest:
                self.stop(i)
                self.bay_push[i] = (self.now, list(p['pos']), dest)
                self.bay_hit[i] = self.now
                self.changes[i] += 1

    def bay_escape(self, i):
        """Push to the nearest safe cell: reachable, in a straight line without walls or water,
        and off the lane. No push when there is none.
        """
        pos = self.players[i]['pos']
        walls = self.walls(i, BAY)
        lane = LANES[self.bay_beam['lane']]
        a, b = center(*lane['a']), center(*lane['b'])
        start = cell(pos)
        todo, seen = deque([(start, 0)]), {start}
        while todo:
            q, n = todo.popleft()
            at = center(*q)
            if (n and off_lane(at, a, b) >= SAFE and visible(pos, at, BAY, walls)
                and not near_gate(BAY, *q, 1)):
                return list(at)
            if n < 6:
                for m in neighbours(*q):
                    if m not in seen and clear(center(*m), BAY, walls):
                        seen.add(m)
                        todo.append((m, n+1))
        return None

    def tick_bay_push(self):
        for i, push in enumerate(self.bay_push):
            if not push:
                continue
            at, a, b = push
            if self.fights[i] or self.players[i]['region'] != BAY:
                self.bay_push[i] = None
                continue
            t = min(1, (self.now-at)/PUSH_TIME)
            ease = 1-(1-t)**2
            self.players[i].update(pos=[u+(v-u)*ease for u, v in zip(a, b)], moving=False)
            if t >= 1:
                self.bay_push[i] = None
                self.changes[i] += 1

    def bay_sky(self, z):
        """The rain Gyarados calls only falls in the bay."""
        if z != BAY or self.now >= self.bay_shower:
            return None
        scene = self.bay_scene
        return (None if scene and scene['kind'] == 'rain' and self.now < scene['at']+RAIN_FALL
                else '阵雨')
