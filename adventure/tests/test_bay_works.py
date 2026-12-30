"""Shipwreck Bay after the fire: the village is built up again step by step, never before anybody's eyes, and
Gyarados comes along with everybody at the pier, told once."""
import json
import re
import shutil
import subprocess
import unittest
from math import dist
from pathlib import Path
from unittest import mock

import test_bay_story
from activities.life import HOUR
from field.staging import fits, main_part
from rooms import saves
from stories import bay_data
from stories.bay_scenes import STANDS
from stories.bay_data import (AUNT, BAY, ELDER, GYARADOS, HOLD, HOMECOMING, JOINED)
from world import regions
from world.regions import MAPS, TOWN, VILLAGE_PIER, Z, center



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

    def watch(self, hours):
        """The clock runs by itself; nobody sleeps."""
        for _ in range(hours):
            self.f.pressed_at[:] = self.f.now, self.f.now
            self.pass_hours(1)

    def grows(self, seen):
        order = ['out', 'tent', 'frame', 'mend', 'fixed']
        for n in range(5):
            steps = [order.index(row[n]) for row in seen]
            self.assertTrue(all(0 <= b-a <= 1 for a, b in zip(steps, steps[1:])), steps)
            self.assertEqual(4, steps[-1])

    def test_every_night_slept_in_the_open_brings_the_village_on(self):
        from activities.life import HOUR as real
        f = self.f
        seen = [self.look()[0]]
        for _ in range(6):
            f.pressed_at[:] = f.now, f.now
            f.life.offset += (32-f.life.hour(f.now)) % 24*real  # till eight in the morning, as the menu does
            self.run_for(.3)
            seen.append(self.look()[0])
            self.watch(3)
            self.assertEqual(seen[-1], self.look()[0], 'nothing changes by day before their eyes')
        self.grows(seen)

    def test_who_never_sleeps_finds_it_done_in_the_dark(self):
        """In the middle of the village, awake for a week: a step a night, before sunrise."""
        f, seen = self.f, [self.look()[0]]
        for _ in range(24*7):
            self.watch(1)
            self.run_for(1.2)  # the picture is black for a moment
            if self.look()[0] != seen[-1]:
                self.assertTrue(4.9 <= f.life.hour(f.now) < 6.2, f.life.hour(f.now))
                seen.append(self.look()[0])
        self.assertEqual(6, len(seen))
        self.grows(seen)

    def test_the_picture_is_black_when_a_hut_changes_before_somebody_awake(self):
        f = self.f
        f.pressed_at[:] = f.now, f.now
        f.life.offset += (28.95-f.life.hour(f.now)) % 24*HOUR  # just before five
        self.run_for(.2)
        old, at, shown = self.look()[0], None, []
        for _ in range(140):
            f.pressed_at[:] = f.now, f.now
            f.tick(.05)
            shown.append(f.bay_view(0, BAY)['bay'].get('blink'))
            if at is None and self.look()[0] != old:
                at = f.now
        self.assertIsNotNone(at)
        self.assertIsNone(shown[0])
        dark = at-f.bay_blink
        self.assertTrue(.75 < dark < 1.2, dark)
        code = "const {blink}=await import(process.argv[1]); console.log(JSON.stringify(%s.map(blink)))" % [0, .7, dark, 1.7, 2.8]
        web = Path(test_bay_story.__file__).parents[1]/'web/bay.js'
        k = json.loads(subprocess.run(['node', '--input-type=module', '-e', code, web.as_uri()], capture_output=True,
                                      text=True, check=True).stdout)
        self.assertEqual([0, 1, 1, 1, 0], k)

    def test_an_older_save_only_goes_forward(self):
        f = self.f
        f.flags[bay_data.BUILT], f.flags[bay_data.LOOKED] = '3', '%d:%d' % (f.life.day(f.now)+40, 9999)
        f.bay_houses, f.bay_watched = None, False
        self.run_for(.2)
        self.assertEqual(3, f.bay_days())

    def test_a_rest_till_evening_builds_nothing(self):
        from activities.life import HOUR as real
        f = self.f
        f.life.offset += (32-f.life.hour(f.now)) % 24*real
        self.run_for(.3)
        before = self.look()[0]
        self.pass_hours(12)
        self.assertEqual(before, self.look()[0])

    def test_a_friend_who_put_the_controller_down_does_not_stop_the_work(self):
        f = self.f
        for i in (0, 1):
            self.put(i, 38, 30)
        self.run_for(.2)
        before = f.bay_days()
        f.pressed_at[1] = f.now-100
        for visit in range(8):
            f.pressed_at[0] = f.now
            self.put(0, 32, 30, z=test_bay_story.TOWN)
            self.run_for(.2)
            self.pass_hours(24)
            self.assertEqual(before, f.bay_days()) if not visit else None  # not before somebody comes back
            f.pressed_at[0] = f.now
            self.put(0, 38, 30)
            self.run_for(.2)
        self.assertGreater(f.bay_days(), before)

    def test_nothing_is_built_by_day_while_a_friend_looks_on(self):
        f = self.f
        f.life.offset += (32-f.life.hour(f.now)) % 24*HOUR
        self.run_for(.2)
        before = f.bay_days()
        self.put(0, 32, 30, z=test_bay_story.TOWN)
        self.watch(10)
        self.put(0, 38, 30)
        self.run_for(.2)
        self.assertEqual(before, f.bay_days())

    def away(self, hours):
        for i in range(2):
            self.put(i, 32, 30, z=test_bay_story.TOWN)
        self.run_for(.1)
        self.pass_hours(hours)
        for i in range(2):
            self.put(i, 38, 30)
        self.run_for(.2)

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

    def test_after_a_long_absence_everything_stands(self):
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

    def test_after_the_hold_the_journal_points_at_ampharos(self):
        f = self.f
        f.flags.update({bay_data.PHOTO: 'x', bay_data.NORTHWARD: '1'})
        for at in ((BAY, 45, 30), (TOWN, 30, 38), (Z('starfall_lake'), 20, 20)):
            for i in (0, 1):
                f.players[i].update(region=at[0], pos=center(*at[1:]))
                f.seen[i]['lamplight'] = 'done'
            self.assertEqual('lamplight', f.goal(0)['id'], at)
            for s in f.view(0)['trip']['spots']:
                self.assertFalse(s['id'] == 'lamplight' and s['done'])
        f.flags[bay_data.GIVEN] = 'x'
        self.assertNotEqual('lamplight', f.goal(0)['id'])
        self.assertEqual('old', f.bay_panel(0, bay_data.LAMP, 1)['photo'], 'one sees what one shows')

    def test_every_town_that_is_named_exists(self):
        known = {name for name in map(str, regions.NAMES) if name.endswith('镇')}
        self.assertIn('潮汐镇', known)
        for path in (Path(test_bay_story.__file__).parents[1]/'server').rglob('*.py'):
            for name in re.findall('潮.镇|枫.镇', path.read_text(encoding='utf-8')):
                self.assertIn(name, known, path)

    def forget(self):
        """Nobody has heard anything of this evening yet."""
        for i in (0, 1):
            self.f.panel[i], self.f.unread[i] = None, []
            for key in [k for k in self.f.seen[i] if k.removeprefix('once:') in STANDS or k in ('bay_tried', 'bay_ready')]:
                del self.f.seen[i][key]

    def assertTogether(self, key):
        for i in (0, 1):
            self.assertTrue(fits([*map(main_part, self.f.bay_cast(key)), self.f.hero_box(0), self.f.hero_box(1)]), key)

    def test_the_raging_one_waits_for_a_friend_in_a_menu(self):
        f = self.f
        self.forget()
        for key in (GYARADOS, bay_data.RAIN, bay_data.BYE):
            f.flags.pop(key, None)
        f.flags.update({key: 'x' for key in bay_data.SITES}, **{bay_data.MET: 'x', bay_data.TALK: 'x'})
        f.bay_scene = f.bay_houses = None
        for i in (0, 1):
            f.panel[i], f.seen[i][bay_data.ASK], f.seen[i][bay_data.INTRO] = None, 1, 1
        self.assertEqual('ready', f.bay_phase())
        self.put(0, 47, 38)
        self.put(1, 20, 32)
        f.pressed_at = [f.now, f.now]
        f.menus[1] = 1e9
        f.act(0, 'site', GYARADOS)
        self.run_for(2)
        self.assertIsNone(f.panel[0], 'it waits for the friend')
        f.menus[1] = None
        self.run_for(2)
        self.assertEqual([GYARADOS]*2, [p and p[0] for p in f.panel])
        self.assertTogether(GYARADOS)

    def test_whoever_stands_at_the_end_of_the_pier_stays_on_it(self):
        f = self.f
        for row in (39, 40):
            for key in (GYARADOS, bay_data.DOWN, bay_data.PARTING):
                with self.subTest(row=row, key=key):
                    self.put(0, 47, row)
                    f.bring(0, f.bay_cast(key))
                    self.assertLessEqual(dist(f.players[0]['pos'], center(47, row)), 3*24)
                    self.assertEqual(center(47, row)[0], f.players[0]['pos'][0])

    def test_a_friend_at_the_other_end_sees_the_rain_and_the_plank(self):
        f = self.f
        self.forget()
        for key in (bay_data.RAIN, bay_data.BYE):
            f.flags.pop(key, None)
        f.flags[GYARADOS] = 'x'
        f.bay_step, f.bay_since, f.bay_scene = 0, f.now, None
        self.put(0, 47, 38)
        self.put(1, 20, 32)
        met = []
        for _ in range(4000):
            f.pressed_at = [f.now, f.now]
            f.tick(.05)
            for key in {p[0] for p in f.panel if p} | {(f.bay_scene or {}).get('kind')} - {None}:
                if key not in met:
                    met.append(key)
                    if key == bay_data.DOWN:
                        self.assertEqual(list(center(47, 38)), list(f.players[0]['pos']), 'who is there stays there')
                    if key in STANDS:
                        self.run_for(.1)
                        self.assertTogether(key)
                        if f.bay_scene:
                            self.assertEqual([0, 1], sorted(f.bay_scene['seats']))
            for i in (0, 1):
                if f.panel[i]:
                    f.act(i, 'dismiss', f.panel[i][1])
            if bay_data.BYE in f.flags:
                break
        self.assertEqual([bay_data.DOWN, 'rain', bay_data.RAINED, 'plank', bay_data.PARTING, 'part', bay_data.FAREWELL],
                         [k for k in met if k in STANDS])

    @unittest.skipUnless(shutil.which('node'), 'needs node')
    def test_nobody_swims_over_the_planks_of_the_pier(self):
        web = Path(test_bay_story.__file__).parents[1]/'web/bay.js'
        code = '''const {roundPier} = await import(%r)
const out = []
for (const [from, to] of [[[52, 38], [45, 39]], [[45, 39], [52, 38]]]) {
  const px = v => v*24+12, at = {x: px(from[0]), y: px(from[1])}, goal = to.map(px)
  for (let n = 0; n < 900; n++) {
    const [x, y] = roundPier(at, goal), d = Math.hypot(x-at.x, y-at.y), step = Math.min(d, 2)
    if (d > .01) { at.x += (x-at.x)/d*step; at.y += (y-at.y)/d*step }
    out.push([at.x/24, at.y/24])
  }
  out.push(['end', Math.hypot(at.x-goal[0], at.y-goal[1])])
}
console.log(JSON.stringify(out))''' % web.as_uri()
        done = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True, timeout=60)
        self.assertEqual(0, done.returncode, done.stderr[-600:])
        for x, y in json.loads(done.stdout):
            if x == 'end':
                self.assertLess(y, 3)
            else:
                self.assertNotIn((int(x), int(y)), VILLAGE_PIER)

    def test_no_magikarp_leaps_over_dry_sand(self):
        text = (Path(test_bay_story.__file__).parents[1]/'web/bay.js').read_text(encoding='utf-8')
        spots = json.loads(re.search(r'^const CROWD = (.*)$', text, re.M)[1])
        spots.append(json.loads(re.search(r'^const WAIT = (\[.*?\])', text, re.M)[1]))
        self.assertEqual(6, len(spots))
        for x, y in spots:
            for up in (0, 32/24):  # as high as they leap; px() in bay.js adds half a cell
                self.assertIn(MAPS[BAY]['rows'][int(y+.5-up)][int(x+.5)], '~+', (x, y, up))
                self.assertGreaterEqual(y+.5-up, 38.1, 'the beach is painted down to there')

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
