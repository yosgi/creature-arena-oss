"""The photo and the two sheets of letter paper in Tide Town: asked at the right moment, played to the
end, never lost and never written by one alone. Walking into a scene goes along the roads."""
import unittest
from math import dist

import test_tide_story as story
from activities.life import HOUR
from reading import answer, hold
from world.places import SPOTS
from world.regions import MAPS, OUTDOORS, TOWN, Z, center, clear

LIGHTHOUSE = Z('room.lighthouse')
LOOKS = dict(looks=[dict(look=0, outfit='', accessories={})]*2, fed=True)


class TideLettersTest(unittest.TestCase):
    setup_game = story.TideStoryTest.setup_game
    look = story.TideStoryTest.look
    resolve = story.TideStoryTest.resolve
    watch = story.TideStoryTest.watch
    save_and_restore = story.TideStoryTest.save_and_restore
    to_outcome = story.TideStoryTest.to_outcome

    def ready(self, solo=False, photo=True, hour=9):
        """The promise is made; both stand near the lighthouse."""
        f = self.setup_game(solo)
        f.tide_story.update(accepted=True, met=True, heard=True, choice=['give', 'give'])
        if photo:
            f.flags['tide_photo'] = 'x'
            f.tide_story['photo'] = LOOKS
        f.panel = [None, None]
        self.hour(hour)
        for i, x in ((0, 20), (1, 21)):
            f.players[i].update(region=TOWN, pos=center(x, 38))
        return f

    def hour(self, h):
        f = self.f
        f.life.offset += (h-f.life.hour(f.now)) % 24*HOUR
        f.sky = '晴'

    def seconds(self, n):
        for _ in range(round(n/.05)):
            self.f.tick(.05)

    def qiao(self, i=0):
        """Talk to him where he is; the two trainers are not moved."""
        self.f.panel[i] = None
        self.f.life.speak(self.f, i, 4, False)
        self.f.tick_dialogue()
        return self.f.actions(i)

    def test_a_friend_who_leaves_while_they_write_leaves_the_letters_for_both(self):
        f = self.ready()
        f.tide_story['letters'] = dict(day=f.life.day(f.now), shown=False, told=False)
        f.set_presence([False, True])
        self.assertIn('两个人都在', f.travel_view(0)['goal']['hint'])
        for _ in range(3):  # the journal sends them to him, so he says it every time
            self.assertIn('等你们俩都在', self.qiao()['text'])
        self.assertFalse(f.tide_scene)
        f.panel = [None, None]
        # Online but in another place: the same.
        f.set_presence([False, False])
        f.players[1].update(region=Z('windmill_meadow'), pos=center(20, 20))
        self.assertIn('等你们俩都在', self.qiao()['text'])
        # Together in his house at night: nothing about the two of them.
        self.hour(20)
        for i in (0, 1):
            f.players[i].update(region=LIGHTHOUSE, pos=center(3+i, 6))
        said = self.qiao()['text']
        self.assertIn('天亮了到灯塔下来', said)
        self.assertNotIn('等你们俩', said)
        # Both back beside Ampharos: he takes them out.
        self.hour(9)
        f.panel = [None, None]
        for i in (0, 1):
            f.players[i].update(region=TOWN, pos=center(20+i, 38))
        f.life.speak(f, 0, 4, False)
        self.assertEqual('write', f.tide_scene['kind'])

    def test_indoors_at_night_he_keeps_the_paper(self):
        for solo in (True, False):
            with self.subTest(solo=solo):
                f = self.ready(solo, hour=20)
                self.seconds(40)
                self.assertEqual(LIGHTHOUSE, f.life.residents[4].z)
                for i in (0, 1):
                    f.players[i].update(region=LIGHTHOUSE, pos=center(3+i, 6))
                told = self.qiao()
                self.assertEqual('tide_quest', told['id'])
                self.assertIn('天亮了来灯塔下', told['text'])
                self.assertNotIn('等你们俩', told['text'])  # both are standing there
                self.assertNotIn('信纸', self.qiao()['text'])  # once a day; he has more to say
                self.assertEqual(LIGHTHOUSE, f.life.residents[4].z)
                # The next day in front of the lighthouse.
                self.hour(9)
                for i in (0, 1):
                    f.players[i].update(region=TOWN, pos=center(20+i, 38))
                self.assertEqual('tide_letter', self.qiao()['id'])

    def test_the_photo_comes_before_the_letters(self):
        f = self.to_outcome(solo=True)
        f.act(0, 'dismiss', None)
        self.assertFalse(f.letters_open())
        self.assertEqual('dragon_photo', self.qiao()['id'])
        self.resolve(0, 'shoot')
        self.resolve(0, 'continue')
        self.assertEqual('tide_letter', f.panel[0][0])
        # Far away he says where, once, and never brings out the paper first.
        f = self.ready(photo=False)
        f.players[0].update(pos=center(44, 29))
        self.assertIn('合照还没拍', self.qiao()['text'])
        self.assertNotIn('合照还没拍', self.qiao()['text'])

    def test_nobody_is_asked_who_could_not_take_part(self):
        def far(f): f.players[1].update(pos=center(44, 29))
        def away(f): f.players[1].update(region=Z('ranch'))
        def offline(f): f.offline[1] = True
        def rides(f): f.players[1]['ride'] = dict(ph='ride', form='lapras', seat=0)
        def fishes(f): f.life.lines[1] = dict(phase='wait')
        def fights(f): f.players[1]['battling'] = True
        def reads(f): f.tide_open(1, 'tide_departure')
        for busy in (far, away, offline, rides, fishes, fights, reads):
            with self.subTest(busy.__name__):
                f = self.ready()
                busy(f)
                before = list(f.players[1]['pos'])
                f.life.speak(f, 0, 4, False)
                told = f.actions(0)
                self.assertEqual('tide_quest', told['id'])
                self.assertIn('都得空', told['text'])
                # The same when it happens while the question is on screen.
                f = self.ready()
                self.assertEqual('tide_letter', self.qiao()['id'])
                ticket = f.panel[0][1]
                busy(f)
                f.act(0, 'resolve', [ticket, 'write'])
                self.assertIsNone(f.tide_story['letters'])
                self.assertIsNone(f.tide_scene)
                self.assertNotIn('tide_letters', f.flags)
                self.assertLess(dist(before, f.players[1]['pos']) if busy is far else 0, 1)
                self.assertEqual(busy is rides, 'ride' in f.players[1])

    def test_one_who_put_the_controller_down_does_not_write(self):
        f = self.ready()
        self.qiao()
        f.pressed_at[1] = f.now-500
        for _ in range(40):
            f.act(0, 'pledge', [f.panel[0][1], 'write'])
            f.tick(.1)
        self.assertIsNone(f.tide_story['letters'])
        hold(f, 'write')
        self.assertTrue(f.tide_story['letters'])

    def test_later_means_tomorrow_and_survives_a_reload(self):
        f = self.ready(True)
        self.assertIn('还有一样东西', self.qiao()['text'])
        f.act(0, 'heard', f.panel[0][1])  # the last page was on the screen
        self.resolve(0, 'later')
        f.words, f.panel = [[], []], [None, None]
        self.assertEqual(3, len({self.qiao()['text'] for _ in range(3)}))
        self.assertNotIn('信纸', str([self.qiao()['text'] for _ in range(6)]))
        back = self.f = self.save_and_restore()
        back.panel = [None, None]
        self.assertEqual('tide_quest', self.qiao()['id'])
        self.f.life.offset += 24*HOUR
        again = self.qiao()
        self.assertEqual('tide_letter', again['id'])
        self.assertIn('信纸我还留着', again['text'])

    def test_a_panel_closed_by_mistake_can_be_opened_again(self):
        for solo in (True, False):
            with self.subTest(solo=solo):
                f = self.ready(solo)
                self.assertEqual('tide_letter', self.qiao()['id'])
                f.act(0, 'dismiss', f.panel[0][1])
                self.assertIsNone(f.panel[0])
                self.assertIn('再叫我一声', f.notices[0][1])
                f.offer_letters(0)
                self.seconds(3)
                self.assertIsNone(f.panel[0], 'he does not insist')
                again = self.qiao()
                self.assertEqual('tide_letter', again['id'])
                self.assertIn('出远门的人', again['text'], 'closed early: not heard to the end, so all of it again')
                self.resolve(0, 'later')  # an answer: not again today
                self.assertNotIn('先揣着', str(f.notices[0]))
                f.words, f.panel = [[], []], [None, None]
                self.assertEqual('tide_quest', self.qiao()['id'])

    def test_nobody_keeps_the_paper_in_his_pocket_while_they_write(self):
        for solo in (True, False):
            with self.subTest(solo=solo):
                f = self.ready(solo)
                self.qiao()
                for i in (0, 1):
                    if f.panel[i]:
                        f.act(i, 'dismiss', f.panel[i][1])
                self.assertIn('先揣着', str(f.notices))
                self.qiao()
                answer(f, 0, 'write')
                self.assertIsNotNone(f.tide_scene)
                self.assertNotIn('先揣着', str(f.notices))

    def test_a_restart_in_the_middle_loses_nothing(self):
        for solo in (True, False):
            with self.subTest(solo=solo):
                f = self.ready(solo)
                self.qiao()
                answer(f, 0, 'write')
                self.assertIsNotNone(f.tide_scene)
                # Closed during the scene: he plays it again when both are there.
                self.f = f = self.save_and_restore()
                self.game = f.game if hasattr(f, 'game') else self.game
                f.offline = [False, False]
                f.panel = [None, None]
                for i, x in ((0, 20), (1, 21)):
                    f.players[i].update(region=TOWN, pos=center(x, 38))
                self.assertFalse(f.letters_open())
                f.life.speak(f, 0, 4, False)
                self.assertEqual(('write', [0, 1]), (f.tide_scene['kind'], f.tide_scene['seats']))
                self.seconds(20)
                self.assertEqual('tide_letter_same', f.panel[0][0])
                # Closed on the last page: only that page comes again.
                f.panel = [None, None]
                f.load_tide_story(f.tide_state())
                self.assertEqual('tide_letter_same', self.qiao()['id'])
                f.act(0, 'resolve', [f.panel[0][1], 'continue'])
                self.assertTrue(f.tide_state()['letters']['told'])
                self.seconds(8)
                self.assertEqual('tide_quest', self.qiao()['id'])

    def test_a_save_that_lost_the_scene_gets_it_back(self):
        f = self.ready(True)
        f.flags['tide_letters'] = 'x'
        state = f.tide_state()
        state['letters'] = dict(day=0)  # written indoors at night by an earlier version
        f.load_tide_story(state)
        f.life.speak(f, 0, 4, False)
        self.assertEqual('write', f.tide_scene['kind'])

    # ---- walking to the places ----
    def test_nobody_is_pulled_through_a_wall(self):
        f = self.ready()
        dragon = center(SPOTS['lamplight']['x'], SPOTS['lamplight']['y'])
        rows, walked, refused = MAPS[TOWN]['rows'], 0, 0
        for y in range(len(rows)):
            for x in range(len(rows[0])):
                start = center(x, y)
                f.players[0]['pos'] = list(start)  # whoever stands where somebody came to can still leave
                if not clear(start, TOWN, f.walls(0, TOWN)) or dist(start, dragon) > 400:
                    continue
                ways = f.tide_ways([0])
                if not ways:
                    refused += 1
                    continue
                walked += 1
                f.tide_play('sit', [0])
                last = start
                while f.tide_scene:
                    f.now += .05
                    f.tide_scene_step()
                    at = f.players[0]['pos']
                    self.assertTrue(clear(at, TOWN), (x, y, at))
                    self.assertLess(dist(last, at), 9)  # walks, does not jump
                    last = list(at)
                f.panel = [None, None]
        self.assertGreater(walked, 60)
        self.assertGreater(refused, 20)

    def test_the_scene_waits_until_everybody_has_arrived(self):
        f = self.ready()
        f.players[1]['pos'] = center(18, 34) if clear(center(18, 34), TOWN) else center(17, 37)
        f.tide_play('sit', [0, 1])
        s = f.tide_scene
        while f.now < s['at']+1.2:
            f.now += .05
            f.tide_scene_step()
        self.assertEqual([False, False], [p['moving'] for p in f.players])

    def test_a_friend_on_the_water_stays_there(self):
        f = self.ready()
        f.players[1].update(pos=center(16, 39), ride=dict(ph='ride', form='lapras', seat=0))
        self.assertEqual([0], f.tide_near_seats(0))

    def test_a_scene_does_not_swallow_the_one_of_the_friend(self):
        f = self.ready()
        f.tide_play('feed', [0])
        f.tide_play('sit', [1])
        self.assertEqual('tide_outcome', f.panel[0][0])

    def test_he_walks_out_of_the_lighthouse(self):
        f = self.ready(True, photo=False, hour=20)
        self.seconds(40)
        self.assertEqual(LIGHTHOUSE, f.life.residents[4].z)
        f.offer_photo(0)
        last = list(f.life.residents[4].pos)
        for _ in range(100):
            f.tick(.05)
            q = f.life.residents[4]
            if q.z >= OUTDOORS:
                self.assertLess(dist(last, q.pos), 40)
                last = list(q.pos)
        self.assertEqual(TOWN, q.z)


if __name__ == '__main__':
    unittest.main()
