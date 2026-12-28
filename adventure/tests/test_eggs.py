"""Easter eggs (stories/eggs.py, egg_scene.py): who suits, the hints, the scene and what is kept."""
import dataclasses
import json
import pickle
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from battle.encounter import member
from rooms import saves
from rooms.room import Room
from sample_egg import SAMPLE
from stories import eggs
from stories.eggs import Cast, Picture, Take
from stories.registry import EPISODES, hooks
from world.places import SPOTS
from world.regions import REGION_IDS, Z, center, clear

MEADOW = Z('windmill_meadow')
X, Y = SAMPLE.at


class EggCase(unittest.TestCase):
    solo = False
    egg = SAMPLE

    def setUp(self):
        self.enterContext(mock.patch.dict(eggs.TABLE, clear=True))
        eggs.install((self.egg,))
        folder = self.enterContext(tempfile.TemporaryDirectory())
        self.room = Room()
        self.room.path = Path(folder) / 'ABCDEFGH.gz'
        self.room.tokens = ['a', None if self.solo else 'b']
        game = self.room.game
        game.solo = self.solo
        game.players[0]['name'], game.players[1]['name'] = '甲', '乙'
        game.open_picker()
        for i in range(1 if self.solo else 2):
            game.choose(i, [0])
        self.f = game.field
        self.settle(self.f)

    def settle(self, f):
        f.tide_story.update(active=True, met=True, heard=True, accepted=True, choice=['keep', 'keep'],
                            opening=[True, True], departure=[True, True])
        self.clear(f)
        f.title_until = [0, 0]
        for i in (0, 1):
            f.books[i][0].update(member('squirtle', 5, MEADOW), form='squirtle')
            f.party[i] = [0]
            f.sync_lead(i)
            f.players[i].update(region=MEADOW, pos=center(X+i, Y+1), face=4)
            f.title_seen[i].update(REGION_IDS)
        self.calm(f)

    def clear(self, f):
        f.panel, f.words, f.listen = [None, None], [[], []], [None, None]
        f.gains, f.life.talk = [None, None], [None, None]
        f.title_until = [0, 0]

    def calm(self, f, seconds=1.5):
        """Let time pass without wild partners and without anything else to read."""
        for _ in range(int(seconds/.05)):
            f.wild.clear()
            for group in f.local:
                group.clear()
            f.tick(.05)

    def give(self, form, seat=0, lead=True, **more):
        f = self.f
        f.add_mon(seat, dict(member('charmander', 8, MEADOW), form=form, **more), card=False)
        n = len(f.books[seat])-1
        if lead:
            f.manage(seat, ['lead', n])
        self.calm(f, .5)
        return n

    def view(self, seat=0):
        return self.f.view(seat)['trip']['eggs']

    def press(self, seat=0):
        self.f.act(seat, 'site', self.egg.key)
        self.calm(self.f, .1)

    def play(self, seconds=30, f=None):
        f = f or self.f
        for _ in range(int(seconds*10)):
            if not f.egg_scene:
                return
            self.calm(f, .1)
        self.fail('the scene never ends')


