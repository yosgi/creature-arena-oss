import tempfile
import unittest
from collections import Counter
from pathlib import Path
from random import Random
from unittest.mock import patch

from activities.life import HOUR
from battle.encounter import member
from battle.trials import difficulty
from creatures.field_data import CATALOG, FORMS, FORM_STATS, LINES
from field.wild import Field
from rooms import saves
from rooms.room import Room, join, leave
from stories import homeland
from world import places
from world.places import GYM_STAFF, SPOTS, STEPS
from world.regions import (
    GATES, GYM_ROOMS, HOME, LAKE_ISLAND, OUTDOORS, STORM_ZONES, Z, cell, center, clear,
    region_id, route,
)
from world.sky import SKY_SPAN, SKY_START

from real_battle import started
from test_growth import Peer


def game(solo=False):
    return Field([dict(partner=0), dict(partner=1)], solo, seed=1)


class Journey(unittest.TestCase):
    def setUp(self):
        self.f = game()

    def do(self, k, cmd, i=0):
        f = self.f
        p = f.players[i]
        p['region'] = SPOTS[k]['z']
        s = f.nearest(i, k)
        self.assertTrue(s, k)
        p['pos'] = center(s['x'], s['y'])
        f.act(i, 'site', k)
        a = f.view(i)['trip']['point']
        self.assertIn(cmd, [name for name, _ in a['buttons']], a)
        f.act(i, 'resolve', [a['ticket'], cmd])
        self.assertIsNone(f.panel[i])

    def test_points_and_assets(self):
        self.assertEqual(set(CATALOG), set(FORMS))
        for k, s in SPOTS.items():
            # Indoor places (such as the gyms) are reached from the door.
            if s['z'] < OUTDOORS:
                start = HOME
            else:
                exit = GATES[s['z']][0]
                start = center(exit['x'], exit['y']-1)
            if k in ('lake_island', 'suicune'):
                # Suicune and the return point can only be reached after riding Lapras to the
                # island.
                start = center(*LAKE_ISLAND)
            self.assertTrue(start == center(s['x'], s['y'])
                            or route(start, center(s['x'], s['y']), s['z'], True), k)
            for form in [s['form'], s.get('ally')]+s.get('bench', []):
                if form:
                    self.assertIn(form, FORMS)
        # The boss in the tree hollow and the rival duel at the station bench of the old chapter
        # one were removed. Chapter two added a boss, elites and gym rematches; chapter three the
        # stele king, 4 elites, Elderheart and two gyms; chapter four the clock tower, the
        # volunteer battle (a boss), 3 elites and the harbour gym; chapter five number 07, 3
        # elites, Thundrel and the gorge gym. The Weezing of the misty woods and the Skarmory of
        # the north mountain are bosses too.
        for kind, n in [('boss', 15), ('elite', 1), ('legend', 7), ('gym', 9)]:
            self.assertEqual(n, sum(s['kind'] == kind for s in SPOTS.values()))

    def test_story_opponents_ease_after_each_loss(self):
        f = game()
        def health(outcome):
            f.results = [None, None]
            f.begin_trial(0, 'fog_lead', False)
            trial = f.fights[0]
            hp = trial.game.spec['parties'][1][0]['health']
            f.finish_trial(trial, outcome)
            return hp
        full = SPOTS['fog_lead']['power']
        self.assertEqual(full, health('B'))
        self.assertNotIn('容易', f.results[0]['rule'])  # nobody is told to just try again
        self.assertAlmostEqual(full*.88, health('retreat'), 2)  # a retreat does not count
        self.assertAlmostEqual(full*.88, health('B'), 2)
        for _ in range(8):
            low = health('B')
        self.assertAlmostEqual(full*.55, low, 2)  # there is a lower limit
        health('A')
        self.assertEqual(full, health('retreat'))  # a win resets it
        # Legends and the Suicune battle stay as they are.
        self.assertFalse(f.eases(SPOTS['raikou']))
        self.assertFalse(f.eases(SPOTS['lake_first']))

    def test_gym_staff_and_leader_loss(self):
        f = self.f
        guard = GYM_STAFF['gym_staff:fog_gym:0']
        f.players[0].update(region=guard['z'], pos=center(guard['x'], guard['y']+1))
        leader = SPOTS['fog_gym']
        f.walk_to[0] = (center(leader['x'], leader['y']), ('site', 'fog_gym'))
        f.tick(.075)
        self.assertEqual(guard['id'], f.staff_approach[0][0])
        f.tick(.6)
        self.assertIsNone(f.fights[0])
        self.assertEqual(guard['line'], f.view(0)['gymGreeting']['text'])
        f.act(0, 'gymReady', 'another_guard')
        self.assertIsNone(f.fights[0])
        f.act(0, 'gymReady', guard['id'])
        self.assertEqual(guard['id'], f.fights[0].site['id'])
        f.finish(0, 'A')
        f.close_result(0)
        self.assertEqual('胜利', f.seen[0][guard['id']])
        self.assertEqual('胜利', f.seen[1][guard['id']])  # beaten for both
        self.assertIn('好友打赢了', f.notices[1][1])
        self.assertTrue(next(n for n in f.view(0)['gymStaff'] if n['id'] == guard['id'])['cleared'])

        f.ch4['code'][0] = True
        f.request(0, 'fog_gym', False)
        self.assertIsNone(f.fights[0])
        self.assertIn(GYM_STAFF['gym_staff:fog_gym:1']['name'], f.notices[0][1])
        f.begin_trial(0, 'gym_staff:fog_gym:1', False)
        f.finish(0, 'A')
        f.close_result(0)
        f.life.coins[0] = 79
        f.request(0, 'fog_gym', False)
        self.assertTrue(f.view(0)['canRetreat'])  # nothing to see yet
        f.fights[0].game.frames = [None, None]
        self.assertFalse(f.view(0)['canRetreat'])
        f.act(0, 'retreat', None)
        self.assertIsNone(f.fights[0].retreated)
        f.finish(0, 'B')
        self.assertEqual(40, f.life.coins[0])
        self.assertEqual(39, f.view(0)['coinsLost'])
        f.close_result(0)
        self.assertEqual([], f.gym_staff_remaining(0, 'fog_gym'))
        f.request(0, 'fog_gym', False)
        f.finish(0, 'error')
        self.assertEqual(40, f.life.coins[0])

    def test_indoor_gyms_use_two_ordered_checkpoints(self):
        # The rebuilt Tide, Wind and Maple gyms work differently; see test_gyms.py.
        leaders = ('sandstone', 'deepwood', 'fog_gym', 'canyon_gym')
        for key in leaders:
            with self.subTest(gym=key):
                s = SPOTS[key]
                z = s['z']
                layout = GYM_ROOMS[region_id(z)]
                exit = GATES[z][0]
                door = next(g for g in GATES[exit['to']] if g['to'] == z)
                self.assertEqual((5, layout['entry']), door['landing'])
                self.assertFalse(any(s['id'] == key for s in self.f.spots_for(0, exit['to'])))
                start = center(*door['landing'])
                stage = center(s['x'], s['y'])
                cells = [cell(pos) for pos in reversed(route(start, stage, z, travel=True))]
                first, second = layout['checkpoints']
                self.assertLess(cells.index(first), cells.index(second))
                for n, checkpoint in enumerate((first, second)):
                    guard = GYM_STAFF[f'gym_staff:{key}:{n}']
                    self.assertTrue(clear(center(guard['x'], guard['y']), z))
                    self.assertFalse(route(start, stage, z, travel=True, blocked={checkpoint}))
        self.assertEqual(SPOTS['wind']['z'], SPOTS['wind_rematch']['z'])

    def test_staff_victories_survive_leader_defeat_and_save_restore(self):
        from test_saves import room, restored
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            f.ch4['code'][0] = True
            for key in ('gym_staff:fog_gym:0', 'gym_staff:fog_gym:1'):
                f.begin_trial(0, key, False)
                f.finish(0, 'A')
                f.close_result(0)
            f.request(0, 'fog_gym', False)
            f.finish(0, 'B')
            r.save()
            after = restored(r.path).game.field
            self.assertEqual([], after.gym_staff_remaining(0, 'fog_gym'))
            self.assertEqual([], after.gym_staff_remaining(1, 'fog_gym'))
            after.request(0, 'fog_gym', False)
            self.assertIsNotNone(after.fights[0])
            after.finish(0, 'error')

    def test_difficulty_uses_active_team_and_matchup(self):
        f = self.f
        f.books[0] = [member('squirtle', 1, 0), member('bulbasaur', 10, 0),
                      member('pikachu', 10, 0)]
        f.party[0] = [0]
        self.assertEqual('medium', difficulty(f, 0, 'wartortle', 6))
        self.assertEqual('strong', difficulty(f, 0, 'blastoise', 12))
        f.party[0] = [0, 1, 2]
        self.assertEqual('weak', difficulty(f, 0, 'blastoise', 12))

    def test_nothing_strong_is_called_weak(self):
        """Suicune, and a wild one of level 17 against a team of level 8."""
        f = self.f

        def label(level, form, at, site=None, coop=False):
            for i in (0, 1):
                f.books[i] = [member(k, level, 0) for k in ('squirtle', 'mareep', 'geodude')]
                f.party[i] = [0, 1, 2]
            return difficulty(f, 0, form, at, site=site, coop=coop)
        self.assertEqual('weak', label(8, 'growlithe', 9))
        self.assertNotEqual('weak', label(8, 'growlithe', 17))
        for coop in (False, True):
            lake, road = SPOTS['lake_first'], SPOTS['road']
            self.assertEqual(['strong', 'strong', 'medium'],
                             [label(lake['level']+d, 'suicune', lake['level'], lake, coop) for d in (-2, 1, 4)])
            self.assertNotEqual('weak', label(road['level']-1, road['form'], road['level'], road, coop))

    def test_both_trainers_read_one_word(self):
        """1P saw "medium" and 2P "weak" for the same man, and he beat two partners below his level."""
        f, site = self.f, SPOTS['bay_west']
        f.books = [[member('bulbasaur', 6, 0)], [member('squirtle', 14, 0), member('geodude', 14, 0)]]
        f.party = [[0], [0, 1]]
        for i in (0, 1):
            f.players[i].update(region=site['z'], pos=center(site['x'], site['y']))

        def grade(i):
            return next(s for s in f.trip_view(i)['spots'] if s['id'] == 'bay_west')['grade']
        words = [difficulty(f, i, site['form'], site['level'], site=site, coop=True) for i in (0, 1)]
        self.assertEqual(words[0], words[1])
        self.assertEqual(words, [grade(0), grade(1)])
        f.books[0] = [member('squirtle', 8, 0), member('geodude', 8, 0)]
        f.party[0] = [0, 1]
        self.assertNotEqual('weak', difficulty(f, 0, site['form'], site['level'], site=site))

    def test_the_label_of_a_gym_follows_the_levels(self):
        """Measured: two levels below her nearly every battle was lost, whatever the types say."""
        f, gym = self.f, SPOTS['tide']

        def label(team, level, coop=False, count=3):
            for i in (0, 1):
                f.books[i] = [member(form, level, 0) for form in team]
                f.party[i] = list(range(count))
            return difficulty(f, 0, gym['form'], gym['level'], site=gym, coop=coop)
        for team in (('mareep', 'marill', 'meowth'), ('charmander', 'sentret', 'psyduck')):
            for coop in (False, True):
                self.assertEqual(['strong', 'medium', 'weak'],
                                 [label(team, gym['level']+d, coop) for d in (-2, 0, 5)], (team, coop))
            self.assertEqual('strong', label(team, gym['level'], count=1))

    def test_bay_opens_the_tide_road_once(self):
        f = self.f
        for k in STEPS['bay']:
            f.flags[k] = '已救出'
        self.do('bay', 'fight')
        self.assertNotIn('terrain', f.fights[0].game.spec)
        f.finish(0, 'A')
        self.assertIn('bay', f.flags)
        self.assertIn(0, f.view(1)['trip']['roads'])
        # Gyarados stays to guard the village and cannot be caught.
        self.assertFalse(f.bay_visible('bay_west'))
        self.assertEqual(len(f.books[0]), 1)
        f.act(0, 'ok', None)
        f.players[0].update(region=11, pos=center(32, 24))
        f.act(0, 'shortcut', 0)
        self.assertEqual(f.players[0]['region'], 7)
        f.act(0, 'shortcut', 0)
        self.assertEqual(f.players[0]['region'], 11)

    def test_real_approach_and_weather(self):
        f = self.f
        f.flags['gym_open:tide'] = 'x'
        f.players[0].update(region=SPOTS['tide']['z'], pos=center(11, 20))
        f.act(0, 'site', 'tide')
        for _ in range(200):
            f.tick(.075)
            if f.panel[0]:
                break
        self.assertEqual(f.actions(0)['id'], 'tide')
        # The weather changes every 5 to 10 minutes of real time (SKY_SPAN).
        for seconds, sky in [(1640, '小雨'), (2540, '雷雨'), (640, '薄雾'), (0, '晴')]:
            f.life.offset = SKY_START+seconds-f.now
            f.tick_trip()
            self.assertEqual(f.sky, sky)

    def test_solutions(self):
        f = self.f
        for key in ('flute', 'road'):
            self.do(key, 'help')
        self.assertTrue(f.open_track('road'))
        # Both choices in the red rock valley open the old road; see test_valley_story.py for the
        # way there.
        for end in ('散去幻境', '保留幻境'):
            f.flags['village'] = end
            self.assertTrue(f.open_track('village'))

    def test_boss_retains_form_when_level_is_below_gate(self):
        f = self.f
        f.add_mon(0, dict(member('magikarp', 12, 0), form='gyarados'), source='gift')
        self.assertEqual(f.books[0][-1]['form'], 'gyarados')
        mon = f.grow(0, len(f.books[0])-1, dict(key='pichu', rank=0, level=2))
        self.assertEqual(mon['form'], 'gyarados')

    def test_ambush(self):
        f = self.f
        self.do('nest', 'help')
        self.assertTrue(f.nearest(0, 'nest'))
        m = next(m for m in f.local[4].values() if m['key'] == 'weedle')
        m['next'] = 0
        x, y = m['pos']
        f.wander(m, {'pos': [x+43, y]}, 0)
        self.assertGreater(m['velocity'][0], 0)
        f.now += 15
        self.assertIsNone(f.nearest(0, 'nest'))

    def test_bench_rewards(self):
        f = self.f
        f.add_mon(0, member('pichu', 5, 9))
        f.add_mon(0, member('pichu', 5, 9))
        f.begin_trial(0, 'tide', False)
        f.fights[0].used[0].add(1)
        f.finish(0, 'A')
        rows = f.results[0]['teammates']
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]['old'], 'pichu')
        self.assertEqual(rows[0]['form'], 'pikachu')
        self.assertGreater(rows[0]['gained'], 0)
        # Number 2 is in the team but did not fight and gets the team share. The older `teammates`
        # list still only names those who fought.
        bench = f.books[0][2]
        self.assertGreater(bench['xp'], member('pichu', 5, 9)['xp'])
        row = next(r for r in f.results[0]['growth'] if r['slot'] == 2)
        self.assertFalse(row['fought'])
        self.assertEqual(row['gained'], bench['xp']-125)

    def test_team(self):
        f = self.f
        for n in range(1, 8):
            f.add_mon(0, member('pichu', n, 9))
        self.assertEqual(f.party[0], list(range(6)))
        f.act(0, 'team', ['in', 7])
        f.act(0, 'lead', 7)
        self.assertEqual(f.players[0]['slot'], 0)
        for v in (['box', 0], ['in', 7], ['up', 7], ['lead', 7]):
            f.act(0, 'team', v)
        self.assertEqual(f.players[0]['lead'], 'pichu')
        self.assertEqual(f.party[0][0], 7)
        f.act(0, 'team', ['auto'])
        self.assertEqual(f.party[0], [7, 6, 5, 4, 3, 2])
        for v in (True, None, ['in', False], ['box', -1], ['up', 5555], ['in', {}], ['lead', 7, 1]):
            f.act(0, 'team', v)
        self.assertEqual(len(f.books[0]), 8)
        self.assertEqual(f.party[1], [0])

    def test_moving_up_and_down_never_duplicates(self):
        """"Move up" once wrote the same partner into two places. Moving up or down only swaps two
        neighbours.
        """
        f = self.f
        for n in range(1, 6):
            f.add_mon(0, member('pichu', n, 9))
        self.assertEqual(f.party[0], [0, 1, 2, 3, 4, 5])
        f.act(0, 'team', ['up', 3])
        self.assertEqual(f.party[0], [0, 1, 3, 2, 4, 5])
        f.act(0, 'team', ['down', 3])
        self.assertEqual(f.party[0], [0, 1, 2, 3, 4, 5])
        f.act(0, 'team', ['up', 1])
        self.assertEqual(f.party[0], [1, 0, 2, 3, 4, 5])
        self.assertEqual(f.players[0]['slot'], 1)
        f.act(0, 'team', ['down', 5])
        f.act(0, 'team', ['up', 1])
        self.assertEqual(f.party[0], [1, 0, 2, 3, 4, 5])
        for _ in range(10):
            f.act(0, 'team', ['up', 5])
        self.assertEqual(f.party[0], [5, 1, 0, 2, 3, 4])
        self.assertEqual(sorted(f.party[0]), list(range(6)))

    def test_load_repairs_a_party_with_duplicates(self):
        f = self.f
        for n in range(1, 4):
            f.add_mon(0, member('pichu', n, 9))
        f.party[0] = [2, 2, 1, 99, 'x', 1, 0]
        f.party[1] = []
        f.clean_party()
        self.assertEqual(f.party[0], [2, 1, 0])
        self.assertEqual(f.party[1], [0])

    def test_legends(self):
        f = self.f
        self.do('spring', 'help')
        f.life.offset = SKY_START+1640-f.now  # in the rain
        f.tick_trip()
        self.do('suicune', 'fight')
        f.finish(0, 'A')
        f.act(0, 'ok', None)
        self.do('suicune', 'befriend')
        self.assertEqual(f.books[0][-1]['key'], 'suicune')
        f.life.offset = SKY_START+2540-f.now  # in the thunderstorm
        f.storm_rng.random = lambda: 0  # Raikou always comes in this thunderstorm
        f.tick_trip()
        self.do('raikou', 'fight')
        f.finish(0, 'retreat')

    def test_every_other_rain_is_a_shower(self):
        """After light rain the next one skips a turn, and the one after it is a shower; other
        weather stays. Rain is less than a fifth in all.
        """
        from world.sky import RAIN_TURN, SKY, SKY_SPAN, SKY_START, weather_at
        f = self.f
        skies = []
        for cycle in range(4):
            for k in range(len(SKY)):
                f.now = SKY_START-f.life.offset+cycle*sum(SKY_SPAN)+sum(SKY_SPAN[:k])+1
                f.start_weather()
                skies.append(f.sky)
                self.assertEqual(f.sky, f.sky_at(f.now))
        self.assertEqual([turn if s == '小雨' else s for turn in RAIN_TURN for s in SKY], skies)
        whole = [weather_at(t)[2] for t in range(0, 4*sum(SKY_SPAN), 10)]
        self.assertLess(sum(s in ('小雨', '阵雨', '雷雨') for s in whole)/len(whole), .17)

    def test_raikou_comes_with_one_storm_in_five(self):
        """Raikou only comes in a thunderstorm, 20% each. One storm is decided once, also when
        loading computes the weather again.
        """
        f = self.f
        here = lambda: [z for z in STORM_ZONES if any(s['id'] == 'raikou' for s in f.locations(z))]
        came = 0
        for n in range(2000):
            for k in range(6):
                f.now = n*sum(SKY_SPAN)+sum(SKY_SPAN[:k])+SKY_START-f.life.offset+1
                f.start_weather()
                found = here()
                if f.sky != '雷雨':
                    self.assertEqual([], found)
                else:
                    came += len(found)
                    f.sky_step = -1
                    f.start_weather()
                    self.assertEqual(found, here())
        self.assertTrue(330 <= came <= 470, came)

    def test_entei_waits_for_the_village_and_one_clear_spell_in_five(self):
        """Entei only comes by day in clear weather after the village of Ninetales is settled, 20%
        for each clear spell. One spell is decided once, also after loading.
        """
        f = self.f
        z = Z('red_rock_valley')
        here = lambda: any(s['id'] == 'entei' for s in f.locations(z))
        def sky(n, k):
            f.now = n*sum(SKY_SPAN)+sum(SKY_SPAN[:k])+SKY_START-f.life.offset+1
            end = f.now+SKY_SPAN[k]-2
            while f.life.night(f.now) and f.now < end:
                f.now += 20
            f.now = min(f.now, end)
            f.start_weather()
            return not f.life.night(f.now)
        f.storm_rng.random = lambda: 0
        sky(0, 0)
        self.assertEqual('晴', f.sky)
        self.assertFalse(here())
        self.assertNotIn('sun-roll', f.flags)
        f.flags['village'] = '散去幻境'
        sky(1, 0)
        self.assertTrue(here())
        while not f.life.night(f.now):
            f.now += 20
        self.assertFalse(here())
        sky(1, 1)
        self.assertFalse(here())
        f.storm_rng = Random(7)
        came = days = 0
        for n in range(2, 1002):
            for k in (0, 2, 4):
                if not sky(n, k):  # a night is longer than a clear spell
                    continue
                days += 1
                self.assertEqual('晴', f.sky)
                found = here()
                came += found
                f.sky_step = -1
                f.start_weather()
                self.assertEqual(found, here())
        self.assertGreater(days, 1800)
        self.assertTrue(.17*days <= came <= .23*days, (came, days))

    def test_entei_keeps_away_from_the_village(self):
        a, b = SPOTS['entei'], SPOTS['village']
        self.assertGreater(abs(a['x']-b['x'])+abs(a['y']-b['y']), 20)

    def test_independent_invites(self):
        f = self.f
        self.do('tide', 'coop', 1)
        t = f.invite['ticket']
        for i, v in [(0, [t+1, True]), (1, [t, True]), (0, [t, 'yes'])]:
            f.act(i, 'reply', v)
            self.assertFalse(any(f.fights))
        f.act(0, 'reply', [t, True])
        self.assertIs(f.fights[0], f.fights[1])
        f.finish(1, 'A')
        for i in (0, 1):
            self.assertEqual(f.results[i]['coins'], 18)
            f.act(i, 'ok', None)
            self.assertEqual(f.view(i)['trip']['badges'], ['浪花徽章'])
        # Alone, with the friend out of reach; together only the shared battle is offered.
        f.players[1].update(region=Z('tide_town'), pos=center(20, 20))
        self.do('tide_rematch', 'fight')
        f.finish(0, 'A')
        self.assertEqual(f.results[0]['coins'], 40)
        self.assertIsNone(f.results[0]['badge'])

    def test_invite_reaches_a_partner_who_is_talking(self):
        """The companion talks to the same leader: an invitation closes that talk. During another
        talk there is only a note and the talk goes on.
        """
        f = self.f
        f.panel[0] = ('tide', 901)
        self.do('tide', 'coop', 1)
        self.assertIsNone(f.panel[0])
        f.act(1, 'reply', [f.invite['ticket'], False])
        f.panel[0] = ('road', 902)
        self.do('tide', 'coop', 1)
        self.assertEqual(('road', 902), f.panel[0])
        self.assertIn('同伴邀请你', f.notices[0][1])

    def test_both_asking_for_the_same_fight_starts_it(self):
        f = self.f
        self.do('tide', 'coop', 1)
        f.request(1, 'tide', True)
        self.assertFalse(any(f.fights), '自己再点一次不算接受')
        f.request(0, 'tide', True)
        self.assertIsNotNone(f.fights[0])
        self.assertIs(f.fights[0], f.fights[1])
        self.assertIsNone(f.invite)

    def test_solo_and_ai(self):
        f = game(True)
        f.now = f.next_ai
        f.tick_trip()
        self.assertEqual(len(f.books[1]), 2)
        f.act(0, 'duel', None)
        self.assertTrue(f.fights[0].game.spec['solo'])
        f.finish(0, 'B')
        self.assertIsNone(f.results[1])
        self.assertEqual(f.stats[1]['wins'], 1)
        self.assertEqual(f.stats[0]['losses'], 1)

    def test_duel_invite_cooldown(self):
        # For 30 seconds after a refusal or expiry no new invitation is possible. The server
        # checks it (the client's key follows duelWait).
        f = game()
        f.now = 60
        f.act(0, 'duel', None)
        ticket = f.invite['ticket']
        f.act(1, 'reply', [ticket, False])
        self.assertIsNone(f.invite)
        f.act(0, 'duel', None)
        self.assertIsNone(f.invite)
        self.assertGreater(f.view(0)['trip']['duelWait'], 25)
        f.act(1, 'duel', None)
        self.assertIsNone(f.invite)
        f.now += 31
        self.assertEqual(f.view(0)['trip']['duelWait'], 0)
        f.act(0, 'duel', None)
        self.assertIsNotNone(f.invite)
        # the same after it expired
        f.now = f.invite['until']+0.1
        f.tick_trip()
        self.assertIsNone(f.invite)
        f.act(1, 'duel', None)
        self.assertIsNone(f.invite)
        f.now += 31
        f.act(1, 'duel', None)
        self.assertIsNotNone(f.invite)

    def test_checkpoint(self):
        with tempfile.TemporaryDirectory() as folder:
            r = Room()
            r.path = Path(folder)/'save.gz'
            r.tokens = ['Alice', 'Bob']
            g = r.game
            for i in (0, 1):
                g.act(i, dict(rev=g.revision, action='ok', value=dict(name='小'+str(i), look=i)))
            for i in (0, 1):
                g.choose(i, [i])
            self.f = f = g.field
            for i in (0, 1):
                f.act(i, 'dismiss', None)
            self.do('flute', 'help')
            self.do('tide', 'fight')
            f.finish(0, 'A')
            f.life.bags[0]['balls'] = 3
            f.add_mon(1, member('pichu', 5, 7))
            f.life.found.add(2)
            r.save()
            restored = Room()
            restored.path = r.path
            self.assertFalse(saves.restore(restored, 'fake'))
            self.assertTrue(saves.restore(restored, 'Bob'))
            restored.save()
            self.assertTrue(saves.restore(restored, 'Alice'))
            ff = restored.game.field
            self.assertEqual(ff.flags, f.flags)
            self.assertEqual(ff.books, f.books)
            self.assertEqual(ff.party, f.party)
            self.assertEqual(ff.life.bags, f.life.bags)
            self.assertEqual(ff.life.found, {2})
            self.assertEqual(ff.trip_view(0)['badges'], ['浪花徽章'])
            self.assertEqual(ff.players[0]['pos'], f.players[0]['pos'])
            ff.tick(.075)
            self.assertEqual(restored.game.view(0)['scene']['kind'], 'field')

    def test_old_berry_save_migrates(self):
        # A save from before the berries were removed: wild partners have fed/bonus and no down,
        # and the bags hold special/autoSweet.
        with tempfile.TemporaryDirectory() as folder:
            r = Room()
            r.path = Path(folder)/'save.gz'
            r.tokens = ['Alice', 'Bob']
            g = r.game
            for i in (0, 1):
                g.act(i, dict(rev=g.revision, action='ok', value=dict(name='小'+str(i), look=i)))
            for i in (0, 1):
                g.choose(i, [i])
            f = g.field
            for m in f.wild.values():
                del m['down'], m['down_by']
                m.update(fed=0, bonus=0)
            for bag in f.life.bags:
                bag.update(special=2, autoSweet=True)
            r.save()
            restored = Room()
            restored.path = r.path
            self.assertTrue(saves.restore(restored, 'Alice'))
            ff = restored.game.field
            self.assertTrue(all(m['down'] == 0 and 'fed' not in m for m in ff.wild.values()))
            self.assertNotIn('special', ff.life.bags[0])
            for i in (0, 1):
                ff.players[i]['moving'] = True
            for _ in range(5):
                ff.tick(.075)
            restored.game.view(0)


