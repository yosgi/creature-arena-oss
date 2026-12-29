"""The button "go now" in the journal really takes the player there: up to the thing in the room they are
in, or out of the door. Asked in every room of the world, from the door and from the mat itself.
"""
import collections
import importlib.util
import json
import random
import subprocess
import unittest
from math import dist
from pathlib import Path
from unittest import mock

from battle.encounter import member
from field.interact import GOODS
from field.spacing import open_sites
from field.staging import walkable
from rooms.room import Room
from activities.gym_puzzles import LINES
from battle.readiness import GOALS
from battle.trials import difficulty
from creatures.field_data import FORMS
from stories import gym_practice, valley
from stories.bay_data import BRIGADE
from stories.gym_practice import PLACES
from stories.lake import FIRST
from stories.registry import hooks
from stories.ranch import CALL, CHOICE, EVIDENCE, FRAUD, HUT, RANCH
from stories.ranch_life import WEAVER, WOOL
from world.places import GYM_STAFF, SPOTS
from world.regions import GATES, LAKE_ISLAND_CELLS, MAPS, OUTDOORS, REGION_IDS, Z, ROOMS, cell, center, clear, counter_cell, neighbours, route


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


class Answers(Journal):
    """"Go now" goes, or says in one line why not: on the island of the lake and in the water nothing happened."""
    def press(self):
        f = self.f
        f.notices[0] = None
        f.act(0, 'goal', None)
        going = bool(f.walk_to[0] or f.paths[0] or f.panel[0] or f.departing[0])
        return going, f.notices[0] and f.notices[0][1]

    def test_every_press_is_answered(self):
        f, lake = self.f, Z('starfall_lake')
        goal = dict(id='x', z=lake, x=38, y=22, name='x')
        with mock.patch.object(type(f), 'goal', lambda f, i, home=None: dict(goal)):
            self.stand(lake, 36, 24)
            self.assertEqual((True, None), self.press())
            f.stop(0)
            # On its very cell while it is not there: a way of no length is no way.
            self.stand(lake, 38, 22)
            self.assertEqual('就在这儿了，四处看看吧。', self.press()[1])
            f.stop(0)
            f.players[0]['pos'] = center(*sorted(LAKE_ISLAND_CELLS)[0])
            self.assertEqual((False, '从这里走不过去。先看看怎么过这片水吧。'), self.press())
            self.assertIsNone(f.on_way[0])
            f.players[0]['ride'] = dict(form='lapras', ph='ride', seat=0, z=lake, at=f.players[0]['pos'], since=0)
            self.assertEqual((False, '还在水上呢。先靠岸，再走过去。'), self.press())