class Hints(EggCase):
    def test_the_suitable_partner_in_front_looks_at_the_place(self):
        self.assertNotIn('hint', self.view())
        self.give('charmander')
        self.assertEqual([[*center(X, Y), 'sample_fire'], None], self.view()['hint'])
        self.assertEqual(self.view()['hint'], self.view(1)['hint'])
        self.assertNotIn('ball', self.view())
        self.assertEqual([['egg.sample_fire', X, Y, '灭了的营火', '借个火', 1]], self.view()['here'])

    def test_a_partner_behind_comes_to_the_front_with_one_press(self):
        n = self.give('charmander', lead=False)
        self.assertEqual([['sample_fire', 'charmander', False], None], self.view()['ball'])
        self.assertNotIn('hint', self.view())
        for wrong in (None, [], ['ball'], ['ball', 'x'], ['ball', []], 'ball'):
            self.f.act(0, 'egg', wrong)
        self.assertEqual(0, self.f.party[0][0])
        self.f.act(0, 'egg', ['ball', 'sample_fire'])
        self.assertEqual(n, self.f.party[0][0])
        self.assertIn('hint', self.view())
        self.assertNotIn('ball', self.view())
        self.f.act(0, 'egg', ['ball', 'sample_fire'])  # sent twice
        self.assertEqual(n, self.f.party[0][0])

    def test_no_ball_while_the_friend_already_leads_the_right_one(self):
        self.give('charmander', seat=1)
        self.give('charmander', lead=False)
        self.assertNotIn('ball', self.view())
        self.assertEqual([None, [*center(X, Y), 'sample_fire']], self.view()['hint'])

    def test_a_local_murmurs_only_when_nobody_suits(self):
        self.f.egg_murmured.clear()
        self.f.egg_murmur = None
        self.calm(self.f, .5)
        self.assertEqual([*center(32, 25), '谁能借个火？', 'sample_fire'], self.view()['murmur'])
        self.calm(self.f, 6)
        self.assertNotIn('murmur', self.view())
        self.calm(self.f, 46)
        self.assertIn('murmur', self.view())
        self.calm(self.f, 6)
        self.give('charmander', lead=False)
        self.calm(self.f, 60)
        self.assertNotIn('murmur', self.view())

    def test_the_murmur_changes_and_gets_rarer(self):
        egg = dataclasses.replace(SAMPLE, local=('看火的人', '一', '二'))
        heard = []
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: egg}):
            self.f.egg_murmur, self.f.egg_murmured = None, {}
            for _ in range(1200):
                self.calm(self.f, .5)
                said = self.view().get('murmur')
                if said and (not heard or self.f.now-heard[-1][0] > 6):
                    heard.append((self.f.now, said[2]))
        self.assertEqual(['一', '二', '一', '二'], [line for _, line in heard][:4])
        gaps = [b[0]-a[0] for a, b in zip(heard, heard[1:])]
        self.assertTrue(45 < gaps[0] < 60 and gaps[1] > gaps[0]+30 and gaps[2] > gaps[1]+30, gaps)

    def test_nothing_far_away_or_at_the_wrong_time(self):
        self.give('charmander')
        for i in (0, 1):
            self.f.players[i]['pos'] = center(X+i, Y+12)
        self.calm(self.f, .5)
        self.assertEqual({'found'}, set(self.view()))
        self.f.players[0]['pos'] = center(X, Y+1)
        closed = dataclasses.replace(SAMPLE, when=lambda f: False)
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: closed}):
            self.calm(self.f, .5)
            self.assertEqual({'found'}, set(self.view()))
            self.press()
            self.assertIsNone(self.f.egg_scene)

    def test_goal_and_journal_never_mention_it_before(self):
        self.give('charmander')
        view = self.f.view(0)
        rest = dict(view, trip={k: v for k, v in view['trip'].items() if k != 'eggs'})
        text = json.dumps(rest, ensure_ascii=False, default=str)
        for word in (SAMPLE.name, SAMPLE.label(self.f), 'sample_fire'):
            self.assertNotIn(word, text)
        self.assertEqual([], view['trip']['eggs']['found'])


