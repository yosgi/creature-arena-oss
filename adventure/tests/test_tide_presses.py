"""Tide Town and its rooms: whatever one can press answers, at every hour and in every weather."""
import unittest
from unittest import mock

from presses import press_all
from rooms.session import Adventure
from world.regions import GATES, REGION_IDS, TOWN, center

ROOMS = tuple(g['to'] for g in GATES[TOWN] if g['kind'] == 'door')
LOOKS = dict(looks=[dict(look=0, outfit='', accessories={})]*2, fed=True)
DONE = dict(met=True, heard=True, accepted=True)
# Before the promise, on the way with the bread, after the gym, and after each of the two choices.
STATES = {
    'morning': {},
    'bread': dict(accepted=True),
    'told': DONE,
    'kept': dict(DONE, choice=['keep', 'keep']),
    'given': dict(DONE, choice=['give', 'give'], photo=LOOKS),
    'letters': dict(DONE, choice=['give', 'give'], photo=LOOKS, letters=dict(day=0, shown=True, told=True)),
}
PLANS = (5, 7, 9, 13, 17, 20, 23)  # one hour of every part of the day
PEOPLE = ('talk:4', 'lamplight', 'tide_cook')  # Uncle Qiao, Ampharos and the owner of the skewer stall


def field(state, solo=False):
    g = Adventure()
    g.players[0]['name'], g.players[1]['name'] = '甲', '乙'
    g.solo = solo
    g.open_picker()
    for i in range(1 if solo else 2):
        g.choose(i, [i])
    f = g.field
    f.panel, f.words = [None, None], [[], []]
    f.tide_story.update(dict(active=True, opening=[True, True]), **STATES[state])
    if state in ('told', 'kept', 'given', 'letters'):
        for row in f.seen:
            row['tide'] = '胜利'
    if f.tide_story['photo']:
        f.flags['tide_photo'] = 'x'
    if f.tide_story['letters']:
        f.flags['tide_letters'] = '1'
    for i in (0, 1):
        f.players[i].update(region=TOWN, pos=center(20+i, 24))
    f.grace = [f.now+1e6]*2  # no wild partner interferes
    f.tick(.05)
    return f


class EveryPress(unittest.TestCase):
    """A tour of all 24 hours at the start, and of one hour of every part of the day later on. Before a
    merge run it with PRESSES=full."""

    def press(self, state, zones, talkers=(), **how):
        opened = press_all(self, lambda solo: field(state, solo), zones, **how)
        for who in talkers:
            self.assertTrue(opened[who], f'{who} never spoke')
        return opened

    def test_the_first_morning(self):
        self.press('morning', (TOWN,), PEOPLE)

    def test_with_the_bread(self):
        self.press('bread', (TOWN,), PEOPLE, tour=PLANS)

    def test_after_the_gym(self):
        self.press('told', (TOWN,), PEOPLE, tour=PLANS)

    def test_after_keeping_the_bread(self):
        self.press('kept', (TOWN,), PEOPLE, tour=PLANS)

    def test_after_giving_it(self):
        self.press('given', (TOWN,), PEOPLE, tour=PLANS)

    def test_after_the_letters(self):
        self.press('letters', (TOWN,), PEOPLE, tour=PLANS)

    def test_people_on_their_ways(self):
        self.press('letters', (TOWN,), ('talk:4',), watching=True, tour=PLANS)

    def test_the_rooms(self):
        for state in ('morning', 'given'):
            with self.subTest(state):
                opened = self.press(state, ROOMS, tour=PLANS)
                self.assertTrue(any(name.startswith('talk:') and n for name, n in opened.items()))

    def test_a_mistake_is_found(self):
        def boom(*args, **kwargs):
            raise KeyError('mutant')
        with mock.patch('stories.tide_grill.words', boom), self.assertRaises(AssertionError) as found:
            self.press('morning', (TOWN,), tour=(9,))
        self.assertIn('mutant', str(found.exception))
        self.assertIn(REGION_IDS[TOWN], str(found.exception))


if __name__ == '__main__':
    unittest.main()