class TrueReasons(unittest.TestCase):
    """What "go now" says when nobody goes: "a way over this water" was heard on dry sand and in a gym."""
    WATER, GYM = '从这里走不过去。先看看怎么过这片水吧。', '道馆里的机关还挡着路。先想办法打开它。'

    def setUp(self):
        spec = importlib.util.spec_from_file_location('stage_server', Path(__file__).resolve().parents[1]/'tools/stage/server.py')
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        self.stage = module.Stage(dict(rooms={}))
        self.stage.new(False)

    def press(self, zone, at, friend=None):
        f = self.stage.f
        self.stage.quiet()
        f.on_way, f.staff_approach, f.departing, f.notices = [None]*2, [None]*2, [None]*2, [None]*2
        for i in (0, 1):
            f.stop(i)
            f.players[i].update(region=zone, pos=list(friend if i and friend else at))
        f.now += .01
        f.act(0, 'goal', None)
        going = f.walk_to[0] or f.paths[0] or f.panel[0] or f.departing[0] or f.fights[0] or f.players[0]['region'] != zone
        return bool(going), f.notices[0] and f.notices[0][1]

    def test_a_hut_is_watered_from_its_wall_and_that_is_there(self):
        """Seen in play: its middle is three steps away, but its wall is what one waters."""
        self.stage.scene('bay-brigade')
        f = self.stage.f
        f.flags[BRIGADE] = '1'
        house, goal = 'bay_house3', f.goal(0)
        self.assertEqual(house, goal['id'])
        left, top, right, bottom = f.nearest(0, house)['body']
        said = set()
        for x in range(left-30, right+31, 6):
            for y in (top-20, bottom+20):
                if clear([x, y], goal['z'], f.walls(0, goal['z'])):
                    f.bay_work.clear()
                    going, note = self.press(goal['z'], [x, y], friend=[left-60, bottom+40])
                    said.add(note)
                    self.assertTrue(going or note, (x, y))
        self.assertTrue(any(said))
        self.assertNotIn(self.WATER, said)

    def test_a_closed_gym_names_its_devices(self):
        f = self.stage.f
        self.stage.station(0)
        for key, room in (('wind', 'room.wind_gym'), ('tide', 'room.tide_gym')):
            for row in f.seen:
                row.pop(key, None)
            with mock.patch.object(type(f), 'goal', lambda f, i, home=None: dict(SPOTS[key], id=key)):
                g = GATES[Z(room)][0]
                self.assertEqual((False, self.GYM), self.press(Z(room), center(g['x'], g['y']-1)))
                f.gym_room(0).unlock('')
                self.assertTrue(self.press(Z(room), center(g['x'], g['y']-1))[0])

    def test_on_every_map_they_go_or_the_reason_is_true(self):
        dice, met = random.Random(3), collections.Counter()
        for part in range(7):
            self.stage.new(False)
            self.stage.station(part)
            f = self.stage.f
            for zone in range(len(MAPS)):
                if (zone if zone < OUTDOORS else ROOMS[zone-OUTDOORS][0]) not in f.story_regions():
                    continue
                walls = f.walls(0, zone)
                ground = sorted(walkable([q for g in GATES[zone] if (g['x'], g['y']) not in walls
                                          for q in neighbours(g['x'], g['y']) if clear(center(*q), zone, walls)], zone, walls))
                for at in dice.sample(ground, min(8, len(ground))):
                    for i in (0, 1):
                        f.players[i].update(region=zone, pos=center(*at))
                    if not f.goal(0):
                        continue
                    going, note = self.press(zone, center(*at))
                    where = part, REGION_IDS[zone], at, f.goal(0)['id'], note
                    seated = any(sits(f, 0) for sits in hooks('seated'))
                    self.assertTrue(going or note or seated or f.staged(0), where)
                    self.assertNotEqual(self.WATER, note, where)  # all of this ground is joined to an exit
                    if not going and note == self.GYM:
                        self.assertFalse(f.gym_room(0).open, where)
                    met[going] += 1
        self.assertGreater(met[True], 20*met[False])


