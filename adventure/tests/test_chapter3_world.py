"""The world of chapter three: four zones west of home, two gyms in any order, three choices for
the partner that refuses to fight, the second rival battle, the stele that changes the weather,
when Elderheart appears, saves and broken data, entry points that never raise, and texts that
do not give away what happened ten years ago.
"""
import gzip
import json
import math
import tempfile
import unittest
from collections import deque
from pathlib import Path
from unittest.mock import patch

from activities.skills import BY_ZONE
from battle.trials import Trial
from field.catalog import WORLD
from rooms import saves
from rooms.room import Room
from stories import chapter3, elites
from stories.chapter3 import CHOICES, GOALS, GYMS, STORY, fresh_state
from world import places
from world.regions import (
    FURNITURE, GATES, MAPS, NAMES, OUTDOORS, ROOMS, ROOM_TABLE, SITES, Z, ZONES, center, clear,
    route, zone_grid,
)

from test_chapter1_world import (
    Helpers, cleared_gym_staff, field, setUpModule, tearDownModule, worst,
)

ROOT = Path(__file__).resolve().parents[2]
ZONE_IDS = ('deepwood', 'elder_heart', 'wind_stones', 'sand_halls')
DEEP, ELDER, STONES, HALLS = (Z(z) for z in ZONE_IDS)
NEW = (DEEP, ELDER, STONES, HALLS)
ROOM_IDS = ('room.sandstone_gym', 'room.deepwood_gym')
CH1 = {Z(z) for z in ('maple_wood', 'orchard_slope', 'maple_bridge')}
CH3_KEYS = {k for k, s in places.SPOTS.items()
            if (s['z'] if s['z'] < OUTDOORS else ROOMS[s['z'] - OUTDOORS][0]) in NEW}
FORBIDDEN = ('白川', '实验', '十年')


def win(f, i, *keys):
    for k in keys:
        f.seen[i][k] = '胜利'


class Layout(unittest.TestCase):
    def test_ids_shape_and_rooms(self):
        self.assertEqual(['常青深林', '古树之心', '风蚀石阵', '沙下回廊'], [NAMES[z] for z in NEW])
        for z in NEW:
            self.assertEqual(3, ZONES[z]['chapter'])
            rows = MAPS[z]['rows']
            self.assertEqual((64, 48), (len(rows[0]), len(rows)))
            self.assertGreaterEqual(sum(g['kind'] == 'gate' for g in GATES[z]), 2, NAMES[z])
            self.assertTrue(SITES[z])
        for rid, home in zip(ROOM_IDS, (STONES, DEEP)):
            self.assertIn(rid, WORLD['regionIds'])
            self.assertEqual(home, ROOMS[Z(rid) - OUTDOORS][0])
        # World map: each of the four has its own cell and overlaps nothing.
        grids = [zone_grid(z) for z in range(OUTDOORS)]
        self.assertEqual(len(grids), len(set(grids)))

    def test_planned_connections(self):
        links = {(NAMES[a], NAMES[g['to']], g['name']) for a in range(OUTDOORS) for g in GATES[a] if g['kind'] == 'gate'}
        for row in [('常青林', '常青深林', '林间深径'), ('常青深林', '古树之心', '深林北径'),
                    ('雾松林', '古树之心', '根桥'), ('岩岸', '风蚀石阵', '西崖沙道'),
                    ('风蚀石阵', '沙下回廊', '流沙阶梯'), ('常青深林', '沙下回廊', '沙根隧道')]:
            self.assertIn(row, links)
            self.assertIn((row[1], row[0], row[2]), links)
        # Directions: the deep forest is west of the evergreen forest, the heart of the old tree
        # north of the deep forest and west of the misty pines, the wind-carved stones west of the
        # rocky shore, and the sand corridor north of the stones.
        west = lambda a, b: zone_grid(a)[0] < zone_grid(b)[0]
        north = lambda a, b: zone_grid(a)[1] < zone_grid(b)[1]
        self.assertTrue(west(DEEP, Z('evergreen_wood')))
        self.assertTrue(north(ELDER, DEEP) and west(ELDER, Z('mist_pines')))
        self.assertTrue(west(STONES, Z('rocky_shore')))
        self.assertTrue(north(HALLS, STONES))

    def test_looks_from_the_server(self):
        music = [WORLD['looks'][z]['music'] for z in NEW]
        self.assertEqual([dict(family='forest', variant='deep'), dict(family='forest', variant='harp'),
                          dict(family='town', variant='ruins'), dict(family='cave', variant='sandglass')], music)
        self.assertEqual(['dust', 'dust'], [WORLD['looks'][z]['particles'] for z in (STONES, HALLS)])
        audio = (Path(__file__).parents[1] / 'web/audio/scenes.js').read_text()
        places = (Path(__file__).parents[1] / 'web/places.js').read_text()
        for v in ('deep:', 'harp:', 'ruins:', 'sandglass:'):
            self.assertIn(v, audio)
        self.assertIn("p==='dust'", places)
        self.assertIn('room.sandstone_gym', places)


