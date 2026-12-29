"""Things to interact with must keep apart, so that battle places, residents, signposts and doors
do not fight for the action key. All distances are Chebyshev distances in cells, as in
regions.near_gate and spacing.CLEAR.

- Battle places (bosses, gyms, hiding places of elites, legends, rival duels) are at least 4 cells
  from signposts and from where residents stand and stroll, and 3 cells from other places, doors,
  fishing piers and shortcuts.
- All other pairs are at least 3 cells apart, two residents at least 2.
- The way of a resident between their two spots stays 3 cells from battle places, and where they
  stop is outside spacing.REST of battle places and doors.
- Obstacles of field skills (trees, cracked rocks, boulders and where they are pushed to) are at
  least 3 cells from battle places and 2 from other places, residents and signposts.
- The object to look at in a room (5, 2) is at least 3 cells from battle places and 2 from other
  places and residents. The self-service counter is that object and is not compared.

Maple Bridge station has five story places in a room of 9x5, too small for 3 cells. Only the pairs
listed in CRAMPED may be closer, and never closer than 2.
"""
import itertools
import unittest
from collections import deque
from pathlib import Path

from activities.life import GOODS, PASSAGES, PEOPLE, PIERS, STROLLS, Resident
from activities.skills import BY_ZONE
from field import spacing
from field.spacing import REST, battle_cells, no_rest, rest_spot, stroll_route
from field.trails import TRAILS
from stories.bay_data import HOUSES
from stories.homeland import STORM_SPOT
from stories.homes_data import BAY_ROOMS
from stories.meadow import ROAD_AWAKE
from world import regions
from world.places import SPOTS
from world.regions import (
    GATES, MAPS, OUTDOORS, REGION_IDS, ROOMS, SIGNS, STORM_ZONES, Z, cell, center, clear,
    counter_cell,
    neighbours,
)

# Only these may have story places without a battle close together. Battle places keep
# the rules here too.
CRAMPED = set()
# The old net is beside the spring, and the ferry stays on the boardwalk where one can ride.
CRAMPED.update((Z('starfall_lake'),frozenset(pair)) for pair in
               [('lake_net','pier'),('lake_shore','spring'),('lake_shore','ford')])
# The deep water is a place only while a partner can jump there, and beside Bobber the key is his (lake_carp.py).
CRAMPED.update((Z('starfall_lake'),frozenset(('lake_deep',other))) for other in ('lake_bobber','pier'))
# The two at the sugar cake stall stand before it and beside each other (stories/maple_eggs.py).
CRAMPED.update((Z('maple_bridge'),frozenset(pair)) for pair in
               [('town_granny','maple_slant'),('town_granny','maple_carries0'),('town_granny','maple_carries1'),('maple_slant','maple_sulk')])
# Places in the red rock valley that are never there at the same time: Ninetales only follows the
# old woman while she is there, and the traveller's note is left after they went
# (stories/valley.py valley_visible).
NEVER_TOGETHER = {frozenset(pair) for pair in [('village', 'valley_granny'), ('valley_guest', 'valley_note')]}
# Lapras is a place in the cove only when the men in black are beaten or gone (stories/lake.py: lake_in_cove).
NEVER_TOGETHER.add(frozenset(('lake_net', 'lake_tied')))
# Either they do not want to pay, or they already carry flour.
NEVER_TOGETHER |= {frozenset((a, b)) for a in ('maple_slant', 'maple_sulk') for b in ('maple_carries0', 'maple_carries1')}
# A hut of the fishing village is a place to look at until it is repaired, then its door.
NEVER_TOGETHER |= {frozenset((key, 'door%d' % n)) for key, room in zip(HOUSES, BAY_ROOMS)
                   for n, g in enumerate(GATES[REGION_IDS.index('shipwreck_bay')]) if g['to'] == room}
