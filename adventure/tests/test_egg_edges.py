"""Easter eggs in unusual situations: who stands where, who is missing, damaged or future saves."""
import dataclasses
import math
import unittest
from unittest import mock

from activities.life import HOUR
from sample_egg import SAMPLE
from stories import eggs
from stories.eggs import Cast
from test_eggs import MEADOW, X, Y, EggCase
from world.places import SPOTS
from world.regions import Z, center


class Start(EggCase):
    def test_trainers_who_never_moved_have_no_direction_yet(self):
        mates = dataclasses.replace(SAMPLE, start='near', takes={**SAMPLE.takes, 'small': dataclasses.replace(
            SAMPLE.takes['small'], steps=(eggs.pose('mate', 'hop'), *SAMPLE.takes['small'].steps))})
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: mates}):
            self.give('charmander')
            self.f.egg_end() if self.f.egg_scene else None
            self.f.egg_near = [None, None]
            for p in self.f.players:
                p.pop('face', None)
            self.calm(self.f, 2)
            self.assertIn('mate', self.f.egg_scene['cast'])


class ByItself(EggCase):
    egg = dataclasses.replace(SAMPLE, start='near')

    def start(self, egg, *spots):
        self.enterContext(mock.patch.dict(eggs.TABLE, {SAMPLE.id: egg}))
        for p, at in zip(self.f.players, spots):
            p['pos'] = center(*at)
        self.f.egg_near = [None, None]

    def test_the_friends_partner_does_not_count_for_an_egg_of_ones_own(self):
        self.start(dataclasses.replace(self.egg, both=False), (X, Y+1), (X+3, Y+1))
        self.give('charmander', seat=1)
        self.assertIsNotNone(self.f.egg_hint[1])
        self.calm(self.f, 4)
        self.assertIsNone(self.f.egg_scene)
        self.assertIsNone(self.f.point_of(0))

    def test_a_friend_far_away_does_not_open_the_ordinary_dialogue(self):
        self.start(dataclasses.replace(self.egg, hint=14), (X, Y+1), (X+12, Y+1))
        self.give('charmander', seat=1)
        self.assertIsNotNone(self.f.egg_hint[1])
        self.calm(self.f, 4)
        self.assertIsNone(self.f.egg_scene)
        self.assertIsNone(self.f.point_of(0))


class Hints(EggCase):
    def friend_with_the_right_one(self, **where):
        self.give('charmander', seat=1, lead=False)
        self.f.players[1].update(where)
        self.f.egg_murmur, self.f.egg_murmured = None, {}
        self.calm(self.f, 1)

    def test_a_friend_elsewhere_or_away_does_not_silence_the_local(self):
        self.friend_with_the_right_one(region=Z('tide_town'))  # nobody calls out to them there
        self.assertIn('murmur', self.view())
        self.f.players[1]['region'] = MEADOW
        self.clear(self.f)  # a story of the ranch may have spoken to them
        self.calm(self.f, 1)
        self.assertNotIn('murmur', self.view())
        self.assertIn('ball', self.view())
        self.f.egg_murmured = {}
        self.f.offline[1] = True
        self.calm(self.f, 1)
        self.assertIn('murmur', self.view())

    def test_a_ball_wiggles_although_a_distant_friend_leads_the_right_one(self):
        self.f.players[0]['pos'], self.f.players[1]['pos'] = center(X-6, Y), center(X+6, Y)
        self.give('charmander', seat=1)
        self.give('charmander', lead=False)
        self.assertIsNotNone(self.view()['ball'][0])
        self.f.players[1]['pos'] = center(X+1, Y)
        self.calm(self.f, .5)
        self.assertNotIn('ball', self.view())


class AloneHints(EggCase):
    solo = True

    def test_the_local_speaks_when_only_the_companion_could_change_partners(self):
        self.give('charmander', seat=1, lead=False)
        self.f.egg_murmur, self.f.egg_murmured = None, {}
        self.calm(self.f, 1)
        self.assertIn('murmur', self.view())

    def test_the_companion_never_counts_for_an_egg_of_ones_own(self):
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: dataclasses.replace(SAMPLE, both=False)}):
            self.give('charmander', seat=1)
            self.f.egg_murmur, self.f.egg_murmured = None, {}
            self.calm(self.f, 1)
            self.assertIn('murmur', self.view())