class Routes(unittest.TestCase):
    """The four zones can be reached from Tide town without the zones of chapters one and two,
    even with every obstacle in place.
    """

    def test_reachable_without_other_chapters(self):
        start = Z('tide_town')
        seen, todo = {start}, deque([start])
        while todo:
            z = todo.popleft()
            for g in GATES[z]:
                to = g['to']
                if to < OUTDOORS and to not in seen and to not in CH1 and ZONES[to].get('chapter') in (None, 3):
                    seen.add(to)
                    todo.append(to)
        self.assertTrue(set(NEW) <= seen)
        for z in NEW:
            ins = [a for a in range(OUTDOORS) for g in GATES[a] if g['to'] == z]
            self.assertGreaterEqual(len(ins), 2, NAMES[z])

    def test_every_gate_and_spot_walkable_with_all_obstacles(self):
        for z in NEW:
            for g in GATES[z]:
                if g['to'] >= OUTDOORS:
                    continue
                self.assertTrue(clear(center(*g['landing']), g['to']))
            # All exits are connected with each other, also with every obstacle in place.
            first = GATES[z][0]
            for g in GATES[z][1:]:
                self.assertTrue(route(center(first['x'], first['y']), center(g['x'], g['y']), z, travel=True,
                                      blocked=worst(z)), (NAMES[z], first['name'], g['name']))
        for k in CH3_KEYS:
            s = places.SPOTS[k]
            if s['z'] < OUTDOORS:
                g = GATES[s['z']][0]
                self.assertTrue(route(center(g['x'], g['y']), center(s['x'], s['y']), s['z'], True,
                                      blocked=worst(s['z'])), k)
            else:
                exit = GATES[s['z']][0]
                self.assertTrue(route(center(exit['x'], exit['y']-1), center(s['x'], s['y']), s['z'], True), k)

    def test_skill_corners_stay_optional(self):
        for z in NEW:
            self.assertTrue(1 <= len(BY_ZONE[z]) <= 3, NAMES[z])
            for o in BY_ZONE[z]:
                self.assertIn(o['purpose'], ('cache', 'habitat'))


class Gyms(Helpers, unittest.TestCase):
    def test_both_orders_count_as_badges_four_and_five(self):
        self.assertEqual({'sandstone': '沙岩徽章', 'deepwood': '深林徽章'},
                         {k: places.SPOTS[k]['badge'] for k in GYMS})
        for order in (GYMS, GYMS[::-1]):
            f = field()
            win(f, 0, 'tide', 'wind', 'maple')
            for n, k in enumerate(order):
                s = places.SPOTS[k]
                cleared_gym_staff(f,k)
                self.do(f, k, 'fight')
                self.assertIsInstance(f.fights[0], Trial)
                self.assertEqual(s['terrain'], f.fights[0].game.spec['terrain'])
                f.finish(0, 'A')
                f.close_result(0)
                self.assertEqual(4 + n, f.badge_count(0))
                self.assertIn(s['badge'], f.view(0)['trip']['badges'])

    def test_a_gym_works_with_zero_badges(self):
        f = field()
        cleared_gym_staff(f,'deepwood')
        self.do(f, 'deepwood', 'fight')
        f.finish(0, 'A')
        self.assertEqual(1, f.badge_count(0))

    def test_leaders_disagree_after_their_fight(self):
        f = field()
        self.assertEqual(chapter3.SUYAN['before'], self.look(f, 'suyan')['text'])
        win(f, 0, 'sandstone', 'deepwood')
        self.do(f, 'reluctant', 'respect')
        a, b = self.look(f, 'suyan')['text'], self.look(f, 'taiyi')['text']
        self.assertIn('天生', a)
        self.assertIn('还没想好', b)
        self.assertIn(chapter3.YOUR_CHOICE['respect'], a)


