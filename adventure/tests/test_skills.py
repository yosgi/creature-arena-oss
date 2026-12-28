"""Field skills: who can use them, collisions, regrowing, shared boulders, checks, saves, and
obstacles that never block the main story.
"""
import tempfile
import unittest
from collections import deque
from pathlib import Path
from unittest import mock

from activities.life import PASSAGES, PEOPLE, PIERS
from activities.skills import BY_ZONE, DAY, OBSTACLES, REACH, SKILLS, able, qualified
from battle.encounter import member
from field.trails import TRAILS
from field.wild import Field
from rooms import saves
from rooms.room import Room
from stories.lake_folk import FENCE
from stories.valley import VALLEY
from world.places import SPOTS
from world.regions import (
    GATES, HOME, MAPS, OUTDOORS, SITES, Z, cell, center, clear, neighbours, route,
)


def everything(z):
    """The worst case: every obstacle is there, and boulders block both their first place and the
    one they are pushed to.
    """
    out = set()
    for o in BY_ZONE[z]:
        out.add((o['x'], o['y']))
        if 'to' in o:
            out.add(tuple(o['to']))
    return out


def reach(z, blocked, start=None):
    start = start or cell(HOME)
    seen = {start}
    todo = deque(seen)
    while todo:
        for q in neighbours(*todo.popleft()):
            if q not in seen and clear(center(*q), z, blocked):
                seen.add(q)
                todo.append(q)
    return seen


def steps(z, a, b, blocked):
    d = {a: 0}
    todo = deque([a])
    while todo:
        q = todo.popleft()
        if q == b:
            return d[q]
        for n in neighbours(*q):
            if n not in d and clear(center(*n), z, blocked):
                d[n] = d[q]+1
                todo.append(n)
    return 10**6


def needed(z):
    """Every cell the story, routes and tests depend on in region z."""
    out = {}
    for n, g in enumerate(GATES[z]):
        out['gate %s %s' % (n, g['name'])] = (g['x'], g['y'])
    for src in GATES:
        for g in src:
            if g['to'] == z:
                out['landing ' + g['name']] = tuple(g['landing'])
    for k, s in SPOTS.items():
        if s['z'] == z:
            out['spot ' + k] = (s['x'], s['y'])
    for k, pts in TRAILS.items():
        if SPOTS[k]['z'] == z:
            for n, q in enumerate(pts):
                out['trail %s %d' % (k, n)] = tuple(q)
    if z in PIERS:
        x, y = PIERS[z]
        out['pier'] = (x, y-1)
    for name, a, b, _ in PASSAGES:
        for r, x, y in (a, b):
            if r == z:
                out['passage ' + name] = next(q for q in neighbours(x, y) if clear(center(*q), z))
    for person in PEOPLE:
        r, x, y = person[3]
        if r == z:
            out['resident ' + person[0]] = (x, y)
    return out


