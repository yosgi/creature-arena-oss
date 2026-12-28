"""What the third pair of players met at Starfall Lake: words that lag behind where somebody stands, a way to the
island nobody finds, and a button that still asks for a fight (stories/lake.py, lake_stage.py)."""
import unittest

import lake_steps
from stories.lake import LAPRAS, LEGEND
from stories.lake_data import AT_THE_NET, DRAGON_SPOT, FAREWELL, FRONT, LANDING, MEN, NET_SPOT, WAY_AFLOAT, WAY_NORTH, WAY_NOTE
from stories.lake_stage import AFTER, ASKED, CAME, FIRST, HEAR, HEARD, HOME, SEEN, WELCOME
from test_lake_second_round import FREE, SAFE, STEP, run_for, spot
from test_lake_walks import field
from world.regions import TILE, center

WALKED_HOME = {SEEN: '1', FIRST: '1', **dict.fromkeys(AFTER, '1')}
HALF = 320//2-20  # half of a half picture, less what the camera leans to one side


def plays_for(f, seconds):
    """Both hold their controllers: nobody is led after the friend for having put it down."""
    end = f.now+seconds
    while f.now < end:
        f.pressed_at = [f.now, f.now]
        f.tick(STEP)


def lines(f, i):
    return [row['text'] for row in f.actions(i)['dialogue']]


class AtTheSpringAlready(unittest.TestCase):
    def hears(self, one, two):
        f = field(one, **WALKED_HOME)
        f.flags.pop(HEARD, None)  # an old save would have it filled in
        f.lake_hears = 0
        f.offline = [False, False]
        f.paths = [[], []]
        f.players[1]['pos'] = center(*two)
        return f

    def test_the_one_at_the_net_says_what_it_is(self):
        """One has walked on while the friend stayed at the boardwalk, reading or not."""
        for busy in (False, True):
            f = self.hears(FRONT, NET_SPOT)
            if busy:
                f.open_talk(0, 'lake_dragon')
            plays_for(f, 61 if busy else .3)  # a talk for both waits a minute for whoever still reads
            self.assertIn(HEARD, f.flags)
            self.assertEqual(HEAR, f.panel[1][0])
            self.assertEqual([row[1] for row in AT_THE_NET], lines(f, 1), busy)
            self.assertNotIn('过去看看', ''.join(lines(f, 1)))

    def test_both_at_the_boardwalk_are_sent_there(self):
        f = self.hears(FRONT, (16, 23))
        f.flags.pop(HOME)  # Ampharos has only just turned to go
        f.lake_dragon = center(*DRAGON_SPOT)
        plays_for(f, .3)
        self.assertEqual([row[1] for row in FAREWELL], lines(f, 0))

    def test_the_words_stay_while_they_are_read(self):
        f = self.hears(FRONT, NET_SPOT)
        plays_for(f, .3)
        before = lines(f, 1)
        f.flags[CAME] = 'out'
        self.assertEqual(before, lines(f, 1))

    def test_the_men_come_after_it(self):
        f = self.hears(FRONT, NET_SPOT)
        plays_for(f, .3)
        for _ in range(400):
            for i in (0, 1):
                if f.panel[i] and f.panel[i][0] == HEAR:
                    f.last_line[i] = f.panel[i][1]
                    f.act(i, 'dismiss', f.panel[i][1])
            plays_for(f, STEP)
        self.assertIn(CAME, f.flags)


class TheWay(unittest.TestCase):
    def test_her_welcome_in_the_south_leads_to_the_right_shore(self):
        for at, told in ((NET_SPOT, True), (LANDING[0], False)):
            for solo in (False, True):
                f = field(at, solo, **FREE)
                f.flags.update({ASKED: '1', LAPRAS: '1'})
                f.open_talk(0, WELCOME)
                self.assertEqual(told, WAY_NORTH[1] in lines(f, 0), (at, solo))

    def test_the_journal_keeps_the_way(self):
        f = field(NET_SPOT, **FREE)
        f.open_talk(0, 'lake_rescue')
        f.act(0, 'resolve', [f.panel[0][1], 'join'])
        for i in (0, 1):
            self.assertIn(WAY_NOTE, str(f.log[i]))

    def test_whoever_rides_in_the_south_is_told_once(self):
        f = field(NET_SPOT, **SAFE)
        said = []
        f.notice = lambda i, text, *_: said.append((i, text))
        f.afloat = lambda i: i == 0
        run_for(f, 5)
        self.assertEqual([(0, WAY_AFLOAT)], [row for row in said if row[1] == WAY_AFLOAT])
        f.players[0]['pos'] = center(20, 19)
        f.sea_said = [{}, {}]
        said.clear()
        run_for(f, 1)
        self.assertNotIn((0, WAY_AFLOAT), said)


class WhatOneSees(unittest.TestCase):
    def test_both_men_are_inside_one_half_of_a_shared_picture(self):
        for x, y in MEN:
            for at in (NET_SPOT, (26, 36), (28, 36)):
                self.assertLess(abs(center(x, y)[0]-center(*at)[0])+TILE/2, HALF)

    def test_beaten_suicune_asks_for_no_fight(self):
        f = field((32, 14), **SAFE)
        f.sky = '小雨'
        self.assertNotIn('verb', spot(f, 0, LEGEND))
        f.seen[0][LEGEND] = '胜利'
        self.assertEqual('邀请', spot(f, 0, LEGEND)['verb'])
        self.assertNotIn('verb', spot(f, 1, LEGEND))


if __name__ == '__main__':
    unittest.main()