class Roaming(EggCase):
    """Hide and seek: for a while the trainers run about, and the scene goes on afterwards wherever they are."""
    found = False

    def setUp(self):
        Roaming.found = False
        steps = (eggs.line('keeper', '藏好了吗？'), eggs.roam(40, lambda f, s: Roaming.found), eggs.mark(),
                 eggs.line('A', '到这儿来啦。'))
        self.egg = dataclasses.replace(SAMPLE, takes={**SAMPLE.takes, 'small': dataclasses.replace(
            SAMPLE.takes['small'], steps=steps, short=())})
        super().setUp()
        self.give('charmander')
        self.press()
        self.calm(self.f, 4)
        self.assertEqual('roam', self.f.egg_scene['wait'][0])

    def test_one_runs_about_and_it_ends_when_the_time_is_up(self):
        f, began = self.f, self.f.now
        for p in f.players:
            p['pos'] = center(X-20, Y)
        self.calm(f, 30)
        self.assertEqual('roam', f.egg_scene['wait'][0])
        said = set()
        while f.egg_scene:
            said |= {row['text'] for row in f.egg_scene['says']}
            over = f.egg_scene['over']
            self.calm(f, .1)
        self.assertLess(f.now-began, 50)
        self.assertIn('到这儿来啦。', said)
        self.assertFalse(over)
        self.assertTrue(f.egg_seen('sample_fire'))

    def test_one_walks_with_the_keys(self):
        f, z = self.f, self.egg.z
        x = next(x for x in range(X-6, X+6) if all(clear(center(x+n, Y+2), z) for n in range(3)))
        for i in (0, 1):
            f.players[i]['pos'] = center(x, Y+2)
            f.act(i, 'axis', [1, 0])
        was = [list(p['pos']) for p in f.players]
        self.calm(f, .5)
        for i in (0, 1):
            self.assertGreater(f.players[i]['pos'][0], was[i][0]+8)

    def test_the_game_may_end_before(self):
        Roaming.found = True
        self.calm(self.f, .2)
        self.assertTrue(self.f.egg_scene['over'] and self.f.egg_scene['marked'])

    def test_a_battle_another_map_or_a_lost_connection_ends_it_quietly(self):
        for how in ('battle', 'map', 'offline'):
            with self.subTest(how):
                if how != 'battle':
                    self.doCleanups()
                    self.setUp()
                f = self.f
                if how == 'battle':
                    f.fights[0] = mock.MagicMock()
                elif how == 'map':
                    f.players[0]['region'] = Z('tide_town')
                else:
                    f.set_presence([True, False])
                f.tick_egg_scene(.05)
                self.assertFalse(f.egg_seen('sample_fire'))
                self.assertTrue(f.egg_scene is None or f.egg_scene['home'])
                f.fights[0] = None

    def test_the_friend_may_leave(self):
        self.f.set_presence([False, True])
        self.calm(self.f, 1)
        self.assertEqual('roam', self.f.egg_scene['wait'][0])

    def test_the_room_can_be_copied_meanwhile(self):
        self.assertEqual(self.f.egg_scene['wait'], pickle.loads(pickle.dumps(self.f.egg_scene['wait'])))  # no function


class Indoors(EggCase):
    """An egg may be in a room."""
    egg = dataclasses.replace(
        SAMPLE, zone='room.maple_gym', at=(10, 12), local=(), local_at=(), cast={}, props={},
        takes={name: dataclasses.replace(take, stays={}, steps=(eggs.go('partner', 11, 12), eggs.mark()), short=(),
                                         picture=Picture()) for name, take in SAMPLE.takes.items()})

    def test_it_plays_in_the_gym_and_in_the_lobby(self):
        for room in ('room.maple_gym', 'room.sprout_lobby'):
            with self.subTest(room):
                z = Z(room)
                x, y = next((x, y) for y in range(4, 14) for x in range(3, 20)
                            if all(clear(center(x+a, y+b), z) for a in (0, 1, 2) for b in (0, 1)))
                egg = dataclasses.replace(self.egg, zone=room, at=(x, y), takes={
                    name: dataclasses.replace(take, steps=(eggs.go('partner', x+1, y), eggs.mark()))
                    for name, take in self.egg.takes.items()})
                eggs.TABLE.clear()
                eggs.install((egg,))
                self.egg, self.f.egg_log = egg, {}
                self.give('charmander')
                for i in (0, 1):
                    self.f.players[i].update(region=z, pos=center(x+i, y+1))
                self.calm(self.f, 2)
                self.assertIn('here', self.view())
                self.press()
                self.assertIn('scene', self.view())
                self.play()
                self.assertTrue(self.f.egg_seen('sample_fire'))


