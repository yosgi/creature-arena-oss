"""The four people of Starfall Lake (stories/lake_folk.py) and the steps of the rescue."""
import unittest

import lake_steps
from reading import read_all
from activities.life import HOUR
from rooms.session import Adventure
from stories.lake_data import MEN, NET_SPOT, TIES
from stories.lake_folk import BOBBER, DAYS, LINES, MEET, NAMES, NEWS, SEDGE, SINKER, WET, plan
from stories.lake_stage import ASKED, CAME, FIRST, HEARD, HOME, KNOT, NET, SEEN, SWUM
from world.regions import cell, center, clear, route
from stories.lake_data import LAKE


def field(solo=False):
    game = Adventure()
    game.open_picker()
    game.choose(0, [0])
    game.choose(1, [1])
    f = game.field
    for i in (0, 1):
        f.act(i, 'dismiss', None)
        f.players[i].update(region=LAKE, pos=center(8, 24))
    f.tide_story['active'] = True
    return f


class People(unittest.TestCase):
    def test_everybody_has_a_place_and_words_for_every_hour(self):
        f = field()
        for wet in (False, True):
            for hour in range(24):
                stands = {}
                for key in DAYS:
                    goal, doing, _ = plan(key, hour, wet)
                    at = f.lake_folk_cell(goal)
                    self.assertTrue(clear(center(*at), LAKE), (key, hour, at))
                    self.assertTrue(route(center(8, 24), center(*at), LAKE, travel=True), (key, hour, at))
                    self.assertIn(doing, LINES[key])
                    self.assertNotIn(at, stands, (key, stands.get(at), hour))
                    stands[at] = key
        for key in DAYS:
            self.assertIn('', MEET[key])
            self.assertEqual({'dark', 'net', 'clear'}, set(NEWS[key]))
            for lines in LINES[key].values():
                self.assertEqual(len(lines), len(set(lines)))

    def test_the_brothers_share_the_small_roof_in_the_rain(self):
        f = field()
        f.tick(.075)
        for _ in range(900):
            f.sky = '小雨'
            f.tick(.075)
        at = {k: cell(f.lake_folk[k]['pos']) for k in (BOBBER, SINKER)}
        self.assertEqual({BOBBER: WET[BOBBER][0], SINKER: WET[SINKER][0]}, at)

    def test_they_walk_and_never_jump_while_somebody_is_there(self):
        f = field()
        f.tick(.075)
        was = {k: list(w['pos']) for k, w in f.lake_folk.items()}
        for _ in range(1500):
            f.life.offset += .4  # the hours pass quickly
            f.tick(.075)
            for k, w in f.lake_folk.items():
                far = max(abs(w['pos'][0]-was[k][0]), abs(w['pos'][1]-was[k][1]))
                self.assertLess(far, 6, k)
                was[k] = list(w['pos'])

    def moon(self, f, days=1):
        for _ in range(days):
            f.life.offset += 24*HOUR
            f.sky = '晴'
            lake_steps.put(f, [0, 1], (40, 22))
            f.tick(.075)
            f.unseen = [0, 0]  # the picture of the map has opened
            read_all(f)  # the news of the road; the fish waits for it
            for _ in range(80):
                f.sky = '晴'
                f.tick(.075)

    def test_full_moon_jumps_once_a_day_and_three_times_in_all(self):
        f = field()
        f.life.offset += (10-f.life.hour(f.now)) % 24*HOUR
        self.moon(f)
        self.assertEqual(0, f.lake_leaps())  # not in the dark water
        f.flags.update({SEEN: '1', FIRST: '1', HOME: '1', HEARD: '1', CAME: 'gone', KNOT[0]: '1', KNOT[1]: '1',
                        NET: '1', 'lake_freed': '1', SWUM: '1', ASKED: '1'})
        for n in (1, 2, 3, 3):
            self.moon(f)
            self.assertEqual(n, f.lake_leaps())
        self.assertEqual('moon', f.lake_news())

    def test_a_jump_nobody_saw_to_the_end_comes_again(self):
        f = field()
        f.life.offset += (10-f.life.hour(f.now)) % 24*HOUR
        f.flags.update({SEEN: '1', FIRST: '1', HOME: '1', HEARD: '1', NET: '1', 'lake_freed': '1', SWUM: '1', ASKED: '1'})
        lake_steps.put(f, [0, 1], (40, 22))
        f.sky = '晴'
        f.tick(.075)
        f.unseen = [0, 0]
        f.sky = '晴'
        lake_steps.wait(f, lambda: f.lake_leap, limit=3)
        lake_steps.put(f, [0, 1], (8, 24))
        f.tick(.075)
        self.assertEqual((None, 0), (f.lake_leap, f.lake_leaps()))

    def test_auntie_sedge_is_in_her_hut_at_night(self):
        f = field()
        f.life.offset += (23-f.life.hour(f.now)) % 24*HOUR
        f.tick(.075)
        f.lake_folk.clear()
        self.assertNotIn(SEDGE, [s['id'] for s in f.locations(LAKE)])

    def test_what_they_say_follows_the_story(self):
        f = field()
        self.assertEqual('dark', f.lake_news())
        f.flags[FIRST] = '1'
        self.assertEqual('net', f.lake_news())
        f.flags[NET] = '1'
        self.assertEqual('clear', f.lake_news())
        # Nobody names Suicune or the men before the two have met them.
        for rows in NEWS.values():
            self.assertNotIn('水君', rows['dark']+rows['net'])
        self.assertEqual(4, len(set(NAMES.values())))


