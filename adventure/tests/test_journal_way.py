"""The button "go now" in the journal really takes the player there: up to the thing in the room they are
in, or out of the door. Asked in every room of the world, from the door and from the mat itself.
"""
import json
import subprocess
import unittest
from math import dist
from pathlib import Path
from unittest import mock

from battle.encounter import member
from field.interact import GOODS
from rooms.room import Room
from stories import gym_practice
from stories.gym_practice import PLACES
from stories.lake import FIRST
from stories.ranch import CALL, CHOICE, EVIDENCE, FRAUD, HUT, RANCH
from stories.ranch_life import WEAVER, WOOL
from world.places import GYM_STAFF, SPOTS
from world.regions import GATES, MAPS, OUTDOORS, REGION_IDS, Z, cell, center, clear, counter_cell, route


class Journal(unittest.TestCase):
    def setUp(self):
        self.room = Room()
        game = self.room.game
        game.solo = True
        game.players[0]['name'], game.players[1]['name'] = '甲', '乙'
        game.open_picker()
        game.choose(0, [0])
        self.f = f = game.field
        f.panel[:] = [None, None]
        f.start_weather = lambda: None

    def stand(self, z, x, y):
        f = self.f
        for i in (0, 1):
            f.stop(i)
            f.players[i].update(region=z, pos=center(x, y))
        f.panel[:], f.life.talk[:], f.events[:] = [None, None], [None, None], [None, None]
        f.arrived[0], f.exit_used[0] = -9, None

    def walk(self, until, seconds=25):
        f = self.f
        for _ in range(int(seconds*20)):
            f.tick(.05)
            if until():
                return True
        return False


class Rooms(Journal):
    def setUp(self):
        super().setUp()
        self.f.seen[0].update({key: '胜利' for key in GYM_STAFF})  # or they challenge on the way

    def go(self, z, goal, start, until):
        """Presses the button with this goal, standing at start."""
        self.stand(z, *start)
        with mock.patch.object(self.f, 'travel_view', lambda i: dict(goal=goal)):
            self.f.act(0, 'goal', None)
        return self.walk(until)

    def starts(self, z):
        gate = GATES[z][0]
        mat = gate['x'], gate['y']
        return [q for q in (mat, (mat[0], mat[1]-1), (mat[0], mat[1]+1)) if clear(center(*q), z)]

    def test_out_of_every_room(self):
        for z in range(OUTDOORS, len(MAPS)):
            self.setUp()  # some rooms begin a scene of their own, which goes on in the next one
            f = self.f
            for start in self.starts(z):
                with self.subTest(room=REGION_IDS[z], start=start):
                    goal = dict(id='nowhere', z=GATES[z][0]['to'], x=5, y=5, via=0)
                    if any(shut(f, GATES[z][0]) for shut in _shuts()):
                        continue
                    self.assertTrue(self.go(z, goal, start, lambda: f.players[0]['region'] != z))

    def test_out_of_a_room_and_on_to_the_goal(self):
        """One press in the journal, with nothing patched: out of the door and all the way."""
        for room, start in (('room.lighthouse', (4, 6)), ('room.bakery', (5, 6)), ('room.tackle_shop', (4, 4))):
            self.setUp()
            f = self.f
            with self.subTest(room):
                z = Z(room)
                town = GATES[z][0]['to']
                goal = dict(id='tide_practice', z=town, x=44, y=9)  # at the other end of the town
                self.stand(z, *start)
                f.travel_view = lambda i: dict(goal=dict(goal, **({'via': 0} if f.players[0]['region'] == z else {})))
                f.act(0, 'goal', None)
                self.assertTrue(self.walk(lambda: f.players[0]['region'] == town
                                          and dist(f.players[0]['pos'], center(44, 9)) < 60, 60), f.players[0])

    def test_up_to_what_there_is_to_look_at(self):
        for z in range(OUTDOORS, len(MAPS)):
            self.setUp()  # some rooms begin a scene of their own, which goes on in the next one
            f = self.f
            x, y = MAPS[z]['inspect']
            for start in self.starts(z):
                with self.subTest(room=REGION_IDS[z], start=start):
                    self.assertTrue(self.go(z, dict(id='nowhere', z=z, x=x, y=y), start,
                                            lambda: dist(f.players[0]['pos'], center(x, y)) < 46))

    def test_up_to_every_counter_and_whatever_stands_in_the_middle(self):
        for z in range(OUTDOORS, len(MAPS)):
            self.setUp()  # some rooms begin a scene of their own, which goes on in the next one
            f = self.f
            cells = [counter_cell(z)] if z-OUTDOORS in GOODS else []
            self.stand(z, *self.starts(z)[0])
            f.tick(.05)  # the puzzle of a gym closes part of it
            # A thing in the wall, or a cell nobody can stand on: they stop beside it.
            rows = MAPS[z]['rows']
            free = {tuple(cell(p)) for p in (center(a, b) for b, r in enumerate(rows[:24]) for a in range(min(24, len(r))))
                    if clear(p, z)}
            solid = [(a, b-1) for a, b in sorted(free) if (a, b-1) not in free and [a, b-1] != list(MAPS[z]['inspect'])
                     and route(center(*self.starts(z)[0]), center(a, b), z, travel=True, blocked=f.walls(0, z))]
            for x, y in cells+solid[:1]:
                with self.subTest(room=REGION_IDS[z], at=(x, y)):
                    self.assertTrue(self.go(z, dict(id='nowhere', z=z, x=x, y=y), self.starts(z)[0],
                                            lambda: dist(f.players[0]['pos'], center(x, y)) < 60))


