"""Playing with Snorlax (stories/meadow.py): pushing it in vain while it lies in the lane, and jumping
on its belly once it sleeps somewhere else.
"""
from math import dist

from stories.meadow_data import (ALONE_RESULTS, AWAKE, BOTH_RESULTS, CHEERS, ENTRANCE, HOP,
                                 JOURNAL, MEADOW, MUMBLES, NAPS, SHOVE, SIDE, SLIDE, WAITS_AT)
from world.regions import center, clear


def rest_cell(x, y, z=MEADOW):
    """The nearest cell where one can stand, below the picture if possible."""
    from activities.life import rest_spot  # life imports the stories
    return next((q for q in ((x, y), (x, y+1), (x-3, y), (x+3, y)) if clear(center(*q), z)),
                rest_spot(z, x, y))


class MeadowPlay:
    """Mixed into Field."""

    # ---- Pushing ----
    def road_asleep(self):
        """It still lies in the lane and nobody is waking it."""
        return self.tide_story['active'] and 'road' not in self.flags and self.road_move is None

    def beside_lane(self, i):
        p = self.players[i]
        return (p['region'] == MEADOW and not self.offline[i] and not self.fights[i]
                and dist(p['pos'], center(*SIDE)) < 5*24)

    def mead_react_now(self):
        return any(self.mead_shove) or bool(self.mead_react and self.now-self.mead_react['at'] < 2.6)

    def road_push(self, i):
        if not self.road_asleep() or self.mead_react and self.now-self.mead_react['at'] < 1.2:
            return
        for seat in [0, 1] if self.solo else [i]:
            if self.mead_shove[seat] or self.held(seat) or self.players[seat]['region'] != MEADOW:
                continue
            row = SIDE[1]+seat
            self.stop(seat)
            self.players[seat].update(pos=[center(ENTRANCE, 0)[0]-9, center(0, row)[1]+(12 if seat else -8)], face=6, moving=True)
            self.mead_shove[seat] = self.now+(.3 if self.solo and seat else 0)
            self.changes[seat] += 1

    def tick_push(self):
        for i, at in enumerate(self.mead_shove):
            if at is not None and (self.fights[i] or self.players[i]['region'] != MEADOW or self.offline[i]):
                self.mead_shove[i] = None
        busy = [i for i, at in enumerate(self.mead_shove) if at is not None]
        # Both count as together when the second starts before the first gives up.
        # Alone it takes longer while the friend stands close enough to join in.
        alone = len(busy) == 1 and not self.solo and self.beside_lane(1-busy[0])
        if busy and self.now-max(self.mead_shove[i] for i in busy) >= SHOVE+alone*1.4:
            both = len(busy) == 2
            n = self.mead_pushes[both]
            self.mead_pushes[both] += 1
            kinds = BOTH_RESULTS if both else ALONE_RESULTS
            kind = kinds[n % len(kinds)]
            self.mead_react = dict(kind=kind, at=self.now, seats=busy)
            self.mead_effect(kind, busy[0])
            if both and 'mead_pushed' not in self.flags:
                self.flags['mead_pushed'] = '1'
                self.want_save = True
                for i in self.tide_seats():
                    self.record(i, JOURNAL['push'])
            if self.life.residents[WAITS_AT].z == MEADOW:
                self.mead_say('xiaosui', CHEERS[kind])
            for i in busy:
                self.mead_shove[i] = None
                self.players[i]['moving'] = False
                if kind in ('boing', 'roll'):
                    a = list(self.players[i]['pos'])
                    self.mead_slide[i] = (self.now+(.5 if kind == 'roll' else 0), a, center(50, SIDE[1]+i))
                self.changes[i] += 1
        for i, slide in enumerate(self.mead_slide):
            if slide:
                at, a, b = slide
                k = max(0, min(1, (self.now-at)/SLIDE))
                self.players[i]['pos'] = [u+(v-u)*(1-(1-k)**2) for u, v in zip(a, b)]
                if k >= 1:
                    self.mead_slide[i] = None
                    self.changes[i] += 1

    # ---- On its belly, once it sleeps elsewhere ----
    def road_awake(self):
        """Whether it sits up at this hour."""
        first, last = AWAKE.get(self.road_way(), (0, 0))
        return first <= self.life.hour(self.now) < last

    def road_napping(self):
        return (self.road_ready() and self.tide_story['active'] and not self.mead_walk
                and not self.road_awake() and not self.shared_story_claimed('road')
                and 'road' not in self.busy_sites)

    def road_jump(self, i):
        if not self.road_napping():
            return
        x, y = NAPS[self.road_way()]
        for seat in [0, 1] if self.solo else [i]:
            p = self.players[seat]
            if self.mead_hop[seat] or self.held(seat) or p['region'] != MEADOW or p.get('ride'):
                continue
            self.stop(seat)
            top = [center(x, y)[0]+(-10 if seat else 14), center(x, y)[1]+1]
            back = center(*rest_cell(x+(-1 if seat else 1), y+1))
            self.mead_hop[seat] = (self.now+(.4 if self.solo and seat else 0), list(p['pos']), top, back)
            p['face'] = 0
            self.changes[seat] += 1
        self.mead_effect('hop', i)
        n = self.mead_again = self.mead_again+1
        if n % 2 == 0:
            self.mead_say('snorlax', MUMBLES[n//2 % len(MUMBLES)])

    def tick_hops(self):
        for i, hop in enumerate(self.mead_hop):
            if not hop:
                continue
            at, a, top, back = hop
            t = self.now-at
            if self.players[i]['region'] != MEADOW or self.fights[i]:
                self.mead_hop[i] = None
                continue
            k = max(0, min(1, t/.5))
            pos = [u+(v-u)*k for u, v in zip(a, top)]
            if t > HOP-.5:
                k = min(1, (t-HOP+.5)/.5)
                pos = [u+(v-u)*k for u, v in zip(top, back)]
            self.players[i].update(pos=pos, moving=False)
            if t >= HOP:
                self.mead_hop[i] = None
                self.changes[i] += 1