class Reluctant(Helpers, unittest.TestCase):
    def test_each_choice_completes_and_is_recorded_per_seat(self):
        for cmd in CHOICES:
            f = field(solo=False)
            a = self.look(f, 'reluctant')
            self.assertEqual(list(CHOICES), [c for c, _ in a['buttons']])
            self.do(f, 'reluctant', cmd)
            self.assertEqual([cmd, None], f.ch3['reluctant'])
            self.assertIn(chapter3.RELUCTANT_LOG[cmd], json.dumps(f.log, ensure_ascii=False))
            self.assertEqual([], self.look(f, 'reluctant')['buttons'])
            self.assertNotIn('reluctant', f.ch3_goals(0))
            # The friend chooses differently: each choice is recorded separately, and the texts
            # mention what the other one did.
            other = CHOICES[(CHOICES.index(cmd) + 1) % 3]
            self.do(f, 'reluctant', other, 1)
            self.assertEqual([cmd, other], f.ch3['reluctant'])
            self.assertIn(chapter3.RELUCTANT_LABEL[other], self.look(f, 'reluctant')['text'])
            # A choice cannot be changed.
            f.act(0, 'resolve', [1, 'encourage'])
            self.assertEqual(cmd, f.ch3['reluctant'][0])

    def test_buoy_only_describes(self):
        f = field()
        a = self.look(f, 'buoy')
        self.assertEqual([], a['buttons'])
        self.assertIn('浮标', a['text'])