class Scene(EggCase):
    def test_a_whole_scene_is_the_same_for_both_and_stays(self):
        self.give('charmander')
        bread = [bag.get('bread', 0) for bag in self.f.life.bags]
        self.press()
        one, two = self.view()['scene'], self.view(1)['scene']
        self.assertEqual(one, two)
        self.assertEqual({'partner', 'keeper', 'dog'}, set(one['cast']))
        self.assertNotIn('here', self.view())
        told = set()
        while self.f.egg_scene:
            told |= {row[2] for row in self.view()['scene']['says']}
            told |= {row and row[0] for row in self.f.speech}
            self.calm(self.f, .1)
        self.assertLessEqual({'着了！', '好暖和呀。', '火苗稳稳地烧着。'}, told)
        self.assertEqual([['sample_fire', 'small', 'charmander', False, self.f.life.day(self.f.now)]], self.view(1)['found'])
        self.assertEqual([['sample_fire.fire', 30, 25, 'campfire', 0]], self.view()['props'])
        self.assertEqual([n+1 for n in bread], [bag['bread'] for bag in self.f.life.bags])
        self.assertTrue(self.f.egg_seen('sample_fire', 'small') and not self.f.egg_seen('sample_fire', 'big'))

    def test_a_trainer_who_is_not_there_says_nothing(self):
        """Lost connection, or far away on the same map: the other one says it where the line allows that."""
        self.give('charmander')
        self.press()
        f = self.f
        self.assertTrue(f.egg_there('A') and f.egg_there('B'))
        for gone in ('offline', 'far'):
            with self.subTest(gone):
                f.offline[1] = gone == 'offline'
                if gone == 'far':
                    f.players[1]['pos'] = [f.players[0]['pos'][0]+2000, f.players[0]['pos'][1]]
                f.egg_scene['says'].clear()
                self.assertEqual(0, f.egg_say('B', '好暖和呀。'))
                self.assertTrue(f.egg_say('B', '着了！', True))
                self.assertEqual([('A', '着了！')], [(w['who'], w['text']) for w in f.egg_scene['says']])

    def test_the_friends_partner_counts_for_the_one_who_presses(self):
        self.give('charmander', seat=1)
        self.press(0)
        self.assertEqual(1, self.f.egg_scene['seat'])
        only_own = dataclasses.replace(SAMPLE, both=False)
        self.f.egg_end()
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: only_own}):
            self.assertEqual('other', self.f.egg_offer(only_own, 0))

    def test_pressing_from_afar_walks_there_first(self):
        self.give('charmander')
        self.f.players[0]['pos'] = center(X, Y+6)
        self.f.act(0, 'site', self.egg.key)
        self.assertTrue(self.f.paths[0])
        self.calm(self.f, 3)
        self.assertIsNotNone(self.f.egg_scene)

    def test_walking_away_before_the_mark_leaves_it_open(self):
        self.give('charmander')
        self.press()
        self.f.players[0]['pos'] = center(X, Y+14)
        self.play(5)
        self.assertFalse(self.f.egg_seen('sample_fire'))
        self.assertNotIn('props', self.view())
        self.f.players[0]['pos'] = center(X, Y+1)
        self.calm(self.f, 1.5)
        self.assertIn('hint', self.view())
        self.press()
        self.play()
        self.assertTrue(self.f.egg_seen('sample_fire'))

    def test_walking_away_after_the_mark_counts(self):
        self.give('charmander')
        self.press()
        while not self.f.egg_scene['marked']:
            self.calm(self.f, .1)
        self.f.players[0]['region'] = Z('ranch')
        self.calm(self.f, .2)
        self.assertIsNone(self.f.egg_scene)
        self.assertTrue(self.f.egg_seen('sample_fire'))

    def test_trainers_are_free_to_walk_and_act(self):
        self.give('charmander')
        self.press()
        self.assertFalse(any(self.f.held(i) or self.f.busy(i) for i in (0, 1)))
        before = list(self.f.players[1]['pos'])
        for _ in range(6):
            self.f.act(1, 'axis', [0, 1])
            self.calm(self.f, .1)
        self.assertNotEqual(before, self.f.players[1]['pos'])
        self.assertIsNotNone(self.f.egg_scene)

    def test_dialogue_ends_it_and_nothing_begins_during_one(self):
        self.give('charmander')
        self.press()
        self.f.tell(0, (('旁白', '有人来了。'),))
        self.calm(self.f, .2)
        self.assertIsNotNone(self.f.egg_scene)  # news waits for the end
        self.assertIsNone(self.f.panel[0])
        self.f.panel[0] = ('road', 999)  # a talk does not
        self.calm(self.f, .1)
        self.assertIsNone(self.f.egg_scene)
        self.f.panel[0] = None
        self.calm(self.f, .5)
        self.assertEqual('word', self.f.panel[0][0])
        self.assertNotIn('hint', self.view())
        self.f.act(0, 'site', self.egg.key)
        self.assertIsNone(self.f.egg_scene)

    def test_road_news_and_story_scenes_come_first(self):
        self.give('charmander')
        self.assertFalse(any(playing(self.f) for playing in hooks('playing')))
        with mock.patch.object(self.f, 'order_stage', lambda: 3):
            self.f.order_told = 2
            self.assertFalse(self.f.egg_calm())
        self.f.order_told = 0
        self.press()
        self.assertTrue(any(playing(self.f) for playing in hooks('playing')))  # so the news waits
        self.f.school_scene = dict(kind='x', z=0)
        self.assertTrue(self.f.egg_stage())

    def test_a_present_from_the_story_does_not_cut_the_scene(self):
        self.give('charmander')
        gives = dataclasses.replace(SAMPLE.takes['small'], done=lambda f, seats: f.add_mon(
            0, member('pichu', 5, MEADOW), card=True))
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: dataclasses.replace(
                SAMPLE, takes={**SAMPLE.takes, 'small': gives})}):
            self.press()
            while not self.f.egg_scene['marked']:
                self.calm(self.f, .1)
            self.assertIsNotNone(self.f.egg_scene)
            self.assertTrue(self.f.gains[0])
            self.calm(self.f, 1)
            self.assertIsNotNone(self.f.egg_scene)

    def test_changing_the_leader_ends_it(self):
        self.give('charmander')
        self.press()
        self.f.act(0, 'team', ['lead', 0])
        self.calm(self.f, .1)
        self.assertIsNone(self.f.egg_scene)

    def test_the_ordinary_reaction_for_everybody_else(self):
        self.assertEqual('看看', self.view()['here'][0][4])
        self.press()
        self.assertEqual('炭还是黑的。风一吹，灰就飞起来。', self.f.point_of(0)['text'])
        self.assertIsNone(self.f.egg_scene)
        self.assertEqual([], self.view()['found'])

    def test_a_thing_that_has_changed_is_described_as_it_is(self):
        self.f.egg_log['sample_fire'] = {'small': 1}
        self.press()
        self.assertIn('火烧得正好', self.f.point_of(0)['text'])

    def test_no_line_is_lost_when_the_friend_is_away(self):
        """What one trainer says in an egg the other one says when they are not there."""
        lines = [(egg.id, step[2], step[3]) for story in EPISODES for egg in story.eggs or () for take in egg.takes.values()
                 for step in eggs.flat((*take.steps, *(take.short or ()))) if step[0] == 'line' and step[1] in ('A', 'B')]
        self.assertGreater(len(lines), 10)
        self.assertEqual([], [row for row in lines if not row[2]])


