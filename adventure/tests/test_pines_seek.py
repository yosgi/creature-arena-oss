"""The fourth figure (stories/pines_seek.py): who meets Shade, the game of hide and seek, and what is kept."""
import unittest
from math import dist

from stories import eggs, pines_seek as S
from stories.eggs import PARTNER
from stories.school import CARDS, DONE, END, FOREST, GHOST, NOTE, SCHOOL, STAY, TOGETHER
from battle.encounter import member
from creatures.field_data import ROOT
from test_meadow_story import clock, game
from world.regions import center, clear, route


class Seek(unittest.TestCase):
    solo = False

    def setUp(self):
        self.start('haunter')

    def start(self, form, hour=22, end=STAY):
        self.f = f = game(self.solo)
        f.flags.update({END: end, DONE: NOTE, 'school_started': '1', 'school_north': '1'})
        clock(f, hour)
        mon = member(ROOT[form], 20, FOREST)
        mon['form'] = form
        f.add_mon(0, mon)
        slot = len(f.books[0])-1
        f.party[0] = [slot]
        f.players[0].update(slot=slot, lead=form)
        for i in (0, 1):
            f.seen[i]['school_counting'] = 1
            f.players[i].update(region=FOREST, pos=center(26+i, 14))
            f.grace[i] = f.now+999
        self.tick(3)
        f.panel, f.words, f.gains, f.order_told = [None, None], [[], []], [None, None], None

    def tick(self, seconds, step=.1):
        for _ in range(round(seconds/step)):
            self.f.tick(step)

    def press(self):
        egg = eggs.TABLE[S.ID]
        self.f.act(0, 'site', egg.key)
        self.tick(2)
        self.assertTrue(self.f.egg_scene, 'did not begin')
        # The page lights the two ghosts and holds up the drawing by this.
        self.assertTrue(self.f.school_view(0)['school'].get('kin'))

    def play(self, where, limit=100):
        """Until the end; the trainers stand at these cells as soon as they may run."""
        f, said, found = self.f, set(), None
        for _ in range(limit*10):
            s = f.egg_scene
            if not s:
                break
            said |= {w.get('text') for w in s['says']} | {n[1] for n in f.notices if n}
            if s.get('seek'):
                found = s['seek']['found']
                if s['wait'] and s['wait'][0] == 'roam':
                    for i, at in enumerate(where):
                        f.players[i]['pos'] = center(*at)
            self.tick(.1)
        self.assertIsNone(f.egg_scene)
        return said, found

    def test_every_stage_meets_shade_and_the_drawing_changes(self):
        for form, word in (('gastly', '小的那只'), ('haunter', '你看我'), ('gengar', '你看我')):
            with self.subTest(form):
                self.start(form)
                self.assertNotIn('four', self.f.view(0)['trip']['school'])
                self.press()
                self.assertTrue(self.f.view(0)['trip']['school']['busy'], 'a second Shade stands by the door')
                said, _ = self.play(((34, 24), (34, 25)))
                self.assertTrue(any(word in (t or '') for t in said), said)
                self.assertTrue(self.f.view(1)['trip']['school']['four'])

    def test_only_by_night_after_the_story_and_never_with_itself(self):
        egg = eggs.TABLE[S.ID]
        self.assertTrue(self.f.egg_open(egg))
        clock(self.f, 12)
        self.assertFalse(self.f.egg_open(egg))
        clock(self.f, 22)
        self.f.books[0][self.f.players[0]['slot']]['bond'] = S.GHOST
        self.assertFalse(self.f.egg_open(egg))
        self.start('haunter', end='')
        self.assertFalse(self.f.egg_open(egg))
        self.start('haunter', end=TOGETHER)
        self.assertTrue(self.f.egg_open(egg))

    def test_shade_that_came_along_meets_a_small_one_and_they_play_too(self):
        self.start('gengar', end=TOGETHER)
        f = self.f
        f.books[0][f.players[0]['slot']]['bond'] = S.GHOST
        self.assertFalse(f.egg_open(eggs.TABLE[S.ID]))
        self.assertTrue(f.egg_open(eggs.TABLE[S.SHADE_ID]))
        self.tick(12)  # the bell that greets them has rung out
        self.assertIs(eggs.TABLE[S.SHADE_ID], f.egg_hint[0])
        f.act(0, 'site', eggs.TABLE[S.SHADE_ID].key)
        self.tick(2)
        self.assertEqual('gastly', f.egg_scene['cast']['shade']['form'])
        self.assertTrue(f.school_view(0)['school'].get('kin'))
        told = [set(), set()]
        said = set()
        for _ in range(1100):
            if not f.egg_scene:
                break
            said |= {w.get('text') for w in f.egg_scene['says']}
            for i in (0, 1):
                told[i].add((f.notices[i] or (0, ''))[1])
            self.tick(.1)
        self.assertIsNone(f.egg_scene)
        for i in (0, 1):
            self.assertTrue(any('快藏起来' in t for t in told[i]), told[i])
        self.assertTrue(any('小鬼斯' in (t or '') for t in said))
        self.assertTrue(f.view(1)['trip']['school']['four'])
        # That was the one evening with a fourth figure: another Gengar does not play it once more.
        del f.books[0][f.players[0]['slot']]['bond']
        self.assertFalse(f.egg_open(eggs.TABLE[S.ID]))
        self.assertFalse(f.egg_open(eggs.TABLE[S.SHADE_ID]))

    def test_far_away_they_win(self):
        self.press()
        said, found = self.play(((54, 24), (55, 24)))
        self.assertIsNone(found)
        self.assertTrue({'十！', S.COUNTING[0]} <= said)
        self.assertTrue(any('你们赢了' in (t or '') for t in said))

    def test_behind_the_things_they_are_found_sometimes_but_never_at_the_first(self):
        ends = []
        for n in range(8):
            self.start('haunter')
            self.f.school_rng.seed(n)
            self.press()
            began = self.f.now
            _, found = self.play((S.PLACES[n % 4], S.PLACES[n % 4]))
            ends.append(found is not None)
            self.assertGreater(self.f.now-began, S.COUNT)
        self.assertTrue(any(ends))

    def test_whoever_is_found_is_named(self):
        self.press()
        for _ in range(900):
            s = self.f.egg_scene
            if s.get('seek'):
                for i in (0, 1):
                    self.f.players[i]['pos'] = center(54+i, 24)
            if s.get('seek') and s['wait'] and s['wait'][0] == 'roam' and self.f.now-s['seek']['at'] > S.COUNT+1:
                break
            self.tick(.1)
        self.f.players[1]['pos'] = list(s['cast'][PARTNER]['pos'])
        self.f.players[0]['pos'] = center(54, 24)
        self.tick(.3)
        self.assertEqual(1, s['seek']['found'])

    def test_the_friend_goes_into_the_school_and_the_game_goes_on(self):
        self.press()
        self.tick(20)
        self.f.players[1].update(region=SCHOOL, pos=center(21, 4))
        self.tick(2)
        self.assertTrue(self.f.egg_scene)
        self.assertEqual([0], S.hiders(self.f, self.f.egg_scene))

    def test_leaving_ends_it_quietly_and_keeps_the_drawing(self):
        self.press()
        while not self.f.egg_scene.get('seek'):
            self.tick(.1)
        self.f.players[0].update(region=SCHOOL, pos=center(21, 4))
        self.tick(3)
        self.assertIsNone(self.f.egg_scene)
        self.assertTrue(self.f.egg_seen(S.ID))
        self.assertIsNone(self.f.panel[0])

    def test_they_get_everywhere_in_time(self):
        walls = self.f.walls(0, FOREST)
        spots = [(26, 12), *S.PLACES]
        for a in spots:
            for dx in (0, 1):
                self.assertTrue(clear(center(a[0]+dx, a[1]), FOREST, walls), (a, dx))
            for b in spots:
                way = route(center(*a), center(*b), FOREST, True, walls)
                self.assertTrue(a == b or way, (a, b))
                at = [center(*a), *way]
                self.assertLess(sum(dist(p, q) for p, q in zip(at, at[1:]))/S.SPEED, 14, (a, b))


