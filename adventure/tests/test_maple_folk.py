"""The people of the street in Maple Town: one place at a time, somewhere dry, and words that fit."""
import unittest

from field.spacing import rest_spot
from stories import maple_folk as mf, maple_story as ms, maple_town as mt
from test_maple_town import Town
from world.regions import cell, center, clear


class Days(unittest.TestCase):
    def test_every_place_is_free_and_nobody_shares_one(self):
        for hour in range(24):
            for wet in (False, True):
                now = {key: mf.plan(key, hour+.5, wet) for key in mf.PEOPLE}
                out = {key: row for key, row in now.items() if row != mf.HOME}
                self.assertEqual(len(out), len({row[0] for row in out.values()}), (hour, wet))
                for key, (at, _, face) in out.items():
                    self.assertTrue(clear(center(*at), mt.TOWN), key)
                    self.assertEqual(at, tuple(rest_spot(mt.TOWN, *at)), key)
                    self.assertIn(face, range(8))

    def test_only_the_moths_keep_somebody_up_at_night(self):
        self.assertEqual(['town_v5'], [key for key in mf.PEOPLE if mf.plan(key, 23) != mf.HOME])


class Street(Town):
    def hour(self, hour):
        from activities.life import HOUR
        life = self.f.life
        life.offset += ((hour-life.hour(self.f.now)) % 24)*HOUR

    def test_they_walk_to_their_evening_place_and_can_be_spoken_to_there(self):
        f = self.f
        for p in f.players:
            p.update(region=mt.TOWN, pos=center(30, 27))
        self.hour(16.3)
        self.run_for(1)
        self.assertEqual((22, 25), cell(f.maple_folk_of('town_v0')['pos']))
        self.hour(16.6)
        self.run_for(1)
        self.assertTrue(f.maple_folk_of('town_v0')['moving'])
        self.run_for(25)
        self.assertEqual((25, 40), cell(f.maple_folk_of('town_v0')['pos']))
        point = f.location('town_v0', mt.TOWN)
        self.assertEqual((25, 40), (point['x'], point['y']))
        f.players[0].update(pos=center(25, 38))
        f.act(0, 'site', 'town_v0')  # walks up to where they are now
        self.run_for(3)
        self.assertIn(f.town_bubbles['town_v0'][1], mf.LINES['town_v0']['late'])

    def test_what_they_say_follows_the_story(self):
        f = self.f
        self.hour(12)
        for key in mf.PEOPLE:
            self.assertGreaterEqual(len(f.maple_folk_lines(0, key)), 2)
        f.seen[0]['maple'] = '胜利'
        f.note_read(0, ms.RAILS)
        lines = f.maple_folk_lines(0, 'town_v0')
        self.assertEqual((*mf.LINES['town_v0']['rails'], *mf.LINES['town_v0']['badge']), lines[:2])
        self.assertNotIn(lines[0], f.maple_folk_lines(1, 'town_v0'))

    def test_the_old_driver_sits_by_his_engine_after_the_lap_and_not_in_the_train(self):
        f = self.f
        for p in f.players:
            p.update(region=mt.TOWN, pos=center(20, 24))
        self.hour(15.2)
        self.run_for(.5)
        self.assertFalse(f.maple_folk_there(mf.DRIVER))
        f.flags[ms.LAPPED] = '1'
        self.run_for(.5)
        self.assertTrue(f.maple_folk_there(mf.DRIVER))
        self.assertTrue(f.town_view(0)['away'])
        self.hour(17)
        self.run_for(.5)
        self.assertFalse(f.maple_folk_there(mf.DRIVER))
        self.assertNotIn('away', f.town_view(0))

    def test_nobody_vanishes_or_appears_before_a_trainer(self):
        f = self.f
        for p in f.players:
            p.update(region=mt.TOWN, pos=center(20, 24))
        f.flags[ms.LAPPED] = '1'
        self.hour(15.2)
        self.run_for(.5)
        f.players[1].update(pos=center(56, 38))
        self.hour(17)
        self.run_for(1)
        self.assertTrue(f.maple_folk_there(mf.DRIVER))
        f.players[1].update(pos=center(20, 25))
        self.run_for(1)
        self.assertFalse(f.maple_folk_there(mf.DRIVER))
        f.players[0].update(pos=center(56, 38))
        self.hour(15.2)
        self.run_for(1)
        self.assertFalse(f.maple_folk_there(mf.DRIVER))


del Town

if __name__ == '__main__':
    unittest.main()
