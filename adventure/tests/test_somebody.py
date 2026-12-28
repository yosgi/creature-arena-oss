"""Whoever the page shows as a person has a closed cell: nobody walks into them (field/somebody.py)."""
import unittest

from field.somebody import SETTLED
from field.wild import Field
from stories.fog_data import THIN
from stories.fog_folk import WICK
from world.regions import Z, center

WOODS = Z('fog_woods')


class StoryPeople(unittest.TestCase):
    def setUp(self):
        self.f = f = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], False, seed=5)
        f.tide_story['active'] = True
        f.flags[THIN] = '1'
        f.life.offset = 10*3600

    def test_people_who_come_with_a_story_are_solid(self):
        """Uncle Wick shared the cell of the trainer, with his hat on their head: only the page knew he was a person."""
        f = self.f
        f.tick(.075)
        spot = f.location(WICK, WOODS)
        self.assertIn('trainer', spot)
        self.assertIn(center(spot['x'], spot['y']), f.story_people(WOODS))
        self.assertIn((spot['x'], spot['y']), f.people_cells(WOODS))
        self.assertIn((spot['x'], spot['y']), f.walls(0, WOODS))

    def test_whoever_is_on_the_way_is_no_wall(self):
        f = self.f
        self.assertFalse(f.on_their_way('x', (10, 10)))
        self.assertTrue(f.on_their_way('x', (14, 10)))
        f.now += SETTLED+.1
        self.assertFalse(f.on_their_way('x', (14, 10)))


if __name__ == '__main__':
    unittest.main()