class HeartAndRival(Helpers, unittest.TestCase):
    def test_talk_and_rival_wait_for_both_gyms(self):
        f = field()
        for k in ('heart_talk', 'rival2'):
            self.assertEqual([], self.look(f, k)['buttons'])
        f.players[0].update(region=ELDER, pos=center(32, 24))
        self.assertIn(f.view(0)['goal']['id'], GYMS)
        win(f, 0, 'sandstone')
        self.assertEqual('deepwood', f.ch3_goal_spot(0, 'rival2'))
        win(f, 0, 'deepwood')
        self.do(f, 'heart_talk', 'listen')
        self.assertTrue(f.ch3['heart'][0])
        self.assertIn(chapter3.HEART_LOG, json.dumps(f.log, ensure_ascii=False))
        self.assertIn('duel', [c for c, _ in self.look(f, 'rival2')['buttons']])

    def duel(self, f, outcome, host=0):
        self.do(f, 'rival2', 'duel', host)
        if not f.solo:
            v = f.invite
            self.assertEqual('duel', v['id'])
            f.act(1 - host, 'reply', [v['ticket'], True])
        trial = f.fights[host]
        self.assertTrue(trial.duel)
        f.finish(host, outcome)
        for i in trial.seats:
            f.close_result(i)

    def test_solo_result_is_real_and_rival_leaves(self):
        for outcome, result in (('A', 'victory'), ('B', 'loss'), ('draw', 'draw')):
            f = field()
            win(f, 0, *GYMS)
            self.duel(f, outcome)
            r = f.ch3['rival']
            self.assertEqual(('done', result, 'city'), (r['state'], r['result'][0], r['hints'][0]))
            self.assertTrue(f.ch3_rival_away())
            self.assertIn(chapter3.RIVAL_RESULT[result], json.dumps(f.log, ensure_ascii=False))
            # The rival is away: duels are refused, and she neither follows, catches nor levels
            # up.
            f.act(0, 'duel', None)
            self.assertIsNone(f.fights[0])
            f.players[0].update(region=DEEP, pos=center(32, 24))
            before = json.dumps(f.books[1])
            f.next_ai = 0
            f.now = r['away_until'] - 5
            f.tick(.1)
            self.assertEqual(before, json.dumps(f.books[1]))
            f.now = r['away_until'] + 1
            f.tick(.1)
            self.assertFalse(f.ch3_rival_away())
            self.assertIn(chapter3.SOLO_BACK, json.dumps(f.log, ensure_ascii=False))

    def test_duo_gets_different_hints(self):
        f = field(solo=False)
        win(f, 0, *GYMS)
        win(f, 1, *GYMS)
        self.duel(f, 'B', host=1)
        r = f.ch3['rival']
        # Number 1 started it, so outcome B means that the other one (number 0) won.
        self.assertEqual(['victory', 'loss'], r['result'])
        self.assertEqual(['canyon', 'city'], r['hints'])
        self.assertNotEqual(*[f.ch3_view(i)['chapter3']['hint'] for i in (0, 1)])
        self.assertFalse(f.ch3_rival_away())
        self.assertEqual([], self.look(f, 'rival2')['buttons'])

    def test_a_retreat_or_an_ordinary_duel_does_not_count(self):
        f = field()
        win(f, 0, *GYMS)
        self.do(f, 'rival2', 'duel')
        self.assertTrue(f.fights[0].rival2)
        f.finish(0, 'retreat')
        self.assertEqual('waiting', f.ch3['rival']['state'])
        f.close_result(0)
        f.act(0, 'duel', None)
        self.assertFalse(f.fights[0].rival2)
        f.finish(0, 'A')
        self.assertEqual('waiting', f.ch3['rival']['state'])

    def test_declined_invite_then_plain_duel_does_not_count(self):
        """After the invitation at the root bridge was declined, an ordinary duel started within
        900 seconds by a friend who has not finished must not count as the second rival battle.
        """
        f = field(solo=False)
        win(f, 0, *GYMS)
        self.do(f, 'rival2', 'duel', 0)
        v = f.invite
        self.assertTrue(v['rival2'])
        f.act(1, 'reply', [v['ticket'], False])
        self.assertIsNone(f.invite)
        f.now += 300
        f.act(1, 'duel', None)
        v = f.invite
        self.assertFalse(v['rival2'])
        f.act(0, 'reply', [v['ticket'], True])
        trial = f.fights[1]
        self.assertTrue(trial.duel)
        self.assertFalse(trial.rival2)
        f.finish(1, 'A')
        self.assertEqual('waiting', f.ch3['rival']['state'])
        self.assertEqual([None, None], f.ch3['rival']['result'])
        self.assertFalse(f.ch3_goal_done(0, 'rival2'))
        self.assertFalse(f.ch3_goal_done(1, 'rival2'))
        # The same after an invitation expired: ask again at the root bridge, let it expire, and a
        # later ordinary duel does not count.
        for i in (0, 1):
            f.close_result(i)
        self.do(f, 'rival2', 'duel', 0)
        f.now = f.invite['until'] + 1
        f.tick(.1)
        self.assertIsNone(f.invite)
        f.request(0, 'duel')
        f.act(1, 'reply', [f.invite['ticket'], True])
        f.finish(0, 'A')
        self.assertEqual('waiting', f.ch3['rival']['state'])

    def test_a_long_rival_duel_still_counts(self):
        """A battle at the root bridge that ends after more than 901 seconds is still recorded."""
        f = field()
        win(f, 0, *GYMS)
        self.do(f, 'rival2', 'duel')
        f.now += 1500
        f.finish(0, 'A')
        self.assertEqual(('done', 'victory'), (f.ch3['rival']['state'], f.ch3['rival']['result'][0]))

    def test_while_away_the_ai_still_helps_in_coop(self):
        """The rival's absence only blocks duels. The AI companion still takes the second seat in
        shared gym battles, so solo play does not get stuck.
        """
        f = field()
        win(f, 0, *GYMS)
        self.duel(f, 'A')
        self.assertTrue(f.ch3_rival_away())
        self.do(f, 'sandstone', 'coop')
        self.assertIsInstance(f.fights[0], Trial)
        self.assertEqual([0, 1], f.fights[0].seats)
        self.assertIn('约不了对战', chapter3.SOLO_AWAY)