class Layout(unittest.TestCase):
    def test_count_and_spread(self):
        self.assertGreaterEqual(len(OBSTACLES), 18)
        # About 20 places in the 12 home zones, and 1 or 2 in each zone of chapters one and two.
        self.assertLessEqual(len(OBSTACLES), 2*OUTDOORS)
        for z in range(OUTDOORS):
            self.assertTrue(1 <= len(BY_ZONE[z]) <= 3, z)
        self.assertEqual({'cut', 'smash', 'strength'}, {o['kind'] for o in OBSTACLES})
        self.assertEqual({'shortcut', 'cache', 'habitat'}, {o['purpose'] for o in OBSTACLES})

    def test_obstacles_sit_on_open_ground_off_the_road(self):
        for o in OBSTACLES:
            rows = MAPS[o['z']]['rows']
            for x, y in [(o['x'], o['y'])] + ([tuple(o['to'])] if 'to' in o else []):
                self.assertIn(rows[y][x], '.,', o)
            self.assertFalse(any(cell(s) == (o['x'], o['y']) for s in SITES[o['z']]), o)

    def test_nothing_needed_is_blocked(self):
        """From town every exit, door, place and trail of every zone can be reached with all
        obstacles in place.
        """
        for z in range(OUTDOORS):
            walls = everything(z)
            base = reach(z, ())
            now = reach(z, walls)
            for name, q in needed(z).items():
                if z == Z('starfall_lake') and name in ('spot lake_island', 'spot suicune'):
                    from world.regions import LAKE_ISLAND
                    self.assertNotIn(q, base)
                    self.assertIn(q, reach(z, walls, LAKE_ISLAND))
                    continue
                self.assertIn(q, base, (z, name))
                self.assertIn(q, now, (z, name, 'blocked by an obstacle'))
                # Check it once more with the real path finding.
                if q != cell(HOME):
                    self.assertTrue(route(HOME, center(*q), z, travel=True, blocked=walls),
                                    (z, name))
            # Obstacles only close the small corner behind them, and no road is among the closed
            # cells.
            rows = MAPS[z]['rows']
            lost = base - now - walls
            self.assertFalse({q for q in lost if rows[q[1]][q[0]] in '=+'}, z)
            self.assertLess(len(lost), 40, z)

    def test_town_reaches_every_zone(self):
        """Across zones: every exit and landing place is connected, and all 12 home zones can be
        walked to from town.
        """
        connected, todo = {9}, deque([9])
        while todo:
            z = todo.popleft()
            inside = reach(z, everything(z)) if z < OUTDOORS else None
            for g in GATES[z]:
                if g['to'] >= OUTDOORS or g['to'] in connected:
                    continue
                self.assertIn((g['x'], g['y']), inside)
                self.assertIn(tuple(g['landing']), reach(g['to'], everything(g['to'])))
                connected.add(g['to'])
                todo.append(g['to'])
        self.assertEqual(set(range(OUTDOORS)), connected)

    def test_purposes_match_the_map(self):
        for o in OBSTACLES:
            z = o['z']
            walls = everything(z) | {(o['x'], o['y'])}
            if o['purpose'] in ('cache', 'habitat'):
                # Corners and habitats can only be entered through the cell of the obstacle.
                self.assertNotIn(tuple(o['inside']), reach(z, walls), o)
                self.assertIn(tuple(o['inside']), reach(z, walls - {(o['x'], o['y'])}), o)
            else:
                # Shortcuts: without the obstacle the way between its two sides is at least ten
                # steps shorter.
                around = [q for q in neighbours(o['x'], o['y']) if clear(center(*q), z)]
                far = max(steps(z, a, b, walls) for a in around for b in around if a != b)
                self.assertGreaterEqual(far, 14, o)