class Mistakes(EggCase):
    """A mistake in the code of one egg must not cost the players their room."""

    def broken(self, **change):
        take = dataclasses.replace(SAMPLE.takes['small'], **change)
        self.enterContext(mock.patch.dict(eggs.TABLE, {SAMPLE.id: dataclasses.replace(
            SAMPLE, takes={**SAMPLE.takes, 'small': take})}))
        self.give('charmander')

    def fails(self):
        with self.assertLogs(level='ERROR') as log:
            self.press()
            self.calm(self.f, 2)
        self.assertIn('sample_fire', log.output[0])
        self.assertEqual(1, len(log.output), 'it does not start again and again')
        self.assertIsNone(self.f.egg_scene)
        for seat in (0, 1):
            self.assertNotIn('scene', self.view(seat))

    def oops(self, *_):
        raise KeyError('oops')

    def test_a_step_that_fails_ends_the_scene_and_nothing_else(self):
        self.broken(steps=(eggs.wait(.2), eggs.run(self.oops)))
        self.fails()
        self.assertFalse(self.f.egg_seen('sample_fire'))
        self.assertIsNone(self.f.point_of(0))
        self.f.act(0, 'move', [1, 0])
        self.calm(self.f, .5)

    def test_what_already_counted_is_saved(self):
        self.broken(done=self.oops)
        self.f.want_save = False
        with self.assertLogs(level='ERROR'):
            self.press()
            self.play()
        self.assertTrue(self.f.egg_seen('sample_fire'))
        self.assertTrue(self.f.want_save)

    def test_functions_asked_outside_a_scene_may_fail_too(self):
        def oops(*args):
            raise KeyError('kettle')
        table = lambda **change: mock.patch.dict(eggs.TABLE, {'sample_fire': dataclasses.replace(SAMPLE, **change)}, clear=True)
        with table(when=oops), self.assertLogs(level='ERROR') as log:
            self.calm(self.f, 2)
            self.view()
            self.press()
            self.assertIsNone(self.f.egg_scene)
        self.assertEqual(1, len(log.records))  # not once per step
        self.give('pichu')  # nobody who suits, so the ordinary reaction comes
        for change in (dict(other=oops), dict(other=lambda f, i: 7), dict(label=oops)):
            self.f.egg_faults.clear()
            with self.subTest(change), table(**change), self.assertLogs(level='ERROR'):
                self.press()
                self.view()
                self.clear(self.f)
        self.calm(self.f, 1)

    def test_the_first_step_and_the_picture_may_fail_too(self):
        self.broken(steps=(eggs.run(self.oops),))
        self.fails()
        self.broken(steps=(eggs.wait(9),))
        self.press()
        self.f.egg_scene['cast']['keeper']['pos'] = None
        with self.assertLogs(level='ERROR'):
            self.assertNotIn('scene', self.view())
        self.assertIsNone(self.f.egg_scene)


class ManyEggs(EggCase):
    def test_a_view_does_not_place_the_cast_of_every_egg(self):
        many = {'many%d' % n: dataclasses.replace(SAMPLE, id='many%d' % n) for n in range(26)}
        with mock.patch.dict(eggs.TABLE, many, clear=True):
            self.give('charmander')
            with mock.patch.object(self.f, 'walls', wraps=self.f.walls) as walls:
                self.assertEqual(26, len(self.view()['here']))
                self.f.egg_look_around()
            self.assertLess(walls.call_count, 5)

    def test_a_partner_looks_for_room_with_one_set_of_walls(self):
        with mock.patch.object(self.f, 'walls', wraps=self.f.walls) as walls:
            self.f.egg_follower(0, 0)
        self.assertEqual(1, walls.call_count)

    def test_who_is_there_agrees_with_the_cast(self):
        def same(**change):
            egg, f = dataclasses.replace(SAMPLE, **change), self.f
            self.assertEqual([bool(f.egg_cast(egg, 0, seat)) for seat in (0, 1)], [f.egg_here(egg, 0, seat) for seat in (0, 1)])
            return f.egg_here(egg, 0, 0)
        self.assertTrue(same())
        self.assertTrue(same(cast={'x': Cast(spot='road')}))  # Snorlax is still asleep there
        self.assertFalse(same(cast={'x': Cast(spot='farm_dog')}))
        self.assertFalse(same(cast={'x': Cast(spot='farm_dog', form='pichu')}))
        self.assertTrue(same(cast={'x': Cast(spot='farm_dog', look=3, at=(30, 25))}))
        n = self.give('arcanine', seat=1, lead=False, bond='sample_dog')
        self.assertTrue(same())
        self.f.players[1]['pos'] = center(X+14, Y)
        self.assertFalse(same())
        self.f.players[1]['pos'] = center(X+1, Y)
        self.f.manage(1, ['lead', n])
        self.assertTrue(same())

    def test_one_place_is_the_same_as_among_all(self):
        for zone in ('ranch', 'windmill_meadow', 'starfall_lake'):
            rows = self.f.locations(Z(zone))
            self.assertTrue(rows)
            for row in rows:
                self.assertEqual(row, self.f.location(row['id'], Z(zone)))
        self.assertIsNone(self.f.location('farm_dog', MEADOW))
        self.assertIsNone(self.f.location('nowhere', MEADOW))


