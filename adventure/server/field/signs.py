"""Signposts, fast travel and the story goal, mixed into Field. The server decides; the client
only shows it.
"""
from math import dist

from world.regions import (SIGNS, ROOMS, NAMES, OUTDOORS, TOWN, GATES, center, sign_landing,
                     next_gate, route)
from creatures.field_data import POOLS, CRUSH_GAP
from field.journey import SPOTS, STEPS, heading
from world.regions import ZONES
from stories.lake import LAKE
from stories.fog import WOODS
from stories import chapter2
from stories import chapter3
from stories import chapter4
from stories import chapter5
from stories.north import SPOT_KEYS as NORTH_SPOTS
from activities.shop import equipped

# Within this many pixels a signpost can be read directly; otherwise the trainer walks there
# first.
SIGN_REACH = 46
# Aggressive wild partners do not attack for a few seconds after a warp, as after a battle.
WARP_GRACE = 3
# Order of story goals. It follows the story once the road is open, and boss levels rise along it.
GOALS = ['tide', 'road', 'wind', 'bay', 'village', 'school', 'bridge', 'lamplight']


def sign_center(z):
    _, x, y, _ = SIGNS[z]
    return center(x, y)


def migrate_signs(visited, finds, seen):
    """Signposts for saves that predate them: every zone that was visited, searched or had a place
    inspected. Tide town is always unlocked.
    """
    out = []
    for i in range(2):
        got = {TOWN}
        got.update(z for z in (visited[i] if i < len(visited) else []) if type(z) is int
                   and 0 <= z < OUTDOORS)
        got.update(ROOMS[r-OUTDOORS][0] for r in (finds[i] if i < len(finds) else [])
                   if type(r) is int and OUTDOORS <= r < OUTDOORS+len(ROOMS))
        got.update(SPOTS[k]['z'] for k in (seen[i] if i < len(seen) else {}) if k in SPOTS)
        out.append(got)
    return out