class Rules(unittest.TestCase):
    def setUp(self):
        self.f = Field([dict(partner=0), dict(partner=1)], False, seed=3)  # Charmander, Squirtle
        self.f.grace = [1e9, 1e9]

    def stand(self, i, o):
        """Put player i on the open side, right beside the obstacle."""
        f, p = self.f, self.f.players[i]
        z = o['z']
        p['region'] = z
        outside = reach(z, f.walls(i, z))
        x, y = f.boulder(o)
        q = next(q for q in neighbours(x, y) if q in outside)
        p['pos'] = center(*q)
        return q

    def first(self, kind, purpose=None):
        return next(o for o in OBSTACLES if o['kind'] == kind
                    and (purpose is None or o['purpose'] == purpose))

    def test_nobody_is_sent_through_a_hedge(self):
        """The nearest cell beside the bush was one behind the next row: the walk never began."""
        f, asked = self.f, 0
        for o in OBSTACLES:
            p, z = f.players[0], o['z']
            p['region'] = z
            x, y = f.boulder(o)
            walls = f.walls(0, z)
            for a in range(x-2, x+3):
                for b in range(y-2, y+3):
                    if not clear(center(a, b), z, walls):
                        continue
                    p['pos'], f.notices[0] = center(a, b), None
                    found = f.skill_target(0, o['id'])
                    if found:
                        self.assertTrue(route(p['pos'], found[0], z, True, walls), (o['id'], a, b))
                    else:
                        asked += 1
                        self.assertIn('够不着', f.notices[0][1])
        self.assertTrue(asked)

    def test_eligibility(self):
        self.assertTrue(able('charmander', 'cut'))  # claws
        self.assertTrue(able('bulbasaur', 'cut'))  # grass
        self.assertTrue(able('caterpie', 'cut'))  # bug
        self.assertFalse(able('squirtle', 'cut'))
        for form in ('machop', 'geodude', 'larvitar', 'marshtomp'):
            self.assertTrue(able(form, 'smash'), form)
        self.assertFalse(able('pichu', 'smash'))
        self.assertTrue(able('machop', 'strength'))  # fighting
        self.assertTrue(able('snorlax', 'strength'))  # heavy
        self.assertFalse(able('geodude', 'strength'))
        self.assertFalse(able('pichu', 'strength'))
        for rule in SKILLS.values():
            self.assertTrue(rule['move'] and rule['hint'] and rule['tip'])
        book = [member('squirtle', 3, 9), member('pichu', 3, 9), member('machop', 3, 9),
                member('geodude', 3, 9)]
        self.assertEqual('machop', qualified(book, [0, 1, 2, 3], 'smash'))
        self.assertEqual('geodude', qualified(book, [0, 3, 2], 'smash'))
        self.assertIsNone(qualified(book, [0, 1], 'smash'))
        self.assertIsNone(qualified(book, [], 'cut'))

    def test_collision_before_and_after_cut(self):
        f = self.f
        o = self.first('cut', 'cache')
        z, spot = o['z'], (o['x'], o['y'])
        self.stand(0, o)
        self.assertIn(spot, f.walls(0, z))
        self.assertFalse(clear(center(*spot), z, f.walls(0, z)))
        self.assertNotIn(tuple(o['inside']), reach(z, f.walls(0, z), cell(f.players[0]['pos'])))
        # Choosing a spot inside the corner does not lead there.
        f.act(0, 'move', center(*o['inside']))
        for _ in range(60):
            f.tick(.075)
            self.assertNotIn(cell(f.players[0]['pos']), (spot, tuple(o['inside'])))
        # Pushing with the stick does not get in either.
        for _ in range(30):
            dx, dy = spot[0]*24+12-f.players[0]['pos'][0], spot[1]*24+12-f.players[0]['pos'][1]
            n = max(1, abs(dx)+abs(dy))
            f.act(0, 'axis', [dx/n, dy/n])
            f.tick(.075)
        self.assertNotEqual(spot, cell(f.players[0]['pos']))
        self.stand(0, o)
        view = f.view(0)['obstacles']
        self.assertEqual('小火龙', next(v for v in view if v['id'] == o['id'])['who'])
        f.act(0, 'skill', o['id'])
        self.assertIn(o['id'], f.cleared)
        self.assertIn('居合斩', f.notices[0][1])
        self.assertNotIn(spot, f.walls(0, z))
        # The tree is gone for the friend as well.
        self.assertNotIn(spot, f.walls(1, z))
        self.assertTrue(f.skill_events[0])
        # Walk in and pick up the item of the corner.
        before = (f.life.coins[0], dict(f.life.bags[0]))
        f.act(0, 'move', center(*o['inside']))
        self.assertTrue(f.paths[0])
        for _ in range(200):
            f.tick(.075)
            if o['id'] in f.caches:
                break
        self.assertIn(o['id'], f.caches)
        self.assertNotEqual(before, (f.life.coins[0], f.life.bags[0]))
        self.assertIn('找到了', f.notices[0][1])

    def test_interact_walks_up_then_uses(self):
        f = self.f
        o = self.first('cut')
        q = self.stand(0, o)
        # Choosing an obstacle from a few cells away walks there first and cuts it on arrival.
        outside = reach(o['z'], f.walls(0, o['z']))
        far = next(c for c in sorted(outside, key=lambda c: abs(c[0]-q[0])+abs(c[1]-q[1]))
                   if abs(c[0]-q[0])+abs(c[1]-q[1]) >= 4)
        f.players[0]['pos'] = center(*far)
        f.act(0, 'interact', {'skill': o['id']})
        self.assertTrue(f.walk_to[0])
        for _ in range(300):
            f.tick(.075)
            if not f.walk_to[0]:
                break
        self.assertIn(o['id'], f.cleared)

    def test_regrowth(self):
        f = self.f
        o = self.first('cut')
        self.stand(0, o)
        f.act(0, 'skill', o['id'])
        self.assertIn(o['id'], f.cleared)
        f.now += DAY+1
        f.tick_skills()
        # While someone is in the zone it does not grow back, so nobody is locked into the corner.
        self.assertIn(o['id'], f.cleared)
        f.players[0]['region'] = (o['z']+1) % OUTDOORS
        f.tick_skills()
        self.assertNotIn(o['id'], f.cleared)
        self.assertIn((o['x'], o['y']), f.walls(0, o['z']))

    def test_reward_under_the_meadow_boulder(self):
        """The boulder in the windmill meadow: the item is not visible before pushing. Afterwards
        whoever steps on it takes it once, and the friend receives the same.
        """
        f = self.f
        o = next(o for o in OBSTACLES if o['z'] == Z('windmill_meadow') and o['kind'] == 'strength')
        item, qty = o['reward']
        self.assertEqual((o['x'], o['y']), tuple(o['inside']))
        shown = lambda i: next(v for v in f.view(i)['obstacles'] if v['id'] == o['id'])['cache']
        f.add_mon(0, member('machop', 4, o['z']))
        self.stand(0, o)
        f.players[0]['pos'] = center(o['x']-1, o['y'])  # push east while standing in the west
        self.assertIsNone(shown(0))
        f.act(0, 'skill', o['id'])
        self.assertIn('下面好像压着什么东西', f.notices[0][1])
        f.players[1]['region'] = o['z']
        self.assertEqual([o['inside']]*2, [shown(0), shown(1)])
        before = [f.life.bags[i].get(item, 0) for i in (0, 1)]
        f.players[1]['pos'] = center(*o['inside'])
        for _ in range(2):
            f.tick_skills()
            self.assertEqual([n+qty for n in before], [bag[item] for bag in f.life.bags])
            self.assertEqual([None, None], [shown(0), shown(1)])
        self.assertIn('在石碾下面找到了', f.notices[1][1])
        self.assertIn('也分给你', f.notices[0][1])

    def test_overflow_becomes_coins_instead_of_vanishing(self):
        f = self.f
        bag, coins = f.life.bags[0], f.life.coins
        for have, qty, left, paid in ((8, 10, 15, 15), (15, 10, 15, 50), (15, 1, 15, 10),
                                      (5, 10, 15, 0)):
            bag['ball_crown'], coins[0] = have, 0
            text = f.stow(0, 'ball_crown', qty)
            self.assertEqual((left, paid), (bag['ball_crown'], coins[0]), (have, qty))
            self.assertEqual(paid > 0, '金币' in text)

    def test_town_corner_holds_ten_crown_balls(self):
        """The ring of trees in the top right corner of Tide town: the balls are visible before
        cutting. Whoever walks in gets 10 gold balls, and so does the friend, once.
        """
        f = self.f
        o = next(o for o in OBSTACLES if o['z'] == Z('tide_town'))
        self.assertEqual(['ball_crown', 10], o['reward'])
        for i in (0, 1):
            f.players[i]['region'] = o['z']
            view = next(v for v in f.view(i)['obstacles'] if v['id'] == o['id'])
            self.assertEqual(('ball_crown', o['inside'], False),
                             (view['ball'], view['cache'], view['open']))
        f.players[0]['pos'] = center(*o['inside'])
        f.tick_skills()
        f.tick_skills()
        for i in (0, 1):
            self.assertEqual(10, f.life.bags[i]['ball_crown'])
            self.assertIn('金冠球 ×10', f.notices[i][1])

    def test_shared_boulder(self):
        f = self.f
        o = self.first('strength')
        f.add_mon(0, member('machop', 4, o['z']))
        self.stand(0, o)
        f.players[1]['region'] = 9
        f.act(0, 'skill', o['id'])
        self.assertEqual(tuple(o['to']), f.pushed[o['id']])
        for i in (0, 1):
            walls = f.walls(i, o['z'])
            self.assertNotIn((o['x'], o['y']), walls)
            self.assertIn(tuple(o['to']), walls)
        self.assertIn('好友推开了', f.notices[1][1])
        self.assertIn('怪力', f.notices[0][1])
        # Permanent: it never goes back.
        f.players[0]['region'] = 9
        f.now += 10*DAY
        f.tick_skills()
        self.assertIn(o['id'], f.pushed)
        # "Push" walks to the other side of the boulder and never stands on the cell it moves to.
        g = Field([dict(partner=0), dict(partner=1)], False, seed=3)
        g.grace = [1e9, 1e9]
        g.add_mon(0, member('machop', 4, o['z']))
        self.f, keep = g, f
        self.stand(0, o)
        g.act(0, 'interact', {'skill': o['id']})
        for _ in range(200):
            g.tick(.075)
            if not g.walk_to[0]:
                break
        self.assertIn(o['id'], g.pushed)
        self.f = f = keep
        # After pushing there is no prompt any more.
        f.players[1]['region'] = o['z']
        self.assertTrue(next(v for v in f.view(1)['obstacles'] if v['id'] == o['id'])['open'])

    def test_every_obstacle_can_be_cleared_by_walking_up(self):
        for o in OBSTACLES:
            f = self.f = Field([dict(partner=0), dict(partner=1)], False, seed=3)
            f.grace = [1e9, 1e9]
            # entering the village in the red rock valley opens a talk first
            f.seen[0]['valley_enter'] = 1
            f.add_mon(0, member('machop', 4, o['z']))
            f.party[0] = [1, 0] if o['kind'] != 'cut' else [0, 1]
            self.stand(0, o)
            f.act(0, 'interact', {'skill': o['id']})
            for _ in range(200):
                f.tick(.075)
                if not f.walk_to[0]:
                    break
            self.assertTrue(f.is_open(o), o)
            self.assertNotIn((o['x'], o['y']), f.walls(0, o['z']), o)

    def test_rejections(self):
        f = self.f
        o = self.first('cut')
        # Squirtle cannot cut trees: only a hint, noted once in the journal.
        self.stand(1, o)
        f.act(1, 'skill', o['id'])
        self.assertNotIn(o['id'], f.cleared)
        self.assertEqual(SKILLS['cut']['hint'], f.notices[1][1])
        self.assertEqual('', next(v for v in f.view(1)['obstacles'] if v['id'] == o['id'])['who'])
        f.act(1, 'skill', o['id'])
        self.assertEqual(1, sum(SKILLS['cut']['tip'] in line for line in f.log[1]))
        # Too far away, even for a Charmander that could do it.
        q = self.stand(0, o)
        f.players[0]['pos'] = [f.players[0]['pos'][0]+(q[0]-o['x'])*REACH,
                               f.players[0]['pos'][1]+(q[1]-o['y'])*REACH]
        f.act(0, 'skill', o['id'])
        self.assertNotIn(o['id'], f.cleared)
        # Another zone, an unknown number or the wrong type: ignored.
        self.stand(0, o)
        f.players[0]['region'] = (o['z']+1) % OUTDOORS
        f.act(0, 'skill', o['id'])
        # Obstacle ids may have gaps (ranges per chapter), so an unknown number is one above the
        # largest id and not len(OBSTACLES).
        for bad in (-1, max(o['id'] for o in OBSTACLES) + 1, 10**6, True, '0', 1.0, None, [0],
                    {'x': 1}):
            f.act(0, 'skill', bad)
            f.act(0, 'interact', {'skill': bad})
        self.assertFalse(f.cleared)
        # Charmander can do neither rock smash nor strength.
        for kind in ('smash', 'strength'):
            r = self.first(kind)
            self.stand(0, r)
            f.act(0, 'skill', r['id'])
            self.assertEqual(SKILLS[kind]['hint'], f.notices[0][1])
        self.assertFalse(f.pushed)

    def test_wild_cannot_cross(self):
        f = self.f
        o = self.first('smash')
        f.add_mon(0, member('geodude', 4, o['z']))
        self.stand(0, o)
        f.act(0, 'skill', o['id'])
        self.assertIn(o['id'], f.cleared)
        self.assertIn((o['x'], o['y']), f.wild_walls(o['z']))

    def test_habitat_calls_a_rare_partner_once_a_day(self):
        f = self.f
        o = self.first('smash', 'habitat')
        f.add_mon(0, member('machop', 4, o['z']))
        self.stand(0, o)
        count = len(f.local[o['z']])
        f.act(0, 'skill', o['id'])
        self.assertEqual(count+1, len(f.local[o['z']]))
        m = f.wild[f.serial]
        self.assertEqual(center(*o['inside']), m['home'])
        self.assertGreaterEqual(m['rank'], 4)
        f.cleared.clear()
        f.act(0, 'skill', o['id'])
        self.assertEqual(count+1, len(f.local[o['z']]))

    def test_habitat_works_again_after_the_rare_one_leaves(self):
        # Once the rare partner was caught and an ordinary one took its place, the habitat never
        # called a rare one again.
        f = self.f
        o = self.first('smash', 'habitat')
        f.add_mon(0, member('machop', 4, o['z']))
        self.stand(0, o)
        f.act(0, 'skill', o['id'])
        m = f.wild[f.serial]
        self.assertEqual(m['habitat'], o['id'])
        f.take(m)
        f.remove(0, m, True)
        self.assertFalse(any(q[2] == m['home'] for q in f.respawn))
        f.now += DAY + 1
        f.cleared.clear()
        f.act(0, 'skill', o['id'])
        self.assertTrue(any(q.get('habitat') == o['id'] for q in f.wild.values()))

    def test_corner_items_are_one_time(self):
        f = self.f
        o = next(o for o in OBSTACLES if 'reward' in o)
        f.caches[o['id']] = f.now
        f.now += DAY * 3
        f.tick_skills()
        self.assertIn(o['id'], f.caches)

    def test_boulder_not_pushed_onto_a_wild_partner(self):
        f = self.f
        o = self.first('strength', 'shortcut')
        f.add_mon(0, member('machop', 4, o['z']))
        self.stand(0, o)
        m = next(iter(f.local[o['z']].values()))
        m['pos'] = list(center(*o['to']))
        f.act(0, 'skill', o['id'])
        self.assertNotIn(o['id'], f.pushed)

    def test_old_save_player_on_obstacle_is_moved(self):
        f = self.f
        o = self.first('cut', 'habitat')
        f.players[0].update(region=o['z'], pos=list(center(o['x'], o['y'])))
        f.unstick()
        self.assertNotIn(tuple(cell(f.players[0]['pos'])), f.walls(0, o['z']))
        f.players[0]['pos'] = list(center(*o['inside']))
        f.unstick()
        self.assertNotEqual(cell(f.players[0]['pos']), tuple(o['inside']))

    def test_solo_companion_shares_the_path(self):
        f = Field([dict(partner=0), dict(partner=1)], True, seed=3)
        o = next(o for o in OBSTACLES if o['kind'] == 'cut')
        f.players[0].update(region=o['z'])
        self.f = f
        self.stand(0, o)
        f.act(0, 'skill', o['id'])
        self.assertNotIn((o['x'], o['y']), f.walls(1, o['z']))

    def test_errors_never_escape(self):
        f = self.f
        f.cleared = None  # a broken state must not bring the room down either
        with self.assertLogs(level='ERROR'):
            f.tick_skills()
            f.use_skill(0, 0)
            self.assertEqual([], f.skills_view(0)['obstacles'])


