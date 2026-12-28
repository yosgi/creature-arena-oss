"""Shipwreck Bay after the fire: the village is built up again step by step, never before anybody's eyes, and
Gyarados comes along with everybody at the pier, told once."""
import unittest
from math import dist
from unittest import mock

import test_bay_story
from activities.life import HOUR
from rooms import saves
from stories import bay_data
from stories.bay_data import (AUNT, BAY, ELDER, GYARADOS, HOLD, HOMECOMING, JOINED)
from world.regions import center



class WorksTest(test_bay_story.BayStoryTest):

    def setUp(self):
        super().setUp()
        self.enter(0, 1)
        self.calm()
        self.finish(answer='later')
        for i in range(2):
            if self.f.panel[i]:
                self.f.act(i, 'dismiss', None)
        self.run_for(.2)

    def look(self):
        return [self.f.bay_state(n) for n in range(5)], sorted(self.f.bay_things or ()), [
            self.f.bay_site(k)['state'] for k in bay_data.SITES]

    def pass_hours(self, hours):
        from activities.life import HOUR as real
        self.f.life.offset += hours*real
        self.run_for(.2)

    def away(self, hours):
        for i in range(2):
            self.put(i, 32, 30, z=test_bay_story.TOWN)
        self.run_for(.1)
        self.pass_hours(hours)
        for i in range(2):
            self.put(i, 38, 30)
        self.run_for(.2)

    def test_nothing_changes_before_their_eyes(self):
        before = self.look()
        for _ in range(9):
            self.pass_hours(8)
            self.assertEqual(before, self.look())

    def test_one_trainer_who_stays_sees_no_change_either(self):
        before = self.look()
        self.put(1, 32, 30, z=test_bay_story.TOWN)
        self.pass_hours(80)
        self.put(1, 38, 30)
        self.run_for(.2)
        self.assertEqual(before, self.look())

    def test_the_village_grows_visit_by_visit(self):
        seen = [self.look()[0]]
        for _ in range(8):
            self.away(24)
            seen.append(self.look()[0])
        order = ['out', 'tent', 'frame', 'mend', 'fixed']
        for n in range(5):
            steps = [order.index(row[n]) for row in seen]
            self.assertTrue(all(0 <= b-a <= 1 for a, b in zip(steps, steps[1:])), steps)
            self.assertEqual(4, steps[-1])
        self.assertGreater(len(set(seen[2])), 1)  # not all of them alike

    def test_a_long_absence_never_mends_everything_at_once(self):
        self.away(24*30)
        self.assertNotIn('fixed', self.look()[0])
        self.away(24*30)
        self.assertEqual({'fixed'}, set(self.look()[0]))

    def test_a_moment_away_changes_nothing(self):
        self.pass_hours(20-self.f.life.hour(self.f.now)+3.9 if self.f.life.hour(self.f.now) < 20 else 0)
        before = self.look()[0]
        self.away(.5)
        self.assertEqual(before, self.look()[0])

    def test_a_night_in_the_wreck_counts(self):
        before = self.look()[0]
        for i in range(2):
            self.put(i, 5, 5, z=HOLD)
        self.run_for(.1)
        self.pass_hours(24)
        for i in range(2):
            self.put(i, 38, 30)
        self.run_for(.2)
        self.assertNotEqual(before, self.look()[0])

    def test_the_state_is_in_the_save(self):
        self.away(24)
        before = self.look()[0]
        self.f = self.restore()
        self.run_for(.1)
        self.assertEqual(before, [self.f.bay_target()[n] for n in range(5)])

    # ---- Gyarados comes along ----
    def test_it_waits_until_both_are_there(self):
        self.away(24)
        self.put(0, 44, 31)
        self.run_for(3)
        self.assertIsNone(self.f.bay_scene)
        self.assertIsNone(self.f.panel[0])
        self.put(1, 43, 31)
        self.run_for(.2)
        self.assertEqual([0, 1], self.f.bay_scene['seats'])

    def test_nobody_waits_for_ever(self):
        self.away(24)
        self.put(0, 44, 31)
        self.f.pressed_at[1] = self.f.now-999
        self.run_for(.3)
        self.assertEqual('home', self.f.bay_scene['kind'])

    def home(self):
        self.away(24)
        for i, at in enumerate(((42, 30), (57, 31))):
            self.put(i, *at)
        self.run_for(.2)
        was = [p['pos'][:] for p in self.f.players]
        for _ in range(400):
            self.f.tick(.05)
            for a, p in zip(was, self.f.players):
                self.assertLess(dist(a, p['pos']), 16)  # they walk, nobody jumps
            was = [p['pos'][:] for p in self.f.players]
            if not self.f.bay_scene:
                break
        self.run_for(.1)

    def test_everybody_stands_at_the_pier_when_the_talk_opens(self):
        self.home()
        f = self.f
        for i in range(2):
            self.assertEqual(HOMECOMING, f.panel[i][0])
            self.assertLess(dist(f.players[i]['pos'], center(47, 37)), 48)
        for key in (AUNT, ELDER):
            self.assertLess(dist(f.bay_pair[key].pos, center(47, 36)), 4*32)

    def test_whoever_says_yes_says_it_for_both(self):
        for who in (0, 1):
            with self.subTest(who=who):
                if who:
                    self.setUp()
                self.home()
                self.choose(who, 'join')
                self.assertEqual([None, None], self.f.panel)
                self.assertIn(JOINED, self.f.flags)
                self.run_for(8)
                self.assertFalse(any(p and p[0] == HOMECOMING for p in self.f.panel))
                self.assertFalse(any(self.f.owes(i, HOMECOMING) for i in range(2)))

    def test_a_friend_who_was_away_hears_it_later(self):
        self.away(24)
        f = self.f
        for i, at in enumerate(((42, 30), (44, 30))):
            self.put(i, *at)
        f.set_presence([False, True])
        self.run_for(bay_data.SCENES['home']+3)
        self.assertEqual(HOMECOMING, f.panel[0][0])
        self.choose(0, 'join')
        self.assertIsNone(f.panel[0])
        self.run_for(8)
        f.set_presence([False, False])
        for i in range(2):
            self.put(i, 42+2*i, 30)
        self.run_for(12)
        self.assertEqual(HOMECOMING, f.panel[1] and f.panel[1][0])
        self.assertEqual([], f.actions(1)['buttons'])  # it has been decided
        self.assertFalse(f.panel[0] and f.panel[0][0] == HOMECOMING)

    # ---- Smaller things the players missed ----
    def test_the_button_counts_the_strokes_and_no_press_is_lost(self):
        f = self.f
        for k in (*bay_data.SITES, GYARADOS, bay_data.RAIN, bay_data.BYE):
            f.flags.pop(k, None)
        key = bay_data.WEST
        f.flags[key+bay_data.WON] = 'x'
        f.bay_work.clear()
        self.at(0, key)
        for done in (0, 1, 2):
            self.assertEqual([done, 3], f.bay_point(dict(id=key))['strokes'])
            f.act(0, 'site', key)
            self.run_for(.15)  # as fast as one can press
        self.assertIn(key, f.flags)

    def test_a_water_partner_gets_a_button_at_the_fire_and_a_word_about_it(self):
        f = self.f
        for k in (*bay_data.SITES, GYARADOS, bay_data.RAIN, bay_data.BYE):
            f.flags.pop(k, None)
        f.players[0]['lead'] = f.players[1]['lead'] = 'pidgey'
        self.assertTrue(f.bay_point(dict(id=bay_data.FIRE)).get('hidden'))
        f.players[0]['lead'] = 'quagsire'
        point = f.bay_point(dict(id=bay_data.FIRE))
        self.assertEqual(('浇水', False), (point['verb'], point['hidden']))
        self.put(0, 44, 32)
        f.bay_hint(0)
        self.assertIn('浇水', str(f.notices[0]))

    def test_the_photo_leads_to_the_lighthouse(self):
        f = self.f
        self.put(0, 2, 7, z=HOLD)
        f.bay_find_photo(0)
        self.assertTrue(any('电龙' in str(line) for line in f.log[0]))
        rows = f.bay_panel(0, bay_data.BOX, 1)['dialogue']
        self.assertFalse(any('背面' in str(r['speaker']) for r in rows), rows)
        self.put(0, 22, 39, z=test_bay_story.TOWN)
        f.panel[0], f.words[0] = None, []
        f.bay_hint(0)
        self.assertIn('旧照', str(f.notices[0]))

    def test_the_man_who_wins_says_so(self):
        for key in bay_data.SITES:
            self.f.words[0] = []
            self.put(0, 38, 30)
            self.f.bay_after_result(0, key+bay_data.LOST)
            self.assertIn(bay_data.LOST_LINES[key][1], str(self.f.words[0]))

    def test_villagers_go_round_whoever_stands_there(self):
        f = self.f
        f.flags[bay_data.BUILT] = '1'
        self.run_for(.2)
        pearl = f.bay_pair[AUNT]
        self.put(1, 57, 24)
        for where in ('goal', 'way'):
            home = pearl.goal
            pearl.pos = list(center(46, 31))
            pearl.waypoints = [center(*home), center(44, 30)]
            self.put(0, *(home if where == 'goal' else (44, 30)))
            for _ in range(300):
                f.tick(.05)
                self.assertGreater(dist(pearl.pos, f.players[0]['pos']), 17, where)
            if where == 'way':
                self.assertLess(dist(pearl.pos, center(*home)), 2)
            self.put(0, 38, 27)
            self.run_for(12)
            self.assertLess(dist(pearl.pos, center(*home)), 2, where)


