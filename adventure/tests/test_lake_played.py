"""What two new players met at Starfall Lake: a button that never answered, an island that was empty until one
stood on it, halves of the picture on the wrong side, a talk in two boxes, and no dry minute to look at the
water (stories/lake.py, lake_stage.py)."""
import unittest

from stories.lake import CLEAR, CROSSED, EPISODE, LAPRAS, LEGEND, SHORE, TIED
from stories.lake_data import FRONT, LAKE, NET_CELL, NET_SPOT, TIES, TRAIL, WATCH
from stories.lake_stage import AFTER, ASKED, CAME, FIRST, HEARD, KNOT, LEFT, NET, SEEN, SWUM, WELCOME
from stories.lake_walks import SUICUNE
from test_lake_walks import MET, field
from world.regions import LAKE_ISLAND, LAKE_SHORE, center

STEP = .075
HEARD_IT = {**MET, **dict.fromkeys(AFTER, '1'), HEARD: '1'}
SAFE = {**HEARD_IT, CAME: 'gone', NET: '1', SWUM: '1', ASKED: '1', LAPRAS: '1'}


def run_for(f, seconds):
    end = f.now+seconds
    while f.now < end:
        f.tick(STEP)


def point(f, key):
    return next((s for s in f.locations(LAKE) if s['id'] == key), None)


class InTheNet(unittest.TestCase):
    def test_the_first_press_at_lapras_answers(self):
        """The button named her, and the server dropped every press."""
        for solo in (False, True):
            for knots, words in (((), '左边的木桩，又看看右边'), (KNOT[:1], '右边那根木桩'), (KNOT[1:], '左边那根木桩')):
                with self.subTest(knots, solo=solo):
                    f = field(NET_SPOT, solo, **HEARD_IT, **{CAME: 'gone'}, **dict.fromkeys(knots, '1'))
                    f.act(0, 'site', TIED)
                    self.assertEqual(TIED, f.panel[0] and f.panel[0][0])
                    self.assertIn(words, f.actions(0)['text'])
                    view = f.lake_stage_view()
                    left = [n for n in (0, 1) if KNOT[n] not in knots]
                    self.assertEqual((left, round(f.now, 2)), (view['knots'], view['heed']))

    def test_the_hint_stands_at_the_posts_only_while_there_is_something_to_untie(self):
        f = field(NET_SPOT, **HEARD_IT)
        f.flags[CAME] = 'beaten'
        self.assertEqual([], f.lake_stage_view()['knots'])
        f.flags[CAME] = 'gone'
        self.assertEqual([0, 1], f.lake_stage_view()['knots'])
        f.flags['ranch_fraud'] = 'done'
        self.assertEqual(KNOT[0], f.goal(0)['id'])
        self.assertEqual(TIES[0], (f.goal(0)['x'], f.goal(0)['y']))

    def test_nobody_knows_who_is_in_the_net_before_they_saw_it(self):
        f = field(FRONT, **HEARD_IT)
        self.assertNotIn('拉普拉斯', point(f, NET)['name']+point(f, NET).get('label', ''))
        f.flags[CAME] = 'out'
        self.assertIn('拉普拉斯', point(f, NET)['label'])


class Quiet(unittest.TestCase):
    def test_no_small_talk_while_she_is_in_the_net(self):
        f = field(NET_SPOT, **HEARD_IT)
        for came, tense in ((None, False), ('out', True), ('gone', True)):
            f.flags.pop(CAME, None)
            if came:
                f.flags[CAME] = came
            self.assertEqual(tense, bool(EPISODE.tense(f, LAKE)), came)
        f.flags[NET] = '1'
        self.assertFalse(EPISODE.tense(f, LAKE))


class Welcome(unittest.TestCase):
    def test_lapras_is_in_the_picture_while_they_read_of_her(self):
        f = field(NET_SPOT, **{k: v for k, v in SAFE.items() if k != LAPRAS})
        for at in (NET_SPOT, LAKE_SHORE):
            f.lake_cove = at == NET_SPOT
            f.players[0]['pos'] = f.players[1]['pos'] = center(*at)
            f.flags[LAPRAS] = 'yes'
            for i in (0, 1):
                f.join_team(i, LAPRAS)
            f.open_talk(0, WELCOME)
            f.tick(STEP)
            shore = point(f, SHORE)
            self.assertIsNotNone(shore, at)
            self.assertEqual(at == NET_SPOT, bool(shore.get('cove')))
            f.panel = [None, None]
            f.tick(STEP)
            self.assertIsNone(point(f, SHORE))


class OneTalk(unittest.TestCase):
    def test_a_friend_who_listens_from_afar_reads_the_same_page(self):
        """Else the shared picture shows two boxes, and both say the same line."""
        for reader in (0, 1):
            f = field(NET_SPOT, **HEARD_IT, **{CAME: 'out'})
            f.players[1-reader]['pos'] = center(16, 23)  # still on the west boardwalk
            f.act(reader, 'site', NET)
            f.actions(reader)
            f.join_in(1-reader, reader)
            self.assertEqual(f.actions(reader)['dialogue'], f.actions(1-reader)['dialogue'], reader)
            self.assertNotIn('AB'[1-reader]+'：', f.actions(reader)['text'])