class Later(EggCase):
    def test_a_grown_partner_brings_another_version(self):
        n = self.give('charmander')
        self.press()
        self.play()
        self.calm(self.f, 2)
        self.assertNotIn('hint', self.view())
        self.assertEqual('看看', self.view()['here'][0][4])  # not twice on one day
        self.f.books[0][n]['form'] = 'charizard'
        self.f.sync_lead(0)
        self.calm(self.f, 1)
        self.assertIn('hint', self.view())
        self.press()
        self.play()
        self.assertEqual(['small', 'big'], [row[1] for row in self.view()['found']])
        self.assertEqual('logstack', self.view()['props'][0][3])

    def test_what_stays_for_a_day_is_gone_the_next(self):
        self.give('charizard')
        self.press()
        self.play()
        self.assertIn('props', self.view())
        self.f.life.offset += 24*3600
        with mock.patch.object(self.f.life, 'day', lambda now: 99):
            self.assertNotIn('props', self.view())

    def test_a_repeat_gives_nothing_and_shows_no_mark(self):
        self.give('charmander')
        self.press()
        self.play()
        self.f.egg_days['sample_fire'] -= 1
        self.calm(self.f, 2)
        bread = self.f.life.bags[0]['bread']
        self.assertNotIn('hint', self.view())
        self.assertEqual('借个火', self.view()['here'][0][4])
        self.press()
        self.play()
        self.assertEqual(bread, self.f.life.bags[0]['bread'])
        self.assertEqual(1, len(self.view()['found']))

    def test_nobody_meets_itself(self):
        own = dataclasses.replace(SAMPLE, who={**SAMPLE.who, 'growlithe': 'small'})
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: own}):
            self.give('growlithe', bond='sample_dog')
            self.assertNotIn('hint', self.view())
            self.assertIsNone(self.f.egg_actor(own, 0))
            written_for_it = dataclasses.replace(own, own=True)
            self.assertEqual((0, 'small'), self.f.egg_actor(written_for_it, 0))
            # Another partner leads: the one who travels along walks out of the party.
            self.give('charmander')
            self.press()
            dog = self.f.egg_scene['cast']['dog']
            self.assertEqual(0, dog['back'])
            self.assertNotEqual(center(28, 25), dog['pos'])

    def test_saves(self):
        self.give('charmander')
        self.press()
        self.play()
        saves.checkpoint(self.room)
        loaded = Room()
        loaded.path = self.room.path
        self.assertTrue(saves.restore(loaded, 'a'))
        g = loaded.game.field
        self.assertEqual(self.f.egg_log, g.egg_log)
        self.assertEqual(self.f.egg_props, g.egg_props)

    def test_old_and_damaged_saves(self):
        self.f.load_eggs(None)
        self.assertEqual({}, self.f.egg_log)
        self.f.load_eggs(dict(seen={'later_egg': {'a': dict(form='pichu', day=1)}, 'x': 3, 'y': {'a': 1}},
                              props={'a.b': ['on', None], 'c': 1}, days=[1]))
        self.assertEqual({'later_egg'}, set(self.f.save_eggs()['seen']))
        self.assertEqual({'a.b': ['on', None]}, self.f.egg_props)
        self.assertEqual([], self.view()['found'])


