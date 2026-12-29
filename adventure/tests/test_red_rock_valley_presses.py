"""Red Rock Valley: whatever one can press answers, at every hour and in every weather, at each stage of the story."""
import unittest

from presses import press_all
from rooms.session import Adventure
from stories.valley import FOX, FOX_GRAVE, FOX_MOUTH, MOUTH, Walker
from stories.valley_words import (
    ALU, AUNTIE, CHOICE, DAY, ENTER, FADE, GRANNY, GU, GUEST, KIDS, LEAVE, MEMORY, MET, NOTE, ODD, REST, SEEN_GRAVE,
    SEEN_WELL, STOP, TINDER, VALLEY, WELL)
from world.regions import center

STREET = (ALU, KIDS, GU, GUEST, GRANNY, WELL)
ROAD = (AUNTIE, TINDER)
TRUTH = (MET, ODD, SEEN_WELL, SEEN_GRAVE)
STAGES = {
    'live': dict.fromkeys((MET,), '1'),
    'odd': dict.fromkeys((MET, ODD), '1'),
    'choice': dict.fromkeys(TRUTH, '1'),
    'guard': {**dict.fromkeys(TRUTH, '1'), CHOICE: 'stop'},
    'ruin': {**dict.fromkeys(TRUTH, '1'), FOX: STOP, FADE: 'done'},
    'rest': {**dict.fromkeys(TRUTH, '1'), FOX: LEAVE, REST: '1'},
}
PLANS = (4, 9, 15, 18, 22)  # one hour of every part of their day


def field(stage, solo=False):
    g = Adventure()
    g.players[0]['name'], g.players[1]['name'] = '甲', '乙'
    g.solo = solo
    g.open_picker()
    for i in range(1 if solo else 2):
        g.choose(i, [i])
    f = g.field
    f.panel, f.words = [None, None], [[], []]
    f.flags.update(STAGES[stage])
    f.init_valley()
    if FOX in f.flags:
        f.flags[DAY] = str(f.life.day(f.now)-2)
        f.valley_fox = Walker(FOX_GRAVE)
    elif stage in ('choice', 'guard'):
        f.valley_granny, f.valley_fox = Walker(MOUTH), Walker(FOX_MOUTH)
    for i in (0, 1):
        f.seen[i].update({ENTER: 1, MEMORY: 1})
        f.players[i].update(region=VALLEY, pos=center(33+i, 33))
    f.grace = [f.now+1e6]*2
    f.tick(.05)
    return f


class EveryPress(unittest.TestCase):
    def press(self, stage, talkers, **how):
        opened = press_all(self, lambda solo: field(stage, solo), (VALLEY,), **how)
        for who in talkers:
            self.assertTrue(opened[who], f'{who} never spoke')

    def test_the_village_by_day_and_night(self):
        self.press('live', (*STREET, *ROAD))

    def test_when_they_know_that_something_is_wrong(self):
        self.press('odd', STREET, tour=PLANS)

    def test_before_the_choice(self):
        self.press('choice', (FOX, WELL), tour=PLANS)

    def test_ninetales_stands_in_the_way(self):
        self.press('guard', (FOX,), tour=PLANS)

    def test_the_valley_after_the_village(self):
        self.press('ruin', (FOX, NOTE, *ROAD), tour=PLANS)

    def test_the_valley_when_they_were_left_in_peace(self):
        self.press('rest', (FOX, NOTE, *ROAD), tour=PLANS)


if __name__ == '__main__':
    unittest.main()