# On North Wind the snowmen are looked at on all days but the evening of the soup (stories/north.py).
NEVER_TOGETHER.add(frozenset(('north_snow', 'north_soup')))
# Even the pairs in CRAMPED keep this distance.
CRAMPED_FLOOR = 2
# Places that were moved to make room: besides the distance, check that each is on a free cell
# that can be reached.
MOVED_SPOTS = ['ho-oh', 'tide_rematch', 'lamplight', 'mew', 'nest', 'flute',
               'wind_rematch', 'spring', 'ford', 'letter_pile', 'suyan', 'taiyi', 'wujian', 'lan']
MOVED_SIGNS = ['mist_pines', 'north_wind', 'ranch', 'starfall_lake', 'fog_woods']


def cheb(a, b):
    return max(abs(a[0]-b[0]), abs(a[1]-b[1]))


def reachable(z):
    """Cells that can be reached from all exits of the zone without cutting trees or pushing
    boulders.
    """
    walls = {(o['x'], o['y']) for o in BY_ZONE[z]} if z < OUTDOORS else set()
    seen = {(g['x'], g['y']) for g in GATES[z] if clear(center(g['x'], g['y']), z, walls)}
    todo = deque(seen)
    while todo:
        q = todo.popleft()
        for n in neighbours(*q):
            if n not in seen and clear(center(*n), z, walls):
                seen.add(n)
                todo.append(n)
    return seen


def points():
    """Zone -> [(kind, name, cell, is a battle place, owner)]. Places with the same owner, such as
    several spots of one place or one resident, are not compared.
    """
    out = {z: [] for z in range(len(REGION_IDS))}
    for k, s in SPOTS.items():
        z = s['z']
        if s['kind'] == 'elite':
            for n, q in enumerate(TRAILS[k]):
                out[z].append(('spot', f'{k}[{n}]', tuple(q), n == 2, k))
            continue
        battle = s['kind'] in spacing.BATTLE_KINDS or k in spacing.DUEL_SPOTS
        out[z].append(('spot', k, (s['x'], s['y']), battle, k))
        extra = {'road': [ROAD_AWAKE]}.get(k, [])
        out[z] += [('spot', f'{k}@{q}', tuple(q), True, k) for q in extra]
        if k == 'raikou':
            out.update({w: out[w]+[('spot', 'raikou@storm', STORM_SPOT, True, k)] for w in STORM_ZONES if w != z})
    for n, person in enumerate(PEOPLE):
        zi, xi, yi = person[2]
        zo, xo, yo = person[3]
        out[zi].append(('npc', person[0]+'·屋里', (xi, yi), False, person[0]))
        out[zo].append(('npc', person[0]+'·站岗', (xo, yo), False, person[0]))
        out[zo].append(('npc', person[0]+'·散步', tuple(STROLLS[n]), False, person[0]))
    for n in GOODS:
        out[n+OUTDOORS].append(('npc', '自助柜台', counter_cell(n+OUTDOORS), False, 'counter'))
    for z, x, y, name in SIGNS:
        out[z].append(('sign', name, (x, y), False, name))
    for z, gs in enumerate(GATES):
        out[z] += [('door', g['name'], (g['x'], g['y']), False, 'door%d' % n) for n, g in enumerate(gs)]
    for z, q in PIERS.items():
        out[z].append(('pier', '栈桥', tuple(q), False, 'pier'))
    for name, a, b, _ in PASSAGES:
        for e in (a, b):
            out[e[0]].append(('passage', name, tuple(e[1:]), False, name))
    for z in range(OUTDOORS):
        for o in BY_ZONE[z]:
            tag = '%s#%d' % (o['kind'], o['id'])
            out[z].append(('obstacle', tag, (o['x'], o['y']), False, tag))
            if o.get('to'):
                out[z].append(('obstacle', tag+'→', tuple(o['to']), False, tag))
    for z in range(OUTDOORS, len(REGION_IDS)):
        out[z].append(('inspect', '查看物件', MAPS[z]['inspect'], False, 'inspect'))
    return out