class OldSaves(test_bay_story.BayStoryTest):
    """Before the work went by visits a house stood again so many days after the rain."""
    WAS = (2, 3, 4, 3, 2)

    def old_village(self, days, **flags):
        self.enter(0, 1)
        self.calm()
        self.finish(answer='later')
        f = self.f
        f.life.offset += days*24*HOUR
        f.flags.update(flags)
        for key in (bay_data.BUILT, bay_data.LOOKED):
            f.flags.pop(key, None)
        self.assertEqual(days, f.life.day(f.now)-int(f.flags[bay_data.DAY]))
        return self.restore()

    def test_a_house_that_stood_still_stands(self):
        for days in (0, 1, 2, 3, 4, 7):
            for flags in ({}, {bay_data.HOME: '1', bay_data.SLEPT: '1'}):
                with self.subTest(days=days, flags=flags):
                    self.tearDown()
                    self.setUp()
                    looks = self.old_village(days, **flags).bay_target()
                    for n, least in enumerate(self.WAS):
                        if days >= least:
                            self.assertIn(looks[n], bay_data.LIVED_IN, looks)
                        elif days == least-1 and days:
                            self.assertIn(looks[n], bay_data.LIVED_IN | {'mend'}, looks)
                    if not days:
                        self.assertNotIn('fixed', looks)

    def test_the_homecoming_had_mended_all_of_them(self):
        looks = self.old_village(1, **{bay_data.HOME: '1'}).bay_target()
        self.assertLessEqual(set(looks), bay_data.LIVED_IN)

    def test_an_older_length_of_the_hour_is_the_same_day(self):
        """Saves without `hour` count 20 seconds for one."""
        read = saves.decode

        def older(value):
            v = read(value)
            if isinstance(v, dict) and 'hour' in v:
                now = v['data']['now']
                v['life']['offset'] = (v['life']['offset']+now)*20/v.pop('hour')-now
            return v
        with mock.patch.object(saves, 'decode', older):
            looks = self.old_village(4).bay_target()
        self.assertLessEqual(set(looks), bay_data.LIVED_IN)


if __name__ == '__main__':
    unittest.main()
