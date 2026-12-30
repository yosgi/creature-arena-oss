"""Maple Bridge town: the little train, eight activities, the stamp card, the evening show, small
stories and Sprout Biotech.
"""
import json
import unittest
from activities.town_games import GAMES
from math import dist

from activities import town_games as tg
from activities.life import HOUR
from creatures.field_data import FORMS
from rooms import rewind
from rooms.session import Adventure
from stories import maple_story as ms, maple_town as mt
from world import town_map, town_train as tt
from world.places import SPOTS
from world.regions import GATES, MAPS, cell, center, clear, route

STEP = 1/30


class Town(unittest.TestCase):
    solo = False

    def setUp(self):
        game = Adventure()
        game.open_picker()
        game.solo = self.solo
        game.choose(0, [0])
        if not self.solo:
            game.choose(1, [1])
        self.game, self.f = game, game.field
        for i in (0, 1):
            self.f.players[i]['name'] = '甲乙'[i]
            self.f.act(i, 'dismiss', None)
        for i in (0, 1):
            self.f.players[i].update(region=mt.TOWN, pos=center(30+i, 19))
        self.f.tick(STEP)

    def run_for(self, seconds, each=None):
        for n in range(round(seconds/STEP)):
            if each:
                each(n*STEP)
            self.f.tick(STEP)

    def go(self, i, key):
        s = SPOTS[key]
        self.f.players[i].update(region=s['z'], pos=center(s['x'], s['y']), moving=False)
        self.f.stop(i)
        self.site(i, key)

    def site(self, i, key):
        """Start a game without the question whether the friend plays along (class Asking)."""
        self.f.act(i, 'site', key)
        if self.f.asking:
            kind = next(k for k, game in GAMES.items() if game.title == self.f.asking[1])
            self.f.drop_asking()
            self.f.town_begin(i, kind, asked=True)

    def tap(self, i, k):
        self.f.act(i, 'town', [k])

    def town(self, i):
        view = self.f.trip_view(i)['town']
        json.dumps(view)
        return view

    def until(self, test, limit=120):
        t = 0
        while not test():
            self.f.tick(STEP)
            t += STEP
            self.assertLess(t, limit, 'timed out')
        return t


