"""Two trainers on one couch answer the same talk, through the real pages and the real server: one opens it with a
press, the friend reads along, and each holds an answer. No choice may be lost without a word."""
import json
import subprocess
import unittest
from pathlib import Path

from stories import valley as V
from stories.bay_data import CARP, FED
from test_bay_story import BayStoryTest
from test_shown_is_done import static
from test_valley_story import Village

TICK, HOLD = .075, .6  # HOLD: as in web/choices.js
A, B, Y = 'a', 'b', 'y'  # the keys of the first three rows


class Pages:
    """The two pages (couch_talk.mjs) beside a field."""

    def __init__(self, field):
        self.f, self.keys = field, [{}, {}]
        here = Path(__file__).resolve().parent
        self.node = subprocess.Popen(['node', '--no-warnings', '--experimental-vm-modules', str(here/'couch_talk.mjs'),
                                      str(here.parent/'web')], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        self.node.stdin.write(static()+'\n')

    def close(self):
        self.node.stdin.close()
        self.node.wait(10)
        self.node.stdout.close()

    def tick(self):
        f = self.f
        f.tick(TICK)
        line = dict(now=f.now, trips=[f.trip_view(i) for i in (0, 1)], keys=self.keys,
                    players=[dict(name=p.get('name')) for p in f.players])
        self.node.stdin.write(json.dumps(line, ensure_ascii=False, default=str)+'\n')
        self.node.stdin.flush()
        self.now = json.loads(self.node.stdout.readline())
        for seat, action, *value in self.now['sent']:
            f.act(seat, action, value[0] if value else None)
        return self.now

    def run(self, seconds):
        for _ in range(round(seconds/TICK)):
            self.tick()
        return self.now

    def hold(self, seat, key):
        self.keys[seat] = {key: True} if key else {}


class Carp(BayStoryTest):
    def pages(self, opener):
        self.setUp()
        f = self.f
        self.enter(0, 1)
        self.calm()
        self.finish()
        self.run_for(.2)
        f.panel[:], f.listen[:] = [None, None], [None, None]
        f.flags.pop(FED, None)
        f.bay_feed = None
        for i in (0, 1):
            self.at(i, CARP)
        f.offline[:], f.pressed_at[:] = [False, False], [f.now, f.now]
        pages = Pages(f)
        self.addCleanup(pages.close)
        f.act(opener, 'site', CARP)  # only one of them presses
        pages.run(5)
        self.assertEqual([CARP, CARP], [p and p[0] for p in f.panel])
        self.assertEqual(3, len(pages.now['rows']))
        return f, pages

    def both(self, f):
        self.assertTrue(f.shared_story_claimed(CARP))
        self.assertIn(FED, f.flags)

    def test_each_answer_counts_in_every_order(self):
        for opener in (0, 1):
            for feeds in (0, 1):
                for late in (0,) if opener else (-.45, 0, .45):
                    with self.subTest(opener=opener, feeds=feeds, invited_later=late):
                        f, pages = self.pages(opener)
                        self.assertIn('各选各的', pages.now['say'])
                        first, second = (feeds, B), (1-feeds, A)
                        if late < 0:
                            first, second = second, first
                        pages.hold(*first)
                        if late:
                            pages.run(abs(late))
                        pages.hold(*second)
                        pages.run(HOLD+.9)
                        self.both(f)
                        pages.hold(0, None)
                        pages.hold(1, None)
                        pages.run(1)
                        self.assertEqual([None, None], f.panel)


class Fox(Village):
    """A talk one opens and the friend only reads along with: one answer counts for both."""

    def pages(self, opener=0):
        self.setUp()
        self.to_choice()
        self.morning()
        self.pick(0, 'later')
        self.close()
        self.run_for(20)
        f = self.f
        f.offline[:], f.pressed_at[:] = [False, False], [f.now, f.now]
        for n in (0, 1, 0, 1):
            f.act(n, 'dismiss', None)  # a word meant for one of them
        f.heard.clear()
        self.open(opener, V.FOX)
        at = f.players[opener]['pos']
        f.players[1-opener].update(region=V.VALLEY, pos=at[:])
        pages = Pages(f)
        self.addCleanup(pages.close)
        pages.run(6)
        self.assertEqual(opener, f.listen[1-opener])
        self.assertIn('谁选都算两个人的', pages.now['say'])
        self.assertEqual(['join', 'pet', 'later'], [cmd for cmd, _ in f.actions(opener)['buttons']])
        return f, pages

    def test_the_other_answer_is_still_given(self):
        for opener in (0, 1):
            for late in (0, .45):
                with self.subTest(opener=opener, late=late):
                    f, pages = self.pages(opener)
                    pages.hold(0, B)
                    if late:
                        pages.run(late)
                    pages.hold(1, A)
                    pages.run(HOLD+.9)
                    self.assertIsNotNone(f.valley_pet)
                    self.assertTrue(f.shared_story_claimed(V.FOX))
                    pages.run(1)
                    self.assertEqual([None, None], f.panel)

    def test_one_answer_closes_it_for_both(self):
        for theirs in (None, Y, B):  # nothing, "later", the same
            with self.subTest(theirs=theirs):
                f, pages = self.pages()
                pages.hold(0, B)
                pages.run(.3)
                pages.hold(1, theirs)
                pages.run(HOLD+.3)
                self.assertEqual(0, f.valley_pet[0])
                self.assertEqual([None, None], f.panel)
                self.assertEqual([False, False], pages.now['open'])

    def test_the_friend_leaves_while_one_is_about_to_answer(self):
        f, pages = self.pages()
        pages.hold(1, A)
        pages.run(.3)
        pages.hold(0, 'x')  # the key to go
        pages.run(HOLD+1)
        self.assertTrue(f.shared_story_claimed(V.FOX))
        self.assertEqual([None, None], f.panel)

    def test_who_lets_go_gives_no_answer(self):
        f, pages = self.pages()
        pages.hold(1, A)
        pages.run(.2)
        pages.hold(0, B)
        pages.run(.2)
        pages.hold(1, None)
        pages.run(HOLD+.3)
        self.assertEqual([None, None], f.panel)
        self.assertFalse(f.shared_story_claimed(V.FOX))


if __name__ == '__main__':
    unittest.main()
