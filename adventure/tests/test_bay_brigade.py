"""Easter egg 7 of Shipwreck Bay: a Water partner leads the fire brigade, and houses are saved by hand."""
from rooms import saves
from rooms.room import Room
from stories import bay_data, eggs
from stories.bay_brigade import EGG
from stories.bay_data import BAY, BRIGADE, DOUSED, FIRE, GYARADOS, HOUSES, PATCH, RAIN, SAVABLE, SITES
from test_bay_story import BayStoryTest
from world.regions import TOWN


class BrigadeTest(BayStoryTest):
    def lead(self, form, i=0):
        p = self.f.players[i]
        self.f.books[i][p['slot']]['form'] = p['lead'] = form

    def burning(self, *seats):
        self.enter(*seats)
        self.f.grace = [self.f.now+1e6]*2
        return self.f

    def brigade(self, form='squirtle'):
        f = self.burning()
        self.lead(form)
        self.at(0, FIRE)
        self.put(0, 45, 32)
        f.act(0, 'site', FIRE)
        self.assertIsNotNone(f.egg_scene)
        for _ in range(900):
            f.tick(.05)
            if not f.egg_scene:
                break
        self.assertIsNone(f.egg_scene)
        return f

    def wet(self, n, i=0):
        for _ in range(bay_data.TUGS):
            self.at(i, HOUSES[n])
            self.f.act(i, 'site', HOUSES[n])
            self.run_for(.4)

    def test_a_water_partner_puts_it_out_and_leads(self):
        f = self.brigade()
        self.assertTrue(f.egg_seen(EGG))
        self.assertIn(DOUSED, f.flags)
        self.assertIn(BRIGADE, f.flags)
        self.assertFalse(f.bay_visible(FIRE))

    def test_another_partner_does_not_start_it(self):
        f = self.burning()
        self.lead('charmander')
        self.put(0, 45, 32)
        f.act(0, 'site', FIRE)
        self.assertIsNone(f.egg_scene)
        self.assertNotIn(DOUSED, f.flags)

    def test_three_houses_are_saved_and_need_no_rebuilding(self):
        f = self.brigade()
        for n in SAVABLE:
            self.assertEqual('泼水', f.nearest(0, HOUSES[n])['verb'])
            self.wet(n)
            self.assertEqual('out', f.bay_state(n))
        for key in SITES:
            f.flags[key] = 'x'
            self.assertEqual(['out']*3, [f.bay_target()[n] for n in SAVABLE])
        f.flags.update({GYARADOS: 'x', RAIN: 'x', bay_data.DAY: str(f.life.day(f.now))})
        self.assertEqual(['fixed']*3, [f.bay_target()[n] for n in SAVABLE])
        self.assertEqual(['out']*2, [f.bay_target()[n] for n in (0, 2)])

    def test_no_house_is_saved_before_the_brigade(self):
        f = self.burning()
        self.at(0, HOUSES[1])
        f.act(0, 'site', HOUSES[1])
        self.assertNotIn(HOUSES[1], f.bay_work)

    def test_a_fallen_house_cannot_be_saved(self):
        f = self.brigade()
        f.flags.update({SITES[0]: 'x', SITES[1]: 'x'})
        f.bay_houses = None
        self.assertEqual([4], [n for n in SAVABLE if f.bay_can_save(n)])

    def test_the_beam_leaves_saved_houses_alone(self):
        f = self.brigade()
        for n in SAVABLE:
            self.wet(n)
        self.put(0, 38, 29)
        lanes, flying = set(), f.bay_beam and f.bay_beam['n']  # one already on its way does no harm
        for _ in range(1600):
            f.tick(.05)
            if f.bay_beam and f.bay_beam['n'] != flying:
                lanes.add(f.bay_beam['lane'])
        self.assertFalse(lanes & {'house%d' % n for n in SAVABLE}, lanes)
        self.assertEqual(['out']*3, [f.bay_state(n) for n in SAVABLE])

    def test_saved_houses_survive_a_restart(self):
        self.brigade()
        self.wet(1)
        f = self.restore()
        self.assertTrue(f.bay_saved(1))
        self.assertEqual('out', f.bay_target()[1])

    def test_a_scene_left_after_the_fire_still_counts(self):
        f = self.burning()
        self.lead('squirtle')
        self.put(0, 45, 32)
        f.act(0, 'site', FIRE)
        while f.egg_scene and not f.egg_scene['marked']:
            f.tick(.05)
        self.put(0, 32, 12)
        self.run_for(10)
        self.assertIsNone(f.egg_scene)
        self.assertIn(BRIGADE, f.flags)

    def test_the_patch_is_watered_once_a_day(self):
        f = self.f
        f.flags.update({GYARADOS: 'x', RAIN: 'x', bay_data.BYE: 'x', bay_data.SENT: 'x', bay_data.DAY: str(f.life.day(f.now))})
        self.lead('squirtle')
        self.put(0, 50, 24)
        self.assertEqual('浇水', f.nearest(0, PATCH)['verb'])
        for _ in range(bay_data.TUGS):
            f.act(0, 'site', PATCH)
            self.run_for(.4)
        self.assertIsNotNone(f.panel[0])
        self.assertFalse(f.bay_waters(0))
        self.assertEqual(BAY, f.players[0]['region'])

    def quiet_village(self):
        f = self.f
        f.flags.update({GYARADOS: 'x', RAIN: 'x', bay_data.BYE: 'x', bay_data.SENT: 'x', bay_data.DAY: str(f.life.day(f.now))})
        self.lead('squirtle')
        return f

    def water(self):
        f = self.f
        self.put(0, 50, 24)
        for _ in range(bay_data.TUGS):
            f.act(0, 'site', PATCH)
            self.run_for(.4)
        f.act(0, 'dismiss', None)

    def test_the_bucket_is_worn_in_the_bay_and_taken_off_outside(self):
        f = self.quiet_village()
        self.assertNotIn('pails', f.bay_view(0, BAY)['bay'])
        self.water()
        self.assertEqual(['head', ''], f.bay_view(1, BAY)['bay']['pails'])
        self.lead('charmander')  # another partner in front has no bucket, and the first one gets it back
        self.assertEqual(['', ''], f.bay_view(0, BAY)['bay']['pails'])
        self.lead('squirtle')
        self.assertEqual(['head', ''], f.bay_view(0, BAY)['bay']['pails'])
        self.put(0, 32, 30, z=TOWN)
        self.run_for(.2)
        self.put(0, 45, 30)
        self.run_for(.2)
        self.assertNotIn('pails', f.bay_view(0, BAY)['bay'])

    def test_a_save_remembers_the_watering_and_the_bucket(self):
        self.quiet_village()
        self.water()
        saves.checkpoint(self.room)
        again = Room()
        again.path = self.room.path
        self.assertTrue(saves.restore(again, 'one'))
        self.assertFalse(again.game.field.bay_waters(0))
        self.assertEqual(['head', ''], again.game.field.bay_pails())

    def test_a_partner_without_a_head_for_it_keeps_the_bucket_at_its_feet(self):
        self.quiet_village()
        self.lead('lapras')
        self.water()
        self.assertEqual(['feet', ''], self.f.bay_pails())
        egg = eggs.TABLE[EGG]
        self.assertEqual(('worn', 'beside', 'beside'), tuple(egg.who[k] for k in ('squirtle', 'lapras', 'blastoise')))