class Map(Town):
    def test_a_big_town_with_four_districts(self):
        rows = [b for b in MAPS[mt.TOWN]['buildings']]
        self.assertGreaterEqual(len({b[2] for b in rows}), 15)
        for s in town_map.STATIONS:
            for spot in (s['wait'], s['land']):
                self.assertTrue(clear(center(*spot), mt.TOWN), s['name'])

    def test_every_place_can_be_reached(self):
        for key in mt.TOWN_SPOTS:
            s = SPOTS[key]
            start = GATES[s['z']][0]
            a, b = center(start['x'], start['y']-1), center(s['x'], s['y'])
            self.assertTrue(dist(a, b) < 30 or route(a, b, s['z'], travel=True), key)

    def test_nobody_on_the_rails_is_ever_stuck(self):
        for d in range(0, int(town_map.LENGTH), 12):
            x, y, a = town_map.at(d)
            if clear([x, y], mt.TOWN):
                self.assertIsNotNone(tt.nudge([x, y], [(x, y, a)], lambda q: clear(q, mt.TOWN), 99), (x//24, y//24))


class Train(Town):
    def test_position_depends_only_on_the_clock(self):
        last = tt.state(0)[0]
        for n in range(int(tt.LAP*2/STEP)):
            d = tt.state(n*STEP)[0]
            self.assertLess((d-last) % town_map.LENGTH, town_map.SPEED*STEP*1.2+.01)
            last = d

    def test_wait_ride_together_and_get_off(self):
        f = self.f
        self.until(lambda: tt.state(f.now)[1] == 1)
        self.go(0, 'stop_central')
        self.go(1, 'stop_central')
        self.assertIn('wait', self.town(0))
        self.until(lambda: f.town_ride[0] and f.town_ride[1])
        self.assertEqual(f.town_ride[0]['car'], f.town_ride[1]['car'])
        self.until(lambda: tt.state(f.now)[1] is None)
        before = list(f.players[0]['pos'])
        f.act(0, 'axis', [1, 0])
        self.run_for(1)
        self.assertGreater(dist(before, f.players[0]['pos']), 20)
        self.assertEqual(f.players[0]['pos'], f.players[1]['pos'])
        self.tap(0, 'b')
        self.until(lambda: not f.town_ride[0])
        self.assertEqual(center(*town_map.STATIONS[1]['land']), f.players[0]['pos'])
        self.assertTrue(f.town_ride[1], 'the friend stays aboard')

    def test_whistle_seats_and_grandpa(self):
        f = self.f
        self.until(lambda: tt.state(f.now)[1] == 0)
        self.go(0, 'stop_central')
        self.assertEqual(1, f.town_ride[0]['car'])
        self.tap(0, 'x')
        self.tap(0, 'y')
        self.run_for(4)
        self.assertIn(mt.GRANDPA, f.flags)
        for _ in range(2):
            self.tap(0, 'x')
        self.assertEqual(0, f.town_ride[0]['car'])
        self.tap(0, 'a')
        self.assertEqual(f.now, f.town_toot)

    def test_disconnect_and_save_land_at_the_nearest_station(self):
        f = self.f
        self.until(lambda: tt.state(f.now)[1] == 0)
        self.go(0, 'stop_central')
        self.run_for(10)
        lands = [center(*s['land']) for s in town_map.STATIONS]
        self.assertIn(f.town_saved()[0]['pos'], lands)
        self.assertTrue(f.town_ride[0])
        f.set_presence([True, False])
        f.tick(STEP)
        self.assertIsNone(f.town_ride[0])
        self.assertLess(min(dist(f.players[0]['pos'], q) for q in lands), 12)

    def test_the_train_moves_people_aside(self):
        f = self.f
        f.players[0]['pos'] = center(46, 16)
        for _ in range(int(tt.LAP/STEP)):
            f.tick(STEP)
            for n in range(4):
                x, y, _ = tt.car(f.now, n)
                self.assertGreater(dist((x, y), f.players[0]['pos']), 8)
        self.assertTrue(clear(f.players[0]['pos'], mt.TOWN))

    def test_wood_train_passes_and_leaves(self):
        seen = [bool(tt.wood_cars(t)) for t in range(0, 88)]
        self.assertTrue(any(seen) and not all(seen))
        f = self.f
        f.players[0].update(region=mt.WOOD, pos=center(20, 30))
        self.run_for(46)
        self.assertTrue(clear(f.players[0]['pos'], mt.WOOD))


class Games(Town):
    def play(self, kind, each=None, seats=(0,)):
        f = self.f
        for i in seats:
            self.go(i, 'game_'+kind)
        self.assertEqual(kind, self.town(0)['play']['kind'])
        self.assertEqual(sorted(seats), f.town_play[0].seats)
        self.until(lambda: f.town_play[0].phase == 'play', 10)
        def step():
            for i in seats:
                if each and f.town_play[i]:
                    each(i, f.town_play[i])
            self.town(0)
            return f.town_play[0].phase == 'end'
        self.until(step, 80)
        line = self.town(0)['play']['line']
        self.assertTrue(line)
        self.run_for(1)
        for i in seats:
            self.tap(i, 'a')
            self.assertIsNone(f.town_play[i])
            self.assertIn(kind, self.town(i)['stamps'])
        return line

    def test_koi(self):
        def each(i, g):
            h = g.hands[i]
            left = [q for q in g.fish if q['by'] is None]
            if left:
                q = min(left, key=lambda q: dist((q['x'], q['y']), (h['x'], h['y'])))
                d = max(1, dist((q['x'], q['y']), (h['x'], h['y'])))
                self.f.act(i, 'axis', [(q['x']-h['x'])/d*.9, (q['y']-h['y'])/d*.9])
                if d < 14:
                    self.tap(i, 'a')
        self.assertIn('捞起', self.play('koi', each, (0, 1)))

    def test_ring_prizes_reach_the_inn(self):
        def each(i, g):
            h = g.hands[i]
            free = [q for q in g.items if q['by'] is None]
            if h['step'] == 'aim' and any(abs(g.aim(h)-q['x']) < .06 for q in free):
                self.tap(i, 'a')
            elif h['step'] == 'power' and any(abs(q['x']-h['aim']) < .2 and abs(g.power(h)-q['d']) < .05 for q in free):
                self.tap(i, 'a')
        self.play('ring', each)
        self.f.players[0]['region'] = mt.INN
        self.assertTrue(self.town(0)['prizes'])

    def test_drums(self):
        def each(i, g):
            for n, (t, side) in enumerate(g.notes):
                if n not in g.hits[i] and abs(t-g.t) < .02:
                    self.f.act(i, 'town', ['hit', side])
        self.assertIn('全场', self.play('drums', each, (0, 1)))

    def test_race_and_calling_the_name(self):
        def each(i, g):
            q = next(q for q in g.runners if q['seat'] == i)
            if q['fun']:
                self.assertIn('喊', g.bar(i)[0][1])
                self.tap(i, 'a')
        self.play('race', each, (0, 1))

    def test_the_friend_who_joins_also_walks_to_the_track(self):
        f = self.f
        self.go(0, 'game_race')
        self.go(1, 'game_race')
        self.assertIs(f.town_play[0], f.town_play[1])
        self.assertTrue(f.paths[0] and f.paths[1])

    def test_two_racers_stand_side_by_side(self):
        for first in (0, 1):
            self.setUp()
            f = self.f
            for i in (first, 1-first):
                self.go(i, 'game_race')
            ends = [cell(f.paths[i][-1]) for i in (0, 1)]
            self.assertNotEqual(*ends)

    def test_an_invite_is_announced_over_the_game_panel(self):
        f = self.f
        self.go(1, 'game_koi')
        f.request(0, 'tide', True)
        self.assertIn('答应', f.notices[1][1])

    def test_race_finishes_without_any_help(self):
        self.play('race')

    def test_ferris_contest_and_photo(self):
        self.play('ferris', None, (0, 1))
        def dress(i, g):
            if self.f.rng.random() < .1:
                self.tap(i, 'right')
                self.tap(i, 'a')
        self.assertIn(tg.award(self.f.players[0]['lead']), self.play('contest', dress, (0, 1)))
        self.play('photo', dress, (0, 1))
        page = self.f.keepsake(1, 'maple_photo')
        self.assertEqual(2, len(page['snap']['seats']))

    def test_every_partner_has_its_own_award(self):
        self.assertEqual(len(FORMS), len({tg.award(k) for k in FORMS}))

    def test_leaving_early_costs_nothing(self):
        f = self.f
        for kind in ('koi', 'ring', 'drums', 'race', 'ferris', 'contest', 'photo'):
            self.go(0, 'game_'+kind)
            self.go(1, 'game_'+kind)
            self.run_for(4)
            coins = f.life.coins[0]
            self.tap(0, 'b')
            self.run_for(1)
            self.assertIsNone(f.town_play[0])
            self.assertEqual([1], f.town_play[1].seats)
            self.assertEqual(coins, f.life.coins[0])
            self.tap(1, 'b')
            f.act(0, 'axis', [0, 1])
            self.assertTrue(f.axis[0])

    def test_skipping_ahead_does_not_lock_the_friend_out(self):
        f = self.f
        for kind in ('koi', 'ring', 'drums', 'race', 'ferris', 'contest', 'photo'):
            self.go(0, 'game_'+kind)
            self.run_for(1)
            self.assertEqual('先开始', self.town(0)['play']['bar'][0][1])
            self.tap(0, 'a')
            self.run_for(1.5)
            self.assertEqual('play', f.town_play[0].phase, kind)
            self.go(1, 'game_'+kind)
            self.assertIs(f.town_play[0], f.town_play[1], kind)
            self.assertEqual([0, 1], f.town_play[0].seats)
            self.run_for(2)
            self.assertTrue(self.town(1)['play']['bar'], kind)
            for i in (0, 1):
                self.tap(i, 'b')

    def test_an_invited_friend_joins_from_afar_and_walks_over(self):
        f = self.f
        f.players[1]['pos'] = center(30, 24)
        self.go(0, 'game_photo')
        f.tick(STEP)
        invite = self.town(1)['invite']
        self.assertEqual(('photo', '甲'), (invite['kind'], invite['name']))
        f.act(1, 'town', ['join', invite['id']+1])
        f.act(1, 'town', ['join'])
        self.assertIsNone(f.town_play[1])
        f.act(1, 'town', ['join', invite['id']])
        self.assertIs(f.town_play[0], f.town_play[1])
        self.assertNotIn('invite', self.town(1))
        self.run_for(8)
        goal = center(SPOTS['game_photo']['x'], SPOTS['game_photo']['y'])
        self.assertLess(dist(f.players[1]['pos'], goal), 40)
        # Nobody is invited to a page of one's own, nor from another place.
        for i in (0, 1):
            self.tap(i, 'b')
        self.go(0, 'stamp_desk')
        self.assertNotIn('invite', self.town(1))
        self.tap(0, 'a')
        self.go(0, 'game_koi')
        f.players[1]['region'] = mt.WOOD
        self.assertNotIn('invite', self.town(1))

    def test_the_friend_runs_into_the_picture_until_the_shutter(self):
        f = self.f
        self.go(0, 'game_photo')
        self.until(lambda: f.town_play[0].phase == 'play')
        self.tap(0, 'a')
        self.run_for(2)
        self.assertGreater(f.town_play[0].count, -1)
        self.go(1, 'game_photo')
        self.assertIs(f.town_play[0], f.town_play[1])
        self.run_for(4)
        self.assertIsNone(f.town_play[0].snap, 'the count starts again when both are ready')
        self.tap(1, 'a')
        self.run_for(2)
        f.act(1, 'town', ['hit', 'right'])
        self.until(lambda: f.town_play[0].phase == 'end', 10)
        self.assertEqual(['stand', 'hug'], [q['pose'] for q in f.town_play[0].snap['seats']])
        for i in (0, 1):
            self.assertEqual(2, len(f.keepsake(i, 'maple_photo')['snap']['seats']))

    def test_a_friend_who_stands_beside_is_in_the_picture_too(self):
        f = self.f
        for far, seats in ((30, 2), (400, 1)):
            self.go(0, 'game_photo')
            f.players[1].update(region=mt.TOWN, pos=[f.players[0]['pos'][0]+far, f.players[0]['pos'][1]])
            self.until(lambda: f.town_play[0].phase == 'play')
            self.assertEqual(seats, len(self.town(0)['play']['shown']))
            self.tap(0, 'a')
            self.until(lambda: f.town_play[0].phase == 'end', 20)
            self.assertEqual(seats, len(f.town_play[0].snap['seats']))
            self.tap(0, 'b')

    def test_one_fish_is_spoken_of_as_one(self):
        self.go(0, 'game_koi')
        play = self.f.town_play[0]
        play.fish[0]['by'] = 0
        self.assertIn('捞起一条', str(play.summary(0)))
        play.fish[1]['by'] = 0
        self.assertIn('2 条', str(play.summary(0)))

    def test_the_picture_does_not_wait_forever_for_the_friend(self):
        self.go(0, 'game_photo')
        self.go(1, 'game_photo')
        self.until(lambda: self.f.town_play[0].phase == 'play')
        self.tap(0, 'a')
        self.until(lambda: self.f.town_play[0].phase == 'end', 20)

    def test_the_photo_spot_reaches_the_camera_and_the_bridge(self):
        f = self.f
        for x, y in ((15, 25), (17, 23), (19, 25)):
            f.players[0]['pos'] = center(x, y)
            self.site(0, 'game_photo')
            self.assertTrue(f.town_play[0], (x, y))
            self.tap(0, 'b')

    def test_both_read_the_rules_before_it_starts(self):
        f = self.f
        self.go(0, 'game_koi')
        self.go(1, 'game_koi')
        self.run_for(1)
        self.tap(0, 'a')
        self.run_for(1)
        self.assertEqual('gather', f.town_play[0].phase)
        self.assertEqual([0], self.town(1)['play']['agreed'])
        self.tap(1, 'a')
        f.tick(STEP)
        self.assertEqual('play', f.town_play[0].phase)

    def test_another_round_together(self):
        f = self.f
        self.go(0, 'game_ferris')
        self.go(1, 'game_ferris')
        self.until(lambda: f.town_play[0].phase == 'end')
        old = f.town_play[0]
        self.tap(1, 'x')
        self.assertIs(old, f.town_play[0], 'a press just after the end belongs to the game')
        self.run_for(1.2)
        self.tap(1, 'x')
        self.assertIsNot(old, f.town_play[0])
        self.assertIs(f.town_play[0], f.town_play[1])
        self.assertEqual([0, 1], f.town_play[0].seats)

    def test_a_beat_counts_when_it_was_seen(self):
        f = self.f
        self.go(0, 'game_drums')
        self.until(lambda: f.town_play[0].phase == 'play')
        g = f.town_play[0]
        for n, (t, side) in enumerate(g.notes[:3]):
            self.until(lambda: g.t >= t+.3)
            # Late arrival, but the page showed the bean on the drum. Nonsense times do not count.
            seen = [t, 'x', t-3][n]
            f.act(0, 'town', ['hit', side, seen])
        self.assertEqual({0: 2}, g.hits[0])

    def sort_together(self):
        f = self.f
        for i in (0, 1):
            f.players[i].update(region=mt.LAB, pos=center(16, 9))
            self.site(i, 'sprout_sort')
        g = f.town_play[0]
        self.assertIs(g, f.town_play[1])
        self.until(lambda: g.phase == 'play')
        return g

    def test_each_sorts_their_own_fruit_and_some_need_both(self):
        f, g = self.f, self.sort_together()
        owners = [q['who'] for q in g.items]
        self.assertEqual({0, 1, 2}, set(owners))
        self.assertLess(abs(owners.count(0)-owners.count(1)), 2)
        mine = next(q for q in g.items if q['who'] == 1)
        self.until(lambda: g.t > mine['t']+.2)
        f.act(0, 'town', ['hit', 'left', g.t])
        self.assertIsNone(mine['to'], 'the friend cannot take it away')
        f.act(1, 'town', ['hit', 'left', g.t])
        self.assertEqual(0, mine['to'])
        both = next(q for q in g.items if q['who'] == 2)
        self.until(lambda: g.t > both['t']+.2)
        for i, to in ((0, None), (1, 1)):
            for q in g.items:
                if q is not both and q['to'] is None and q['t'] < g.t:
                    q.update(to=0, at=g.t)
            f.act(i, 'town', ['hit', 'right', g.t])
            self.assertEqual(to, both['to'])
        self.assertEqual(1, g.claps)

    def test_whoever_stays_sorts_everything(self):
        f, g = self.f, self.sort_together()
        self.tap(1, 'b')
        for who in (1, 2):
            q = next(q for q in g.items if q['who'] == who and q['to'] is None and q['t'] > g.t)
            self.until(lambda: g.t > q['t']+.2)
            for o in g.items:
                if o is not q and o['to'] is None and o['t'] < g.t:
                    o.update(to=0, at=g.t)
            f.act(0, 'town', ['hit', 'left', g.t])
            self.assertEqual(0, q['to'])

    def test_both_point_out_places_from_the_wheel(self):
        f = self.f
        self.go(0, 'game_ferris')
        self.go(1, 'game_ferris')
        g = f.town_play[0]
        self.until(lambda: g.phase == 'play')
        self.tap(0, 'a')
        self.assertEqual({}, g.found, 'too low to see')
        self.until(g.high)
        for i, x in ((0, -1), (1, 1)):
            f.act(i, 'axis', [x, 0])
        self.run_for(1.2)
        self.assertLess(g.eye[0], -.8)
        self.assertGreater(g.eye[1], .8)
        g.eye.update({0: g.PLACES['lighthouse'], 1: g.PLACES['peak']})
        self.tap(0, 'a')
        self.tap(1, 'a')
        self.assertEqual({'lighthouse': 0, 'peak': 1}, g.found)
        self.until(lambda: g.phase == 'end')
        self.assertIn('2', self.town(0)['play']['together'])

    def test_both_stroke_the_patient_then_swap(self):
        f = self.f
        f.players[1].update(region=SPOTS['sprout_exam']['z'])
        self.go(1, 'sprout_exam')
        self.go(0, 'sprout_exam')
        g = f.town_play[0]
        self.assertIs(g, f.town_play[1])
        self.assertEqual(1, g.patient)
        self.until(lambda: g.phase == 'play')
        self.tap(0, 'a')
        self.tap(1, 'a')
        self.assertEqual({0: 1, 1: 1}, g.pats)
        self.until(lambda: g.phase == 'end')
        self.assertTrue(f.keepsake(1, 'maple_checkup'))
        self.assertFalse(f.keepsake(0, 'maple_checkup'))
        self.run_for(1)
        self.tap(1, 'x')
        self.assertIs(f.town_play[0], f.town_play[1])
        self.assertEqual(0, f.town_play[0].patient)

    def test_two_sit_for_the_painter(self):
        f = self.f
        self.go(0, 'town_painter')
        self.go(1, 'town_painter')
        g = f.town_play[0]
        self.assertIs(g, f.town_play[1])
        self.until(lambda: g.phase == 'play')
        f.act(1, 'axis', [1, 0])
        self.run_for(8)
        self.assertEqual('play', g.phase, 'both have to hold still')
        f.act(1, 'axis', [0, 0])
        self.until(lambda: g.phase == 'end', 20)
        self.assertEqual(2, len(self.town(0)['play']['drawings']))

    def test_two_parcels_for_two(self):
        f = self.f
        self.go(0, 'game_delivery')
        f.players[1]['pos'] = center(30, 24)
        f.tick(STEP)
        invite = self.town(1)['invite']
        self.assertEqual('delivery', invite['kind'])
        f.act(1, 'town', ['join', invite['id']])
        job = f.town_job
        self.assertNotEqual(job['goals'][0], job['goals'][1])
        self.assertTrue(self.town(1)['job']['mine'])
        self.assertNotIn('invite', self.town(1))
        for i in (0, 1):
            _, x, y, _ = mt.PARCELS[job['goals'][i]]
            f.players[i]['pos'] = center(x, y)
            f.tick(STEP)
            self.assertIn('delivery', self.town(i)['stamps'])
            self.assertEqual(bool(i), bool(job['end']))
            self.assertFalse(self.town(i)['job']['mine'])

    def test_the_companion_takes_the_second_part_in_solo(self):
        f = self.f
        f.solo = True
        for kind, spot in (('ferris', 'game_ferris'), ('sort', 'sprout_sort'), ('checkup', 'sprout_exam')):
            f.players[0]['region'] = SPOTS[spot]['z']
            self.go(0, spot)
            g = f.town_play[0]
            self.until(lambda: g.phase == 'end', 70)
            did = {'ferris': lambda: 1 in g.found.values(), 'sort': lambda: any(q['by'] == 1 for q in g.items),
                   'checkup': lambda: g.pats.get(1)}[kind]
            self.assertTrue(did(), kind)
            f.town_leave(0)

    def test_delivery_on_foot_and_late(self):
        f = self.f
        for late in (False, True):
            self.go(0, 'game_delivery')
            job = f.town_job
            if late:
                self.until(lambda: job['robotDone'], 60)
            _, x, y, _ = mt.PARCELS[job['to']]
            f.players[0]['pos'] = center(x, y)
            f.tick(STEP)
            self.assertEqual(not late, job['won'])
            self.assertIn('delivery', self.town(0)['stamps'])
            self.until(lambda: not f.town_job, 60)

    def test_the_robot_waits_only_at_the_door_it_went_to(self):
        f = self.f
        self.go(0, 'game_delivery')
        self.go(1, 'game_delivery')
        job, heard = f.town_job, [set(), set()]
        self.assertNotEqual(*job['goals'].values())
        for _ in range(round(60/STEP)):
            f.tick(STEP)
            for i, note in enumerate(f.notices):
                if note:
                    heard[i].add(note[1])
            if job['robotDone']:
                break
        self.assertTrue(job['robotDone'])
        self.assertIn('小机器人先到了，它在门口等着你。', heard[0])
        self.assertFalse(any('小机器人' in s for s in heard[1]), heard[1])
        self.assertEqual([True, False], [self.town(i)['job']['there'] for i in (0, 1)])
        _, x, y, _ = mt.PARCELS[job['goals'][1]]
        f.players[1]['pos'] = center(x, y)
        f.tick(STEP)
        self.assertTrue(f.notices[1][1].startswith('也送到了！\n'))

    def test_the_telescopes_start_apart_and_between_two_places(self):
        self.go(0, 'game_ferris')
        self.go(1, 'game_ferris')
        g = self.f.town_play[0]
        self.assertGreater(g.eye[1]-g.eye[0], .9)
        for x in g.eye.values():
            self.assertGreater(min(abs(x-at) for at in g.PLACES.values()), g.REACH)

    def test_stamps_give_a_crown_then_a_carriage(self):
        f = self.f
        for n, (k, _) in enumerate(mt.STAMPS, 1):
            f.town_stamp(0, k)
            self.assertEqual(n >= 5, mt.CROWN in f.life.wardrobe[0])
        self.assertNotIn(mt.CROWN, f.life.wardrobe[1])
        self.assertEqual(['甲', '乙'], self.town(1)['names'])
        self.assertEqual(tt.CARS+1, f.town_cars())
        coins = f.life.coins[0]
        f.town_stamp(0, 'koi')
        self.assertEqual(coins, f.life.coins[0])


class Moments(Town):
    def test_evening_events_rotate(self):
        f, seen = self.f, set()
        for day in range(3):
            f.life.offset = (day*24+19)*HOUR-f.now
            on = [k for k in mt.EVENTS if f.town_visible(k)]
            self.assertEqual(1, len(on))
            seen.update(on)
            self.go(0, on[0])
            self.assertTrue(self.town(0)['fx'])
        self.assertEqual(set(mt.EVENTS), seen)
        f.life.offset = 9*HOUR-f.now
        self.assertFalse(any(f.town_visible(k) for k in mt.EVENTS))

    def test_leaves_fly_higher_together(self):
        self.go(0, 'leaf0')
        self.go(1, 'leaf0')
        self.assertEqual([1, 2], [q[6] for q in self.f.town_fx if q[1] == 'leaf0'])

    def test_small_stories(self):
        f = self.f
        self.go(0, 'town_granny')
        self.go(0, 'town_granny')
        self.assertIn(mt.GRANNY, f.flags)
        self.go(0, 'town_painter')
        self.until(lambda: f.town_play[0].phase == 'end', 20)
        self.assertEqual(f.players[0]['lead'], f.town_drawing(0)['form'])
        self.go(1, 'sprout_lin')
        self.assertTrue(f.town_flag(mt.LIN, 1))
        self.assertFalse(f.town_flag(mt.LIN, 0))


class Company(Town):
    def ride_lift(self, floor):
        f = self.f
        z = f.players[0]['region']
        self.go(0, mt.LIFTS[mt.FLOORS.index(z)])
        point = f.actions(0)
        f.act(0, 'resolve', [point['ticket'], 'floor%d' % floor])
        self.assertEqual(mt.FLOORS[floor], f.players[0]['region'])

    def leave(self):
        self.f.cross(0, GATES[mt.LOBBY][0])

    def test_check_up_and_bracelet(self):
        f = self.f
        f.players[0]['region'] = mt.LOBBY
        self.leave()
        self.assertEqual(mt.TOWN, f.players[0]['region'], 'a short visit is not stopped')
        for answer in ('no', 'yes'):
            f.flags.pop(mt.band_flag(0), None)
            f.players[0]['region'] = mt.LOBBY
            self.ride_lift(1)
            self.go(0, 'sprout_exam')
            self.until(lambda: f.town_play[0].phase == 'end', 20)
            self.assertEqual(1, f.life.bags[0].get('salve'))
            self.assertTrue(f.keepsake(0, 'maple_checkup'))
            self.run_for(1)
            self.tap(0, 'a')
            self.ride_lift(0)
            self.leave()
            point = f.actions(0)
            self.assertEqual('sprout_band', point['id'])
            f.act(0, 'resolve', [point['ticket'], answer])
            self.assertEqual(answer, f.flags[mt.band_flag(0)])
            self.run_for(ms.GOODBYE+.2)  # her last words are heard inside, and what the check-up brought is read
            if f.panel[0]:
                self.assertIn('体检卡', f.actions(0)['text'])
                self.assertEqual(mt.LOBBY, f.players[0]['region'])
                f.act(0, 'dismiss', None)
                self.run_for(.1)
            self.assertEqual(mt.TOWN, f.players[0]['region'])
        self.assertNotIn(mt.band_flag(1), f.flags)

    def test_closing_the_bracelet_panel_never_traps(self):
        f = self.f
        f.town_set('maple_tour', 0)
        f.players[0]['region'] = mt.LOBBY
        self.leave()
        f.act(0, 'dismiss', None)
        self.assertEqual(mt.TOWN, f.players[0]['region'])
        self.assertNotIn(mt.band_flag(0), f.flags)

    def test_sorting(self):
        f = self.f
        self.go(0, 'sprout_sort')
        def step():
            g = f.town_play[0]
            if g.phase == 'play':
                live = [q for q in g.items if q['to'] is None and .3 < g.t-q['t'] < g.FALL]
                if live:
                    self.tap(0, 'right' if live[0]['blue'] else 'left')
            return g.phase == 'end'
        self.until(step, 60)
        self.assertIn('全分对', self.town(0)['play']['line'])

    def test_nothing_ever_points_at_the_oddities(self):
        f = self.f
        text = []
        for z in mt.FLOORS:
            for k in mt.TOWN_SPOTS:
                if SPOTS[k]['z'] == z:
                    self.go(0, k)
                    if f.panel[0]:
                        p = f.actions(0)
                        text += [p['title'], p['text'], *(b[1] for b in p['buttons'])]
                    f.town_leave(0)
        text += [q[1] for q in f.town_bubbles.values()]+f.log[0]+[p['title']+p['text'] for p in f.keepsakes[0]]
        text += [str(c) for c in mt.CARDS.values()]
        for word in ('三层', 'B3', '标签', '三角', '黑衣', '货车', '菊草叶的主人'):
            self.assertFalse([t for t in text if word in t and '三层' != word], word)

    def test_founder_photo_is_ordinary(self):
        f = self.f
        log = list(f.log[0])
        self.go(0, mt.PHOTO)
        self.assertEqual('年轻的创始人抱着一只菊草叶，两个都笑得很开心。相框擦得很干净。', f.actions(0)['text'])
        self.assertEqual(log, f.log[0])
        self.assertFalse(f.keepsakes[0])

    def test_lapras_in_the_lobby(self):
        f = self.f
        f.players[0].update(region=mt.LOBBY, pos=center(5, 11))
        f.tick(STEP)
        self.assertNotIn('shy', self.town(0))
        f.players[0]['region'] = mt.TOWN
        f.tick(STEP)
        f.players[0].update(region=mt.LOBBY, lead='lapras')
        f.tick(STEP)
        self.assertIn('shy', self.town(0))


class Alone(Town):
    solo = True

    def test_companion_rides_and_plays_along(self):
        f = self.f
        self.until(lambda: tt.state(f.now)[1] == 0)
        self.go(0, 'stop_central')
        self.assertTrue(f.town_ride[1])
        self.run_for(3)
        self.tap(0, 'b')
        self.until(lambda: not f.town_ride[0])
        self.assertIsNone(f.town_ride[1])
        self.assertTrue(clear(f.players[1]['pos'], mt.TOWN))
        self.go(0, 'game_koi')
        self.until(lambda: f.town_play[0].phase == 'end', 60)
        self.assertEqual(2, len(f.town_play[0].hands))
        self.assertFalse([k for k in f.flags if k.startswith('maple_stamp:1')])


class Client(unittest.TestCase):
    def test_the_page_and_the_server_agree_where_the_train_is(self):
        """The page computes the train position from the same timetable. It is less than half a
        pixel off, or passengers would drift out of the train.
        """
        import subprocess
        from pathlib import Path
        times = [n*3.37+.11 for n in range(60)]
        script = ('const T=await import(%s);T.configure({town:%s});const c=%s;'
                  'console.log(JSON.stringify(c.map(t=>[...[0,1,2,3,4].map(n=>T.carAt(t,n)),...T.woodCars(t)])))') % (
            json.dumps((Path(__file__).parents[1]/'web/town.js').as_uri()), json.dumps(mt.public(), ensure_ascii=False), json.dumps(times))
        res = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
        self.assertEqual('', res.stderr)
        for t, rows in zip(times, json.loads(res.stdout)):
            want = [tt.car(t, n) for n in range(5)]+tt.wood_cars(t)
            self.assertEqual(len(want), len(rows), t)
            for a, b in zip(want, rows):
                self.assertLess(dist(a[:2], b[:2]), .5, t)

    def test_a_shopping_bag_hangs_from_the_hand(self):
        """It was a plain box floating beside everybody who walked past, whichever way they went."""
        import subprocess
        from pathlib import Path
        script = '''
const T=await import(%s);T.configure({town:%s})
const any=()=>new Proxy(function(){},{get:(t,k)=>k===Symbol.toPrimitive?()=>'':any(),set:()=>true,apply:()=>any()})
const out=[];let who=null,at=null
const g={save(){},restore(){at=null},translate(x,y){at=[x,y]},fillRect(x,y,w,h){at&&who&&who.bag.push([at[0]+x,at[1]+y,w,h,this.fillStyle])}}
const art=new Proxy({dressed:()=>0,hero:(l,x,y,face)=>out.push(who={x,y,face,bag:[]})},{get:(t,k)=>t[k]||any()})
const all={x:-1e5,y:-1e5,w:2e5,h:2e5}
for(const wet of [false,true]) for(const now of [3.3,41.7,90.1]) {
  const objects=[];T.drawCrowd(art,g,objects,all,now,now,[],[],18,{},0,wet,true,null,[])
  for(const [,paint] of objects) { who=null;paint();if(who) who.wet=wet }
}
console.log(JSON.stringify(out))''' % (
            json.dumps((Path(__file__).parents[1]/'web/town.js').as_uri()), json.dumps(mt.public(), ensure_ascii=False))
        res = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
        self.assertEqual('', res.stderr[-900:])
        people = json.loads(res.stdout)
        shoppers = [p for p in people if p['bag']]
        self.assertGreater(len(shoppers), 20)
        self.assertGreater(len(people), 2*len(shoppers), 'not everybody has been shopping')
        self.assertLessEqual({0, 2, 4, 6}, {p['face'] for p in shoppers})
        for p in shoppers:
            # The figure stands on half pixels, rounded as in the page.
            x, y = (int(p[k]*2+.5)/2 for k in 'xy')
            left, right = min(r[0] for r in p['bag']), max(r[0]+r[2] for r in p['bag'])
            self.assertEqual(0, max(r[1]+r[3] for r in p['bag'])-y, 'neither floats nor drags')
            self.assertLess(min(r[1] for r in p['bag'])-y, -7, 'no handle up to the hand')
            # The near hand from the side; from the front and the back the one without an umbrella.
            hand = (-7 if p['wet'] else 7) if p['face'] % 4 == 0 else 2 if p['face'] < 4 else -2
            self.assertEqual(hand, (left+right)/2-x, p['face'])
            self.assertGreaterEqual(len({r[4] for r in p['bag']}), 4, 'paper, a fold and a label')

    def test_the_parcel_stays_in_sight_on_the_little_train(self):
        """The arrow was tiny, and on the train both it and the name of the house were gone."""
        import subprocess
        from pathlib import Path
        web = Path(__file__).parents[1]/'web'
        script = '''
const cls=()=>{const s=new Set();return {toggle(k,on){on?s.add(k):s.delete(k)},remove:k=>s.delete(k),add:k=>s.add(k),contains:k=>s.has(k)}}
const any=()=>new Proxy(function(){},{get:(t,k)=>k===Symbol.toPrimitive?()=>'':any(),set:()=>true,apply:()=>any()})
const el=()=>({dataset:{},classList:cls(),children:[],style:{},textContent:'',append(...x){this.children.push(...x)},replaceChildren(){this.children=[]},getContext:any,width:36,setAttribute(){},get firstChild(){return this.children[0]},get lastChild(){return this.children.at(-1)}})
const kids=(e,n)=>{for(let k=0;k<n;k++)e.children.push(el());return e}
const box=kids(el(),4),ids={townPlay:box,townBar:kids(el(),3),ui:el()};kids(box.children[0],2)
globalThis.document={getElementById:i=>ids[i]||null,createElement:el,body:{append(){},toggleAttribute(){}},documentElement:{dataset:{},hasAttribute:()=>false},querySelector:()=>null}
globalThis.requestAnimationFrame=()=>1
const T=await import(%s),scene=%s,index=%s
T.mount(()=>{},()=>{},{loadWild:()=>Promise.resolve()},{})
const bar=ids.townBar, town=scene.scene.trip.town, out=[]
const see=()=>{ T.update(scene,1,index); out.push([bar.children[1].textContent,bar.classList.contains('way'),bar.children[0].width]) }
globalThis.ImageData=class{}
const W=await import(%s); W.configure(index)
delete town.play; delete town.invite
town.job={mine:true,done:false,name:'摩天轮',x:23,y:44}; see()
town.rides=[null,{car:1,wave:0}]; see()
delete town.job; see()
console.log(JSON.stringify(out))'''
        view = json.dumps(self.town(), ensure_ascii=False, default=str)
        index = json.dumps(dict(forms={}, town=mt.public()), ensure_ascii=False, default=str)
        res = subprocess.run(['node', '--input-type=module', '-e', script % (*(json.dumps(v) if v.startswith('file') else v for v in (
            (web/'town_games.js').as_uri(), view, index, (web/'town.js').as_uri())),)], capture_output=True, text=True, timeout=60)
        self.assertEqual('', res.stderr[-900:])
        walk, ride, empty = json.loads(res.stdout)
        self.assertEqual(['把包裹送到摩天轮', True, 54], walk)
        self.assertIn('包裹给摩天轮，在', ride[0])
        self.assertEqual([True, 54], ride[1:])
        self.assertNotIn('包裹', empty[0])
        self.assertEqual([False, 36], empty[1:])

    def test_the_town_panel_leaves_with_the_field(self):
        """Accepting a battle invitation during an activity closes the panel and frees the confirm
        key as soon as the battle appears.
        """
        import subprocess
        from pathlib import Path
        web = Path(__file__).parents[1]/'web'
        script = '''
const cls=()=>{const s=new Set();return {toggle(k,on){on?s.add(k):s.delete(k)},remove:k=>s.delete(k),add:k=>s.add(k),contains:k=>s.has(k)}}
const any=()=>new Proxy(function(){},{get:(t,k)=>k===Symbol.toPrimitive?()=>'':any(),set:()=>true,apply:()=>any()})
const el=()=>({dataset:{},classList:cls(),children:[],style:{},textContent:'',append(...x){this.children.push(...x)},replaceChildren(){this.children=[]},getContext:any,setAttribute(){},get firstChild(){return this.children[0]},get lastChild(){return this.children.at(-1)}})
const kids=(e,n)=>{for(let k=0;k<n;k++)e.children.push(el());return e}
const box=kids(el(),4),ids={townPlay:box,townBar:kids(el(),3),ui:el()};kids(box.children[0],2)
globalThis.document={getElementById:i=>ids[i]||null,createElement:el,body:{append(){},toggleAttribute(){}},documentElement:{dataset:{},hasAttribute:()=>false},querySelector:()=>null}
globalThis.requestAnimationFrame=()=>1
const T=await import(%s),scene=%s
T.mount(()=>{},()=>{},{loadWild:()=>Promise.resolve()},{})
const now=()=>[box.classList.contains('show'),T.active(),ids.ui.classList.contains('town-busy')]
T.update(scene,1,{forms:{}});const on=now();T.hide();console.log(JSON.stringify([on,now()]))'''
        f = self.town()
        view = json.dumps(f, ensure_ascii=False, default=str)
        res = subprocess.run(['node', '--input-type=module', '-e', script % (json.dumps((web/'town_games.js').as_uri()), view)],
                             capture_output=True, text=True, timeout=60)
        self.assertEqual('', res.stderr)
        self.assertEqual([[True]*3, [False]*3], json.loads(res.stdout))
        paint = (web/'game.js').read_text(encoding='utf-8').split('\nfunction paint() {', 1)[1].split('\n}\n', 1)[0]
        self.assertLess(paint.index("if (k !== 'field') field.leaveTown()"), paint.index("if (k === 'wildFight')"))

    def town(self):
        from rooms.session import Adventure
        g = Adventure()
        g.open_picker()
        g.choose(0, [0])
        g.choose(1, [1])
        f = g.field
        f.act(1, 'dismiss', None)
        s = SPOTS['game_koi']
        f.players[1].update(region=s['z'], pos=center(s['x'], s['y']), moving=False)
        f.stop(1)
        f.town_begin(1, 'koi', asked=True)
        for _ in range(300):
            f.tick(1/30)
        self.assertTrue(f.town_play[1])
        return g.view(1)

    def test_old_first_chapter_is_gone(self):
        """People and places of the old chapter one are gone, and nobody of the old chapter two is
        in the town or the station.
        """
        gone = {'lost_pup', 'lost_prints0', 'lost_prints1', 'xiaoman', 'xiaoman_tent', 'tent_keeper', 'hollow', 'hatch_nest', 'honey',
                'fruit', 'ticket_booth', 'station_bench', 'chestnut', 'old_mailbox', 'ticket_window', 'platform_bench', 'afeng'}
        self.assertFalse(gone & set(SPOTS))
        text = json.dumps([[s['name'], s.get('label', '')] for s in SPOTS.values() if s['z'] in mt.PLACES], ensure_ascii=False)
        for word in ('小满', '小枫', '归巢', '苇姨', '阿枫', '栗子'):
            self.assertNotIn(word, text)


class Asking(Town):
    """One box asks both whether they play together (field/dialogue.py, PLAY)."""
    def ask(self):
        f = self.f
        for i in (1, 0):
            s = SPOTS['game_koi']
            f.players[i].update(region=s['z'], pos=center(s['x'], s['y']), moving=False)
            f.stop(i)
        f.act(0, 'site', 'game_koi')
        self.assertEqual(['play_together']*2, [panel[0] for panel in f.panel])
        self.assertEqual([None, None], f.town_play)
        self.assertEqual(['join', 1.1], f.pledge_view()[0])  # who asked is waiting

    def hold(self, i, cmd, seconds=1.4):
        for _ in range(int(seconds/.1)):
            if self.f.panel[i]:
                self.f.act(i, 'pledge', [self.f.panel[i][1], cmd])
            self.f.tick(.1)

    def test_the_friend_joins(self):
        self.ask()
        self.hold(0, 'join')
        self.assertIsNotNone(self.f.asking)
        self.hold(1, 'join')
        self.assertEqual([0, 1], self.f.town_play[0].seats)
        self.assertIs(*self.f.town_play)
        self.assertEqual([None, None], self.f.panel)

    def test_the_room_can_be_copied_while_the_friend_thinks(self):
        """Without a copy a mistake in these seconds would cost the room (rooms/rewind.py)."""
        self.ask()
        game = Adventure()
        game.players, game.field, game.kind = self.f.players, self.f, 'field'
        self.f = rewind.Copy(game).game().field
        self.hold(1, 'join')
        self.assertEqual([0, 1], self.f.town_play[0].seats)

    def test_either_says_alone(self):
        for seat in (0, 1):
            self.setUp()
            self.ask()
            self.hold(seat, 'alone')
            self.assertEqual([0], self.f.town_play[0].seats)
            self.assertIsNone(self.f.town_play[1])
            self.assertEqual([None, None], self.f.panel)

    def test_leaving_the_question_starts_nothing(self):
        self.ask()
        self.f.act(1, 'dismiss', None)
        self.assertEqual([None]*4, [*self.f.panel, *self.f.town_play])

    def test_a_friend_who_goes_offline_is_not_waited_for(self):
        self.ask()
        self.f.offline[1] = True
        self.f.tick(.1)
        self.assertEqual([0], self.f.town_play[0].seats)


if __name__ == '__main__':
    unittest.main()