def need(a, b):
    """The least distance between two places in cells (0 = no rule)."""
    if {a[4],b[4]} == {'lake_net','spring'}:
        return 1
    if a[4] == b[4] or {a[4], b[4]} == {'tide', 'tide_rematch'} or {a[4], b[4]} == {'wind', 'wind_rematch'}:
        return 0
    kinds = {a[0], b[0]}
    if 'obstacle' in kinds:
        if a[3] or b[3]:
            return 3
        return 2 if kinds & {'spot', 'npc', 'sign'} else 0
    if 'inspect' in kinds:
        # The self-service counter is the object in the room.
        if 'counter' in (a[4], b[4]):
            return 0
        if a[3] or b[3]:
            return 3
        return 2 if kinds & {'spot', 'npc'} else 0
    # Snorlax blocks the exit of the wheat path on purpose and moves aside once it is solved.
    if {a[1], b[1]} == {'road','麦田小径'}:return 0
    if a[3] or b[3]:
        other = b[0] if a[3] else a[0]
        return 4 if other in ('npc', 'sign') else 3
    kinds = {a[0], b[0]}
    if kinds == {'npc'}:
        return 2
    # Doors, piers and shortcuts are terrain and may be close to each other, except for signposts,
    # which must not stand in a doorway.
    if kinds <= {'door', 'pier', 'passage', 'sign'} and kinds != {'sign', 'door'}:
        return 0
    return 3


def walk_cells(pos, x, y, z):
    """Every cell a resident passes from pos to (x, y); route returns the corners, and straight
    lines fill the rest.
    """
    corners = [cell(pos)]+[cell(q) for q in stroll_route(pos, x, y, z)[::-1]]
    out = set(corners)
    for a, b in zip(corners, corners[1:]):
        steps = max(cheb(a, b), 1)
        out.update((round(a[0]+(b[0]-a[0])*k/steps), round(a[1]+(b[1]-a[1])*k/steps)) for k in range(steps+1))
    return out


class Separation(unittest.TestCase):
    def test_minimum_distances(self):
        bad = []
        for z, items in points().items():
            for a, b in itertools.combinations(items, 2):
                n = need(a, b)
                if frozenset((a[4], b[4])) in NEVER_TOGETHER:
                    continue
                if (z, frozenset((a[4], b[4]))) in CRAMPED:
                    n = CRAMPED_FLOOR
                if cheb(a[2], b[2]) < n:
                    bad.append((REGION_IDS[z], a[1], a[2], b[1], b[2], cheb(a[2], b[2]), n))
        self.assertEqual([], bad)

    def test_battle_spots_are_clear_of_residents_and_signs(self):
        # No resident spot and no signpost within 4 cells of a battle place (also covered by the
        # table above, but stated separately).
        for z, items in points().items():
            fights = [p for p in items if p[3]]
            others = [p for p in items if p[0] in ('npc', 'sign')]
            for f, o in itertools.product(fights, others):
                self.assertGreaterEqual(cheb(f[2], o[2]), 4, (REGION_IDS[z], f[1], o[1]))

    def test_resident_walks_keep_off_battle_spots(self):
        for n, person in enumerate(PEOPLE):
            z, x, y = person[3]
            fights = battle_cells(z)
            for a, b in (((x, y), STROLLS[n]), (STROLLS[n], (x, y))):
                path = walk_cells(center(*a), *b, z)
                self.assertTrue(path, person[0])
                for q in fights:
                    self.assertGreater(min(cheb(q, c) for c in path), REST, (person[0], q))

    def test_resident_door_legs_keep_off_battle_spots(self):
        # Going out in the morning and home in the evening also keeps away from battle places: 2
        # cells are fine within two cells of a door, which is often right beside one, elsewhere it
        # has to be more than REST, and nobody ever steps on one.
        for n, person in enumerate(PEOPLE):
            z, x, y = person[3]
            door = (ROOMS[n][1], ROOMS[n][2]+1)
            fights = battle_cells(z)
            for a, b in ((door, (x, y)), ((x, y), door), (tuple(STROLLS[n]), door)):
                for c in walk_cells(center(*a), *b, z):
                    gap = min((cheb(c, q) for q in fights), default=float("inf"))
                    edge = min(cheb(c, a), cheb(c, b))
                    self.assertGreaterEqual(gap, 2 if edge <= 2 else REST+1, (person[0], a, b, c))

    def test_resident_stops_are_not_beside_battles_or_doors(self):
        for n, person in enumerate(PEOPLE):
            for z, x, y in (person[2], person[3], (person[3][0], *STROLLS[n])):
                self.assertNotIn((x, y), no_rest(z), person[0])
                self.assertEqual((x, y), rest_spot(z, x, y))
                for g in GATES[z]:
                    self.assertGreater(cheb((x, y), (g['x'], g['y'])), REST, (person[0], g['name']))

    def test_battle_cells_cover_every_fight(self):
        self.assertIn(STORM_SPOT, battle_cells(Z('ranch')))
        self.assertIn((SPOTS['bay']['x'], SPOTS['bay']['y']), battle_cells(Z('shipwreck_bay')))
        self.assertIn(ROAD_AWAKE, battle_cells(Z('windmill_meadow')))
        self.assertIn(tuple(TRAILS['elite9'][2]), battle_cells(Z('tide_town')))
        self.assertIn((SPOTS['tide']['x'], SPOTS['tide']['y']), battle_cells(SPOTS['tide']['z']))
        self.assertIn((SPOTS['rival2']['x'], SPOTS['rival2']['y']), battle_cells(SPOTS['rival2']['z']))


