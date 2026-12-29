"""The places a trainer can see, walk to and inspect."""
from math import dist

from field.placing import APART, COVERS
from i18n import say
from stories.registry import LEGENDS, hooks, place_hook
from world.places import SKILLS, SPOTS, heading, place_name
from world.regions import center, clear, neighbours


STEP_AWAY = 30  # pixels from where one stood: then the leader can be asked again


class Points:
    """Mixed into Expedition."""

    def visible_spot(self, s):
        k = s['id']
        visible = place_hook(k, 'visible')
        shown = visible(self, k) if visible else None
        if shown is not None:
            return shown
        if s['kind'] == 'legend':
            # Ask about every legend: Elderheart's check also starts its stay at the old tree,
            # whichever legend this trainer is near.
            return {key: ready(self) for key, ready in LEGENDS.items()}[k]
        return True

    def settled(self, s):
        """Whether this place is a clue that is done and gone. Shortcuts stay."""
        return s['id'] in self.flags and s['kind'] == 'clue' and s['id'] not in SKILLS

    def place_now(self, s, z):
        """An entry of SPOTS as it is now, or None when it is not in this zone or not there."""
        k = s['id']
        if (self.storm_zone if k == 'raikou' else s['z']) != z or not self.visible_spot(s):
            return None
        change = place_hook(k, 'point')
        return change(self, dict(s)) if change else None if self.settled(s) else dict(s)

    def guests(self, z):
        """Places outside SPOTS, which come and go."""
        return [point for extra in hooks('extra_points') for point in extra(self, z)]

    def locations(self, z):
        """The places of a zone as the browser gets them, for both trainers."""
        return [*filter(None, (self.place_now(s, z) for s in SPOTS.values())), *self.guests(z)]

    def location(self, key, z):
        """One of them, without working out all the others, or None."""
        if key in SPOTS:
            return self.place_now(SPOTS[key], z)
        return next((s for s in self.guests(z) if s['id'] == key), None)

    def just_won(self, i, gym):
        """Whether this trainer still stands where they beat this leader: the button does not offer the
        next battle yet, for one press too many would begin it."""
        won = self.won_at[i]
        if won and dist(won[1], self.players[i]['pos']) > STEP_AWAY:
            won = self.won_at[i] = None
        return bool(won and won[0] == gym)

    def spots_for(self, i, z):
        """The places of a zone for one trainer."""
        out = []
        for s in self.locations(z):
            # A gym and its rematch share one arena; each trainer sees the one their own results
            # call for.
            gym = s['id'].removesuffix('_rematch')
            if gym in ('tide', 'wind') and (s['id'] == gym) == (self.seen[i].get(gym) == '胜利'):
                continue
            visible_to = place_hook(s['id'], 'visible_to')
            if visible_to and not visible_to(self, i, s['id']):
                continue
            if s['kind'] == 'elite':
                s = self.trail_place(i, s)
                if not s:
                    continue
            elif s['kind'] == 'legend':
                s = dict(s, hidden=s['id'] not in self.seen[i], level=self.spot_level(i, s))
            if self.just_won(i, gym):
                s = dict(s, wonNow=True)
            out.append(s)
        for extra in hooks('actions_here'):
            out.extend(extra(self, i, z))
        return out

    def nearest(self, i, key):
        p = self.players[i]
        return next((s for s in self.spots_for(i, p['region']) if s['id'] == key), None)

    def stands_at(self, i, s, less=0):
        """Whether this trainer is near enough to the place. body: the box of a picture much larger than its cell;
        right at its edge is near enough (BODY_REACH in web/field/nearby.js, and a little)."""
        x, y = self.players[i]['pos']
        if s.get('body'):
            left, top, right, bottom = s['body']
            if dist((x, y), (min(max(x, left), right), min(max(y, top), bottom))) < 34:
                return True
        return dist((x, y), center(s['x'], s['y'])) <= s.get('reach', 46)-less

    def beside(self, i, key):
        """The place when this trainer stands next to it and it stands still, or None. A place that opens
        from further away (reach, see visit) can be answered from there too."""
        s = self.nearest(i, key)
        if (not s or s.get('roadMoving')
            or not self.stands_at(i, dict(s, reach=max(46, s.get('reach', 46))))):
            return None
        return s

    def visit(self, i, key):
        s = self.nearest(i, key)
        visit = place_hook(key, 'visit')
        if visit and visit(self, i, key, s):
            return
        if not s:
            return self.notice(i, '刚才的动静消失了。')
        p = self.players[i]
        dest = center(s['x'], s['y'])
        if s['kind'] == 'elite' and s['stage'] < 4 and dist(p['pos'], dest) > 120:
            bearing = heading(p['pos'], dest)
            return self.notice(i, say('痕迹在你的{bearing}边，走到附近后自己找。', bearing=bearing))
        self.stop(i)
        # reach: a partner in the water can be reached from more than two cells away (see
        # bay_point).
        if self.stands_at(i, s, 4):
            self.inspect(i, key)
            return self.make_room(i, dest)
        # Stand beside the discovery, leaving its sprite and the trainer visible.
        choices = [center(x, y) for x, y in neighbours(s['x'], s['y'])
                   if clear(center(x, y), p['region'], self.walls(i, p['region']))
                   and (x == s['x'] or y == s['y'])]
        # stands: the cells from which something large is seen and does not hide whoever uses it.
        choices = [q for q in (center(*c) for c in s.get('stands', ()))
                   if clear(q, p['region'], self.walls(i, p['region']))] or choices
        if not choices and s.get('reach'):
            choices = [q for q in (center(x, y) for x in range(s['x']-2, s['x']+3)
                                   for y in range(s['y']-2, s['y']+3))
                       if dist(q, dest) <= s['reach']-6
                       and clear(q, p['region'], self.walls(i, p['region']))]
        # Nobody is sent right before a partner of a story or a gravestone: there they would hide it.
        front = (s['x'], s['y']+1) if s.get('whole') or SPOTS.get(key, {}).get('kind') == 'boss' else None
        slant = [q for q in (center(s['x']+d, s['y']+1) for d in (-1, 1))
                 if front and clear(q, p['region'], self.walls(i, p['region'])) and dist(q, dest) <= s.get('reach', 46)-6]
        # Of the two sides rather the one that hides nobody else, like the old woman beside Ninetales.
        people = self.people(p['region']) if len(slant) > 1 else ()
        slant = [q for q in slant if not any(abs(q[0]-n[0]) < APART and 0 < q[1]-n[1] < COVERS for n in people)] or slant
        if slant:
            choices = [q for q in choices if q != center(*front) and q not in slant]+slant
        if choices:
            dest = self.own_place(i, [dest], choices, lambda q: (dist(q, p['pos'])-15*(q[1] > dest[1])
                                                             + 40*bool(s.get('before') and q[1] < dest[1])),
                                  s.get('reach', 46)-4, {front} if slant else ())
        self.paths[i] = self.guide(i, dest, p['region'])
        if self.paths[i]:
            self.walk_to[i] = (dest, ('spot', key))
            self.errand[i] = (self.visit, key)

    def inspect(self, i, key):
        self.end_way(i)  # they are there
        s = self.nearest(i, key)
        if not s or not self.stands_at(i, s):
            return self.notice(i, '这里已经没有动静了。')
        if 'trainer' in s:
            self.seen[i].setdefault('spoke:'+key, 1)
        touch = place_hook(key, 'touch')
        if touch and touch(self, i, key):
            return
        if key not in self.seen[i]:
            self.mark(i, key, s['name'])
            place, what = place_name(self.players[i]['region']), s['hint'] if s['kind'] == 'elite' else s['name']
            self.record(i, say('第一次走进{place}', place=place) if what == place else
                        say('在{place}发现了{what}', place=place, what=what))
        if s['kind'] == 'elite' and s['stage'] < 4:
            # Each mark points to the next one. The trainer still has to walk there and look.
            # The den (3) writes progress too. Progress is shared, so the friend may walk straight
            # to the den; with seen[key] but no trail key, trail_stage would read it as an old
            # save and skip the wait.
            for seat in self.team(i):
                self.seen[seat]['trail:'+key] = s['stage']+(s['stage'] < 3)
        open_panel = place_hook(key, 'open')
        if open_panel:
            return open_panel(self, i, key)
        self.ticket += 1
        self.panel[i] = (key, self.ticket)
        opened = place_hook(key, 'opened')
        if opened:
            opened(self, i, key)