class Warned(Journal):
    def test_no_walk_by_itself_leads_under_the_raging_gyarados(self):
        """"Stay off the pier!" said the people, and "go now" to the other shore led along it."""
        f, z = self.f, SPOTS['bay_mast']['z']
        for goes in (lambda: f.act(0, 'site', 'bay_east'), lambda: f.act(0, 'goal', None)):
            self.stand(z, 38, 38)
            f.flags.update(bay_met='1')
            with mock.patch.object(f, 'travel_view', lambda i: dict(goal=dict(SPOTS['bay_east'], id='bay_east'))):
                goes()
            self.assertTrue(f.paths[0])
            seen = set()
            self.assertTrue(self.walk(lambda: seen.add(cell(f.players[0]['pos'])) or not f.paths[0]))
            self.assertIn((58, 37), {(x+a, y+b) for x, y in seen for a in (-1, 0, 1) for b in (-1, 0, 1)})
            self.assertFalse(seen & {(47, y) for y in range(35, 41)})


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

    def test_a_place_nobody_has_been_to_is_only_named(self):
        """The journal told of a burning village before anybody had seen the smoke."""
        f, bay = self.f, Z('shipwreck_bay')
        self.stand(Z('fog_woods'), 20, 20)
        with mock.patch.object(type(f), 'chapter_goal', lambda f, *a: 'bay_aunt'), \
                mock.patch('field.signs.hooks', lambda kind: []):
            self.assertEqual('沉船湾', f.goal(0)['name'])
            f.visited[0].append(bay)
            self.assertEqual(SPOTS['bay_aunt']['name'], f.goal(0)['name'])

    def test_somebody_is_a_stranger_until_spoken_to(self):
        f = self.f
        self.stand(RANCH, 30, 26)
        people = lambda: [s for s in f.trip_view(0)['spots'] if 'trainer' in s]
        first = next(s for s in people() if s.get('stranger'))
        f.players[0]['pos'] = center(first['x'], first['y'])
        f.visit(0, first['id'])
        self.assertNotIn('stranger', next(s for s in people() if s['id'] == first['id']))
        # And whoever spoke in a scene that began by itself.
        other = next(s for s in people() if s.get('stranger'))
        f.panel[0] = f.panel[1] = ('scene', 1)
        with mock.patch.object(type(f), 'point_of', lambda f, i: dict(dialogue=[dict(speaker=other['name'], text='喂！')])):
            f.meet_speakers(0)
        f.panel[:] = [None, None]
        self.assertNotIn('stranger', next(s for s in people() if s['id'] == other['id']))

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
            door = next((g for g in GATES[z] if g['to'] == SPOTS[gym]['z']), GATES[z][0])
            self.assertTrue(route(center(door['x'], door['y']+1), center(x, y), z, travel=True), gym)
            self.assertIn(gym, GOALS)
            self.assertGreater(len([q for q in open_sites(z) if cell(q) in gym_practice.around(*place.grass)]), 15)

    def test_the_twin_gym_sends_to_the_wood_behind_the_town(self):
        """Nobody can go there alone, so nothing says so, and the companion comes along by herself."""
        f = self.f
        for i in (0, 1):
            f.seen[i]['wind'] = '胜利'
        self.catch('sentret', 9)
        self.catch('hoppip', 9)
        self.train(9, 9, 9)
        self.lose('maple')
        level = GOALS['maple'].level
        for solo in (True, False):
            with self.subTest(solo=solo):
                f.solo = solo
                self.train(9, 9, 9)
                place = gym_practice.goal_location(f, 0, 'maple')
                self.assertEqual(PLACES['maple'].grass[0], place['z'])
                self.assertIn(f'都到 {level} 级再去道馆', str(place['next']))
                self.assertIn('枫林', str(place['next']))
                self.train(level, level, level)
                place = gym_practice.goal_location(f, 0, 'maple')
                self.assertEqual(SPOTS['maple']['z'], place['z'])
                self.assertNotIn('独自', str(place['next']))
                self.assertNotIn('邀请同伴', str(place['next']))
        f.now += gym_practice.CHECK
        self.train(9, 9, 9)
        gym_practice.restock(f, 0, 'maple')
        self.assertEqual(gym_practice.STOCK, len(gym_practice.wild_ones(f, *gym_practice.fitting(f, 0, 'maple'))))

    def test_after_ninetales_the_journal_says_where_to_train_and_lets_go_again(self):
        f, z = self.f, Z('red_rock_valley')
        self.stand(z, 30, 32)
        f.valley_phase = lambda: 'choice'
        f.flags[valley.CHOICE] = 'stop'
        at = lambda: next(s for s in (h(f, 0, 'village') for h in hooks('goal_location')) if s)
        self.assertEqual('village', at()['id'])
        self.assertNotIn('next', at())
        self.lose('village')
        self.assertIsNone(f.gym_offer)  # no "next time take me along" at such a moment
        self.assertIn('去见九尾', str(at()['next']))
        self.assertNotIn('道馆', str(at()['next']))
        self.assertEqual(z, at()['z'])
        level = GOALS['village'].level
        self.catch('sentret', level)
        self.catch('hoppip', level)
        self.train(level, level, level)
        self.assertNotIn('next', at())
        self.train(1, 1, 1)
        f.flags['village'] = valley.LEAVE  # decided otherwise: nothing to train for
        f.valley_phase = lambda: 'kept'
        self.assertFalse(gym_practice.untrained(f, 0, 'village'))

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
        f.tick(.05)
        goal = self.goal()
        self.assertEqual(RANCH, goal['z'])
        spot = goal['x'], goal['y']
        self.assertIn(spot, gym_practice.around(*PLACES['wind'].grass))
        f.act(0, 'goal', None)
        self.assertTrue(self.walk(lambda: f.players[0]['region'] == RANCH))
        self.walk(lambda: False, 1)
        for start in (None, (30, 40)):  # from the door, and from the other end of the ranch
            if start:
                self.stand(RANCH, *start)
            f.act(0, 'goal', None)
            self.assertTrue(self.walk(lambda: dist(f.players[0]['pos'], center(*spot)) < 60, 60))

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

    def test_a_new_partner_alone_is_no_answer(self):
        """The label at the gym would still say strong."""
        self.stand(RANCH, 30, 26)
        self.f.seen[0].pop('tide')
        self.lose('tide')
        for _ in range(3):
            self.assertTrue(gym_practice.untrained(self.f, 0, 'tide'))
            self.catch('sentret', 3)
        self.train(5, 5, 5)
        self.assertFalse(gym_practice.untrained(self.f, 0, 'tide'))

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

    def test_fewer_than_three_hear_how_many_more(self):
        self.stand(RANCH, 30, 26)
        self.lose()
        self.catch('hoppip', 10)
        self.train(10, 10)
        self.assertTrue(gym_practice.untrained(self.f, 0, 'wind'))
        self.assertIn('还少 1 只。抓来', self.goal()['hint'])
        self.catch('sentret', 8)
        self.assertFalse(gym_practice.untrained(self.f, 0, 'wind'))

    def test_one_who_waits_at_home_is_brought_along(self):
        self.stand(RANCH, 30, 26)
        self.lose()
        self.catch('hoppip', 5)
        self.f.party[0].pop()
        self.assertEqual(1, len(self.f.party[0]))
        hint = self.goal()['hint']
        self.assertIn('让毽子草也上场', hint)
        self.assertNotIn('抓', hint)
        self.f.books[0][0]['key'] = self.f.books[0][0]['form'] = 'hoppip'
        self.assertIn('还少 2 只。带上在家的伙伴', self.goal()['hint'])

    def label(self, gym='wind'):
        f, s = self.f, SPOTS[gym]
        return [difficulty(f, 0, s['form'], s['level'], site=s, coop=coop) for coop in (False, True)]

    def test_label_journal_and_leader_judge_alike(self):
        """Among others the teams of a player who was told to go at 6, 8, 7 and to train at 8, 8, 7, 8."""
        f = self.f
        self.stand(RANCH, 30, 26)
        self.lose()
        self.catch('hoppip', 5)
        self.catch('sentret', 5)
        self.catch('pidgey', 5)
        hoppip, name = f.books[0][1], FORMS[f.books[0][0]['form']]
        for levels, ready, words in (((6, 8, 7, 7), False, name+' 6 级、'+FORMS['sentret']+' 7 级。'),
                                     ((8, 8, 7, 7), False, '还没到的：'+FORMS['sentret']+' 7 级。'),
                                     ((8, 8, 7, 8), False, '换'+FORMS['pidgey']+'上场'),
                                     ((9, 9, 6, 6), False, '6 级'), ((8, 8, 8, 5), True, '都到 8 级了'),
                                     ((10, 10, 10, 5), True, '都到 8 级了')):
            with self.subTest(levels):
                self.train(*levels)
                self.assertEqual('medium' if ready else 'strong', self.label()[0])
                self.assertEqual(not ready, gym_practice.untrained(f, 0, 'wind'))
                line = str(gym_practice.leader_line(f, 'wind', [0]))
                self.assertEqual(ready, not line)
                self.assertNotIn('抓', line)
                self.assertIn(words, self.goal()['hint'])
                self.assertEqual(ready or '换' in words, self.goal()['z'] == SPOTS['wind']['z'])
                self.lose()  # another defeat changes nothing about what they need
                self.assertIn(words, self.goal()['hint'])
        # Without a Hoppip it takes the level cap; the way that is told is the Hoppip.
        hoppip['key'] = hoppip['form'] = 'sentret'
        self.train(9, 9, 9)
        self.assertEqual(('strong', True), (self.label()[0], gym_practice.untrained(f, 0, 'wind')))
        self.assertIn('抓一只', str(gym_practice.leader_line(f, 'wind', [0])))
        self.assertIn('去风车草原上抓一只', self.goal()['hint'])
        self.train(*[f.level_cap(0)]*3)
        self.assertEqual(('medium', False), (self.label()[0], gym_practice.untrained(f, 0, 'wind')))

    def test_the_leader_does_not_send_for_a_hoppip_that_fought(self):
        f, z = self.f, SPOTS['wind']['z']
        for team, line in (((), '抓一只'), (('hoppip', 'sentret'), '都练到 8 级'), (None, '歇口气')):
            with self.subTest(line):
                if team is None:
                    self.train(8, 8, 8)
                for key in team or ():
                    self.catch(key, 6)
                self.stand(z, 12, 6)
                self.lose()
                room = f.gym_room(0)
                f.gym_after[0] = ('wind', 'won', 'wind', [0])
                with mock.patch.object(room, 'ready', return_value=True):
                    f.gym_result(0)
                self.assertIn(line, str(room.stage['line']))
                self.assertEqual(not team and team is not None, '抓' in str(room.stage['line']))

    def both(self, mine, theirs, helper=True):
        """Two trainers with teams of these levels; the wind gym has been lost together."""
        self.setUp()
        f = self.f
        f.solo = False
        for i, levels in enumerate((mine, theirs)):
            for key in ('hoppip' if helper else 'sentret', 'sentret')[:len(levels)-1]:
                f.add_mon(i, member(key, 3, 9))
            for n, level in zip(f.party[i], levels):
                f.books[i][n]['level'] = level
        f.seen[1]['tide'] = '胜利'
        self.stand(RANCH, 30, 26)
        gym_practice.after_battle(f, mock.Mock(site=SPOTS['wind'], seats=[0, 1], duel=False), 'B')
        return str(gym_practice.leader_line(f, 'wind', [0, 1]))

    def test_after_a_battle_together_all_agree(self):
        f, sevens, eights = self.f, (7, 7, 7), (8, 8, 8)
        for mine, theirs, who, hints in ((sevens, sevens, 0, ('都到 8 级再去', '都到 8 级再去')),
                                         (eights, (3, 3, 3), 1, ('也练到 8 级，一起去更稳', '都到 8 级再去')),
                                         ((6, 7, 8), (8, 8, 7), 0, ('都到 8 级再去', '都到 8 级再去')),
                                         (eights, eights, None, ('可以去道馆了', '可以去道馆了'))):
            with self.subTest(mine=mine, theirs=theirs):
                line = self.both(mine, theirs)
                f = self.f
                self.assertEqual('medium' if who is None else 'strong', self.label()[1])
                self.assertEqual('' if who is None else
                                 f.partner_name(1-who)+'的伙伴再练到 8 级，就更稳了。', line)
                for i in (0, 1):
                    self.assertIn(hints[i], f.goal(i)['hint'])
        self.assertIn('也准备好', self.both(eights, (9,)) and self.f.goal(0)['hint'])
        self.f.offline[1] = True
        self.assertIn('可以去道馆了', self.f.goal(0)['hint'])

    def test_the_solo_companion_is_not_judged(self):
        """She keeps a level behind by herself and never finds a Hoppip; nobody can train her."""
        self.both((8, 8, 8), (7, 7, 7), helper=False)
        f = self.f
        f.solo = True
        f.books[0][1].update(member('hoppip', 8, 9))
        self.assertEqual(['medium', 'medium'], self.label())
        self.assertEqual('', gym_practice.leader_line(f, 'wind', [0, 1]))
        self.assertIn('可以去道馆了', self.goal()['hint'])
        self.assertIn('邀请同伴', self.goal()['hint'])
        self.train(8, 8, 7)
        self.assertEqual(['strong', 'strong'], self.label())
        self.assertNotIn(f.partner_name(0), str(gym_practice.leader_line(f, 'wind', [0, 1])))

    def test_nobody_waits_for_a_friend_who_is_offline(self):
        self.both((8, 8, 8), (3, 3, 3))
        f = self.f
        self.assertEqual('strong', self.label()[1])
        f.offline[1] = True
        self.assertEqual(['medium', 'medium'], self.label())
        self.assertEqual('', gym_practice.leader_line(f, 'wind', [0, 1]))
        self.assertIn('可以去道馆了', self.goal()['hint'])
        self.assertNotIn(f.partner_name(0), self.goal()['hint'])
        self.train(8, 8, 7)
        self.assertEqual(['strong', 'strong'], self.label())
        self.assertNotIn(f.partner_name(0), str(gym_practice.leader_line(f, 'wind', [0, 1])))

    def test_whoever_only_changes_the_team_is_not_told_to_train(self):
        self.both((8, 8, 8), (7, 7, 7))
        f = self.f
        f.solo = True
        self.assertNotIn('练好了', self.goal()['hint'])
        self.catch('pidgey', 8)
        self.train(5)
        hint = self.goal()['hint']
        self.assertIn('换'+FORMS['pidgey']+'上场', hint)
        self.assertIn('邀请同伴', hint)
        self.assertNotIn('练好了', hint)
        self.train(5, 8, 5)
        self.assertIn('练好了', self.goal()['hint'])

    def test_the_leader_judges_nobody_who_has_the_badge(self):
        weak, eights = (3, 3, 3), (8, 8, 8)
        self.both(weak, eights)
        f = self.f
        f.seen[0]['wind'] = '胜利'
        self.assertEqual('', gym_practice.leader_line(f, 'wind', [0, 1]))  # the other one is up to it
        self.both(weak, (5, 5, 5))
        f = self.f
        f.seen[0]['wind'] = '胜利'
        line = str(gym_practice.leader_line(f, 'wind', [0, 1]))
        self.assertTrue(line.startswith(f.partner_name(0)), line)
        self.assertEqual('', gym_practice.leader_line(f, 'wind_rematch', [0]))
        for leader in ('wind', 'tide'):  # what is said instead is no judgement
            self.assertRegex(LINES[leader]['won'], '^输赢都算一场好.，歇口气再来')

    def test_whoever_waits_at_home_and_is_ready_is_named(self):
        f = self.f
        self.stand(RANCH, 30, 26)
        self.lose()
        self.catch('hoppip', 8)
        self.catch('sentret', 8)
        self.catch('pidgey', 8)
        f.party[0].remove(3)
        self.train(3)
        self.assertIn('换'+FORMS['pidgey']+'上场', self.goal()['hint'])

    def test_wild_ones_of_a_fitting_level_wait_at_the_place(self):
        f, place = self.f, PLACES['wind']
        self.stand(RANCH, 23, 12)
        self.catch('hoppip', 5)
        self.catch('sentret', 5)
        for z in (RANCH, Z('windmill_meadow')):
            for m in list(f.local[z].values()):
                f.take(m)
        f.tick(gym_practice.CHECK)
        self.assertFalse(f.local[RANCH])  # only after a defeat
        self.lose()
        for levels, band in (((6, 5, 5), (5, 6)), ((8, 8, 6), (6, 7)), ((8, 8, 7), (6, 7)), ((10, 9, 4), (4, 5))):
            with self.subTest(levels):
                self.train(*levels)
                for _ in range(4):
                    f.now += gym_practice.CHECK
                    gym_practice.tick(f, .1)
                fit = [m for m in f.local[RANCH].values() if band[0] <= m['level'] <= band[1]]
                self.assertGreaterEqual(len(fit), gym_practice.STOCK)
                self.assertLessEqual(len(f.local[RANCH]), 3*gym_practice.STOCK)
                self.assertTrue(all(cell(m['home']) in gym_practice.around(*place.grass) for m in fit))
                self.assertIn((self.goal()['x'], self.goal()['y']), {cell(m['home']) for m in fit})
        # The one that is beaten is replaced; with a team that is up to it nobody comes any more.
        self.train(8, 8, 8)
        for m in list(f.local[RANCH].values()):
            f.take(m)
        f.now += gym_practice.CHECK
        gym_practice.tick(f, .1)
        self.assertFalse(f.local[RANCH])

    def test_a_hoppip_is_about_when_the_journal_sends_for_one(self):
        f, z = self.f, Z('windmill_meadow')
        for m in list(f.local[z].values()):
            if m['key'] == 'hoppip':
                f.take(m)
        self.stand(RANCH, 30, 26)
        self.lose()
        f.tick(.05)
        found = [m for m in f.local[z].values() if m['key'] == 'hoppip']
        self.assertEqual(1, len(found))
        self.assertEqual((z, *cell(found[0]['home'])), tuple(self.goal()[k] for k in 'zxy'))

    def goal(self):
        return self.f.goal(0)

    def test_it_ends_with_a_trained_team_or_the_badge(self):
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
                self.assertTrue(gym_practice.untrained(f, 0, 'wind'))  # just any partner is no answer
                if end == 'badge':
                    f.seen[0]['wind'] = '胜利'
                else:
                    level = 8 if end == 'helped' else 10
                    self.train(level, level, level-1)
                    self.assertTrue(gym_practice.untrained(f, 0, 'wind'))
                    self.train(level, level, level)
                self.assertFalse(gym_practice.untrained(f, 0, 'wind'))
                if end == 'helped':  # one left on the bench does not help
                    self.catch('sentret', 8)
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
        gym_practice.load(f, [{'wind': [1, 33, 27], 'tide': [2, 13, 0]}, {}])  # from before readiness.py
        self.assertEqual([{'wind': 1, 'tide': 1}, {}], f.gym_defeats)
        for bad in (None, [], {}, [1, 2], [{'wind': 'x'}, {'nogym': 3}]):
            gym_practice.load(f, bad)
            self.assertEqual([{}, {}], f.gym_defeats)


if __name__ == '__main__':
    unittest.main()