class JustTalking(unittest.TestCase):
    """People who only talk and have no partner: the talk opens and has no battle button. With
    several partners in the team this used to freeze the picture.
    """

    def test_road_trainers_only_talk(self):
        for team in (1, 3):
            for key in homeland.ROAD_TRAINERS:
                f = game(solo=True)
                while len(f.books[0]) < team:
                    f.books[0].append(dict(f.books[0][0]))
                f.party[0] = list(range(team))
                s = SPOTS[key]
                f.players[0].update(region=s['z'], pos=center(s['x'], s['y']))
                f.panel[0] = (key, 1)
                point = f.actions(0)
                self.assertEqual([], point['buttons'])
                self.assertIn(places.DETAIL[key], point['text'])
                f.resolve(0, [1, 'fight'])
                self.assertIsNone(f.fights[0])
                f.view(0)


class Godot(unittest.IsolatedAsyncioTestCase):
    async def test_real_wild_battle_applies_health_step(self):
        import math
        from creatures.growth import stat_multiplier
        f = game()
        f.add_mon(0, member('pichu', 3, 9))
        f.add_mon(0, member('sentret', 3, 9))
        m = f.spawn(9, center(32, 24), 'squirtle')
        m['level'] = 4
        for count, health in [(1, .55), (2, .90), (3, 1.0)]:
            f.party[0] = list(range(count))
            f.start(0, m)
            fight = f.fights[0]
            try:
                f.act(0, 'load', None)
                await started(self, f, 0, fight.game)
                frame = fight.game.frame(0)
                foe = frame['state']['units']['opponent_0']
                expected = math.floor(FORM_STATS['squirtle'][0]*stat_multiplier(4)*health+.5)
                self.assertEqual(expected, foe['max_hp'])
                self.assertEqual(expected, foe['hp'])
            finally:
                proc = fight.game.process
                f.finish(0, 'retreat')
                if proc:
                    await proc.wait()

    async def test_referee(self):
        for key, team, solo in [('duel', True, False), ('bay', True, False), ('wind', False, False),
                                ('tide', True, True)]:
            f = game(solo)
            for i in range(2):
                for form in ['pichu', 'eevee', 'gastly', 'dratini', 'zubat']:
                    f.add_mon(i, dict(member(form, 10, 9), form=LINES[form][-1]))
            f.begin_trial(0, key, team)
            t = f.fights[0]
            m = t.game
            proc = None
            try:
                for i in t.seats:
                    f.act(i, 'load', None)
                await started(self, f, 0, m)
                frame = m.frame(0)
                self.assertEqual(frame['side'], 'a1' if t.coop else 'player')
                uid = frame['side']+'_1'
                self.assertEqual(frame['state']['units'][uid]['evolution_stage'], 3)
                m.meta.update(count=0, mounted=[True, True])
                proc = m.process
                for _ in range(25):
                    await f.advance(0)
                f.act(0, 'card', dict(card_id=frame['side']+'_swap', target=dict(unit_id=uid)))
                await f.advance(0)
                for _ in range(20):
                    await f.advance(0)
                self.assertEqual(m.frame(0)['state']['active'][frame['side']], uid)
                self.assertIn(1, t.used[0])
                if t.coop:
                    f.set_presence([False, True])
                    self.assertTrue(m.assist[1])
                    await f.advance(0)
                f.act(0, 'retreat', None)
                if t.locked_gym:
                    self.assertIsNone(t.retreated)
                    f.finish(0, 'error')
                else:
                    await f.advance(0)
                self.assertFalse(any(f.fights))
            finally:
                m.close()
                if proc:
                    await proc.wait()