class Nearby(unittest.TestCase):
    def test_the_list_is_short_and_begins_with_what_is_new_and_near(self):
        guide = (Path(__file__).resolve().parents[1]/'web/field/guide.js').read_text(encoding='utf-8')
        code = guide[guide.index('const NEARBY'):guide.index('// Whether there is a way')].replace('export ', '')
        spots = [dict(id=n, x=n, y=0, done=n < 3, hidden=n == 5) for n in range(12)]
        run = subprocess.run(['node', '-e', code+'console.log(JSON.stringify(nearest(%s,[12,12]).map(s=>s.id)))'
                              % json.dumps(spots)], capture_output=True, text=True, timeout=60)
        self.assertEqual('', run.stderr)
        self.assertEqual([3, 4, 6, 7], json.loads(run.stdout))


def _shuts():
    from stories.registry import hooks
    return hooks('shuts')


class Ranch(Journal):
    def setUp(self):
        super().setUp()
        self.f.tide_story['active'] = True
        self.f.seen[0]['tide'] = '胜利'
        self.f.flags['road'] = '让开了'
        self.f.reached_zones()

    def goal(self):
        return self.f.goal(0)

    def test_the_hut_from_the_yard_to_the_bell(self):
        f = self.f
        f.flags[CHOICE] = 'refused'
        f.seen[0][CALL] = 1
        self.stand(RANCH, 32, 27)
        self.assertEqual('牧人小屋', self.goal()['name'])
        f.act(0, 'goal', None)
        self.assertTrue(self.walk(lambda: f.players[0]['region'] == HUT))
        self.walk(lambda: False, 1)
        self.assertIn('羊铃', self.goal()['hint'])  # it hangs before their eyes now
        f.act(0, 'goal', None)
        self.assertTrue(self.walk(lambda: f.panel[0]))
        self.assertEqual(EVIDENCE, f.panel[0][0])
        f.act(0, 'dismiss', None)
        self.assertEqual(FRAUD, self.goal()['id'])
        f.act(0, 'goal', None)
        self.assertTrue(self.walk(lambda: f.players[0]['region'] == RANCH))

    def test_the_journal_knows_no_more_than_the_player(self):
        f = self.f
        self.stand(RANCH, 8, 24)
        said = []

        def reads():
            goal = self.goal()
            said.append(goal['name'])
            return goal['name']+goal.get('hint', '')
        for word in ('阿响', '小卷', '阿牧', '小羊', '羊铃'):
            self.assertNotIn(word, reads())
        f.seen[0][CALL] = 1
        for word in ('阿响', '小卷', '阿牧', '羊铃'):
            self.assertNotIn(word, reads())
        f.seen[0][FRAUD] = f.flags[CHOICE] = 'refused'
        for word in ('小卷', '阿牧', '羊铃', '打盹'):
            self.assertNotIn(word, reads())
        f.flags[EVIDENCE] = '1'
        self.assertIn('阿牧', reads())
        f.flags[FRAUD] = '1'
        self.assertEqual('wind', self.goal()['id'])
        f.seen[0]['wind'] = '胜利'
        self.assertEqual(FIRST, self.goal()['id'])
        self.assertNotIn('水君', reads())
        self.assertNotIn('铃野', reads())  # she has not told them yet
        f.seen[0]['wind_after'] = 1
        self.assertIn('风味道不对', reads())
        self.assertGreaterEqual(len(set(said)), 5)

    def test_names_in_the_list_come_with_the_people(self):
        f = self.f
        self.stand(RANCH, 30, 26)
        names = lambda: {s['id']: s['name'] for s in f.trip_view(0)['spots']} if hasattr(f, 'trip_view') else {
            s['id']: s['name'] for s in self.decorated()}
        self.assertFalse({'阿响', '小卷', '数羊的大麦', '老羊白糖'} & set(names().values()))
        f.flags.update({CHOICE: 'refused', EVIDENCE: '1', 'farm_heard': '1'})
        self.assertLessEqual({'阿响', '小卷', '数羊的大麦', '老羊白糖'}, set(names().values()))

    def decorated(self):
        spots = [dict(s) for s in self.f.spots_for(0, RANCH)]
        from stories.registry import hooks
        for decorate in hooks('decorate'):
            decorate(self.f, 0, spots)
        return spots

    def test_all_the_wool_leads_to_granny(self):
        f = self.f
        self.stand(RANCH, 30, 26)
        f.flags.update({k: '1' for k in WOOL[:2]})
        self.assertNotEqual(WEAVER, self.goal()['id'])
        f.flags[WOOL[2]] = '1'
        self.assertEqual(WEAVER, self.goal()['id'])
        f.act(0, 'goal', None)
        self.assertTrue(self.walk(lambda: f.players[0]['region'] == SPOTS[WEAVER]['z']))
        self.walk(lambda: False, 1)
        f.act(0, 'goal', None)
        self.assertTrue(self.walk(lambda: f.panel[0]))
        self.assertEqual(WEAVER, f.panel[0][0])
        # In the middle of the other matter that one comes first.
        f.flags[CHOICE] = 'refused'
        self.assertEqual(EVIDENCE, self.goal()['id'])
        f.flags.update({FRAUD: '1', 'farm_blanket': 'ewe'})
        self.assertNotEqual(WEAVER, self.goal()['id'])