class Near(EggCase):
    egg = dataclasses.replace(SAMPLE, start='near')

    def test_begins_by_itself_when_the_trainer_stands_still(self):
        self.give('charmander')
        self.f.players[0]['pos'] = center(X, Y+1)
        self.calm(self.f, 1.6)
        self.assertIsNotNone(self.f.egg_scene)
        self.f.egg_end()
        self.calm(self.f, 4)
        self.assertIsNone(self.f.egg_scene)  # not again before they have been away


class OnAPlace(EggCase):
    egg = dataclasses.replace(SAMPLE, place='farm_dog', zone='ranch', at=(13, 25), local=(), local_at=(),
                              props={'fire': (13, 26)}, cast={**SAMPLE.cast, 'dog': Cast(spot='farm_dog')},
                              takes={'small': dataclasses.replace(SAMPLE.takes['small'], steps=(
                                  eggs.wait(2), eggs.pose('dog', 'nod'))), 'big': SAMPLE.takes['big']})

    def test_its_button_and_its_person(self):
        for i in (0, 1):
            self.f.players[i].update(region=Z('ranch'), pos=center(13, 26+i))
        self.calm(self.f)
        spot = lambda: next((s for s in self.f.view(0)['trip']['spots'] if s['id'] == 'farm_dog'), None)
        self.assertNotEqual('借个火', spot().get('verb'))
        self.f.act(0, 'site', 'farm_dog')
        self.assertEqual('farm_dog', self.f.panel[0][0])  # as before
        self.clear(self.f)
        self.give('charmander')
        self.assertEqual('借个火', spot()['verb'])
        self.press()
        self.assertIsNone(spot())
        self.assertEqual('growlithe', self.view()['scene']['cast']['dog']['form'])
        self.assertEqual(['farm_dog', SPOTS['farm_dog']['kind']], self.view()['scene']['cast']['dog']['place'])
        self.play()
        self.assertIsNotNone(spot())


class Alone(EggCase):
    solo = True

    def test_the_companions_partner_counts(self):
        self.give('charmander', seat=1)
        self.assertEqual([None, [*center(X, Y), 'sample_fire']], self.view()['hint'])
        self.press()
        self.assertEqual(1, self.f.egg_scene['seat'])
        self.play()
        self.assertTrue(self.f.egg_seen('sample_fire'))


