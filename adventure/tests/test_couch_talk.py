"""Two trainers on one couch answer the same talk, through the real pages and the real server: one opens it with a
press, the friend reads along, and each holds an answer. No choice may be lost without a word."""
import json
import subprocess
import unittest
from pathlib import Path

from stories import sprout, valley as V
from stories.bay_data import CARP, FED
from stories.fog_data import LEAD, STRAIGHT
from test_bay_story import BayStoryTest
from test_fog_story import Helpers as FogStory
from test_maple_town import Town
from test_shown_is_done import static
from test_tide_letters import TideLettersTest
from test_valley_story import Village
from world.places import SPOTS
from world.regions import TOWN, center

TICK, HOLD = .075, .6  # HOLD: as in web/choices.js
A, B, Y = 'a', 'b', 'y'  # the keys of the first three rows


class Pages:
    """The two pages (couch_talk.mjs) beside a field."""

    def __init__(self, field):
        self.f, self.keys, self.click = field, [{}, {}], None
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
        line = dict(now=f.now, trips=[f.trip_view(i) for i in (0, 1)], keys=self.keys, click=self.click,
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

    def to_choices(self):
        """Turn the pages of the talk until the answers are there."""
        for _ in range(12):
            self.run(1.5)
            if self.now['rows']:
                return
            self.hold(0, A)
            self.tick()
            self.hold(0, None)
        raise AssertionError('no answers')


class Carp(BayStoryTest):
    OPENER = True  # one of them presses, and says which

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


class SameAsApart(unittest.TestCase):
    """The box says that each chooses for themselves: then the friend, who holds nothing, sees after an answer what
    they would see on a device of their own. The table in talk.js and the server cannot drift apart unseen."""

    def after(self, story, cmd, seat, couch):
        story = story('setUp')
        f, pages = story.pages(*(0,) if story.OPENER else ())
        self.assertIn('各选各的', pages.now['say'])
        point = f.actions(seat)
        if couch:
            pages.hold(seat, (A, B, Y)[[c for c, _ in point['buttons']].index(cmd)])
            pages.run(HOLD+.3)
            pages.hold(seat, None)
            pages.run(1)
        else:
            f.act(seat, 'resolve', [point['ticket'], cmd])
            for _ in range(24):
                f.tick(TICK)
        seen = [p and (p[0], [c for c, _ in f.actions(i)['buttons']]) for i, p in enumerate(f.panel)]
        story.doCleanups()
        return seen

    def test_the_friend_keeps_what_they_would_keep_apart(self):
        for story, cmds in ((Carp, ('join', 'feed', 'later')), (Dawn, ('pet', 'join', 'later'))):
            for cmd in cmds:
                for seat in (0, 1):
                    with self.subTest(story=story.__name__, cmd=cmd, seat=seat):
                        apart = self.after(story, cmd, seat, False)
                        self.assertEqual(apart, self.after(story, cmd, seat, True))
                        self.assertTrue(apart[1-seat])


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
        self.assertEqual(['pet', 'join', 'later'], [cmd for cmd, _ in f.actions(opener)['buttons']])
        return f, pages

    def test_the_other_answer_is_still_given(self):
        for opener in (0, 1):
            for late in (0, .45):
                with self.subTest(opener=opener, late=late):
                    f, pages = self.pages(opener)
                    pages.hold(0, A)
                    if late:
                        pages.run(late)
                    pages.hold(1, B)
                    pages.run(HOLD+.9)
                    self.assertIsNotNone(f.valley_pet)
                    self.assertTrue(f.shared_story_claimed(V.FOX))
                    pages.run(1)
                    self.assertEqual([None, None], f.panel)

    def test_one_answer_closes_it_for_both(self):
        for theirs in (None, Y, A):  # nothing, "later", the same
            with self.subTest(theirs=theirs):
                f, pages = self.pages()
                pages.hold(0, A)
                pages.run(.3)
                pages.hold(1, theirs)
                pages.run(HOLD+.3)
                self.assertEqual(0, f.valley_pet[0])
                self.assertEqual([None, None], f.panel)
                self.assertEqual([False, False], pages.now['open'])

    def test_the_friend_leaves_while_one_is_about_to_answer(self):
        f, pages = self.pages()
        pages.hold(1, B)
        pages.run(.3)
        pages.hold(0, 'x')  # the key to go
        pages.run(HOLD+1)
        self.assertTrue(f.shared_story_claimed(V.FOX))
        self.assertEqual([None, None], f.panel)

    def test_who_lets_go_gives_no_answer(self):
        f, pages = self.pages()
        pages.hold(1, B)
        pages.run(.2)
        pages.hold(0, A)
        pages.run(.2)
        pages.hold(1, None)
        pages.run(HOLD+.3)
        self.assertEqual([None, None], f.panel)
        self.assertFalse(f.shared_story_claimed(V.FOX))


class Dawn(Village):
    """Both have the page of the morning, and each answers for themselves: whoever is done closes only their own."""
    OPENER = False
    KEYS = dict(pet=A, join=B, later=Y)

    def pages(self):
        self.setUp()
        self.to_choice()
        self.morning()
        f = self.f
        f.offline[:], f.pressed_at[:] = [False, False], [f.now, f.now]
        pages = Pages(f)
        self.addCleanup(pages.close)
        pages.to_choices()
        self.assertEqual([V.DAWN]*2, [p and p[0] for p in f.panel])
        self.assertIn('各选各的', pages.now['say'])
        return f, pages

    def press(self, pages, seat, cmd):
        pages.hold(seat, self.KEYS[cmd])
        pages.run(HOLD+.3)
        pages.hold(seat, None)
        pages.run(.6)

    def test_an_answer_leaves_the_page_of_the_friend_open(self):
        for first in (0, 1):
            for mine in self.KEYS:
                for theirs in self.KEYS:
                    with self.subTest(first=first, mine=mine, theirs=theirs):
                        f, pages = self.pages()
                        friend = 1-first
                        self.press(pages, first, mine)
                        self.assertIsNone(f.panel[first])
                        self.assertEqual(V.DAWN, f.panel[friend] and f.panel[friend][0])
                        self.assertTrue(pages.now['open'][friend])
                        self.assertFalse(f.shared_story_claimed(V.FOX))
                        self.press(pages, friend, theirs)
                        if theirs == 'pet' and mine == 'join':
                            self.assertFalse(f.shared_story_claimed(V.FOX), 'they are asked once more')
                            pages.run(5)
                            self.press(pages, friend, 'later')
                        for seat in (0, 1):  # whoever stroked it is asked once more
                            if f.panel[seat]:
                                self.press(pages, seat, 'later')
                        pages.run(5)
                        for seat in (0, 1):
                            if f.panel[seat] and f.panel[seat][0] == V.DAWN:
                                self.press(pages, seat, 'later')
                        self.assertEqual('join' in (mine, theirs), f.shared_story_claimed(V.FOX))
                        if 'join' in (mine, theirs):
                            self.assertEqual([1, 1], [sum(m.get('bond') == 'village' for m in b) for b in f.books])
                            self.assertFalse(any(n and '就一起走' in str(n[1]) for n in f.notices), 'it would stand beside the card')


class StrokeTogether(Dawn):
    test_an_answer_leaves_the_page_of_the_friend_open = None

    def test_both_strokes_count_and_are_told_apart_from_one(self):
        """Beside each other the second one only said the same words again, and looked lost."""
        for first in (0, 1):
            for late in (0, .3):
                with self.subTest(first=first, late=late):
                    f, pages = self.pages()
                    one, two = (p['pos'] for p in f.players)
                    f.valley_fox.pos = [(one[0]+two[0])/2, (one[1]+two[1])/2+20]
                    pages.hold(first, A)
                    pages.run(late)
                    pages.hold(1-first, A)
                    pages.run(HOLD+.4)
                    self.assertFalse(any(p and p[0] == V.DAWN for p in f.panel))
                    self.assertEqual([V.PET_BOTH]*2, [f.notices[i][1] for i in (0, 1)])
                    pages.hold(0, None)
                    pages.hold(1, None)
                    pages.run(9)
                    self.assertEqual([V.DAWN]*2, [p and p[0] for p in f.panel])  # both are asked again


class TooSoon(Village):
    """A press that comes with the page, before the answers can be read: it answers nothing, and the box says why."""

    def pages(self):
        self.setUp()
        self.to_choice()
        self.morning()
        f = self.f
        f.offline[:], f.pressed_at[:] = [False, False], [f.now, f.now]
        for i in (0, 1):
            f.panel[i] = None
        pages = Pages(f)
        self.addCleanup(pages.close)
        pages.run(1)
        for i in (0, 1):
            f.open_talk(i, V.DAWN)
            f.offered[i] = f.panel[i][1]
        pages.run(6)
        pages.hold(0, A)  # turns to the answers
        while not pages.tick()['rows']:
            pass
        return f, pages

    def test_it_is_said_that_the_key_has_to_go_up_first(self):
        for way in ('key', 'finger'):
            for seat in (0,) if way == 'finger' else (0, 1):
                for late in (0, .15, .3) if seat or way == 'finger' else (None, 0, .15, .3):  # None: held from the page before
                    with self.subTest(way=way, seat=seat, late=late):
                        f, pages = self.pages()
                        if late is not None:
                            pages.hold(0, None)
                            pages.tick()
                            pages.run(late)

                        def hold(down):
                            if way == 'key':
                                pages.hold(seat, A if down else None)
                            else:
                                pages.click = 0 if down else None
                        hold(True)
                        pages.run(4)
                        self.assertEqual([V.DAWN]*2, [p and p[0] for p in f.panel])
                        self.assertIn('先松开，再按住来选', pages.now['say'])
                        self.assertIn(f.players[seat]['name'], pages.now['say'])
                        hold(False)
                        pages.run(.3)
                        self.assertNotIn('先松开', pages.now['say'])
                        hold(True)
                        pages.run(HOLD+.3)
                        self.assertIsNotNone(f.valley_pet)
                        self.assertNotEqual(V.DAWN, f.panel[seat] and f.panel[seat][0])


class HoldsThePage(Town):
    """In the archive one holds the page of the ledger open and the other turns the dial."""

    def test_who_holds_the_page_is_not_told_to_let_go(self):
        for reader in (0, 1):
            with self.subTest(reader=reader):
                self.setUp()
                f, other = self.f, 1-reader
                f.offline[:], f.pressed_at[:] = [False, False], [f.now, f.now]
                f.players[reader].update(region=sprout.ARCHIVE, pos=center(9, 8), moving=False)
                f.players[other].update(region=sprout.ARCHIVE, pos=center(15, 7), moving=False)
                pages = Pages(f)
                self.addCleanup(pages.close)
                pages.run(.5)
                pages.hold(reader, A)
                f.sprout_touch(reader, sprout.LEDGER)
                f.sprout_touch(other, sprout.BOX)
                for turn in range(3):
                    said = set()
                    for _ in range(round(4/TICK)):
                        f.pressed_at[:] = [f.now, f.now]
                        said.add(pages.tick()['say'])
                    self.assertTrue(pages.now['rows'])
                    self.assertFalse([text for text in said if '松开' in text], turn)
                    self.assertEqual(reader, f.sprout_reader and f.sprout_reader[0])
                    self.assertEqual(turn, len(f.sprout_dial))  # the key on the page has turned nothing
                    if turn == 1:  # nor when they let go for a moment and press again
                        pages.hold(reader, None)
                        pages.run(.2)
                        pages.hold(reader, A)
                        pages.run(HOLD+.5)
                        self.assertEqual(1, len(f.sprout_dial))
                    pages.hold(other, 'abyx'[f.sprout_code[turn]])
                    pages.run(HOLD+.4)
                    pages.hold(other, None)
                    pages.run(.2)


class Asleep(Village):
    """One question for both in the box they share, and one of them has put the controller down beside the other."""

    def pages(self, sleeper):
        self.setUp()
        self.to_choice()
        f = self.f
        for i in (0, 1):
            self.look(i)
        self.close()
        awake = 0 if sleeper is None else 1-sleeper
        f.offline[:], f.pressed_at[:] = [False, False], [f.now, f.now]
        self.open(awake, V.FOX)
        f.players[1-awake].update(region=V.VALLEY, pos=f.players[awake]['pos'][:])
        pages = Pages(f)
        self.addCleanup(pages.close)
        pages.run(3)
        if sleeper is not None:
            f.pressed_at[sleeper] = f.now-61
        for _ in range(12):
            pages.run(1.5)
            if pages.now['rows']:
                break
            pages.hold(awake, A)
            pages.tick()
            pages.hold(awake, None)
        pages.run(.3)
        self.assertEqual([V.FOX, V.FOX], [p and p[0] for p in f.panel])
        self.assertEqual('stop', f.actions(awake)['buttons'][0][0])
        return f, pages

    def test_the_box_says_who_decides_and_their_key_or_click_does(self):
        for sleeper in (0, 1):
            for way in ('key', 'click'):
                with self.subTest(sleeper=sleeper, way=way):
                    f, pages = self.pages(sleeper)
                    self.assertIn(f"{f.players[sleeper]['name']}这会儿不在，这次你来定", pages.now['say'])
                    if way == 'key':
                        pages.hold(1-sleeper, A)
                    else:
                        pages.click = 0  # the finger or the mouse on the first row of the box
                    pages.run(HOLD+.6)
                    self.assertTrue(f.valley_can_fight())

    def test_it_says_together_while_both_play(self):
        f, pages = self.pages(None)
        self.assertNotIn('你来定', pages.now['say'])
        pages.hold(1, A)
        pages.run(HOLD+.6)
        self.assertFalse(f.valley_can_fight())
        pages.hold(0, A)
        pages.run(HOLD+1)
        self.assertTrue(f.valley_can_fight())


class Weezing(FogStory):
    """Going into a battle together is asked of the friend, unless they hold down the same answer."""

    def pages(self, opener):
        self.setUp()
        self.part()
        self.choose(STRAIGHT)
        f = self.f
        for i in (0, 1):
            self.shut(i)
            self.at(i, LEAD)
        f.players[1]['pos'][0] += 26
        f.pressed_at[:] = [f.now, f.now]
        f.act(opener, 'site', LEAD)
        pages = Pages(f)
        self.addCleanup(pages.close)
        pages.to_choices()
        self.assertEqual(opener, f.listen[1-opener])
        self.assertEqual(2, len(pages.now['rows']))  # together, or another way
        return f, pages

    def test_both_hold_it_and_the_battle_begins(self):
        for opener, first, late in ((0, 0, 0), (0, 0, .3), (0, 1, .3), (1, 0, .3), (1, 1, .5)):
            with self.subTest(opener=opener, first=first, late=late):
                f, pages = self.pages(opener)
                pages.hold(first, A)
                if late:
                    pages.run(late)
                pages.hold(1-first, A)
                pages.run(HOLD+.2)
                self.assertIsNotNone(f.fights[0])
                self.assertIs(f.fights[0], f.fights[1])
                self.assertIsNone(f.invite)

    def test_whoever_holds_nothing_or_let_go_or_wants_something_else_is_asked(self):
        for theirs in ('nothing', 'let go', 'something else'):
            with self.subTest(theirs):
                f, pages = self.pages(0)
                pages.hold(0, A)
                pages.run(.2)
                if theirs != 'nothing':
                    pages.hold(1, A if theirs == 'let go' else B)
                    pages.run(.2)
                if theirs == 'let go':
                    pages.hold(1, None)
                pages.run(HOLD)
                self.assertEqual([None, None], f.fights)
                self.assertEqual((0, LEAD), (f.invite['host'], f.invite['id']))


class Ampharos(TideLettersTest):
    """One pets it and the other wants the picture: both happen, or whoever is left out reads why."""

    def pages(self, opener):
        self.setUp()
        f = self.ready(photo=False)
        x, y = SPOTS['lamplight']['x'], SPOTS['lamplight']['y']
        for i, d in ((0, -1), (1, 1)):
            f.players[i].update(region=TOWN, pos=center(x+d, y+1))
        f.pressed_at[:] = [f.now, f.now]
        f.act(opener, 'site', 'lamplight')
        pages = Pages(f)
        self.addCleanup(pages.close)
        pages.to_choices()
        self.assertEqual(['photo', 'pet'], [cmd for cmd, _ in f.actions(opener)['buttons']])
        return f, pages

    def test_both_answers_happen(self):
        for opener in (0, 1):
            for first, late in ((0, 0), (0, .3), (1, .3)):
                for wish in (A, B):
                    with self.subTest(opener=opener, first=first, late=late, first_holds=wish):
                        f, pages = self.pages(opener)
                        pages.hold(first, wish)
                        if late:
                            pages.run(late)
                        pages.hold(1-first, B if wish == A else A)
                        petted, photo, said = False, False, ''
                        for _ in range(150):
                            pages.tick()
                            petted |= bool(f.dragon_pats)
                            said += ''.join(str(n[1]) for n in f.notices if n)
                            photo |= any(p and p[0] == 'dragon_photo' for p in f.panel)
                            if not f.panel[0] and not f.panel[1]:
                                pages.keys = [{}, {}]
                        self.assertTrue(photo)
                        # The talk about the picture is for both: then the hand on its head has to wait.
                        self.assertEqual(not petted, '你选的「和它打个招呼」这次没算上' in said)
                        if wish == B:
                            self.assertTrue(petted)


# Only the pages are looked at here; the stories have their own tests.
for one, base in ((Dawn, Village), (Asleep, Village), (Weezing, FogStory), (Ampharos, TideLettersTest)):
    for name in dir(base):
        if name.startswith('test_'):
            setattr(one, name, None)
del one, base, name, FogStory, TideLettersTest


if __name__ == '__main__':
    unittest.main()