class Defeat(Journal):
    """Lost in a gym: the journal leads to the wild ones, until they are up to it."""
    def setUp(self):
        super().setUp()
        self.f.tide_story['active'] = True
        self.f.seen[0]['tide'] = '胜利'
        self.f.flags.update({'road': '1', CHOICE: 'refused', EVIDENCE: '1', FRAUD: '1'})

    def lose(self, gym='wind', outcome='B'):
        trial = mock.Mock(site=SPOTS[gym], seats=[0], duel=False)
        gym_practice.after_battle(self.f, trial, outcome)

    def test_every_place_can_be_walked_to(self):
        for gym, place in PLACES.items():
            z, x, y = place.grass
            door = next(g for g in GATES[z] if g['to'] == SPOTS[gym]['z'])
            self.assertTrue(route(center(door['x'], door['y']+1), center(x, y), z, travel=True), gym)
            self.assertGreater(place.trained, 3)

    def test_the_way_from_the_leader_to_the_grass(self):
        f, z = self.f, SPOTS['wind']['z']
        self.stand(z, 12, 6)
        f.flags['gym_open:wind'] = '1'
        self.assertNotIn('hint', self.goal())
        self.lose()
        goal = self.goal()
        self.assertEqual('wind', goal['id'])
        self.assertIn('毽子草', goal['hint'])
        # Without one that does well against her it leads to the meadow, to one that is about today.
        x, y = goal['x'], goal['y']
        self.assertEqual(Z('windmill_meadow'), goal['z'])
        self.assertIn((x, y), {cell(m['home']) for m in f.local[goal['z']].values() if m['key'] == 'hoppip'})
        self.catch('hoppip', 4)
        goal = self.goal()
        self.assertEqual((RANCH, *PLACES['wind'].grass[1:]), (goal['z'], goal['x'], goal['y']))
        f.act(0, 'goal', None)
        self.assertTrue(self.walk(lambda: f.players[0]['region'] == RANCH))
        self.walk(lambda: False, 1)
        for start in (None, (30, 40)):  # from the door, and from the other end of the ranch
            if start:
                self.stand(RANCH, *start)
            f.act(0, 'goal', None)
            x, y = PLACES['wind'].grass[1:]
            self.assertTrue(self.walk(lambda: dist(f.players[0]['pos'], center(x, y)) < 30, 60))

    def catch(self, key, level):
        self.f.add_mon(0, member(key, level, 9))

    def train(self, *levels):
        f = self.f
        for n, level in zip(f.party[0], levels):
            f.books[0][n]['level'] = level

    def test_without_one_about_it_leads_to_where_they_live(self):
        f = self.f
        z = Z('windmill_meadow')
        f.local[z] = {k: m for k, m in f.local[z].items() if m['key'] != 'hoppip'}
        self.stand(RANCH, 30, 26)
        self.lose()
        goal = self.goal()
        self.assertEqual(PLACES['wind'].home, (goal['z'], goal['x'], goal['y']))

    def test_a_new_partner_is_enough_where_no_helper_is_named(self):
        f, plain = self.f, gym_practice.Practice(13, PLACES['wind'].grass, 'x')
        with mock.patch.dict(PLACES, wind=plain):
            self.stand(RANCH, 30, 26)
            self.lose()
            self.assertTrue(gym_practice.untrained(f, 0, 'wind'))
            self.assertEqual(plain.grass, tuple(self.goal()[k] for k in 'zxy'))
            self.catch('sentret', 3)
            self.assertFalse(gym_practice.untrained(f, 0, 'wind'))

    def test_the_companion_offers_to_come_along(self):
        for coop, played in ((False, True), (True, False)):
            with self.subTest(coop=coop):
                self.setUp()
                f, z = self.f, SPOTS['wind']['z']
                f.solo = True
                self.stand(z, 12, 6)
                f.players[1].update(region=z, pos=center(13, 6))
                trial = mock.Mock(site=SPOTS['wind'], seats=[0], duel=False, coop=coop)
                with mock.patch.object(f, 'speak_up') as said:
                    gym_practice.after_battle(f, trial, 'B')
                    f.results[0] = {'result': 'defeat'}
                    gym_practice.tick(f, .1)
                    f.now += 20
                    gym_practice.tick(f, .1)
                    said.assert_not_called()  # the result is still on the screen
                    f.results[0] = None
                    gym_practice.tick(f, .1)
                    f.now += gym_practice.OFFER_AFTER
                    for _ in range(3):
                        gym_practice.tick(f, .1)
                    self.assertEqual(played, said.called)
                    self.assertLessEqual(said.call_count, 1)
                self.assertIn(f.partner_name(0), self.goal()['hint'])

    def test_the_offer_is_dropped_by_the_next_battle(self):
        f, z = self.f, SPOTS['wind']['z']
        f.solo = True
        self.stand(z, 12, 6)
        trial = mock.Mock(site=SPOTS['wind'], seats=[0], duel=False, coop=False)
        for how in ('starts', 'won'):
            with self.subTest(how), mock.patch.object(f, 'speak_up') as said:
                gym_practice.after_battle(f, trial, 'B')
                gym_practice.tick(f, .1)
                if how == 'won':
                    gym_practice.after_battle(f, trial, 'A')
                else:
                    f.fights[0] = trial
                    gym_practice.tick(f, .1)
                    f.fights[0] = None
                f.now += 20
                gym_practice.tick(f, .1)
                gym_practice.tick(f, .1)
                said.assert_not_called()

    def test_a_released_helper_is_no_helper(self):
        self.stand(RANCH, 30, 26)
        self.lose()
        self.catch('hoppip', 5)
        self.assertEqual(RANCH, self.goal()['z'])
        n = len(self.f.books[0])-1
        self.f.books[0][n]['released'] = True
        self.f.party[0].remove(n)
        self.assertEqual(Z('windmill_meadow'), self.goal()['z'])

    def test_fewer_than_three_hear_of_one_more(self):
        self.stand(RANCH, 30, 26)
        self.lose()
        self.catch('hoppip', 10)
        self.train(10, 10)
        self.assertTrue(gym_practice.untrained(self.f, 0, 'wind'))
        self.assertIn('再抓一只', self.goal()['hint'])
        self.catch('sentret', 3)
        self.assertFalse(gym_practice.untrained(self.f, 0, 'wind'))

    def test_one_who_waits_at_home_is_brought_along(self):
        self.stand(RANCH, 30, 26)
        self.lose()
        self.catch('hoppip', 5)
        self.f.party[0].pop()
        self.assertEqual(1, len(self.f.party[0]))
        self.assertIn('再带上一只', self.goal()['hint'])
        self.assertNotIn('抓', self.goal()['hint'])

    def test_losing_again_with_a_trained_team_brings_it_back(self):
        f = self.f
        self.stand(RANCH, 30, 26)
        self.catch('hoppip', 7)
        self.catch('sentret', 7)
        self.train(7, 7, 7)
        for total in (21, 24, 27):
            self.lose()
            self.assertTrue(gym_practice.untrained(f, 0, 'wind'), total)
            kept = gym_practice.EPISODE.save(f)
            gym_practice.load(f, json.loads(json.dumps(kept)))
            self.train(*[total//3+1]*3)
            self.assertFalse(gym_practice.untrained(f, 0, 'wind'), total)
        # At the level cap nothing is left to train, with the helper; without, there is still the helper.
        self.assertEqual(30, 3*f.level_cap(0))
        self.lose()
        self.assertFalse(gym_practice.untrained(f, 0, 'wind'))
        f.gym_defeats[0].clear()
        hoppip = f.books[0][f.party[0][1]]
        hoppip['key'] = hoppip['form'] = 'sentret'
        self.lose()
        self.assertTrue(gym_practice.untrained(f, 0, 'wind'))
        self.assertEqual(Z('windmill_meadow'), self.goal()['z'])

    def goal(self):
        return self.f.goal(0)

    def test_it_ends_with_a_trained_team_or_the_badge(self):
        place = PLACES['wind']
        for end in ('helped', 'level', 'badge'):
            with self.subTest(end):
                self.setUp()
                f = self.f
                self.stand(RANCH, 30, 26)
                self.lose()
                self.assertTrue(gym_practice.untrained(f, 0, 'wind'))
                self.assertFalse(gym_practice.untrained(f, 1, 'wind'))
                self.catch('sentret' if end != 'helped' else 'hoppip', 3)
                self.catch('sentret', 3)
                self.train(3, 3, 3)
                self.assertTrue(gym_practice.untrained(f, 0, 'wind'))  # just any partner is no answer
                if end == 'badge':
                    f.seen[0]['wind'] = '胜利'
                else:
                    total = place.helped if end == 'helped' else place.trained
                    self.train(total//3, total//3, total-total//3*2-1)
                    self.assertTrue(gym_practice.untrained(f, 0, 'wind'))
                    self.train(total//3, total//3, total-total//3*2)
                self.assertFalse(gym_practice.untrained(f, 0, 'wind'))
                if end == 'helped':  # one just caught would lose, and so would one left on the bench
                    self.train(9, 4, 8)
                    self.assertTrue(gym_practice.untrained(f, 0, 'wind'))
                    self.train(9, 5, 7)
                    self.assertFalse(gym_practice.untrained(f, 0, 'wind'))
                    self.catch('sentret', 3)
                    f.party[0][1], f.party[0][3] = f.party[0][3], f.party[0][1]
                    self.assertTrue(gym_practice.untrained(f, 0, 'wind'))

    def test_only_a_defeat_counts_and_the_save_keeps_it(self):
        f = self.f
        for outcome in ('A', 'draw', 'retreat'):
            self.lose(outcome=outcome)
        self.assertEqual([{}, {}], f.gym_defeats)
        self.lose()
        kept = gym_practice.EPISODE.save(f)
        gym_practice.start(f)
        gym_practice.load(f, kept)
        self.assertTrue(gym_practice.untrained(f, 0, 'wind'))
        for bad in (None, [], {}, [1, 2], [{'wind': 'x'}, {'nogym': 3}]):
            gym_practice.load(f, bad)
            self.assertEqual([{}, {}], f.gym_defeats)


if __name__ == '__main__':
    unittest.main()
