"""Gym students who walk up to a trainer and must be beaten before the leader."""
from math import dist

from i18n import listing, say
from world.places import GYM_STAFF
from world.regions import center, visible


class GymStaff:
    """Mixed into Expedition. Gyms with puzzles change part of this (activities/gyms.py)."""

    def gym_staff_remaining(self, i, key):
        if self.seen[i].get(key) == '胜利':
            return []
        return [s['name'] for n, s in GYM_STAFF.items() if s['leader'] == key
                and self.seen[i].get(n) != '胜利']

    def gym_staff_notice(self, i, key):
        names = self.gym_staff_remaining(i, key)
        return say('挑战馆主前，请先战胜馆员：{names}。靠近馆员就能开始。', names=listing(names))

    def gym_greeting(self, i):
        pending = self.staff_approach[i]
        if pending:
            key, started = pending
            staff = GYM_STAFF[key]
            return dict(id=key, started=started, name=staff['name'], text=staff['line'])
        return None

    def start_gym_staff(self, i, key):
        pending = self.staff_approach[i]
        if not pending or key != pending[0]:
            return
        self.staff_approach[i] = None
        if key not in self.busy_sites and not self.busy(i, include_walk=False):
            # A friend in the same room is asked to step in as well. After a no the next approach is for one alone.
            if self.side_by_side(i, key) and not self.solo:
                self.story_fight(i, key)
            else:
                self.begin_trial(i, key, self.solo and self.side_by_side(i, key))

    def gym_staff(self, i):
        z = self.players[i]['region']
        pending = self.staff_approach[i]
        for key, s in GYM_STAFF.items():
            if s['z'] != z:
                continue
            cleared = self.seen[i].get(key) == '胜利' or self.seen[i].get(s['leader']) == '胜利'
            pos = center(s['x'], s['y'])
            approach = bool(pending and pending[0] == key)
            if approach:
                target = self.players[i]['pos']
                progress = min(1, max(0, (self.now-pending[1])/.52))
                fraction = progress*max(0, 1-22/max(22, dist(pos, target)))
                pos = [a+(b-a)*fraction for a, b in zip(pos, target)]
            yield dict(id=key, name=s['name'], pos=pos, look=s['look'], approach=approach,
                       cleared=cleared)

    def tick_gym_staff(self, i, p):
        pending = self.staff_approach[i]
        if self.busy(i, include_walk=False):
            self.staff_approach[i] = None
            return
        for npc in self.gym_staff(i):
            key = npc['id']
            if (npc['cleared'] or key in self.busy_sites or self.invite and self.invite['id'] == key
                or self.now < self.staff_retry[i].get(key, 0)):
                continue
            s = GYM_STAFF[key]
            pos = center(s['x'], s['y'])
            if dist(p['pos'], pos) > 46 or not visible(p['pos'], pos, p['region']):
                continue
            if not pending or pending[0] != key:
                self.stop(i)
                self.staff_approach[i] = (key, self.now)
            elif self.now >= pending[1]+15:
                self.start_gym_staff(i, key)
            return
        self.staff_approach[i] = None
