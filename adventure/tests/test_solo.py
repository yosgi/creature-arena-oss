"""Run with python3 -m unittest -v test_solo.py."""
import unittest
from contextlib import nullcontext
from types import SimpleNamespace
from unittest.mock import patch

from field.trip import AFTER_SCENE
from rooms.room import Room
from stories import scenes
from world.regions import TOWN, center


class CompanionNews(unittest.TestCase):
    """What the companion caught is told between scenes and talks, never in the middle."""

    def setUp(self):
        room = Room()
        room.tokens[0], room.clients[0] = 'owner', SimpleNamespace(closed=False)
        g = room.game
        for action, value in (('solo', dict(name='小岚', look=5)), ('ok', [0])):
            room.act(0, dict(action=action, value=value, rev=g.revision))
        self.f = f = g.field
        f.tide_story.update(accepted=True, met=True, heard=True, opening=[True, True], choice=['give', 'give'])
        f.panel, f.words, f.sky = [None, None], [[], []], '晴'
        for i in (0, 1):
            f.players[i].update(region=TOWN, pos=center(21+2*i, 38))
        f.title_until = [0, 0]
        self.assertFalse(scenes.engaged(f, 0))

    def told(self, seconds):
        """Seconds until the news comes, or None."""
        f, start, size = self.f, self.f.now, len(self.f.books[1])
        while f.now < start+seconds:
            f.now += .1
            f.tick_companion()
            if len(f.books[1]) > size:
                self.assertIn('收服了', str(f.notices[0][1]))
                return f.now-start
        return None

    def test_it_waits_for_the_end_and_a_moment_longer(self):
        f = self.f
        def scene(on): f.tide_scene = dict(kind='feed', at=f.now, seats=[0, 1]) if on else None
        def talk(on): f.life.talk[0] = dict(name='阿澄', text='「早啊！」') if on else None
        def page(on): f.panel[0] = ('tide_quest', 9) if on else None
        def words(on): f.words[0] = [('乔叔', (('乔叔', '早啊！'),))] if on else []
        def result(on): f.results[0] = dict(kind='wildResult') if on else None
        def another_story(on): self.on = on
        for busy in (scene, talk, page, words, result, another_story):
            with self.subTest(busy.__name__):
                del f.books[1][1:]
                f.next_ai = f.now+3
                other = patch.object(scenes, 'scene_of', lambda f, i, but='': ('valley', 'x') if self.on else ('', ''))
                with other if busy is another_story else nullcontext():
                    busy(True)
                    self.assertTrue(scenes.engaged(f, 0))
                    self.assertIsNone(self.told(90))
                    busy(False)
                    self.assertAlmostEqual(AFTER_SCENE, self.told(30), delta=.3)

    def test_it_keeps_its_hour_when_nothing_is_going_on(self):
        self.f.next_ai = self.f.now+3
        self.assertAlmostEqual(3, self.told(10), delta=.2)
        self.assertAlmostEqual(60, self.told(70), delta=.3)


class SingleTrainer(unittest.TestCase):
    def setUp(self):
        self.room = Room()
        self.room.tokens[0] = 'owner'
        self.room.clients[0] = SimpleNamespace(closed=False)
        self.g = self.room.game
        self.profile = dict(name='小岚', look=5)

    def send(self, action, value=None, seat=0):
        self.room.act(seat, dict(action=action, value=value, rev=self.g.revision))

    def test_occupied_seat_is_never_replaced(self):
        self.send('solo', self.profile, seat=1)
        self.assertFalse(self.g.solo)
        self.room.tokens[1] = 'friend'
        self.assertFalse(self.room.can_start_solo())
        self.send('solo', self.profile)
        self.assertFalse(self.g.solo)
        self.assertEqual(self.g.kind, 'lobby')
        self.send('ok', self.profile)
        self.send('ok', dict(name='小林', look=4), seat=1)
        self.assertEqual(self.g.kind, 'pick')
        self.assertFalse(self.g.solo)

    def test_solo_after_ready_preserves_character(self):
        self.send('ok', self.profile)
        self.send('solo')
        self.assertTrue(self.g.solo)
        self.assertEqual(self.g.players[0]['name'], '小岚')
        self.assertEqual(self.g.players[0]['look'], 5)
        self.assertNotEqual(self.g.players[1]['name'], '小岚')
        self.assertFalse(self.room.can_start_solo())

    def test_solo_starter_enters_tide_town(self):
        from world.regions import TOWN

        self.send('solo', self.profile)
        self.send('ok', [0])
        self.assertEqual(self.g.kind, 'field')
        self.assertEqual(self.g.players[0]['region'], TOWN)
        self.assertEqual(self.g.players[0]['team'], [0])
        self.assertEqual(self.g.players[1]['team'], [1])
        self.assertEqual(self.g.view(0)['scene']['book'][0]['level'], 1)
