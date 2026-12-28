"""What the picture review of Shipwreck Bay asked for: the second beam is watched, whoever speaks in the rain is there,
one decision counts for both, and nothing small comes before the story while the village burns."""
from math import dist
from unittest import mock

from activities import casting
from stories import bay_data
from stories.bay_data import (ASK, AUNT, BAY, BOX, BYE, COME, DOWN, EAST, ELDER, FAREWELL, GYARADOS, HOLD, INTRO, MAST, MET, PHOTO,
                              RAIN, RAINED, SITES, WEST)
from test_bay_story import BayStoryTest
from world.places import SPOTS
from world.regions import MAPS, PASSABLE, TILE, Z, cell, center

LAND = [(x, y) for y, row in enumerate(MAPS[BAY]['rows']) for x, k in enumerate(row) if k in PASSABLE]


class DirectorTest(BayStoryTest):
    def burning(self):
        self.f.flags[MET] = 'x'
        return self.f

    def test_the_second_beam_is_a_scene_and_then_comes_the_talk(self):
        f = self.f
        for i in (0, 1):
            self.put(i, 41, 31)
        self.run_for(bay_data.SCENES['intro']+.2)
        for i in (0, 1):
            self.assertEqual(INTRO, f.panel[i][0])
            f.act(i, 'dismiss', None)
        self.run_for(.2)
        self.assertEqual(('guard', [0, 1]), (f.bay_scene['kind'], f.bay_scene['seats']))
        self.assertEqual('pier', f.bay_beam['lane'])
        end = f.bay_beam['at']+f.bay_beam['charge']+f.bay_beam['sweep']
        self.assertLess(end, f.bay_scene['at']+bay_data.SCENES['guard'])
        while f.now < end:
            self.assertEqual([None, None], f.panel)
            f.tick(.05)
        self.run_for(2)
        self.assertEqual([ASK, ASK], [p and p[0] for p in f.panel])

    def test_the_second_beam_comes_after_a_restart_too(self):
        for wait in (0, 1, 4):
            self.room.path.unlink(missing_ok=True)
            f = self.start(False)
            for i in (0, 1):
                self.put(i, 41, 31+i)
            self.run_for(bay_data.SCENES['intro']+.2)
            for i in (0, 1):
                f.act(i, 'dismiss', None)
            self.run_for(wait)
            f = self.restore()
            f.offline[:] = [False, False]
            self.run_for(bay_data.SCENES['guard']+2)
            self.assertEqual([ASK, ASK], [p and p[0] for p in f.panel], wait)

    def test_after_the_win_nobody_stands_under_the_dialogue_box(self):
        class Won:
            seats = [0, 1]
        for places, want in ((((47, 40), (47, 39)), ((47, 38), (47, 37))), (((47, 36), (47, 40)), ((47, 36), (47, 38))),
                             (((44, 34), (47, 38)), ((44, 34), (47, 38)))):
            f = self.start(False)
            f.flags.pop(GYARADOS, None)
            f.flags.update({MET: 'x', **dict.fromkeys(SITES, 'x')})
            for i in (0, 1):
                self.put(i, *places[i])
            f.bay_trial_result(Won, GYARADOS, 'A')
            self.assertEqual(want, tuple(cell(p['pos']) for p in f.players))

    def test_partners_keep_out_of_the_way_of_whoever_speaks_in_the_rain(self):
        f = self.f
        f.flags.update({MET: 'x', **dict.fromkeys(SITES, 'x'), GYARADOS: 'x', RAIN: 'x', bay_data.DAY: '0'})
        self.put(0, 47, 38)
        self.put(1, 47, 37)
        self.run_for(1)
        self.assertEqual(RAINED, f.panel[0][0])
        for i in (0, 1):
            self.assertEqual(center(*f.bay_pair[AUNT].goal), f.attention(i))

    def test_nobody_fishes_or_chats_until_the_farewell(self):
        f = self.burning()
        self.put(1, 41, 31)
        shore = [at for at in LAND if any(casting.water(BAY, at[0]+a, at[1]+b) for a in (-1, 0, 1) for b in (-1, 0, 1))]
        stages = ({MET: 'x'}, {MET: 'x', **dict.fromkeys(SITES, 'x')}, {MET: 'x', GYARADOS: 'x'}, {MET: 'x', GYARADOS: 'x', RAIN: 'x'})
        for flags in stages:
            f.flags.clear()
            f.flags.update(flags, **({bay_data.DAY: str(f.life.day(f.now))} if GYARADOS in flags else {}))
            self.put(0, 41, 30)
            self.assertTrue(f.bond_hush())
            with mock.patch.dict(f.players[0], region=Z('room.bay_street')), mock.patch.dict(f.players[1], region=Z('room.bay_street')):
                self.assertTrue(f.bond_hush(), 'nor in a house there')
            for at in shore:
                self.put(0, *at)
                self.assertIsNone(casting.landing(f, 0), at)
        f.flags[BYE] = 'x'
        self.assertFalse(f.bond_hush())
        self.assertTrue(any(casting.landing(f, 0) for at in shore if not self.put(0, *at)))

    def test_no_toy_is_offered_where_a_captive_can_be_reached(self):
        from activities.map_play import HERE
        f = self.burning()
        for key in SITES:
            s = SPOTS[key]
            for x, y in LAND:
                if dist(center(x, y), center(s['x'], s['y'])) > 60:
                    continue
                self.put(0, x, y)
                self.assertEqual([], [p['id'] for p in HERE[BAY] if f.play_near(0, p['id'])], (key, x, y))
        f.flags[WEST] = 'x'
        self.put(0, 18, 33)
        self.assertTrue(f.play_near(0, 'bay_clam'))

    def test_whoever_speaks_in_the_rain_stands_at_the_pier(self):
        f = self.burning()
        f.flags.update(dict.fromkeys(SITES, 'x'))
        self.put(0, 47, 38)
        self.put(1, 47, 37)
        self.run_for(1)
        f.flags.update({GYARADOS: 'x', bay_data.DAY: str(f.life.day(f.now))})
        for _ in range(900):
            f.tick(.05)
            if f.panel[0] and f.panel[0][0] == DOWN:
                for i in (0, 1):
                    f.act(i, 'dismiss', None)
            if f.panel[0] and f.panel[0][0] == RAINED:
                break
        self.assertEqual(RAINED, f.panel[0][0])
        for key in (AUNT, ELDER):
            at = f.bay_pair[key].pos
            self.assertIn(cell(at), COME[key])
            self.assertTrue(all(dist(at, p['pos']) > 30 for p in f.players), key)

    def test_they_make_room_wherever_the_trainers_stand(self):
        f = self.burning()
        f.flags.update({**dict.fromkeys(SITES, 'x'), GYARADOS: 'x', RAIN: 'x', bay_data.DAY: str(f.life.day(f.now))})
        for a in LAND:
            if not (44 <= a[0] <= 53 and 30 <= a[1] <= 40):
                continue
            self.put(0, *a)
            self.put(1, a[0], a[1])
            for key in COME:
                at = f.bay_come(key)
                self.assertIn(at, LAND)
                self.assertGreater(dist(center(*at), center(*a)), 30, (key, a))

    def test_one_answer_ends_the_farewell_for_both(self):
        for cmd in ('join', 'later'):
            self.tearDown()
            self.setUp()
            f = self.burning()
            f.flags.update({**dict.fromkeys(SITES, 'x'), GYARADOS: 'x', RAIN: 'x', bay_data.DAY: str(f.life.day(f.now))})
            for i in (0, 1):
                self.put(i, 47, 38-i)
                for page in (DOWN, RAINED, bay_data.PARTING):
                    f.seen[i][page] = f.seen[i]['once:'+page] = 1
            f.bay_step = 3
            self.run_for(.3)
            self.assertEqual([FAREWELL]*2, [p and p[0] for p in f.panel])
            self.choose(0, cmd)
            times = 0
            for _ in range(400):
                f.tick(.05)
                times += any(p and p[0] == FAREWELL for p in f.panel)
            self.assertIn(BYE, f.flags)
            self.assertEqual(0, times, cmd)
            self.assertFalse(any(row[0] == FAREWELL for rows in f.unread for row in rows))

    def test_the_photo_is_shown_with_its_words(self):
        f = self.f
        f.flags.update({GYARADOS: 'x', RAIN: 'x', BYE: 'x', bay_data.SENT: 'x', bay_data.DAY: str(f.life.day(f.now))})
        self.assertNotIn('photo', self.open(0, BOX))
        self.choose(0, 'lift')
        self.run_for(.2)
        self.assertIn(PHOTO, f.flags)
        self.assertEqual('old', f.actions(0)['photo'])