class Signposts:
    def init_signs(self):
        self.signs = [{TOWN}, {TOWN}]
        # Counts warps. The client fades on every change, because a warp inside one zone does not
        # change the map.
        self.warped = [0, 0]

    def walk_sign(self, i, z):
        p = self.players[i]
        if type(z) is not int or not 0 <= z < OUTDOORS or p['region'] != z:
            return
        if dist(p['pos'], sign_center(z)) <= SIGN_REACH:
            self.stop(i)
            return self.read_sign(i, z)
        dest = center(*sign_landing(z))
        self.stop(i)
        # Avoid field-skill obstacles too: uncut trees and rocks that were not moved.
        self.paths[i] = route(p['pos'], dest, z, travel=True, blocked=self.walls(i, z))
        if self.paths[i]:
            self.walk_to[i] = (dest, ('sign', z))

    def read_sign(self, i, z):
        p = self.players[i]
        if p['region'] != z or dist(p['pos'], sign_center(z)) > SIGN_REACH+8:
            return
        x, y = sign_center(z)
        if y < p['pos'][1]-4:
            p['face'] = 4
        if z not in self.signs[i]:
            self.signs[i].add(z)
            # Unlocking a signpost is a key moment: the room saves as soon as it sees want_save.
            self.want_save = True
            # The client shows the unlock card when `signs` changes; here it only goes into the
            # journal.
            self.record(i, '解锁了' + SIGNS[z][3] + '，可以在石碑处快速旅行。')
            self.changes[i] += 1
            return
        self.notice(i, self.sign_report(i, z))

    def sign_report(self, i, z):
        # Story places that only appear for a while (circling, footprints, a talk in the woods) do
        # not count as exploration.
        places = [s for s in SPOTS.values() if s['z'] == z and s['kind'] not in ('legend', 'elite')
                  and not s.get('transient')]
        rooms = [n+OUTDOORS for n, r in enumerate(ROOMS) if r[0] == z]
        done = sum(s['id'] in self.seen[i] for s in places) + sum(r in self.finds[i] for r in rooms)
        pool = set(POOLS[z])
        owned = {b.get('key') for b in self.books[i]} | {b.get('form') for b in self.books[i]}
        lines = [NAMES[z] + '　已调查 %d/%d　物种 %d/%d' % (done, len(places)+len(rooms),
                                                         len(pool & owned), len(pool))]
        if ZONES[z].get('chapter'):
            lines.append(self.crush_note(i, z))
        hint = self.sign_hint(i, z)
        if hint:
            lines.append('下一处 · ' + hint)
        return '\n'.join(lines)

    def crush_note(self, i, z):
        """Signposts in chapter one state when a throw without a battle is allowed: the lead
        partner is CRUSH_GAP levels above.
        """
        lead = self.books[i][self.players[i]['slot']]['level']
        low, high = ZONES[z]['wild']
        top = lead - CRUSH_GAP
        if top < low:
            return '碾压直投 · 随行 Lv%d，这里的野生伙伴（Lv%d–%d）都要先对战' % (lead, low, high)
        if top >= high:
            return '碾压直投 · 随行 Lv%d，Lv%d 以下的都能直接投球（稀有的仍要先对战）' % (lead, high)
        return '碾压直投 · 随行 Lv%d，只有 Lv%d–%d 的能直接投球，更高的要先对战' % (lead, low, top)

    def sign_hint(self, i, z):
        here = (SIGNS[z][1], SIGNS[z][2])
        todo = [s for s in self.spots_for(i, z) if not s.get('hidden')
                and s['id'] not in self.seen[i] and s['kind'] not in ('legend', 'elite')]
        if todo:
            s = min(todo, key=lambda s: dist(here, (s['x'], s['y'])))
            return s['name'] + '（' + heading(here, (s['x'], s['y'])) + '边）'
        for n, r in enumerate(ROOMS):
            if r[0] == z and n+OUTDOORS not in self.finds[i]:
                return r[4] + '（' + heading(here, (r[1], r[2])) + '边）'
        for g in GATES[z]:
            if (g['kind'] == 'gate' and g['to'] not in self.visited[i]
                and self.gate_open(z, g['to'])):
                return '沿' + g['name'] + '去' + NAMES[g['to']]
        return '这一带都走遍了'

    def warp_refusal(self, i, z, flying=False):
        """None when this warp is possible, otherwise what to tell the player. An invalid zone
        number gets an empty string.
        """
        if type(z) is not int or not 0 <= z < OUTDOORS:
            return ''
        p = self.players[i]
        if (z not in self.story_regions() or z not in self.signs[i] or self.busy(i)
            or p['region'] >= OUTDOORS or p.get('battling')):
            return '现在走不开'
        origin = p['region']
        if flying:
            if not equipped(self, i, 'fly'):
                return '需要佩戴白羽翅膀才能从地图飞行。'
        elif (not self.town_platform(i)
              and (origin not in self.signs[i]
                   or dist(p['pos'], sign_center(origin)) > SIGN_REACH)):
            return '靠近已解锁的石碑才能快速旅行。'

    def warp(self, i, z, flying=False):
        why = self.warp_refusal(i, z, flying)
        if why is not None:
            return why and self.notice(i, why)
        self.warp_go(i, z)

    def warp_go(self, i, z):
        """Warp there; the caller has already checked that it is allowed."""
        x, y = sign_landing(z)
        # The solo companion comes along, as through a door.
        for seat in ([0, 1] if self.solo else [i]):
            if seat != i and (self.fights[seat] or self.players[seat].get('battling')):
                continue
            self.stop(seat)
            q = self.players[seat]
            spot = center(x, y)
            if seat != i:
                spot = self.companion_landing(spot, z, seat)
            q.update(region=z, pos=spot, face=4, moving=False)
            self.grace[seat] = max(self.grace[seat], self.now+WARP_GRACE)
            self.warped[seat] += 1
            self.events[seat] = None
            self.changes[seat] += 1
        self.notice(i, '来到了' + SIGNS[z][3])

    def sign_act(self, i, action, value):
        if action == 'sign':
            return self.walk_sign(i, value)
        if action in ('warp', 'fly'):
            return self.warp(i, value, flying=action == 'fly')

    def goal_done(self, i, k):
        if self.tide_story['active'] and k == 'lamplight':
            return True  # New journeys handle the Ampharos goal in tide_goal
        if k == 'lamplight':
            return self.seen[i].get(k) == 'done'
        if k == 'school':
            return self.school_over()
        if k == 'village':
            # Winning is not the end: both outcomes depend on the final decision
            return k in self.flags
        if SPOTS[k]['kind'] == 'gym':
            return self.seen[i].get(k) == '胜利'
        return k in self.flags or self.seen[i].get(k) == '胜利'

    def goal(self, i):
        """The next story goal: {id, name, z, x, y}, plus `via` (which exit to take here) when it
        lies in another zone.
        Inside the zones of a chapter (rooms included) that chapter's goal comes first; otherwise
        home goals, then chapters one to five in order.
        """
        z = self.players[i]['region']
        home = z if z < OUTDOORS else ROOMS[z-OUTDOORS][0]
        ch1, ch2, ch3 = self.ch1_goals(i), self.ch2_goals(i), self.ch3_goals(i)
        ch4, ch5 = self.ch4_goals(i), self.ch5_goals(i)
        # Chapters two to five are closed until they are rebuilt, so do not point there
        if self.roadworks:
            ch2, ch3, ch4, ch5 = [], [], [], []
        chapter = ZONES[home].get('chapter')
        # The chapter of the current zone comes first, then home and chapters one to five.
        k = (ch5[0] if ch5 and chapter == 5 else ch4[0] if ch4 and chapter == 4 else ch3[0] if ch3
             and chapter == 3 else ch2[0] if ch2 and chapter == 2 else ch1[0] if ch1
             and (chapter == 1 if self.roadworks else chapter) else None)
        # After Lapras is safe the main story continues in the misty woods. There it comes before
        # chapter four, and at the lake before the lighthouse errand; other chapter zones still
        # show their own goal first.
        fog = self.fog_goal(i)
        k = (self.ranch_goal(home) or self.lake_goal(i, home)
             or (fog if home in (LAKE, WOODS) else None) or self.school_goal(home)
             or self.bay_goal_here(home) or self.valley_goal(home) or self.north_goal(i, home) or k
             or self.tide_goal(i) or fog)
        revealed = self.story_regions()
        left = [k for k in GOALS if not self.goal_done(i, k)]
        # Prefer places already revealed on the map: pointing at a hidden one only shows "no new
        # clue".
        k = (k or next((k for k in left if self.goal_home(k) in revealed), None)
             or (left[0] if left else None) or (ch1[0] if ch1 else None)
             or (ch2[0] if ch2 else None) or (ch3[0] if ch3 else None) or (ch4[0] if ch4 else None)
             or (ch5[0] if ch5 else None))
        if not k:
            return None
        if k in chapter2.GOALS:
            k = self.ch2_goal_spot(i, k)
        elif k in chapter3.GOALS:
            k = self.ch3_goal_spot(i, k)
        elif k in chapter4.GOALS:
            k = self.ch4_goal_spot(i, k)
        elif k in chapter5.GOALS:
            k = self.ch5_goal_spot(i, k)
        s = (self.fog_goal_location(k) or self.valley_goal_location(k)
             or self.school_goal_location(i, k) or self.ranch_goal_location(k)
             or self.tide_goal_location(k) or SPOTS[k])
        if s.get('id') in NORTH_SPOTS:
            s = self.north_point(dict(s))
        # While a boss still needs earlier clues, point at the first open one. Only keys in SPOTS
        # count: a step can be a plain flag, which must not raise KeyError in the view.
        step = next((n for n in STEPS.get(k, []) if n not in self.flags and n in SPOTS), None)
        if (step and k not in self.flags and self.seen[i].get(k) != '胜利'
            and not (k == 'road' and self.tide_story['active'] and 'meadow_met' not in self.flags)):
            s = SPOTS[step]
        if k == 'hall_keeper' and s['id'] == k:
            s = dict(s, **self.ch4_host())
        if k == 'bay':
            # Shipwreck bay: the aunt at the entrance first, then the place still to be rescued
            # (bay_goal).
            step = self.bay_goal()
            s = dict(SPOTS[step['id']], **step)
        out = dict(id=s['id'], name=s['name'], z=s['z'], x=s['x'], y=s['y'])
        z = self.players[i]['region']
        if z != s['z']:
            out['via'] = next_gate(z, s['z'], self.road_ahead(revealed))
        return out

    def goal_home(self, k):
        """Outdoor zone of a goal; for a room, the zone it stands in."""
        z = SPOTS[k]['z']
        return z if z < OUTDOORS else ROOMS[z-OUTDOORS][0]

    def travel_view(self, i):
        z = self.players[i]['region']
        revealed = self.story_regions()
        gates = [n for n, g in enumerate(GATES[z]) if g['kind'] != 'gate'
                 or self.gate_open(z, g['to'], revealed)]
        goal = self.goal(i)
        if goal:
            dest = goal['z']
            home = dest if dest < OUTDOORS else ROOMS[dest-OUTDOORS][0]
            # A zone that is not revealed yet but can be reached by open roads (after the lake
            # opens) still gets a pointer.
            if home not in revealed and not (self.lake_roads_open() and goal.get('via') in gates):
                goal = None
            elif goal.get('via') not in gates:
                goal.pop('via', None)
        links = [[a, g['to']] for a in sorted(revealed) for g in GATES[a]
                 if g['kind'] == 'gate' and a < g['to'] and self.gate_open(a, g['to'], revealed)]
        return dict(signs=sorted(self.signs[i] & revealed), goal=goal, warped=self.warped[i],
                    revealedRegions=sorted(revealed), revealedLinks=links, openGates=gates,
                    roadworks=[n for n, g in enumerate(GATES[z]) if g['kind'] == 'gate'
                               and self.under_works(z, g['to'])])