class Saves(unittest.TestCase):
    def room(self, folder):
        r = Room()
        r.path = Path(folder)/'save.gz'
        r.tokens = ['Alice', 'Bob']
        g = r.game
        for i in (0, 1):
            g.act(i, dict(rev=g.revision, action='ok', value=dict(name='小'+str(i), look=i)))
        for i in (0, 1):
            g.choose(i, [i])
        return r

    def test_save_and_restore(self):
        with tempfile.TemporaryDirectory() as folder:
            r = self.room(folder)
            f = r.game.field
            boulder = next(o for o in OBSTACLES if o['kind'] == 'strength')
            f.cleared[0] = f.now
            f.cleared[5] = f.now-3
            f.pushed[boulder['id']] = tuple(boulder['to'])
            f.caches[6] = f.now
            f.habitats[2] = f.now
            r.save()
            restored = Room()
            restored.path = r.path
            self.assertTrue(saves.restore(restored, 'Alice'))
            ff = restored.game.field
            self.assertEqual(f.cleared, ff.cleared)
            self.assertEqual(f.pushed, ff.pushed)
            self.assertEqual(f.caches, ff.caches)
            self.assertEqual(f.habitats, ff.habitats)
            self.assertIn(tuple(boulder['to']), ff.walls(1, boulder['z']))
            ff.tick(.075)
            restored.game.view(0)

    def test_a_boulder_pushed_on_an_older_map_lies_where_the_map_has_it_now(self):
        """The boulder of the ranch was pushed to (46, 45) before the map was drawn again."""
        o = next(o for o in OBSTACLES if o['id'] == 12)
        f = Field([dict(partner=0), dict(partner=1)], False, seed=3)
        state = f.skill_state()
        state['pushed'] = [[12, [46, 45]]]
        f.load_skills(state)
        walls = f.walls(0, o['z'])
        self.assertNotIn((46, 45), walls)
        self.assertNotIn((o['x'], o['y']), walls)  # the way they opened stays open
        self.assertIn(tuple(o['to']), walls)

    def test_old_save_without_skills_loads(self):
        with tempfile.TemporaryDirectory() as folder:
            r = self.room(folder)
            r.game.field.cleared[0] = 1
            snapshot = saves.snapshot

            def old(room):
                v = snapshot(room)
                del v['skills']
                # this fixture is a save from before the new stories opened
                v.pop('tideStory', None)
                return v
            saves.snapshot = old
            try:
                r.save()
            finally:
                saves.snapshot = snapshot
            restored = Room()
            restored.path = r.path
            self.assertTrue(saves.restore(restored, 'Alice'))
            ff = restored.game.field
            self.assertEqual({}, ff.cleared)
            self.assertEqual({}, ff.pushed)
            for z in sorted(set(range(OUTDOORS))-ff.roadworks):
                # The fence across a road that is not built yet (regions.fence).
                works = {at for g in GATES[z] if g['kind'] == 'gate' and ff.under_works(z, g['to']) for at in g['fence']}
                village = ff.valley_walls() if z == VALLEY else set()
                fence = {FENCE} if z == Z('starfall_lake') else set()  # between the brothers' gardens
                # The broken bridge and the low gate of the sheep pen on the north mountain also
                # block the way (stories/north.py), separately from obstacles; so do people who stand there.
                self.assertEqual(len(BY_ZONE[z]),
                                 len(ff.walls(0, z)-works-village-fence-ff.bay_walls(z)-set(ff.north_walls(z))
                                     -ff.people_cells(z)))
            ff.tick(.075)

    def test_old_saves_that_differ_are_joined(self):
        """A tree one player had cut is cut for both, and an item only one had taken is handed to
        the other, once.
        """
        reward = next(o for o in OBSTACLES if 'reward' in o and o['reward'][0] == 'ball_crown')
        saved = dict(cleared=[[[0, 5]], [[0, 9], [1, 3]]], caches=[[], [[reward['id'], 1]]])
        f = Field([dict(partner=0), dict(partner=1)], False, seed=3)
        for _ in range(2):
            f.load_skills(saved)
            self.assertEqual({0: 9, 1: 3}, f.cleared)
            self.assertEqual(reward['reward'][1], f.life.bags[0].get('ball_crown', 0))
            self.assertFalse(f.life.bags[1].get('ball_crown'))
            saved = f.skill_state()
        solo = Field([dict(partner=0), dict(partner=1)], True, seed=3)
        solo.load_skills(dict(cleared=[[], [[1, 3]]]))
        self.assertEqual({}, solo.cleared)

    def test_bad_skill_data_is_ignored(self):
        f = Field([dict(partner=0), dict(partner=1)], False, seed=3)
        f.load_skills(dict(cleared=[[[999, 1], [0, 2]]], pushed=[[0, [1, 1]], [999, [1, 1]]],
                           habitats=[[-5, 1]]))
        self.assertEqual({0: 2}, f.cleared)
        self.assertEqual({}, f.pushed)  # number 0 is not a boulder
        self.assertEqual({}, f.habitats)


