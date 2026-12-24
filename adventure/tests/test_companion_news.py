"""The solo companion's own partners: she catches and trains beside the player without a word on the
screen, never gets ahead of the player, and tells about it herself on the road.
"""
import json
import re
import unittest
from unittest.mock import patch

from activities.bond import NEWS_AGE, NEWS_GAP
from activities.bond_lines import CAUGHT, GREW
from battle.encounter import capped, member
from battle.trials import active_slots
from creatures.field_data import FORMS
from field.trip import MATE_CATCH
from stories import scenes
from test_bond import field, listen, run


def solo():
    f = field(solo=True)
    f.banter_from = f.treat[1] = 1e9  # nothing but the news
    return f


def partners(f, level, *keys):
    f.books[0][0] = member(f.books[0][0]['key'], level, 9)
    for key in keys:
        f.add_mon(0, member(key, level, 9), card=False)


def notices(f, seconds):
    """Every notice the player sees in this time."""
    out = []
    for _ in range(round(seconds/.5)):
        f.tick(.5)
        if f.notices[0]:
            out.append(str(f.notices[0]))
    return set(out)


class Quiet(unittest.TestCase):
    def test_she_catches_without_a_word_on_the_screen(self):
        f = solo()
        partners(f, 5, 'pichu', 'mareep', 'zubat')
        with patch.object(f, 'news_ready', return_value=None):
            seen = notices(f, MATE_CATCH*3+130)
        self.assertEqual(5, len(f.books[1]))
        self.assertEqual([], [text for text in seen if '收服' in text or '劲敌' in text])
        self.assertEqual(len(f.books[1]), len({m['key'] for m in f.books[1]}))

    def test_she_has_at_most_one_partner_more(self):
        f = solo()
        run(f, MATE_CATCH*6, .5)
        self.assertEqual(2, len(f.books[1]))
        self.assertLessEqual(f.books[1][1]['level'], f.mate_top())

    def test_walking_beside_you_makes_nobody_grow(self):
        f = solo()
        before = json.dumps(f.books[1][0])
        partners(f, 10, 'pichu')
        run(f, 600, .5)
        self.assertEqual(before, json.dumps(f.books[1][0]))

    def test_battles_never_take_her_past_your_strongest(self):
        f = solo()
        partners(f, 6, 'pichu')
        foe = dict(key='snorlax', rank=5, level=10)
        for _ in range(60):
            f.grow(1, 0, foe)
        mate = f.books[1][0]
        self.assertEqual(6, mate['level'])
        # She goes on from there as soon as you do.
        self.assertEqual(mate, capped(mate, f.level_cap(1)))
        partners(f, 7)
        for _ in range(60):
            f.grow(1, 0, foe)
        self.assertEqual(7, f.books[1][0]['level'])

    def test_old_saves_with_a_strong_companion_keep_her_team(self):
        f = solo()
        f.books[1][0] = strong = member('squirtle', 10, 9)
        f.grow(1, 0, dict(key='snorlax', rank=5, level=10))
        self.assertEqual((10, strong['xp']), (f.books[1][0]['level'], f.books[1][0]['xp']))

    def test_two_players_are_unchanged(self):
        f = field()
        partners(f, 2)
        for _ in range(30):
            f.grow(1, 0, dict(key='snorlax', rank=5, level=10))
        self.assertGreater(f.books[1][0]['level'], 2)
        run(f, MATE_CATCH*2, .5)
        self.assertEqual((1, []), (len(f.books[1]), f.mate_news))


