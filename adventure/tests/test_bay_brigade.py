"""Easter egg 7 of Shipwreck Bay: a Water partner leads the fire brigade, and houses are saved by hand."""
from math import dist

from rooms import saves
from rooms.room import Room
from stories import bay_data, eggs
from stories.bay_brigade import EGG
from stories.bay_data import AUNT, BAY, BRIGADE, DOUSED, FIRE, GYARADOS, HOUSES, PATCH, RAIN, SAVABLE, SITES
from test_bay_story import BayStoryTest
from world.places import SPOTS
from world.regions import TOWN, cell, center, clear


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
            self.assertEqual('浇水', f.nearest(0, HOUSES[n])['verb'])
            before = f.bay_state(n)
            self.wet(n)
            # Water never makes a house look worse; one without a fire stays as it is.
            self.assertEqual({'burning': 'saved', 'whole': 'whole'}[before], f.bay_state(n))
        for key in SITES:
            f.flags[key] = 'x'
            self.assertEqual(['saved', 'saved', 'whole'], [f.bay_target()[n] for n in SAVABLE])
        f.flags.update({GYARADOS: 'x', RAIN: 'x', bay_data.DAY: str(f.life.day(f.now))})
        self.assertEqual(['saved', 'saved', 'whole'], [f.bay_target()[n] for n in SAVABLE])
        f.bay_houses = None
        self.assertEqual([True]*3, [f.bay_lived_in(n) for n in SAVABLE])
        self.assertEqual([False]*2, [f.bay_lived_in(n) for n in (0, 2)])
        self.assertEqual(['out']*2, [f.bay_target()[n] for n in (0, 2)])

    def test_a_house_is_wetted_from_every_side(self):
        f = self.brigade()
        for n, sides in ((1, ((49, 29), (48, 26), (54, 27), (48, 27), (50, 25))), (3, ((40, 34), (46, 34), (42, 32), (44, 32), (43, 36))),
                         (4, ((56, 34), (59, 35), (61, 35)))):
            for at in sides:
                self.put(0, *at)
                self.assertTrue(clear(center(*at), BAY, f.walls(0, BAY)), at)
                self.assertTrue(f.stands_at(0, f.nearest(0, HOUSES[n])), (n, at))

    def test_auntie_pearl_calls_from_the_next_house(self):
        f = self.brigade()
        for n in bay_data.NEXT_HOUSE:
            self.put(0, 46, 30)
            self.run_for(14)
            pearl = next(s for s in f.view(0)['trip']['spots'] if s['id'] == AUNT)
            self.assertLessEqual(dist((pearl['x'], pearl['y']), (SPOTS[HOUSES[n]]['x'], SPOTS[HOUSES[n]]['y'])), 2.5)
            self.assertTrue(pearl['call'])
            self.wet(n)
        self.assertIsNone(f.bay_next_house())

    def test_the_message_names_the_house_that_is_left(self):
        f, said = self.brigade(), []
        f.announce = lambda text, *a, **k: said.append(str(text))
        self.wet(bay_data.NEXT_HOUSE[0])
        self.assertIn(bay_data.HOUSE_NAME[bay_data.NEXT_HOUSE[1]], said[-1])

    def test_auntie_pearl_her_words_the_hint_and_the_journal_mean_one_house(self):
        """Whichever house they save first, and while the friend reads something else."""
        for order in ((3, 1, 4), (4, 3, 1), (1, 4, 3)):
            with self.subTest(order=order):
                self.setUp()
                f, said = self.brigade(), []
                f.flags[bay_data.TALK] = 'x'
                f.announce = lambda text, *a, **k: said.append(str(text))
                for n in (None, *order):
                    if n is not None:
                        self.wet(n)
                    to = f.bay_next_house()
                    if to is None:
                        self.assertNotEqual(f.view(0)['goal']['id'], bay_data.HOUSES[order[-1]])
                        continue
                    name, at = bay_data.HOUSE_NAME[to], bay_data.CALLS_FROM[to]
                    goal = f.view(0)['goal']
                    self.assertEqual((bay_data.HOUSES[to], *at), (goal['id'], goal['x'], goal['y']))
                    self.assertIn(name, goal['name'])
                    if n is not None:
                        self.assertIn(name, said[-1])
                    aunt = f.bay_pair[bay_data.AUNT]
                    where = lambda: ''.join(row[1] for row in f.bay_calls())
                    self.assertTrue(name in where() or dist(aunt.pos, center(*at)) <= 48, where())
                    # The friend beside her reads a page of something else: she runs all the same.
                    self.put(0, 20, 32)
                    self.put(1, *cell(aunt.pos))
                    f.panel[1] = (bay_data.MAST, 999)
                    self.run_for(9)
                    self.assertLess(dist(aunt.pos, center(*at)), 48, (order, n, aunt.pos))
                    self.assertIn('屋顶', where())
                    f.panel[1] = None

    def test_no_house_is_saved_before_the_brigade(self):
        f = self.burning()
        self.at(0, HOUSES[1])
        f.act(0, 'site', HOUSES[1])
        self.assertNotIn(HOUSES[1], f.bay_work)

    def go_now(self, i):
        self.f.act(i, 'goal', None)
        self.run_for(6)

    def test_go_now_leads_to_the_house_and_never_pours(self):
        """In front of it, behind it and from afar, as often as they like: the water is thrown by hand only."""
        for spots in (((45, 32), (44, 32)), ((36, 29), (52, 31)), ((43, 36), (44, 36))):
            with self.subTest(spots=spots):
                self.setUp()
                f = self.brigade()
                f.flags[bay_data.TALK] = 'x'
                for i in (0, 1):
                    self.put(i, *spots[i])
                for _ in range(4):  # what the second one still had to hear
                    for i in (0, 1):
                        if f.panel[i]:
                            f.act(i, 'dismiss', None)
                    self.run_for(5)
                self.assertEqual([None, None], f.panel)
                for i in (0, 1):
                    self.put(i, *spots[i])
                n = f.bay_next_house()
                for i in (0, 1, 0, 1, 0, 1, 0, 1):
                    self.go_now(i)
                    self.assertNotIn('走不过去', str((f.notices[i] or [0, ''])[1]))
                self.assertEqual((n, {}, ''), (f.bay_next_house(), {k: v for k, v in f.bay_work.items() if k in HOUSES}, f.bay_saved(n)))
                for i in (0, 1):
                    self.assertLess(dist(f.players[i]['pos'], center(SPOTS[HOUSES[n]]['x'], SPOTS[HOUSES[n]]['y'])), 36, i)
                    self.assertTrue(f.stands_at(i, f.nearest(i, HOUSES[n])))
                self.wet(n)
                self.assertEqual('saved', f.bay_saved(n))

    def test_go_now_never_unties_the_little_ones(self):
        f = self.brigade()
        for n in SAVABLE:
            self.wet(n)
        f.flags[bay_data.TALK] = 'x'
        self.put(0, 40, 30)
        self.run_for(1)
        key = f.view(0)['goal']['id']
        self.assertIn(key, SITES)
        f.flags[key+bay_data.WON] = 'x'
        for _ in range(4):
            self.assertEqual(key, f.view(0)['goal']['id'])
            self.go_now(0)
        self.assertNotIn(key, f.flags)
        self.assertNotIn(key, f.bay_work)
        self.assertTrue(f.stands_at(0, f.nearest(0, key)))

    def test_a_house_that_can_be_saved_waits_for_them(self):
        """Neither time nor the beam nor the rescues put it out or bring it down once the brigade is on its way."""
        f = self.brigade()
        for sites in ((), SITES[:1], SITES[:2], SITES):
            f.flags.update(dict.fromkeys(sites, 'x'))
            self.put(0, 38, 29)
            self.run_for(60)
            self.assertEqual(list(SAVABLE), [n for n in SAVABLE if f.bay_can_save(n)], sites)

    def test_a_fallen_house_cannot_be_saved(self):
        f = self.brigade()
        f.flags[BRIGADE] = '1'  # a save from before the houses waited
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
        self.assertEqual(['saved', 'saved', 'whole'], [f.bay_state(n) for n in SAVABLE])

    def test_saved_houses_survive_a_restart(self):
        self.brigade()
        self.wet(1)
        f = self.restore()
        self.assertTrue(f.bay_saved(1))
        self.assertEqual('saved', f.bay_target()[1])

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

    def begin(self):
        f = self.burning()
        self.lead('squirtle')
        self.put(0, 45, 32)
        f.act(0, 'site', FIRE)
        self.assertIsNotNone(f.egg_scene)
        return f

    def counted(self):
        f = self.f
        return [DOUSED in f.flags, BRIGADE in f.flags, bay_data.PAIL in f.flags, f.egg_seen(EGG), not f.bay_visible(FIRE)]

    def test_all_of_it_is_written_in_one_step(self):
        f = self.begin()
        for _ in range(400):
            f.tick(.05)
            self.assertIn(self.counted(), ([False]*5, [True]*5))
            if not f.egg_scene:
                break
        self.assertEqual([True]*5, self.counted())

    def test_cut_off_at_any_moment_it_can_be_done_again_or_counts(self):
        """The server stops, or another partner comes to the front, again and again."""
        for cut in ('restart', 'swap'):
            for n in range(0, 44, 3):
                self.tearDown()
                self.setUp()
                f = self.begin()
                self.run_for(n*.25)
                if cut == 'restart':
                    f = self.restore()
                    f.offline[:] = [False, False]
                    f.grace = [f.now+1e6]*2
                elif f.egg_scene:
                    f.books[0].append(dict(f.books[0][0], form='charmander'))
                    f.party[0].append(len(f.books[0])-1)
                    f.manage(0, ['lead', len(f.books[0])-1])
                self.run_for(12)
                done = self.counted()
                self.assertIn(done, ([False]*5, [True]*5), (cut, n))
                if not done[0]:
                    self.lead('squirtle', 0)
                    self.put(0, 45, 32)
                    f.act(0, 'site', FIRE)
                    self.assertIsNotNone(f.egg_scene, (cut, n))

    def test_pressing_during_the_news_of_a_present_only_waits(self):
        f = self.burning()
        self.lead('squirtle')
        self.put(0, 45, 32)
        f.gains[0] = (f.now, f.now)
        for _ in range(3):
            f.act(0, 'site', FIRE)
            self.run_for(.4)
        self.assertEqual([False]*5, self.counted())
        self.run_for(9)
        self.assertIsNotNone(f.egg_scene)

    def test_the_mouthful_waits_for_a_busy_friend_but_not_for_one_who_walks_off(self):
        for stays in (True, False):
            self.room.path.unlink(missing_ok=True)
            self.start(False)
            f = self.burning()
            self.lead('squirtle')
            self.put(0, 45, 32)
            f.gains[0] = (f.now, f.now)
            f.act(0, 'site', FIRE)
            self.assertTrue(f.bay_thirst[0])
            for _ in range(20):  # longer than the promise used to last
                f.gains[0] = (f.now, f.now)
                self.run_for(1)
            self.assertIsNone(f.egg_scene)
            if not stays:
                self.put(0, 36, 29)
                self.run_for(.2)
                self.put(0, 45, 32)
            self.run_for(9)
            self.assertEqual(stays, f.egg_scene is not None)

    def test_every_partner_with_water_can_do_it(self):
        from creatures.field_data import FORMS, ability
        self.assertLessEqual({k for k in FORMS if ability(k) == '渡水'}, set(eggs.TABLE[EGG].who))

    def test_the_words_fit_a_saved_house(self):
        f = self.brigade()
        self.wet(1)
        self.run_for(2)
        self.open(0, HOUSES[1])
        self.assertIn('保住了', self.lines(0)[0])

    def test_the_slower_one_of_two_gets_no_page(self):
        f = self.brigade()
        f.players[1].update(region=BAY)
        for _ in range(4):
            for i in (0, 1):
                self.at(i, HOUSES[1])
                f.act(i, 'site', HOUSES[1])
            self.run_for(.35)
        self.assertEqual([None, None], f.panel)

    def test_the_bucket_stays_on_in_the_rooms_of_the_bay(self):
        f = self.quiet_village()
        self.water()
        for z in sorted(bay_data.WITHIN):
            self.put(0, 5, 6, z=z)
            self.run_for(.1)
            self.assertEqual(['head', ''], f.bay_pails(), z)