class Records(unittest.TestCase):
    def test_mistakes_are_found_at_the_start(self):
        for change in (dict(id='a b'), dict(who={'nobody': 'small'}), dict(who={'pichu': 'small'}), dict(again='week'),
                       dict(at=(99, 3)), dict(local_at=()), dict(cast={}), dict(props={}),
                       dict(who={'pichu': 'a'}, takes={'a': Take((eggs.go('ghost', 1, 1),), '')})):
            with self.subTest(change), self.assertRaises(ValueError):
                eggs.check(dataclasses.replace(SAMPLE, **change))

    def test_unknown_names_are_found_at_the_start(self):
        def take(**change):
            return dict(takes={**SAMPLE.takes, 'big': dataclasses.replace(SAMPLE.takes['big'], **change)})
        def cast(**change):
            return dict(cast={**SAMPLE.cast, 'keeper': dataclasses.replace(SAMPLE.cast['keeper'], **change)})
        for change, word in (
                (take(gift=(('nonsense', 1),)), 'gift'), (take(gift=(('bread', 0),)), 'gift'),
                (cast(spot='nowhere'), 'nowhere'), (cast(spot='farm_dog'), 'farm_dog'),  # on the ranch
                (dict(place='nowhere'), 'nowhere'), (cast(look=99), 'look'), (cast(look=-1), 'look'),
                (cast(outfit='nonsense'), 'outfit'), (cast(form='nobody'), 'form'), (cast(face='up'), 'face'),
                (take(picture=Picture(sky='noon')), 'sky'), (take(picture=Picture(ground='lava')), 'ground'),
                (take(picture=Picture(things=(('nonsense', 1, 1),))), 'nonsense'),
                (take(picture=Picture(cast=(('keeper', 1, 1, 'up'),))), 'face'),
                (take(stays={'fire': 'lit'}), 'lit'), (take(steps=(eggs.prop('fire', 'lit'),)), 'lit'),
                (take(short=(eggs.together(eggs.prop('fire', 'lit')),)), 'lit')):
            with self.subTest(change), self.assertRaisesRegex(ValueError, word):
                eggs.check(dataclasses.replace(SAMPLE, **change))

    def test_a_missing_picture_is_an_error_in_the_tests_but_not_for_the_server(self):
        self.assertEqual([], eggs.UNDRAWN)  # of all real eggs
        gone = dataclasses.replace(SAMPLE, cast={**SAMPLE.cast, 'keeper': dataclasses.replace(SAMPLE.cast['keeper'], outfit='nonsense')})
        with mock.patch.dict(eggs.TABLE, clear=True), mock.patch.object(eggs, 'UNDRAWN', []), self.assertLogs(level='ERROR'):
            eggs.install((gone,))
            self.assertIn(SAMPLE.id, eggs.TABLE)
            self.assertIn('nonsense', eggs.UNDRAWN[0])
        with mock.patch.dict(eggs.TABLE, clear=True), self.assertRaises(ValueError):
            eggs.install((dataclasses.replace(SAMPLE, again='week'),))

    def test_a_table_written_differently_is_named(self):
        self.addCleanup(eggs.egg_names.looks.cache_clear)
        for text in ('', 'const PEOPLE = Object.freeze([1])', 'PEOPLE = [\n  person(1),\n]'):
            eggs.egg_names.looks.cache_clear()
            with self.subTest(text), mock.patch.object(eggs.egg_names, 'source', lambda *names: text), \
                 mock.patch.object(eggs.egg_names, 'outfits', lambda: {SAMPLE.cast['keeper'].outfit}), \
                 self.assertRaisesRegex(ValueError, 'PEOPLE'):
                eggs.check(SAMPLE)

    def test_the_gifts_are_known_before_the_stories(self):
        code = ("import sys; from stories import egg_names as names; from activities import items;"
                "print(names.gift('bread', 1), names.gift('snack', 2), names.gift('nonsense', 1), 'activities.life' in sys.modules)")
        server = Path(eggs.__file__).parents[1]
        out = subprocess.run([sys.executable, '-c', code], cwd=server, capture_output=True, text=True, check=True).stdout
        self.assertEqual('True True False False', out.strip())

    def test_what_comes_and_goes_is_allowed(self):
        guest = Cast(spot='lake_dragon')  # only there for a while, so it is not in SPOTS
        eggs.check(dataclasses.replace(SAMPLE, zone='starfall_lake', cast={'guest': guest, **SAMPLE.cast}))
        gone = dataclasses.replace(SAMPLE.takes['big'], steps=(eggs.prop('fire', ''),), gift=(('coins', 30),))
        eggs.check(dataclasses.replace(SAMPLE, takes={**SAMPLE.takes, 'big': gone}))

    def test_groups(self):
        self.assertEqual({'charmander': 'a', 'charmeleon': 'b', 'charizard': 'b'}, eggs.family('charmander', 'a', 'b'))
        self.assertIn('altaria', eggs.of_type('flying'))


if __name__ == '__main__':
    unittest.main()
