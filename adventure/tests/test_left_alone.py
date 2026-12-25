"""Wild partners warn before they chase, turn back at quiet places and never disturb anybody who is
doing something (field/wild_moves.py)."""
import math
import unittest
from unittest import mock

from activities.map_play import SPOTS
from creatures.field_data import SKITTISH
from creatures.temperament import TELEGRAPH
from field import spacing, wild_moves
from field.wild import Field
from stories import scenes
from world import maps, north_map
from world.regions import OUTDOORS, ZONES, Z, cell, center, clear

RANCH = Z('ranch')


class LeftAlone(unittest.TestCase):
    def setUp(self):
        self.f = f = Field([dict(partner=0), dict(partner=1)], False, seed=5)
        f.sky = '晴'
        f.grace, f.cooldown = [0, 0], [0, 0]
        f.wild.clear()
        for local in f.local:
            local.clear()
        f.players[1].update(region=RANCH, pos=center(3, 3))
        self.addCleanup(spacing.quiet_cells.cache_clear)

    def quiet(self, rule):
        self.enterContext(mock.patch.object(maps, 'quiet', lambda name: rule if name == 'ranch' else None))
        spacing.quiet_cells.cache_clear()

    def open_row(self):
        """Twelve open cells in a row."""
        rows = spacing.MAPS[RANCH]['rows']
        return next((x, y) for y, row in enumerate(rows) for x in range(len(row)-12)
                    if 8 < y < len(rows)-8 and set(row[x:x+12]) <= set('.,'))

    def hunter(self, x, y, key='kangaskhan'):
        self.assertNotIn(key, SKITTISH)
        m = self.f.spawn(RANCH, list(center(x, y)), key)
        m.update(level=5, nature='', next=0)
        return m

    def play(self, seconds, m=None):
        """Emotes seen and whether a battle began."""
        seen = []
        for _ in range(int(seconds*20)):
            self.f.now += .05
            for q in list(self.f.local[RANCH].values()):
                near = self.f.players[0]
                if not self.f.fights[0]:
                    self.f.wander(q, near, .05)
            if m:
                seen.append((round(self.f.now, 2), m['emote'], tuple(m['pos'])))
        return seen

    def test_a_chase_begins_with_a_fair_warning(self):
        for key in ('kangaskhan', 'scyther'):
            with self.subTest(key):
                self.setUp()
                x, y = self.open_row()
                self.f.players[0].update(region=RANCH, pos=list(center(x, y)))
                m = self.hunter(x+3, y, key)
                seen = self.play(4, m)
                self.assertTrue(self.f.fights[0])
                self.assertGreaterEqual(TELEGRAPH, .8)
                start = tuple(center(x+3, y))
                warned = next(t for t, emote, _ in seen if emote == 3)
                moved = next(t for t, _, at in seen if at != start)
                self.assertGreaterEqual(moved-warned+1e-6, TELEGRAPH)

    def test_it_turns_back_at_a_quiet_place(self):
        x, y = self.open_row()
        self.quiet(lambda i, j: i < x+4)
        for inside in (x+3, x+5):  # in the quiet place, and outside with it in between
            with self.subTest(inside):
                p = self.f.players[0]
                p.update(region=RANCH, pos=list(center(inside, y)))
                m = self.hunter(x+7, y)
                if inside == x+5:
                    self.play(1.0, m)  # it has started, then the trainer goes in
                    p['pos'] = list(center(x+1, y))
                for _, _, at in self.play(4, m):
                    self.assertGreaterEqual(cell(at)[0], x+4)
                self.assertFalse(self.f.fights[0])
                self.f.wild.pop(m['id']), self.f.local[RANCH].pop(m['id'])

    def test_hands_on_things_and_scenes_are_not_interrupted(self):
        key, spot = next((k, s) for k, s in SPOTS.items() if s['do'] != 'seat')
        f = self.f
        f.players[0].update(region=spot['z'], pos=list(center(*spot['at'])))
        self.assertFalse(f.left_alone(0))
        f.play_at[key] = f.now
        self.assertTrue(f.left_alone(0))
        self.assertFalse(f.occupied(1))
        self.assertTrue(f.left_alone(1))  # a battle would call the friend away
        f.now += wild_moves.HANDS
        self.assertFalse(f.left_alone(0))
        with mock.patch.object(scenes, 'playing', lambda f: {RANCH+99}):
            self.assertFalse(f.left_alone(0))  # a scene somewhere else
        with mock.patch.object(scenes, 'playing', lambda f: {spot['z']}):
            self.assertTrue(f.left_alone(0))
            m = f.spawn(spot['z'], list(center(*spot['at'])), 'kangaskhan')
            f.engage(0, m)
            self.assertFalse(f.fights[0])

    def walk(self, i, seconds):
        """Time passes while this trainer stands where they are."""
        for _ in range(round(seconds/.05)):
            self.f.now += .05
            self.f.tick_idle()

    def test_whoever_stands_still_or_turns_to_somebody_is_left_in_peace(self):
        f, (x, y) = self.f, self.open_row()
        p = f.players[0]
        p.update(region=RANCH, pos=list(center(x, y)), face=2)
        m = self.hunter(x+3, y)
        self.assertFalse(f.at_rest(0))
        self.walk(0, wild_moves.STANDS+.2)  # reads the journal or the map
        self.assertTrue(f.at_rest(0))
        self.play(6, m)
        self.assertFalse(f.fights[0])
        p['pos'][0] += 3  # walks on: it warns and comes
        self.assertFalse(f.at_rest(0))
        m['next'] = 0
        self.play(4, m)
        self.assertTrue(f.fights[0])

    def test_a_chase_is_given_up_when_the_trainer_stops_or_turns_to_a_person(self):
        f, (x, y) = self.f, self.open_row()
        for stops in (True, False):
            with self.subTest(stops):
                f.fights, f.grace, f.attacked = [None, None], [0, 0], {}
                p = f.players[0]
                p.update(region=RANCH, pos=[center(x, y)[0]+stops, center(x, y)[1]], face=0)
                m = self.hunter(x+4, y)
                if stops:
                    self.walk(0, wild_moves.STANDS+.2)
                else:
                    who = f.life.residents[0]
                    self.addCleanup(setattr, who, 'z', who.z)
                    who.z, who.pos = RANCH, [p['pos'][0], p['pos'][1]+40]
                m['temper_state'] = dict(mode='charge', since=f.now, until=f.now+2)
                self.play(3, m)
                self.assertFalse(f.fights[0])
                f.wild.pop(m['id']), f.local[RANCH].pop(m['id'])

    def test_a_beaten_one_lies_in_plain_view_on_every_map(self):
        """Not under anybody's feet, not behind a tree or a wall, within a throw, and the winner looks at it."""
        f, tried, hidden = self.f, 0, []
        for z in range(OUTDOORS):
            rows = spacing.MAPS[z]['rows']
            open_ = [(x, y) for y in range(2, len(rows)-3) for x in range(2, len(rows[y])-2)
                     if clear(center(x, y), z, f.walls(0, z))]
            for n, c in enumerate(open_[::37]):
                pos = center(*c)
                f.players[0].update(region=z, pos=list(pos), face=0)
                f.players[1].update(region=z, pos=[pos[0]+(-22, 22)[n % 2], pos[1]+4])
                fell = [pos[0]+(0, 8, -14)[n % 3], pos[1]-(0, 10, 24)[n % 3]]
                m = f.spawn(z, fell if clear(fell, z, f.walls(0, z)) else list(pos), 'pidgey')
                f.knock_down(0, m)
                (x, y), tried = m['pos'], tried+1
                self.assertTrue(clear([x, y], z, f.walls(0, z)))
                self.assertLessEqual(math.dist((x, y), pos), 102)
                behind = any(not clear([x, y+d], z, f.walls(0, z)) for d in (18, 36))
                if behind or any(math.dist((x, y), p['pos']) < 26 for p in f.players):
                    hidden.append((z, c))
                f.wild.pop(m['id']), f.local[z].pop(m['id'])
        self.assertGreater(tried, 500)
        self.assertLess(len(hidden), tried*.04, hidden[:20])  # lanes and jetties of one cell

    def test_the_partner_keeps_off_a_beaten_one(self):
        f, (x, y) = self.f, self.open_row()
        f.players[0].update(region=RANCH, pos=list(center(x, y)))
        f.players[1].update(region=RANCH, pos=list(center(x+9, y)))
        self.assertEqual([None, None], f.attend_view(RANCH))
        m = self.hunter(x+2, y)
        f.knock_down(0, m)
        self.assertEqual([[round(v) for v in m['pos']], None], f.attend_view(RANCH))

    def test_a_long_quiet_time_after_a_battle_and_after_a_retreat(self):
        x, y = self.open_row()
        f = self.f
        self.assertGreaterEqual(wild_moves.BATTLE_GRACE, 120)
        for outcome in ('victory', 'retreat'):
            with self.subTest(outcome):
                f.players[0].update(region=RANCH, pos=list(center(x, y)))
                f.grace, f.attacked = [0, 0], {}
                f.engage(0, self.hunter(x+1, y))
                self.assertTrue(f.fights[0])
                f.finish(0, outcome)
                f.now += 5  # reads the result
                if f.results[0]:
                    f.close_result(0)
                over = f.now
                other = self.hunter(x+1, y, 'scyther')
                for seat in (0, 1):  # the friend too
                    f.players[seat].update(region=RANCH, pos=list(center(x, y)))
                    for after in (1, 119):
                        f.now = over+after
                        f.engage(seat, other)
                        self.assertFalse(f.fights[seat])
                self.play(.5, other)
                self.assertFalse(f.fights[0])  # does not even charge
                self.assertEqual('', f.hushed(0))
                f.start(0, other)  # but the trainer may ask for it
                self.assertTrue(f.fights[0])
                f.finish(0, 'retreat')
                f.results = [None, None]
                f.players[1].update(region=RANCH, pos=center(3, 3))

    def test_nothing_attacks_in_the_first_moments_on_a_map(self):
        f = self.f
        self.assertGreaterEqual(wild_moves.ARRIVAL_GRACE, 20)
        f.last_seen = [None, None]  # as after loading
        f.notice_arrivals()
        self.assertEqual([wild_moves.ARRIVAL_GRACE]*2, [at-f.now for at in f.grace])
        f.now += 100
        f.notice_arrivals()
        self.assertLess(max(f.grace), f.now)
        f.players[0].update(region=RANCH, pos=list(center(20, 20)))
        f.notice_arrivals()
        self.assertEqual(wild_moves.ARRIVAL_GRACE, f.grace[0]-f.now)

    def test_the_friend_is_not_called_away_either(self):
        f = self.f
        x, y = self.open_row()
        f.players[0].update(region=RANCH, pos=list(center(x, y)))
        self.assertFalse(f.left_alone(0))
        f.rest[1] = ('seat', 0)
        self.assertTrue(f.left_alone(0))
        f.offline[1] = True
        self.assertFalse(f.left_alone(0))  # nobody is there to be disturbed
        f.offline[1], f.solo = False, True
        self.assertFalse(f.left_alone(0))

    def test_another_kind_is_next(self):
        f = self.f
        x, y = self.open_row()
        f.players[0].update(region=RANCH, pos=list(center(x, y)))
        same, other = self.hunter(x+3, y), self.hunter(x+9, y, 'scyther')
        self.assertTrue(f.its_turn(same))
        f.attacked[RANCH] = ('kangaskhan', f.now)
        self.assertEqual([False, True], [f.its_turn(same), f.its_turn(other)])
        f.now += wild_moves.KIND_REST
        self.assertFalse(f.its_turn(same))
        self.play(3, same)
        self.assertFalse(f.fights[0])
        other['down'] = f.now+60  # the only other one lies on the ground
        self.assertTrue(f.its_turn(same))
        other['down'] = 0
        f.now += wild_moves.KIND_TURN
        self.assertTrue(f.its_turn(same))
        self.assertTrue(f.its_turn(dict(same, region=RANCH+1)))

    def test_every_story_says_where_its_scene_is(self):
        f = self.f
        self.assertFalse(scenes.playing(f))
        for change in (dict(bay_scene=dict(kind='x')), dict(school_scene=dict(z=RANCH)),
                       dict(egg_scene=dict(egg=mock.Mock(z=RANCH))), dict(valley_parting=lambda: True)):
            with self.subTest(change), mock.patch.multiple(f, **change):
                found = list(scenes.playing(f))
                self.assertFalse(scenes.told)
                self.assertEqual(1, len(found))
                self.assertIn(found[0], range(len(ZONES)))

    def test_the_quiet_places_of_the_north_wind_map_count(self):
        z = Z('north_wind')
        x, y = north_map.PEN[:2]
        self.assertTrue(spacing.peaceful(z, center(x, y)))
        self.assertFalse(spacing.peaceful(z, center(32, 40)))

    def test_pichu_reach_their_shelter_among_the_houses(self):
        f, town = self.f, Z('tide_town')
        u, v = ZONES[town]['rain_pichu']
        self.enterContext(mock.patch.object(maps, 'quiet', lambda name: name == 'tide_town' and (
            lambda x, y: 17 <= y <= 38 and 14 <= x <= 53)))
        spacing.quiet_cells.cache_clear()
        f.sky = '小雨'
        f.players[0].update(region=town, pos=list(center(u+6, v)))
        f.life.residents = []
        for spot in ((8, 20), (24, 8), (56, 24)):  # round houses and past doors
            with self.subTest(spot):
                self.assertTrue(clear(center(*spot), town))
                m = f.spawn(town, list(center(*spot)), 'pichu')
                for _ in range(20*150):
                    f.now += .05
                    f.wander(m, f.players[0], .05)
                self.assertLess(math.dist(m['pos'], center(u, v)), 6*24)  # not in front of a door
                f.take(m)
        self.assertFalse(f.fights[0])


if __name__ == '__main__':
    unittest.main()