class Stele(Helpers, unittest.TestCase):
    def trial(self, f):
        self.do(f, 'stele', 'fight')
        t = f.fights[0]
        spec = t.game.spec
        boss = next(u for team in spec['parties'] for u in team if u['family'] == 'glyphsnake' and u['stage'] == 2)
        out = (spec.get('terrain', ''), spec.get('phase', ''), boss['health'])
        t.game.close()
        f.fights[0] = None
        f.players[0]['battling'] = False
        f.busy_sites.discard('stele')
        return out

    def test_glyphs_turn_the_sandstorm_off(self):
        f = field()
        terrain, phase, health = self.trial(f)
        self.assertEqual(('sand', 'sand'), (terrain, phase))
        self.assertNotIn('help', [c for c, _ in self.look(f, 'stele')['buttons']])
        for k in chapter3.GLYPHS:
            self.do(f, k, 'help')
        self.do(f, 'stele', 'help')
        self.assertTrue(f.helped('stele'))
        terrain2, phase2, health2 = self.trial(f)
        self.assertEqual(('', 'neutral'), (terrain2, phase2))
        self.assertAlmostEqual(health * .75, health2)


class Legend(unittest.TestCase):
    def find(self, f, want):
        for t in range(0, 20000, 10):
            f.now = t
            f.sky = f.sky_at(t)
            if f.ch3_legend_ready() == want and 5 <= f.life.hour(t) < 10:
                return t
        self.fail('no such moment')

    def test_needs_both_gyms_a_morning_and_fresh_rain(self):
        f = field()
        f.now, f.sky = 0, '晴'
        for t in range(0, 20000, 10):
            f.now, f.sky = t, f.sky_at(t)
            self.assertFalse(f.ch3_legend_ready())
            self.assertFalse(f.visible_spot(places.SPOTS['elderheart']))
        win(f, 0, *GYMS)
        t = self.find(f, True)
        self.assertNotIn(f.sky, chapter3.RAIN)
        self.assertTrue(any(f.sky_at(t - d) in chapter3.RAIN for d in range(30, 901, 30)))
        self.assertTrue(f.visible_spot(places.SPOTS['elderheart']))
        # It does not appear by itself outside the window: in a world where it never appeared,
        # rain at the same time does not bring it.
        g = field()
        win(g, 0, *GYMS)
        g.now, g.sky = t, '小雨'
        self.assertFalse(g.ch3_legend_ready())

    def test_it_stays_once_it_has_appeared(self):
        """Once it has appeared it stays until the end of the day (at least LEGEND_STAY seconds),
        so a long battle is not wasted when the window passes.
        """
        f = field()
        win(f, 0, *GYMS)
        t = self.find(f, True)
        self.assertGreaterEqual(f.ch3_legend_until - t, chapter3.LEGEND_STAY)
        f.now, f.sky = t + chapter3.LEGEND_STAY - 1, '小雨'
        self.assertTrue(f.ch3_legend_ready())
        f.now = f.ch3_legend_until + 1
        f.sky = f.sky_at(f.now)
        if not f.ch3_legend_window():
            self.assertFalse(f.ch3_legend_ready())

    def test_challenge_is_per_seat(self):
        """Elderheart appears once the friend has finished both gyms, but someone who has not can
        neither fight it nor ask it along.
        """
        f = field(solo=False)
        win(f, 0, *GYMS)
        self.find(f, True)
        s = places.SPOTS['elderheart']
        for i in (0, 1):
            f.players[i].update(region=s['z'], pos=center(s['x'], s['y']))
            f.panel[i] = None
            f.act(i, 'site', 'elderheart')
        buttons = [[c for c, _ in f.view(i)['trip']['point']['buttons']] for i in (0, 1)]
        # With the friend at hand only the shared battle is offered (challenges.one_way).
        self.assertEqual(['coop'], buttons[0])
        self.assertEqual([], buttons[1])
        self.assertEqual(chapter3.LEGEND_WAIT, f.view(1)['trip']['point']['text'])
        f.seen[1]['elderheart'] = '胜利'
        f.panel[1] = None
        f.act(1, 'site', 'elderheart')
        self.assertNotIn('befriend', [c for c, _ in f.view(1)['trip']['point']['buttons']])

    def test_weather_helper_matches_the_live_sky(self):
        f = field()
        for t in (0, 200, 1000, 2500):
            f.now = t
            f.start_weather()
            self.assertEqual(f.sky_at(t), f.sky)