class Told(unittest.TestCase):
    def news(self, f, kind='caught', old='pichu', new='pichu', age=NEWS_AGE):
        f.mate_news.append([kind, old, new, f.now-age])

    def test_she_tells_it_herself_and_once(self):
        f = solo()
        self.news(f)
        heard = listen(f, 60)
        self.assertEqual(3, len(heard))
        self.assertEqual([1, 0, 1], [seat for _, seat, _ in heard])
        self.assertIn(FORMS['pichu'], str(heard[0][2]))
        self.assertEqual([], f.mate_news)

    def test_a_fresh_catch_waits_and_an_evolution_does_not(self):
        f = solo()
        self.news(f, age=0)
        self.assertEqual([], listen(f, NEWS_AGE-5))
        f = solo()
        self.news(f, age=0)
        self.news(f, 'grew', 'squirtle', 'wartortle', age=0)
        self.assertIn(FORMS['wartortle'], str(listen(f, 8)[0][2]))

    def test_a_jump_over_two_forms_is_one_piece_of_news(self):
        f = solo()
        f.mate_grew('squirtle', 'wartortle')
        f.mate_grew('wartortle', 'blastoise')
        self.assertEqual([['grew', 'squirtle', 'blastoise']], [row[:3] for row in f.mate_news])

    def test_a_new_partner_that_evolves_at_once_is_one_piece_of_news(self):
        f = solo()
        self.news(f, 'caught', 'psyduck', 'psyduck', age=0)
        f.mate_grew('psyduck', 'golduck')
        self.assertEqual([['caught', 'psyduck', 'golduck']], [row[:3] for row in f.mate_news])
        heard = listen(f, NEWS_AGE+30)
        self.assertEqual(3, len(heard))
        self.assertIn(FORMS['golduck'], str(heard[0][2]))
        self.assertNotIn(FORMS['psyduck'], str(heard[0][2]))

    def test_one_that_evolves_while_she_tells_about_it_is_told_too(self):
        f = solo()
        self.news(f, 'caught', 'psyduck', 'psyduck')
        while not any(f.speech):
            f.tick(.1)
        f.mate_grew('psyduck', 'golduck')
        listen(f, 20)
        self.assertEqual([['grew', 'psyduck', 'golduck']], [row[:3] for row in f.mate_news])

    def test_a_real_evolution_is_told(self):
        f = solo()
        partners(f, 8, 'pichu', 'mareep')
        f.mate_keeps_pace()
        slots = active_slots(f, 1)
        self.assertNotEqual(f.books[1][slots[0]]['key'], f.books[1][slots[0]]['form'])
        self.assertIn(FORMS[f.players[1]['lead']], str(listen(f, 8)[0][2]))

    def test_never_in_a_scene_a_rest_or_a_talk(self):
        def scene(f):
            return patch.object(scenes, 'scene_of', return_value=('tide', '嘘'))

        def rest(f):
            return patch.object(f, 'rest', [dict(id='x', seat=0, at=f.now), None])

        def talk(f):
            return patch.object(f, 'panel', [('tide_reveal', 1), None])
        for busy in (scene, rest, talk):
            with self.subTest(busy.__name__):
                f = solo()
                self.news(f)
                with busy(f):
                    for _ in range(300):
                        f.now += .1
                        f.tick_bond()
                        self.assertEqual([None, None], f.speech)
                    left = f.now
                heard = listen(f, 20)
                self.assertEqual(3, len(heard))
                self.assertGreater(heard[0][0]-left, 3.5)

    def test_several_pieces_are_minutes_apart_and_worded_differently(self):
        f = solo()
        f.next_ai = 1e9
        first = []
        for _ in range(2):
            self.news(f)
            self.news(f, 'grew', 'squirtle', 'wartortle')
            with patch.object(f, 'bond_pick', return_value=None):  # no jokes in between
                heard = listen(f, NEWS_GAP[1]*2+40)
            self.assertEqual(6, len(heard))
            first += [(at, str(text)) for at, seat, text in heard[::3]]
        for a, b in zip(first, first[1:]):
            self.assertGreaterEqual(b[0]-a[0], NEWS_GAP[0])
        self.assertEqual(4, len({text for _, text in first}))
        # Every wording is used before one comes again.
        for lines, kind in ((CAUGHT, 'caught'), (GREW, 'grew')):
            said = set()
            for n in range(len(lines)):
                f.news_told = [n, n]
                f.tell_news([kind, 'pichu', 'pikachu', f.now])
                said.add(str(f.banter[0][1]))
            self.assertEqual(4, len(said))

    def test_a_restart_keeps_the_distance_and_the_wording(self):
        f = solo()
        self.news(f)
        listen(f, 30)
        g = solo()
        g.now = f.now
        g.load_bond(json.loads(json.dumps(f.save_bond())))
        self.assertEqual([1, 0], g.news_told)
        self.assertGreater(g.news_next, g.now+100)
        for bad in ('x', None, [], [1], [1, -1], [1, 'x'], 1e99):
            g = solo()
            g.load_bond(dict(newsNext=bad, newsTold=bad))
            self.assertEqual([0, 0], g.news_told)
            self.assertLessEqual(g.news_next, g.now+NEWS_GAP[1])

    def test_cut_short_it_is_told_again(self):
        f = solo()
        self.news(f)
        while not any(f.speech):
            f.tick(.1)
        with patch.object(f, 'panel', [('tide_reveal', 1), None]):
            f.tick_bond()
        self.assertEqual([None, None], f.speech)
        self.assertEqual(3, len(listen(f, 30)))

    def test_saves_keep_it_and_drop_what_is_damaged(self):
        f = solo()
        self.news(f)
        g = solo()
        g.load_bond(json.loads(json.dumps(f.save_bond())))
        self.assertEqual([row[:3] for row in f.mate_news], [row[:3] for row in g.mate_news])
        for bad in (None, 3, {}, [1], [['caught']], [['caught', 'nobody', 'pichu', 1]],
                    [['sold', 'pichu', 'pichu', 1]], [['caught', 'pichu', [], 1]],
                    [['caught', 'pichu', 'pichu', 'x']]):
            g.load_bond(dict(f.save_bond(), news=bad))
            self.assertEqual([], g.mate_news, bad)
        old = f.save_bond()
        del old['news']
        g.load_bond(old)
        self.assertEqual([], g.mate_news)

    def test_the_lines(self):
        for words in CAUGHT+GREW:
            self.assertEqual(['A', 'B', 'A'], [who for who, _ in words])
            self.assertIn('{mon}', words[0][1])
            text = ''.join(line for _, line in words)
            self.assertFalse(re.search('[他她]|哥|姐|弟|妹|劲敌', text), text)


if __name__ == '__main__':
    unittest.main()
