"""Easter egg 6: with a Celebi in front, one evening of the misty woods comes back."""
import unittest

from stories import fog_data, fog_dream
from stories.fog import BRIDGE, DETOUR, END, FOX, GRANNY, HEARD, LEAD, ROUTE, START, STRAIGHT, THIN, WON, WOODS
from stories.fog_data import AGAIN, EVENING, FRONT, KNOCK, LEAF, STAY
from world.regions import Z, center

from test_fog_story import Helpers

STEPS = (.1, .075, 1/30, .025)


class Dream(Helpers):
    def before(self, end=DETOUR, solo=False, seat=0, celebi=True, new=True):
        if new:
            self.g = self.game(solo=solo)
            self.f = self.g.field
        f = self.f
        f.flags.update({START: '1', HEARD[LEAD]: '0', HEARD[GRANNY]: '1', THIN: '1', ROUTE: end, END: end, FOX: '0'})
        if end == STRAIGHT:
            f.flags[WON] = '1'
        for n in (0, 1):
            f.seen[n][fog_data.TAG] = 1
            f.seen[n][fog_data.ENTER] = 1
        if celebi:
            self.celebi(seat)
        spot = (9, 23) if end == DETOUR else (31, 20)
        self.put(0, spot)
        self.put(1, (spot[0]+1, spot[1]))
        self.tick(12)
        for i in (0, 1):
            self.shut(i)
        self.tick(9)

    def celebi(self, seat):
        f = self.f
        f.books[seat][f.players[seat]['slot']]['form'] = 'celebi'
        f.sync_lead(seat)
        self.assertEqual('celebi', f.players[seat]['lead'])

    def step(self, seconds, dt=.1):
        for _ in range(round(seconds/dt)):
            self.f.tick(dt)

    def ask(self, choice=AGAIN):
        f = self.f
        self.put(0, (8, 23))
        f.act(0, 'site', BRIDGE)
        self.tick()
        a = f.actions(0)
        self.assertEqual([AGAIN, STAY], [c for c, _ in a['buttons']])
        if f.joint(0):
            self.hold(choice)
        else:
            f.act(0, 'resolve', [a['ticket'], choice])
        self.tick()

    def until(self, phase, limit=120, dt=.1, each=None):
        for _ in range(round(limit/dt)):
            if (self.f.fog_dream or {}).get('phase') == phase:
                return
            if each:
                each()
            self.f.tick(dt)
        self.fail('never reached '+str(phase))

    def test_a_restart_in_the_middle_puts_them_back(self):
        def halfway():
            self.before(new=False)
            self.ask()
            self.was = [list(p['pos']) for p in self.f.players]
            self.until('walk')
        f = self.reload(halfway)
        self.assertIsNone(f.fog_dream)
        self.tick()
        for p, at in zip(f.players, self.was):
            self.assertLess(abs(p['pos'][0]-at[0])+abs(p['pos'][1]-at[1]), 60)
        self.assertFalse(any('fog_back' in row for row in f.seen))
        self.assertFalse(f.egg_seen(EVENING))  # and it can be asked for again

    def test_without_celebi_the_fox_only_waits(self):
        self.before(celebi=False)
        a = self.look(0, BRIDGE)
        self.assertEqual(['tap'], [c for c, _ in a['buttons']])

    def test_staying_leaves_a_leaf_and_the_question_open(self):
        self.before()
        self.ask(STAY)
        f = self.f
        self.assertIsNone(f.fog_dream)
        self.assertFalse(f.egg_seen(EVENING))
        self.assertTrue(f.nearest(0, BRIDGE)['leaf'])
        self.tick(4)
        self.ask(AGAIN)
        self.until('walk')

    def test_the_whole_evening_for_two(self):
        for seat in (0, 1):
            for dt in STEPS:
                with self.subTest(seat=seat, dt=dt):
                    self.before(seat=seat)
                    f = self.f
                    self.ask()
                    before = [list(p['pos']) for p in f.players]
                    self.until('walk', dt=dt)
                    # The one who met the old woman sits as her, the other walks as the fox.
                    self.assertEqual({'0': 'fox', '1': 'granny'}, f.fog_dream_view()['seats'])
                    self.assertEqual(center(*fog_dream.LOST), f.players[0]['pos'])
                    f.act(1, 'site', KNOCK)
                    self.assertEqual(f.now, f.fog_dream['knock'])
                    f.act(1, 'axis', [1, 0])
                    self.step(.5, dt)
                    self.assertEqual(center(7, 22), f.players[1]['pos'])  # she does not get up
                    self.until('home', dt=dt, each=lambda: f.act(0, 'axis', [-1, -.25]))
                    self.until('forth', dt=dt)
                    self.assertTrue(f.egg_seen(EVENING))
                    self.step(3, dt)
                    self.assertIsNone(f.fog_dream)
                    self.assertEqual(before, [list(p['pos']) for p in f.players])
                    self.step(14, dt)
                    self.assertIsNone(f.egg_scene)
                    self.assertIsNone(f.nearest(0, BRIDGE))  # the fox lives at the society now
                    self.assertEqual('hazefox', f.ch4_host().get('pet'))

    def test_nobody_has_to_do_anything(self):
        for solo in (False, True):
            with self.subTest(solo=solo):
                self.before(solo=solo)
                f = self.f
                self.ask()
                self.until('walk')
                self.until('home', limit=60)
                self.assertGreater(f.fog_dream['knocks'], 3)
                self.step(40)
                self.assertTrue(f.egg_seen(EVENING))
                self.assertIsNone(f.fog_dream)

    def test_the_fox_cannot_leave_the_evening(self):
        self.before()
        f = self.f
        self.ask()
        self.until('walk')
        self.until('home', limit=110, each=lambda: f.act(0, 'axis', [1, 0]))
        self.assertEqual(WOODS, f.players[0]['region'])
        self.assertIsNotNone(f.egg_scene)

    def test_an_end_halfway_puts_everybody_back(self):
        for how in ('offline', 'moved'):
            with self.subTest(how):
                self.before()
                f = self.f
                self.ask()
                before = list(f.players[1]['pos'])
                self.until('walk')
                self.step(1)
                if how == 'offline':
                    f.set_presence([True, False])
                else:
                    f.players[0].update(region=Z('fog_harbor'), pos=center(10, 10))
                self.step(6)
                self.assertIsNone(f.fog_dream)
                self.assertEqual(before, f.players[1]['pos'])
                self.assertFalse(f.egg_seen(EVENING))
                self.assertIsNotNone(f.nearest(1, BRIDGE))

    def test_a_restart_in_the_middle_loses_nothing(self):
        def halfway():
            self.before(new=False)
            self.ask()
            self.until('walk')
        f = self.reload(halfway)
        self.tick(1)
        self.assertIsNone(f.fog_dream)
        self.assertFalse(f.egg_seen(EVENING))
        self.assertTrue(f.fog_visible(BRIDGE))

    def test_a_friend_far_away_is_left_alone(self):
        self.before()
        f = self.f
        self.put(1, (30, 23))
        self.ask()
        self.until('walk')
        self.assertEqual({'0': 'fox'}, f.fog_dream_view()['seats'])
        self.assertFalse(f.fog_dream_still(1))
        f.act(1, 'axis', [1, 0])
        self.step(.5)
        self.assertGreater(f.players[1]['pos'][0], center(30, 23)[0])

    def test_the_smallest_stands_in_front(self):
        for solo in (False, True):
            for dt in STEPS:
                with self.subTest(solo=solo, dt=dt):
                    self.before(STRAIGHT, solo=solo)
                    f = self.f
                    self.assertEqual('陪陪它', next(s for s in f.trip_view(0)['spots'] if s['id'] == LEAD)['verb'])
                    f.act(0, 'site', LEAD)
                    self.until('walk', dt=dt)
                    self.assertEqual('little', f.fog_dream['seats'][0])
                    self.until('left', dt=dt)
                    self.until('home', dt=dt)
                    self.step(9, dt)
                    self.assertTrue(f.egg_seen(FRONT))
                    self.assertIsNone(f.fog_dream)
                    self.assertEqual('brave', f.nearest(0, LEAD)['mood'])

    def test_stopping_beside_the_place_is_enough(self):
        self.before(STRAIGHT)
        f = self.f
        f.act(0, 'site', LEAD)
        self.until('left')
        self.step(5)
        self.assertEqual('left', f.fog_dream['phase'])  # it waits for a step of theirs
        f.act(0, 'axis', [0, 1])
        self.step(.3)
        f.act(0, 'axis', [0, 0])
        self.until('home', limit=3)

    def test_near_her_the_fox_walks_on_by_itself(self):
        self.before()
        f = self.f
        self.ask()
        self.until('walk')
        self.step(.5)
        f.players[0]['pos'] = center(9, 23)
        steps = []
        self.until('home', limit=4, each=lambda: steps.append(list(f.players[0]['pos'])))
        self.assertGreater(len(steps), 2)  # it walks, it does not jump

    def test_each_ending_has_its_own_evening(self):
        self.before(STRAIGHT)
        self.assertIsNone(self.f.nearest(0, BRIDGE))
        self.before()
        self.put(0, (31, 20))
        self.f.act(0, 'site', LEAD)
        self.assertIsNone(self.f.egg_scene)


if __name__ == '__main__':
    unittest.main()