class Travelling(EggCase):
    """The old Growlithe of the scene is a partner of the story and has joined the team."""

    def dog(self, seat=1, lead=False, **more):
        return self.give('arcanine', seat=seat, lead=lead, bond='sample_dog', **more)

    def test_the_friend_leads_it_so_that_very_partner_plays_its_part(self):
        self.dog(lead=True)
        self.give('charmander')
        self.press()
        scene = self.f.egg_scene
        self.assertEqual((1, 'arcanine'), (scene['cast']['dog']['seat'], scene['cast']['dog']['form']))
        seats = [a['seat'] for a in scene['cast'].values() if a['seat'] is not None]
        self.assertEqual([0, 1], sorted(seats))  # no second copy
        self.play()
        self.assertTrue(self.f.egg_seen('sample_fire'))

    def test_it_goes_on_when_the_friend_changes_partners_or_leaves(self):
        self.dog(lead=True)
        self.give('charmander')
        self.press()
        self.f.manage(1, ['lead', 0])
        self.calm(self.f, .1)
        self.assertNotIn('seat', self.view()['scene']['cast']['dog'])
        self.play()
        self.assertTrue(self.f.egg_seen('sample_fire'))

    def test_it_is_not_here_while_the_friend_leads_it_far_away(self):
        self.dog(lead=True)
        self.give('charmander')
        for spot in (dict(pos=center(X, Y+14)), dict(region=Z('ranch'))):
            self.f.players[1].update(spot)
            self.calm(self.f, .5)
            self.assertNotIn('hint', self.view())
            self.assertEqual('other', self.f.egg_offer(SAMPLE, 0))

    def test_it_walks_out_of_the_party_as_it_is_now(self):
        self.give('charmander')
        self.dog(seat=0, shiny=True, size=1.2)
        self.press()
        cast = self.f.egg_scene['cast']
        dog = cast['dog']
        self.assertEqual(('arcanine', True, 1.2, None, 0),
                         (dog['form'], dog['shiny'], dog['scale'], dog['seat'], dog['back']))
        for name, other in cast.items():
            if name != 'dog':
                self.assertGreater(math.dist(dog['pos'], other['pos']), 15, name)
        self.assertEqual(1, self.view()['scene']['cast']['dog']['out'])  # out of its ball ...
        while not self.f.egg_scene['home']:
            self.calm(self.f, .1)
        self.calm(self.f, .1)
        self.assertEqual(-1, self.view()['scene']['cast']['dog']['out'])  # ... and back
        self.play(3)

    def test_it_stays_away_while_it_is_in_the_box(self):
        self.give('charmander')
        n = self.dog(seat=0)
        self.assertIn('hint', self.view())
        self.f.manage(0, ['box', n])
        self.calm(self.f, .5)
        self.assertNotIn('hint', self.view())
        self.press()
        self.assertIsNone(self.f.egg_scene)

    def test_an_egg_written_for_it_never_shows_it_twice(self):
        own = dataclasses.replace(SAMPLE, own=True, who={**SAMPLE.who, 'arcanine': 'small'})
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: own}):
            self.dog(seat=0, lead=True)
            self.press()
            self.assertEqual({'partner', 'keeper'}, set(self.f.egg_scene['cast']))
            self.play()