class BothWithShade(Seek):
    """Two players walked about Maple Bridge with Shade for nights: it is played in the Misty Pines, at the old pine."""
    def test_it_begins_with_shade_in_front_of_both(self):
        f = self.f
        for i in (0, 1):
            mon = dict(member(ROOT['gengar'], 13, FOREST), form='gengar', bond=GHOST)
            f.add_mon(i, mon)
            f.party[i] = [len(f.books[i])-1]
            f.players[i].update(slot=f.party[i][0], lead='gengar')
        for hour, there in ((22, True), (1.5, True), (12, False)):
            clock(f, hour)
            self.tick(1)
            with self.subTest(hour=hour):
                self.assertEqual(there, S.shade_ready(f))
                self.assertFalse(S.ready(f))
        clock(f, 22)
        self.tick(12)  # the bell that greets them has rung out
        egg = eggs.TABLE[S.SHADE_ID]
        self.assertIn(egg.key, [row[0] for row in f.view(0)['trip']['eggs'].get('here', [])])
        f.act(0, 'site', egg.key)
        self.tick(2)
        self.assertTrue(f.egg_scene)

    def test_shade_comes_first_when_the_friend_leads_another_gengar(self):
        egg = eggs.TABLE[S.SHADE_ID]
        for shade in (0, 1):
            for presses in (0, 1):
                with self.subTest(shade=shade, presses=presses):
                    self.setUp()
                    f = self.f
                    for i in (0, 1):
                        f.add_mon(i, dict(member(ROOT['gengar'], 13, FOREST), form='gengar', **({'bond': GHOST} if i == shade else {})))
                        f.party[i] = [len(f.books[i])-1]
                        f.players[i].update(slot=f.party[i][0], lead='gengar')
                    clock(f, 22)
                    self.tick(12)
                    self.assertFalse(S.ready(f))
                    f.act(presses, 'site', egg.key)
                    self.tick(2)
                    self.assertIs(egg, f.egg_scene and f.egg_scene['egg'])
                    self.assertEqual(shade, f.egg_scene['seat'])  # Shade itself, not the other one

    def test_the_card_of_shade_says_where_it_looks_at_night(self):
        self.assertIn('老松树', str([m[-1] for m in CARDS['aying']['moments']]))


for name in [n for n in dir(Seek) if n.startswith('test_')]:
    setattr(BothWithShade, name, None)


class SeekAlone(Seek):
    solo = True

    test_the_friend_goes_into_the_school_and_the_game_goes_on = None
    test_whoever_is_found_is_named = None


if __name__ == '__main__':
    unittest.main()