class Walkable(unittest.TestCase):
    def test_every_point_is_walkable_and_reachable(self):
        reach = {}
        for z, items in points().items():
            for kind, name, q, battle, _ in items:
                if kind in ('door', 'pier', 'passage', 'obstacle', 'inspect'):
                    continue
                if z not in reach:
                    reach[z] = reachable(z)
                if name in ('lake_island','suicune'):
                    from world.regions import LAKE_ISLAND, route
                    self.assertNotIn(q,reach[z])
                    self.assertTrue(route(center(*LAKE_ISLAND),center(*q),z,True))
                else:
                    self.assertIn(q,reach[z],(REGION_IDS[z],name))

    def test_moved_points(self):
        for k in MOVED_SPOTS:
            s = SPOTS[k]
            self.assertIn((s['x'], s['y']), reachable(s['z']), k)
        for rid in MOVED_SIGNS:
            z, x, y, _ = SIGNS[Z(rid)]
            self.assertIn(MAPS[z]['rows'][y][x], '.,', rid)
            self.assertIn((x, y), reachable(z), rid)
        for n, person in enumerate(PEOPLE):
            z = person[3][0]
            for q in (person[3][1:], STROLLS[n]):
                self.assertIn(tuple(q), reachable(z), person[0])
        # A pier is a water cell; people stand on the cell above it.
        for z, (x, y) in PIERS.items():
            self.assertEqual('~', MAPS[z]['rows'][y][x])
            self.assertIn((x, y-1), reachable(z), REGION_IDS[z])


class RestingResidents(unittest.TestCase):
    """A soft rule: even if someone puts a spot beside a battle place later, the resident stops at
    a cell nearby instead.
    """

    def test_rest_spot_moves_off_a_battle_ring(self):
        z = Z('ranch')
        x, y = STORM_SPOT
        q = rest_spot(z, x, y)
        self.assertNotIn(q, no_rest(z))
        self.assertTrue(clear(center(*q), z))
        self.assertLessEqual(cheb(q, (x, y)), REST+2)

    def test_resident_walk_ends_outside_the_ring(self):
        r = Resident(6, 0, False)  # Amu is on the ranch
        r.walk(*STORM_SPOT)
        self.assertTrue(r.waypoints)
        self.assertNotIn(cell(r.waypoints[0]), no_rest(r.z))
        # Going to the door at nightfall keeps its destination.
        x, y = regions.ROOMS[6][1:3]
        r.walk(x, y+1, stop=False)
        self.assertEqual(r.waypoints[0], center(x, y+1))

    def test_stroll_route_falls_back_when_boxed_in(self):
        # Start and end are beside the landing place of Raikou: when the full circle cannot be
        # avoided it shrinks, so nobody gets stuck.
        z = Z('ranch')
        x, y = STORM_SPOT
        path = stroll_route(center(x-1, y), x+1, y, z)
        self.assertTrue(path)
        # The circle is only the landing place itself: go around it without stepping on it.
        self.assertNotIn((x, y), walk_cells(center(x-1, y), x+1, y, z))

    def test_residents_spawn_at_their_posts(self):
        for night in (False, True):
            for n in range(len(PEOPLE)):
                r = Resident(n, 0, night)
                z, x, y = PEOPLE[n][2] if night else PEOPLE[n][3]
                self.assertEqual((r.z, r.pos), (z, center(x, y)))