class Missing(EggCase):
    egg = dataclasses.replace(SAMPLE, cast={**SAMPLE.cast, 'dog': Cast(spot='lake_dragon')})  # never on the meadow

    def test_nothing_begins_while_somebody_of_the_scene_is_not_there(self):
        self.give('charmander')
        self.assertNotIn('hint', self.view())
        self.assertEqual('看看', self.view()['here'][0][4])
        self.press()
        self.assertIsNone(self.f.egg_scene)

    def test_a_place_without_a_body_is_nobody(self):
        thing = dataclasses.replace(SAMPLE, cast={**SAMPLE.cast, 'dog': Cast(spot='farm_board')})
        with mock.patch.object(self.f, 'location', lambda key, z: dict(SPOTS['farm_board'], trainer=None, form='')):
            self.assertIsNone(self.f.egg_cast(thing, 0))
            self.assertFalse(self.f.egg_here(thing, 0, 0))


class Later(EggCase):
    def with_steps(self, *steps, **more):
        take = dataclasses.replace(SAMPLE.takes['small'], steps=steps, **more)
        egg = dataclasses.replace(SAMPLE, takes={**SAMPLE.takes, 'small': take})
        self.enterContext(mock.patch.dict(eggs.TABLE, {SAMPLE.id: egg}))
        self.give('charmander')
        self.press()

    def test_who_came_back_down_can_fly_again(self):
        self.with_steps(eggs.hide('dog'), eggs.show('dog', 28, 25), eggs.go('dog', 34, 25, straight=True))
        self.calm(self.f, 1)
        self.assertGreaterEqual(self.view()['scene']['cast']['dog']['air'], .3)
        self.calm(self.f, 1.2)
        dog = self.view()['scene']['cast']['dog']
        self.assertNotIn('air', dog)
        self.assertEqual(1, dog['up'])

    def test_what_stays_for_a_day_stays_until_the_morning(self):
        self.f.life.offset = 22*HOUR-self.f.now
        self.give('charizard')
        self.press()
        self.play()
        for hour, there in ((23, True), (25, True), (29.9, True), (30.1, False)):
            self.f.life.offset = hour*HOUR-self.f.now
            self.assertEqual(there, 'props' in self.view(), hour)

    def test_a_night_is_one_day_for_a_repeat(self):
        self.f.life.offset = 23*HOUR-self.f.now
        self.give('charmander')
        self.press()
        self.play()
        self.f.life.offset = 25*HOUR-self.f.now
        self.assertIsNone(self.f.egg_actor(SAMPLE, 0))
        self.f.life.offset = 31*HOUR-self.f.now
        self.assertEqual((0, 'small'), self.f.egg_actor(SAMPLE, 0))

    def test_a_story_scene_ends_the_way_home_at_once(self):
        self.give('charmander')
        self.press()
        self.f.egg_mark()
        self.f.egg_scene['cast']['partner']['pos'] = center(X, Y-6)
        self.f.egg_return()
        self.calm(self.f, .1)
        self.assertIsNotNone(self.f.egg_scene)
        with mock.patch.object(self.f, 'egg_stage', lambda z=None: True):
            self.calm(self.f, .1)
        self.assertIsNone(self.f.egg_scene)


class Saves(EggCase):
    def test_damaged_rows_do_no_harm(self):
        for bad in ([], {}, None, 3):
            self.f.egg_log = {}
            self.f.load_eggs(dict(seen={'sample_fire': {'small': dict(form=bad, day=1), 'big': dict(form='charizard', day=1)}}))
            self.assertEqual({'big'}, set(self.f.egg_log['sample_fire']))

    def test_a_partner_of_a_later_version_still_counts(self):
        self.f.load_eggs(dict(seen={'sample_fire': {'small': dict(form='newcomer', shiny=True, day=1)}}))
        self.assertEqual([], self.view()['found'])  # it cannot be drawn
        self.assertTrue(self.f.egg_seen('sample_fire', 'small'))  # so no second present
        self.assertEqual('newcomer', self.f.save_eggs()['seen']['sample_fire']['small']['form'])


if __name__ == '__main__':
    unittest.main()