class Saves(Helpers, unittest.TestCase):
    def room(self, folder):
        r = Room()
        r.path = Path(folder) / 'CH3STORY.gz'
        r.tokens = ['Alice', 'Bob']
        g = r.game
        for i in (0, 1):
            g.act(i, dict(rev=g.revision, action='ok', value=dict(name='小' + str(i), look=i)))
        for i in (0, 1):
            g.choose(i, [i])
        return r

    def restored(self, r):
        back = Room()
        back.path = r.path
        self.assertTrue(saves.restore(back, 'Alice'))
        return back.game.field

    def test_round_trip_and_bad_data(self):
        with tempfile.TemporaryDirectory() as folder:
            r = self.room(folder)
            f = r.game.field
            f.ch3['reluctant'] = ['investigate', 'encourage']
            f.ch3['heart'] = [True, False]
            f.now = 1000.0
            f.ch3['rival'].update(state='done', result=['loss', 'victory'], hints=['city', 'canyon'],
                                  away_until=1600.0, pending=None)
            saves.checkpoint(r)
            raw = json.loads(gzip.decompress(r.path.read_bytes()))
            self.assertEqual(2, raw['version'])
            back = self.restored(r)
            self.assertEqual(f.ch3, back.ch3)
            # The time away is saved with everything else (Field.now is saved too), and she
            # returns when it is over.
            self.assertEqual(1600.0, back.ch3['rival']['away_until'])
            back.now = 1601.0
            back.tick(.1)
            self.assertEqual(0, back.ch3['rival']['away_until'])
            # Too large, infinite, negative or not a number are all rejected; too large is cut to
            # now + AWAY.
            for bad, want in ((1e15, 1000.0 + chapter3.AWAY), (math.inf, 0), (-5, 0), ('soon', 0), (True, 0)):
                raw['chapter3']['rival']['away_until'] = bad
                r.path.write_bytes(gzip.compress(json.dumps(raw).encode()))
                self.assertEqual(want, self.restored(r).ch3['rival']['away_until'], bad)
            # Broken data falls back to defaults item by item, and a pending duel is not saved.
            raw['chapter3'] = {'reluctant': ['shout', 'respect', 'x'], 'heart': 'yes',
                               'rival': {'state': 'done', 'result': ['victory', 5], 'hints': ['moon'],
                                         'away_until': 'soon', 'pending': 3}}
            r.path.write_bytes(gzip.compress(json.dumps(raw).encode()))
            back = self.restored(r).ch3
            self.assertEqual([None, 'respect'], back['reluctant'])
            self.assertEqual([False, False], back['heart'])
            self.assertEqual(dict(state='done', pending=None, result=['victory', None], hints=[None, None],
                                  away_until=0), back['rival'])
            # A save from before chapter three has no chapter3 and loads as the initial state.
            raw.pop('chapter3')
            r.path.write_bytes(gzip.compress(json.dumps(raw).encode()))
            self.assertEqual(fresh_state(), self.restored(r).ch3)
            raw['chapter3'] = 'garbage'
            r.path.write_bytes(gzip.compress(json.dumps(raw).encode()))
            self.assertEqual(fresh_state(), self.restored(r).ch3)