class Rescue(unittest.TestCase):
    def test_the_steps_survive_a_restart(self):
        """After every step the saved flags alone lead on to the next one."""
        f = field()
        order = [{}, {SEEN: '1', FIRST: '1'}, {HOME: '1'}, {HEARD: '1'}, {CAME: 'beaten'}, {CAME: 'gone'},
                 {KNOT[0]: '1', KNOT[1]: '1'}]
        for n in range(1, len(order)):
            f = field()
            for row in order[:n+1]:
                f.flags.update(row)
            lake_steps.put(f, [0, 1], NET_SPOT)
            if CAME not in f.flags:
                lake_steps.wait(f, lambda: f.flags.get(CAME) == 'out' or lake_steps.close(f))
                continue
            lake_steps.untie(f)
            lake_steps.wait(f, lambda: ASKED in f.flags or lake_steps.close(f))
            self.assertIn(SWUM, f.flags)

    def test_one_may_untie_both_knots_when_the_friend_is_away(self):
        f = field()
        f.players[1].update(region=0)
        f.flags.update({SEEN: '1', FIRST: '1', HOME: '1', HEARD: '1', CAME: 'gone'})
        lake_steps.put(f, [0], NET_SPOT)
        lake_steps.untie(f)
        self.assertIn(NET, f.flags)

    def test_everybody_can_stand_where_the_scene_wants_them(self):
        for at in (*MEN, *TIES, NET_SPOT):
            self.assertTrue(clear(center(*at), LAKE), at)
            self.assertTrue(route(center(8, 24), center(*at), LAKE, travel=True), at)

    def test_whoever_runs_off_finds_her_at_the_landing(self):
        f = field()
        f.flags.update({SEEN: '1', FIRST: '1', HOME: '1', HEARD: '1', CAME: 'gone', KNOT[0]: '1', KNOT[1]: '1', NET: '1'})
        lake_steps.put(f, [0, 1], (8, 24))
        lake_steps.wait(f, lambda: SWUM in f.flags, limit=2)
        self.assertTrue(f.lake_visible('lake_shore'))
        self.assertFalse(f.lake_in_cove())

    def test_two_who_read_one_page_do_not_ask_each_other_forever(self):
        f = field()
        f.panel = [('lake_welcome', 4), ('lake_welcome', 4)]
        f.listen = [1, 0]
        for i in (0, 1):
            f.attention(i)

    def test_a_save_from_before_keeps_its_progress(self):
        f = field()
        f.flags.update({FIRST: '1', NET: '1'})
        f.settle_lake({})
        self.assertTrue({HOME, HEARD, *KNOT, SWUM, ASKED} <= set(f.flags))
        f = field()
        f.flags.update({FIRST: '1'})
        f.settle_lake({})
        self.assertIn(HEARD, f.flags)
        self.assertNotIn(SWUM, f.flags)


if __name__ == '__main__':
    unittest.main()