class OwnThing(unittest.TestCase):
    def test_a_map_names_what_is_pushed(self):
        o = next(o for o in OBSTACLES if o['kind'] == 'strength' and 'reward' in o)
        for thing, words in ((None, '大石头'), ('石碾', '石碾')):
            with self.subTest(thing):
                f = Field([dict(partner=0), dict(partner=1)], False, seed=3)
                f.books[0][0].update(member('snorlax', 9, 0), form='snorlax')
                f.wild.clear()
                x, y = f.boulder(o)
                spot = next(q for q in neighbours(x, y) if q != tuple(o['to']) and clear(center(*q), o['z']))
                f.players[0].update(region=o['z'], pos=list(center(*spot)))
                f.players[1].update(region=o['z'], pos=list(center(*o['to'])))
                with mock.patch.dict(o):
                    o.pop('thing', None)
                    if thing:
                        o['thing'] = thing
                    f._use_skill(0, o['id'])
                    self.assertIn('石头那边' if not thing else '石碾那边', f.notices[0][1])
                    f.players[1].update(pos=list(center(4, 4)))
                    f._use_skill(0, o['id'])
                    self.assertIn(o['id'], f.pushed)
                    for text in (f.notices[0][1], f.notices[1][1], f.log[0][-1]):
                        self.assertIn(words, str(text))
                    f.players[0].update(pos=list(center(*o['inside'])))
                    f._tick_skills()
                    self.assertIn(words+'下面', str(f.notices[0][1])+str(f.log[0][-1]))


if __name__ == '__main__':
    unittest.main()


class SignsAndObstacles(unittest.TestCase):
    def test_no_obstacle_near_a_signpost(self):
        # Obstacles, including the place a boulder is pushed to, may not be within 2 cells of a
        # signpost.
        from world.regions import SIGNS
        from activities.skills import BY_ZONE
        for z, x, y, _ in SIGNS:
            for o in BY_ZONE[z]:
                cells = [(o['x'], o['y'])]+([tuple(o['to'])] if o.get('to') else [])
                for cx, cy in cells:
                    self.assertGreater(max(abs(cx-x), abs(cy-y)), 2, (z, o))