class SessionTests(unittest.IsolatedAsyncioTestCase):
    async def test_cold_restart_and_disconnect(self):
        with tempfile.TemporaryDirectory() as folder, patch.dict(
                'os.environ', PROLOGUE_DATA=folder):
            app = dict(rooms={}, creates=Counter(), direct=None)
            host, peer = Peer(), Peer()
            first = await join(app, host, dict(code=''), 'one')
            code = host.data['code']
            second = await join(app, peer, dict(code=code), 'two')
            g = first.room.game
            for i in range(2):
                g.act(i, dict(rev=g.revision, action='ok', value=dict(name='小'+str(i), look=i)))
            for i in range(2):
                g.choose(i, [i])
            f = g.field
            f.life.coins[0] = 128
            f.flags['bay'] = '已放行'
            f.add_mon(1, member('pichu', 5, 6))
            f.begin_trial(1, 'wind', True)
            self.assertEqual(first.room.count_matches(), 1)
            self.assertEqual(first.room.match(1)[1], 0)
            self.assertEqual(first.room.match(0)[1], 1)
            leave(first)
            self.assertTrue(second.room.running())
            self.assertTrue(f.fights[1].game.assist[1])
            rejoined = await join(app, Peer(), host.data, 'one')
            self.assertFalse(f.fights[1].game.assist[1])
            leave(rejoined)
            leave(second)
            app['rooms'].clear()
            self.assertIsNone(await join(app, Peer(), dict(code=code, key='not-a-seat'), 'random'))
            q = await join(app, Peer(), peer.data, 'two')
            self.assertEqual(q.index, 1)
            self.assertTrue(q.room.running())
            self.assertFalse(any(q.room.game.field.fights))
            self.assertEqual(len(q.room.game.field.books[1]), 2)
            p = await join(app, Peer(), host.data, 'one')
            self.assertEqual(p.index, 0)
            self.assertEqual(p.room.game.field.life.coins[0], 128)
            self.assertIn('bay', p.room.game.field.flags)
            self.assertTrue(p.room.game.field.open_track('bay'))
            p.room.game.field.begin_trial(0, 'duel', True)
            leave(q)
            self.assertFalse(p.room.running())
            leave(p)

    async def test_actual_results(self):
        for key, team in [('duel', True), ('bay', False), ('tide', True)]:
            f = game(False)
            f.books[0][0] = dict(member('charmander', 10, 9), form='charizard')
            f.add_mon(0, dict(member('pichu', 10, 9), form='raichu'))
            f.begin_trial(0, key, team)
            t = f.fights[0]
            m = t.game
            proc = None
            try:
                m.meta.update(loaded=[True, True], mounted=[True, True], count=0)
                m.assist = [True, True]
                proc = await started(self, f, 0, m)
                for _ in range(3100):
                    await f.advance(0)
                    if not f.fights[0]:
                        break
                self.assertIsNotNone(f.results[0], key)
                self.assertIn(f.results[0]['result'], ['victory', 'loss', 'draw'])
                if key == 'duel':
                    self.assertEqual(f.stats[1]['losses'], f.stats[0]['wins'])
                    self.assertEqual(f.stats[0]['duels'], 1)
                if key == 'tide':
                    self.assertEqual(f.results[0]['result'], f.results[1]['result'])
                if key == 'bay' and f.results[0]['result'] == 'victory':
                    self.assertTrue(m.phase)
            finally:
                m.close()
                if proc:
                    await proc.wait()