class NothingEscapes(Helpers, unittest.TestCase):
    def test_tick_act_view_survive_bad_state(self):
        f = field(solo=False)
        win(f, 0, *GYMS)
        calls = []
        real = f._ch3_resolve

        def spy(i, key, cmd):
            calls.append((key, cmd))
            return real(i, key, cmd)
        with patch.object(f, '_ch3_resolve', side_effect=spy):
            # Stand at every story place and press the buttons that are really in the panel, which
            # runs _ch3_resolve.
            for k in sorted(STORY):
                a = self.look(f, k)
                for cmd, _ in a['buttons']:
                    f.panel[0] = None
                    self.look(f, k)
                    f.act(0, 'resolve', [f.panel[0][1], cmd])
                    f.invite = None
            acted = {k for k, _ in calls}
            # Bad commands from outside a panel go straight to ch3_resolve and must not raise
            # either.
            for k in sorted(STORY):
                for cmd in ('listen', 'duel', 'encourage', 'bogus', None, 3, [1], {'x': 1}):
                    f.ch3_resolve(0, k, cmd)
                    f.ch3_resolve(1, k, cmd)
        # The round with panel buttons really entered _ch3_resolve.
        self.assertEqual({'reluctant', 'heart_talk', 'rival2'}, acted)
        self.assertTrue(any(cmd in (None, 3, 'bogus') for _, cmd in calls))
        for k in sorted(set(GYMS) | {'stele', 'elderheart', *chapter3.GLYPHS}):
            f.act(0, 'site', k)
        for broken in (None, 5, {'reluctant': 'x'}, {'rival': None}, {'reluctant': [None, None], 'heart': [1],
                       'rival': dict(state='odd', result=[], hints=[], away_until='x', pending='y')}):
            f.ch3 = broken
            f.tick(.1)
            f.view(0)
            f.view(1)
            self.assertEqual(fresh_state(), f.ch3)
        f.load_ch3({'rival': {'state': 'done', 'result': 'x', 'hints': 7, 'away_until': -5}})
        f.tick(.1)
        self.assertEqual('done', f.ch3['rival']['state'])


class Text(unittest.TestCase):
    """No text of chapter three contains the name Shirakawa or the word experiment: this chapter does
    not reveal what happened ten years ago.
    """

    def texts(self):
        out = []
        for name in dir(chapter3):
            v = getattr(chapter3, name)
            if isinstance(v, (str, dict, tuple)) and name.isupper():
                out.append(json.dumps(v, ensure_ascii=False))
        for k in CH3_KEYS:
            out.append(json.dumps(places.SPOTS[k], ensure_ascii=False))
            for table in (places.CLUES, places.AFTER, places.DETAIL, elites.TRAIL_TEXT, places.LEGENDS):
                if k in table:
                    out.append(json.dumps(table[k], ensure_ascii=False))
        for z in NEW:
            out.append(json.dumps({k: v for k, v in ZONES[z].items() if isinstance(v, (str, list, tuple, dict))},
                                  ensure_ascii=False))
        for row in ROOM_TABLE:
            if row[0] in ROOM_IDS:
                out.append(json.dumps(row, ensure_ascii=False))
                out.append(json.dumps(FURNITURE[ROOM_TABLE.index(row)], ensure_ascii=False))
        out.append((ROOT / 'data/i18n/chapter3.json').read_text())
        out.append((ROOT / 'data/chapter3/creatures.json').read_text())
        return out

    def test_no_forbidden_words(self):
        texts = self.texts()
        self.assertGreater(len(texts), 40)
        joined = '\n'.join(texts)
        self.assertIn('宿岩', joined)
        for word in FORBIDDEN:
            self.assertNotIn(word, joined)

    def test_goals_cover_the_chapter(self):
        self.assertEqual(['sandstone', 'deepwood', 'reluctant', 'stele', 'heart_talk', 'rival2'], GOALS)
        self.assertTrue(set(GOALS) <= set(places.SPOTS))


if __name__ == '__main__':
    unittest.main()