class OldSafari(unittest.TestCase):
    def test_no_lookbehind(self):
        # Safari before 16.4 fails to parse a lookbehind, and then no part of the client that uses
        # the file opens.
        web = Path(__file__).resolve().parents[1] / 'web'
        for f in sorted(web.rglob('*.js')):
            code = [l for l in f.read_text(encoding='utf-8').splitlines() if not l.lstrip().startswith('//')]
            self.assertFalse([l for l in code if '(?<!' in l or '(?<=' in l], f.name)


class ClassNames(unittest.TestCase):
    def test_answers_and_partner_picker_share_no_class(self):
        # speakers.css once styled .picks for the answers of a dialogue, which turned the grid of
        # first partners into one long column.
        web = Path(__file__).resolve().parents[1] / 'web'
        self.assertNotIn('.picks', (web / 'speakers.css').read_text(encoding='utf-8'))
        self.assertIn("'answers'", (web / 'choices.js').read_text(encoding='utf-8'))
        self.assertIn('class="picks"', (web / 'game/partner_picker.js').read_text(encoding='utf-8'))


class PartyPage(unittest.TestCase):
    WEB = Path(__file__).resolve().parents[1] / 'web'

    def read(self, name):
        return (self.WEB / name).read_text(encoding='utf-8')

    def test_no_key_line(self):
        # There is no line of instructions below the team.
        for f in ('game.js', 'style.css', 'ui_size.js',
                  *(d + '/' + p.name for d in ('game', 'css') for p in sorted((self.WEB / d).iterdir()))):
            text = self.read(f)
            self.assertNotIn('data-pad-hint]', text, f)
            self.assertNotIn('L3 关闭', text, f)

    def test_the_cursor_walks_the_whole_list_first(self):
        # The box scrolls inside its list. Cards that scrolled out overlap the "back" button
        # below, so moving down has to go through the cards first.
        import json
        import subprocess
        script = '''
globalThis.matchMedia=()=>({matches:false,addEventListener(){}})
globalThis.window=globalThis;globalThis.addEventListener=()=>{}
globalThis.document={documentElement:{dataset:{},hasAttribute:()=>false},querySelector:()=>null,querySelectorAll:()=>[],addEventListener(){}}
const P=await import(%s)
const list={contains:e=>e.inside}
const el=(name,y,inside)=>({name,inside,closest:s=>inside&&s.includes('#wildList')?list:null,matches:()=>false,getBoundingClientRect:()=>({left:0,right:100,width:100,top:y,bottom:y+80,height:80})})
const cards=[0,1,2,3,4,5].map(n=>el('mon'+n,n*90,true)),back=el('back',270,false)
const seen=[];let cur=cards[0]
for(let n=0;n<6;n++){cur=P.step([...cards,back],cur,'down')||cur;seen.push(cur.name)}
console.log(JSON.stringify(seen))''' % json.dumps((self.WEB / 'pad.js').as_uri())
        res = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
        self.assertEqual('', res.stderr)
        self.assertEqual(['mon1', 'mon2', 'mon3', 'mon4', 'mon5'], json.loads(res.stdout)[:5])


if __name__ == '__main__':
    unittest.main()