class Sides(unittest.TestCase):
    def test_after_the_battle_each_stands_on_the_side_of_the_own_half(self):
        for left in (0, 1):
            f = field(FRONT, **{SEEN: '1'})
            # They come from the ranch, one behind the other: the picture has parted, one half each.
            f.players[left]['pos'], f.players[1-left]['pos'] = center(3, 24), center(18, 24)
            run_for(f, .3)
            self.assertEqual(left, f.lake_side)
            f.players[left]['pos'] = center(14, 24)
            run_for(f, .5)
            f.act(left, 'site', FIRST)
            page = f.actions(left)
            f.act(left, 'resolve', [page['ticket'], 'accept'])
            f.act(1-left, 'reply', [f.invite['ticket'], True])
            self.assertTrue(all(f.fights))
            # The friend is set down on the other side meanwhile.
            f.players[left]['pos'], f.players[1-left]['pos'] = center(17, 23), center(15, 23)
            f.finish_trial(f.fights[left], 'A')
            f.tick(STEP)
            for i in (0, 1):
                f.close_result(i)
            end = f.now+20
            while LEFT not in f.flags and f.now < end:
                f.tick(STEP)
            self.assertEqual([center(*WATCH[0]), center(*WATCH[1])], [f.players[i]['pos'] for i in (left, 1-left)])


class PassingBy(unittest.TestCase):
    def test_a_few_steps_past_the_other_change_no_sides(self):
        """As in the picture: only two seconds of walking the other way round do."""
        f = field((20, 38), **SAFE)
        f.lake_side, f.lake_first = 0, False
        a, b = f.players
        a['pos'], b['pos'] = center(24, 38), center(20, 38)
        for moving, seconds, side in ((False, 5, 0), (True, 1.5, 0), (True, .7, 1)):
            for _ in range(round(seconds/STEP)):
                a['moving'] = moving
                f.tick_lake_side(STEP)
            self.assertEqual(side, f.lake_side, (moving, seconds))

    def test_the_first_look_decides_at_once(self):
        """A game continued at the lake, or a page opened again: the picture takes the sides as they stand."""
        f = field((20, 38), **SAFE)
        a, b = f.players
        a['pos'], b['pos'] = center(24, 38), center(20, 38)
        a['moving'] = b['moving'] = False
        f.lake_first = True
        f.tick_lake_side(STEP)
        self.assertEqual(1, f.lake_side)
        a['pos'], b['pos'] = center(18, 38), center(22, 38)
        f.tick_lake_side(STEP)
        self.assertEqual(1, f.lake_side, 'nobody walked')
        f.set_presence([True, True])
        f.tick_lake_side(STEP)
        f.set_presence([False, False])
        f.tick_lake_side(STEP)
        self.assertEqual(0, f.lake_side)
        # A page opened in the middle of a battle starts with 1P on the left.
        a['pos'], b['pos'] = center(22, 38), center(18, 38)
        f.set_presence([True, True])
        f.tick_lake_side(STEP)
        f.set_presence([False, False])
        f.fights[0] = f.fights[1] = object()
        f.tick_lake_side(STEP)
        f.fights[:] = [None, None]
        f.tick_lake_side(STEP)
        self.assertEqual(0, f.lake_side)


class Island(unittest.TestCase):
    def test_suicune_is_seen_there_before_anybody_lands(self):
        f = field(LAKE_SHORE, **HEARD_IT)
        self.assertEqual(center(*TRAIL[0]), f.lake_place_of(SUICUNE))
        f.flags.update(SAFE)
        f.sky = '晴'
        shown = point(f, LEGEND)
        self.assertEqual(TRAIL[0], (shown['x'], shown['y']))
        self.assertIsNone(f.lake_place_of(SUICUNE), 'never two of them')

    def test_a_clear_day_stays_clear_for_whoever_walks(self):
        f = field(LAKE_SHORE, **SAFE)
        f.start_weather()
        dry = 0
        while f.sky == '晴' and dry < 200:
            f.tick(STEP)
            dry += STEP
        self.assertGreaterEqual(dry, CLEAR)
        # Once they have been on the island the shore keeps the weather of the day.
        f.flags[CROSSED] = '1'
        for p in f.players:
            p['pos'] = center(*LAKE_SHORE)
        self.assertFalse(f.lake_waiting())
        f.players[0]['pos'] = center(*LAKE_ISLAND)
        self.assertTrue(f.lake_waiting())

    def test_it_rains_round_suicune_for_whoever_rides_there(self):
        f = field(LAKE_SHORE, **SAFE, **{CROSSED: '1'})
        p = f.players[0]
        p.update(pos=center(30, 20), ride=dict(ph='ride', form='lapras'))
        if not f.afloat(0):
            self.skipTest('no ride')
        self.assertTrue(f.lake_waiting())
        p['pos'] = center(8, 30)
        self.assertFalse(f.lake_waiting())


if __name__ == '__main__':
    unittest.main()
