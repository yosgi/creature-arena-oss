"""Signposts, fast travel and the story goal, mixed into Field. The server decides; the client
only shows it.
"""
from math import dist

from activities.shop import equipped
from creatures.field_data import POOLS, CRUSH_GAP
from i18n import listing, say
from stories.registry import CHAPTERS, GOALS_OVER, hooks
from world.places import SPOTS, STEPS, heading, place_name
from world.regions import (GATES, MAPS, NAMES, OUTDOORS, ROOMS, SIGNS, TOWN, ZONES, center,
                           next_gate, route, sign_landing)

# Within this many pixels a signpost can be read directly; otherwise the trainer walks there
# first.
SIGN_REACH = 46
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
            self.read_sign(i, z)
            return self.make_room(i, sign_center(z))
        dest = self.own_place(i, [sign_center(z)], [center(*sign_landing(z))])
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
            # Unlocking a signpost is a key moment: the room saves as soon as it sees want_save.
            self.want_save = True
            return self.light_sign(i, z)
        self.notice(i, self.sign_report(i, z))

    def light_sign(self, i, z):
        """The client shows the unlock card when `signs` changes; here it only goes into the journal."""
        for seat in self.team(i):
            if z not in self.signs[seat]:
                self.want_save = True
                self.signs[seat].add(z)
                self.record(seat, say('解锁了{sign}，可以在石碑处快速旅行。', sign=SIGNS[z][3]))
                self.changes[seat] += 1

    def sign_report(self, i, z):
        # Story places that only appear for a while (circling, footprints, a talk in the woods) do
        # not count as exploration.
        places = [s for s in SPOTS.values() if s['z'] == z and s['kind'] not in ('legend', 'elite')
                  and not s.get('transient')]
        rooms = [n+OUTDOORS for n, r in enumerate(ROOMS) if r[0] == z]
        done = sum(s['id'] in self.seen[i] for s in places) + sum(r in self.finds[i] for r in rooms)
        pool = set(POOLS[z])
        owned = {b.get('key') for b in self.books[i]} | {b.get('form') for b in self.books[i]}
        lines = [NAMES[z]+say('　已调查 {done}/{places}　物种 {owned}/{species}', done=done,
                              places=len(places)+len(rooms), owned=len(pool & owned),
                              species=len(pool))]
        if ZONES[z].get('chapter'):
            lines.append(self.crush_note(i, z))
        hint = self.sign_hint(i, z)
        if hint:
            lines.append(say('下一处 · {hint}', hint=hint))
        return listing(lines, '\n')

    def crush_note(self, i, z):
        """Signposts in chapter one state when a throw without a battle is allowed: the lead
        partner is CRUSH_GAP levels above.
        """
        lead = self.books[i][self.players[i]['slot']]['level']
        low, high = ZONES[z]['wild']
        top = lead - CRUSH_GAP
        if top < low:
            return say('碾压直投 · 随行 Lv{lead}，这里的野生伙伴（Lv{low}–{high}）都要先对战', lead=lead, low=low,
                       high=high)
        if top >= high:
            return say('碾压直投 · 随行 Lv{lead}，Lv{high} 以下的都能直接投球（稀有的仍要先对战）', lead=lead, high=high)
        return say('碾压直投 · 随行 Lv{lead}，只有 Lv{low}–{top} 的能直接投球，更高的要先对战', lead=lead, low=low,
                   top=top)

    def sign_hint(self, i, z):
        here = (SIGNS[z][1], SIGNS[z][2])
        todo = [s for s in self.spots_for(i, z) if not s.get('hidden')
                and s['id'] not in self.seen[i] and s['kind'] not in ('legend', 'elite')]
        if todo:
            s = min(todo, key=lambda s: dist(here, (s['x'], s['y'])))
            return say('{name}（{direction}边）', name=s['name'],
                       direction=heading(here, (s['x'], s['y'])))
        for n, r in enumerate(ROOMS):
            if r[0] == z and n+OUTDOORS not in self.finds[i]:
                return say('{name}（{direction}边）', name=r[4],
                           direction=heading(here, (r[1], r[2])))
        for g in GATES[z]:
            if (g['kind'] == 'gate' and g['to'] not in self.visited[i]
                and self.gate_open(z, g['to'])):
                return say('沿{name}去{place}', name=g['name'], place=NAMES[g['to']])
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
        elif not self.beside_sign(i):
            return '靠近已解锁的石碑才能快速旅行。'

    def beside_sign(self, i):
        """Whether fast travel begins here: at an unlocked signpost or on the platform in town."""
        p = self.players[i]
        return self.town_platform(i) or (p['region'] in self.signs[i] and p['region'] < OUTDOORS
                                         and dist(p['pos'], sign_center(p['region'])) <= SIGN_REACH)

    def warp(self, i, z, flying=False):
        why = self.warp_refusal(i, z, flying)
        if why is not None:
            return why and self.notice(i, why)
        self.warp_go(i, z, flying)

    def warp_go(self, i, z, flying=False):
        """Warp there; the caller has already checked that it is allowed."""
        x, y = sign_landing(z)
        # The other trainer comes along, as through a door.
        seats = self.leaving(i, z, ('warp', i, z, flying), far=True)
        if seats is None:
            return
        by_train = not flying and self.town_platform(i)
        if not flying:
            # By train or from a stone: both ends are lit for both, so there is a way back from either.
            self.light_sign(i, self.players[i]['region'])
            self.light_sign(i, z)
        for seat in seats:
            if seat != i and (self.fights[seat] or self.players[seat].get('battling')):
                continue
            self.stop(seat)
            self.get_off(seat)
            q = self.players[seat]
            spot = center(x, y)
            if seat != i:
                spot = self.companion_landing(spot, z, seat)
            q.update(region=z, pos=spot, face=4, moving=False)
            self.arrived[seat], self.brought_from[seat] = -9, None
            self.set_apart(seat)  # the friend or a resident may stand there already
            self.arrival(seat)
            self.warped[seat] += 1
            self.events[seat] = None
            self.changes[seat] += 1
        self.set_out(i, seats)
        for seat in seats:
            self.notice(seat, say('坐远途列车来到了{place}。想回去，就找旁边的石碑。', place=place_name(z)) if by_train else say('来到了{sign}', sign=SIGNS[z][3]))

    def sign_act(self, i, action, value):
        if action == 'sign':
            return self.walk_sign(i, value)
        if action in ('warp', 'fly'):
            return self.warp(i, value, flying=action == 'fly')

    def goal_done(self, i, k):
        if k in GOALS_OVER:
            return GOALS_OVER[k](self, i)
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
        # Chapters two to five are closed until they are rebuilt, so do not point there.
        chapters = {n: [] if self.roadworks and n > 1 else episode.chapter_goals(self, i)
                    for n, episode in CHAPTERS.items()}
        k = (next((k for k in (goal(self, i, home) for goal in hooks('goal')) if k), None)
             or self.chapter_goal(chapters, ZONES[home].get('chapter'))
             or next((k for k in (goal(self, i) for goal in hooks('later_goal')) if k), None))
        revealed = self.story_regions()
        left = [k for k in GOALS if not self.goal_done(i, k)]
        # Prefer places already revealed on the map: pointing at a hidden one only shows "no new
        # clue".
        k = (k or next((k for k in left if self.goal_home(k) in revealed), None)
             or (left[0] if left else None)
             or next((goals[0] for goals in chapters.values() if goals), None))
        if not k:
            return None
        s = (next((s for s in (at(self, i, k) for at in hooks('goal_location')) if s), None)
             or SPOTS[k])
        # While a boss still needs earlier clues, point at the first open one. Only keys in SPOTS
        # count: a step can be a plain flag, which must not raise KeyError in the view.
        step = next((n for n in STEPS.get(k, []) if n not in self.flags and n in SPOTS), None)
        if (step and k not in self.flags and self.seen[i].get(k) != '胜利'
            and not s.get('exact')):
            s = SPOTS[step]
        out = dict(id=s['id'], name=s['name'], z=s['z'], x=s['x'], y=s['y'])
        if s.get('note'):
            out['note'] = s['note']  # what a story says about it, instead of the usual sentence
        if s.get('next'):
            out['hint'] = s['next']  # the next step in the words of the story, for the journal
        away = self.goal_home(s['id']) if s['id'] in SPOTS and s['z'] == SPOTS[s['id']]['z'] else None
        if (away is not None and away not in self.visited[i] and not {'note', 'hint'} & set(out)
                and SPOTS[s['id']]['kind'] != 'gym'):
            out['name'] = place_name(away)  # nobody knows yet what there is
        if type(s.get('talk')) is int:
            out['talk'] = s['talk']  # a resident, who may be anywhere on their round
        z = self.players[i]['region']
        if z != s['z']:
            home = s['z'] if s['z'] < OUTDOORS else ROOMS[s['z']-OUTDOORS][0]
            first = next((w for w in (way(self, i, home) for way in hooks('way_on')) if w), None)
            if first:
                return dict({k: v for k, v in out.items() if k not in ('note', 'talk')}, z=z, **first)
            out['via'] = next_gate(z, s['z'], lambda a, b: self.gate_open(a, b, revealed))
        return out

    def goal_way(self, i):
        """The action that takes trainer i to the next goal, or on the way out of this map, or None.
        What it names may be a thing on the wall that nobody can walk into, or no place of the map at
        all: then they go up to it.
        """
        p, goal = self.players[i], self.travel_view(i)['goal']
        z = p['region']
        if not goal:
            return None
        if goal.get('via') is not None:
            return 'interact', goal['via']
        if goal['z'] != z:
            return None
        if 'talk' in goal:
            return 'interact', {'talk': goal['talk']}
        if self.nearest(i, goal['id']):
            return 'site', goal['id']
        x, y = goal['x'], goal['y']
        if z >= OUTDOORS and [x, y] == list(MAPS[z]['inspect']):
            return 'interact', 'inspect'
        walls = self.walls(i, z)
        near = [(x+a, y+b) for a in range(-2, 3) for b in range(-2, 3)]
        for q in sorted(near, key=lambda q: (dist(q, (x, y)), -q[1])):
            if route(p['pos'], center(*q), z, travel=True, blocked=walls):
                return 'move', center(*q)
        return None

    def chapter_goal(self, chapters, chapter):
        """The first open goal of the chapter the trainer is in. Its zones also lead back to
        chapter one, except while the later chapters are closed.
        """
        if not chapter:
            return None
        if chapters.get(chapter):
            return chapters[chapter][0]
        if chapters[1] and (chapter == 1 or not self.roadworks):
            return chapters[1][0]
        return None

    def goal_home(self, k):
        """Outdoor zone of a goal; for a room, the zone it stands in."""
        z = SPOTS[k]['z']
        return z if z < OUTDOORS else ROOMS[z-OUTDOORS][0]

    def travel_view(self, i):
        z = self.players[i]['region']
        revealed = self.story_regions()
        gates = [n for n, g in enumerate(GATES[z])
                 if (g['kind'] != 'gate' or self.gate_open(z, g['to'], revealed))
                 and not any(shuts(self, g) for shuts in hooks('shuts'))]
        goal = self.goal(i)
        if goal:
            dest = goal['z']
            home = dest if dest < OUTDOORS else ROOMS[dest-OUTDOORS][0]
            if home not in revealed:
                goal = None
            elif goal.get('via') not in gates:
                goal.pop('via', None)
        links = [[a, g['to']] for a in sorted(revealed) for g in GATES[a]
                 if g['kind'] == 'gate' and a < g['to'] and self.gate_open(a, g['to'], revealed)]
        return dict(signs=sorted(self.signs[i] & revealed), goal=goal, warped=self.warped[i],
                    revealedRegions=sorted(revealed), revealedLinks=links, openGates=gates,
                    roadworks=[n for n, g in enumerate(GATES[z]) if g['kind'] == 'gate'
                               and self.under_works(z, g['to'])])
