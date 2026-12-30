"""The easter eggs of Maple Town: the two at the sugar cake stall, and the evening on the bridge."""
import unittest

from stories import maple_eggs as me, maple_town as mt
from test_maple_town import Town
from world import town_train as tt
from world.regions import cell, center


class Eggs(Town):
    def hour(self, hour):
        from activities.life import HOUR
        life = self.f.life
        life.offset += ((hour-life.hour(self.f.now)) % 24)*HOUR

    def lead(self, i, form):
        p = self.f.players[i]
        self.f.books[i][p['slot']]['form'] = p['lead'] = form

    def play(self, seconds=90):
        f = self.f
        for _ in range(round(seconds*30)):
            f.tick(1/30)
            if not f.egg_scene:
                return
        self.fail('the scene never ended')

    def stall(self, form):
        self.hour(11)
        self.lead(0, form)
        for i in (0, 1):
            self.f.players[i].update(region=mt.TOWN, pos=center(20+i, 31))
        self.f.gains = [None, None]
        self.run_for(9)  # the card with the name of the map
        self.f.act(0, 'site', me.SLANT)
        self.run_for(1.5)

    def test_a_fighting_partner_makes_them_pay_and_then_they_help(self):
        f = self.f
        self.stall('machop')
        self.assertIsNotNone(f.egg_scene)
        self.play()
        self.assertTrue(f.egg_seen(me.ROGUES))
        self.assertFalse(f.town_visible(me.SLANT))
        self.hour(10)
        self.assertTrue(f.town_visible(me.CARRIES[0]))
        self.hour(15)
        self.assertFalse(f.town_visible(me.CARRIES[0]))

    def test_a_cute_one_is_given_a_cake_and_nothing_is_settled(self):
        f = self.f
        self.stall('marill')
        self.assertIsNone(f.egg_scene)
        self.assertIn('好可爱', str(f.words[0]))
        self.assertFalse(f.egg_seen(me.ROGUES))

    def night(self, form='pikachu', rides=(0,)):
        f = self.f
        self.hour(21)
        self.lead(0, form)
        f.gains = [None, None]
        for i in (0, 1):
            f.players[i].update(region=mt.TOWN, pos=center(30+i, 19))
        for i in rides:
            f.town_ride[i] = dict(car=2, since=f.now)
        for _ in range(round(tt.LAP*30)+30):
            f.tick(1/30)
            if f.rail_halt:
                return True
        return False

    def test_the_train_stands_on_the_bridge_and_goes_on(self):
        f = self.f
        self.assertTrue(self.night(rides=(0, 1)))
        at = tt.car(f.rail_time(), 0)
        self.assertEqual([None, None], f.town_ride)
        self.play()
        self.assertTrue(f.egg_seen(me.DARK))
        self.run_for(.5)
        self.assertIsNone(f.rail_halt)
        self.assertEqual([2, 2], [r and r['car'] for r in f.town_ride])
        self.assertNotEqual(at, tt.car(f.rail_time(), 0))
        self.run_for(tt.LAP)
        self.assertIsNone(f.rail_halt, 'only this one evening')

    def test_somebody_who_walks_away_is_not_waited_for(self):
        f = self.f
        self.assertTrue(self.night())
        f.players[0].update(region=mt.WOOD, pos=center(32, 24))
        self.run_for(1)
        self.assertIsNone(f.rail_halt)
        self.assertFalse(f.egg_seen(me.DARK))

    def test_without_an_electric_partner_it_does_not_stop(self):
        self.assertFalse(self.night('charmander'))

    def begin(self, zone, cell_, key, form):
        f = self.f
        self.lead(0, form)
        for i in (0, 1):
            f.players[i].update(region=zone, pos=center(*cell_))
        f.gains = [None, None]
        self.run_for(9)
        f.act(0, 'site', key)
        self.run_for(2.5)

    def at_the_paper(self):
        for i in (0, 1):
            self.f.players[i].update(region=mt.GYM, pos=center(20+i, 14))
        self.run_for(9)
        return [s for s in self.f.trip_view(0)['spots'] if s['id'] == me.TASTING]

    def test_the_button_names_what_the_taster_goes_to(self):
        self.lead(0, 'snorlax')
        self.assertEqual([('让它试试菜', '传送带的尽头')], [(s['verb'], s['label']) for s in self.at_the_paper()])

    def test_the_taster_doubles_the_lunch_and_comes_again_the_next_day(self):
        f = self.f
        self.assertEqual(['看看那张纸'], [s['label'] for s in self.at_the_paper()])
        self.begin(mt.GYM, (20, 16), me.TASTING, 'snorlax')
        self.assertIsNotNone(f.egg_scene)
        room = f.gym_rooms[mt.GYM]
        self.assertFalse(room.tasted())
        self.assertEqual([], room.mates())  # it cannot pack at the table and taste at the end
        room.put('rice', room.END)
        room.menu, room.missed = ['rice'], 1
        room.update()
        self.assertEqual(1, room.missed)
        self.play()
        for p in f.players:
            p['pos'] = center(12, 16)
        room.missed = 2
        self.assertEqual(1, len(room.mates()))
        self.assertTrue(f.egg_seen(me.TASTER))
        self.assertEqual(4, len(room.rounds))
        room.taste()
        self.assertEqual(4, len(room.rounds))
        self.assertEqual(1, f.life.bags[0].get('lunch'))

    def test_every_box_of_a_doubled_lunch_must_be_packed(self):
        f = self.f
        f.players[0].update(region=mt.GYM, pos=center(19, 15))
        self.run_for(.2)
        room = f.gym_rooms[mt.GYM]
        room.taste()
        for n in range(4):
            self.assertFalse(room.open, n)
            for kind in list(room.menu):
                room.put(kind, room.PACK[0])
                room.pack(room.belt[-1], [0])
            f.now += 3
        self.assertTrue(room.open)

    def test_the_one_in_the_photo_and_the_glove_on_the_roof(self):
        f = self.f
        for form, take in (('chikorita', 'small'), ('meganium', 'big')):
            self.begin(mt.LOBBY, (10, 3), 'sprout_photo', form)
            self.assertIsNotNone(f.egg_scene, form)
            self.play()
            self.assertTrue(f.egg_seen(me.NOSE, take))
            self.assertTrue(all(cell(p['pos'])[0] not in (9, 10, 11) for p in f.players), 'they stand in front of the photo')
        self.begin(mt.ROOF, (13, 7), 'sprout_gardener', 'meganium')
        self.assertIsNotNone(f.egg_scene)
        self.play()
        self.assertTrue(f.egg_seen(me.GLOVE))

    def test_no_glove_before_the_photo(self):
        self.begin(mt.ROOF, (13, 7), 'sprout_gardener', 'chikorita')
        self.assertIsNone(self.f.egg_scene)


del Town


if __name__ == '__main__':
    unittest.main()
