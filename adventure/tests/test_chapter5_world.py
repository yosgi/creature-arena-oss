"""The world of chapter five: three zones east of the wasteland by the railway (plus the storm
trestle to the clock district), the gorge gym, lines A and B kept apart per trainer, the third
rival battle (the rival3 mark), number 07 (by winning or by pulling the switch), the incident
at the base and Xiaoman's egg, the thunderstorm in which Thundrel appears, saves and broken
data, entry points that never raise, and texts that do not mention Shirakawa, ten years, or how
the experiment went wrong.
"""
import gzip
import json
import shutil
import subprocess
import tempfile
import unittest
from collections import deque
from pathlib import Path
from unittest.mock import patch

from activities.skills import BY_ZONE
from battle.trials import Trial
from creatures.field_data import CHAPTER5_ORIGINAL
from field import trails
from field.catalog import WORLD
from rooms import saves
from rooms.room import Room
from stories import chapter5, elites
from stories.chapter5 import A_CLUES, BOSS, B_CLUES, CLUES, GOALS, GYM, LEGEND, STORY, fresh_state
from world import places
from world.regions import (
    FURNITURE, GATES, MAPS, NAMES, OUTDOORS, REGION_INDEX, ROOMS, ROOM_TABLE, SITES, Z, ZONES,
    center, clear, route, zone_grid,
)

from test_chapter1_world import (
    Helpers, cleared_gym_staff, field, setUpModule, tearDownModule, worst,
)

ROOT = Path(__file__).resolve().parents[2]
ZONE_IDS = ('thunder_gorge', 'cliff_wind', 'lab_yard')
GORGE, CLIFF, LAB = (Z(z) for z in ZONE_IDS)
NEW = (GORGE, CLIFF, LAB)
ROOM_IDS = ('room.gorge_gym', 'room.lab_main', 'room.lab_archive')
CH5_KEYS = {k for k, s in places.SPOTS.items()
            if (s['z'] if s['z'] < OUTDOORS else ROOMS[s['z'] - OUTDOORS][0]) in NEW}
# Chapter five may say "experiment" and "missing", but not the name Shirakawa or ten years, nor
# how the experiment went wrong.
FORBIDDEN = ('白川', '十年', '失控', '事故', '爆炸', '暴走', '出了事', '出事故', '实验失败', '实验出错',
             '变异', '改造', '注射', '惨剧')


def win(f, i, *keys):
    for k in keys:
        f.seen[i][k] = '胜利'


def collect(f, i, clues):
    for k in clues:
        f.ch5_take(i, k)


class Layout(unittest.TestCase):
    def test_ids_shape_and_rooms(self):
        self.assertEqual(['雷鸣峡谷', '断崖风道', '废弃研究所外院'], [NAMES[z] for z in NEW])
        for z in NEW:
            self.assertEqual(5, ZONES[z]['chapter'])
            rows = MAPS[z]['rows']
            self.assertEqual((64, 48), (len(rows[0]), len(rows)))
            self.assertGreaterEqual(sum(g['kind'] == 'gate' for g in GATES[z]), 2, NAMES[z])
            self.assertTrue(SITES[z])
            # Raikou (attribute storm) does not visit these three zones: the thunderstorm in the
            # gorge belongs to Thundrel.
            self.assertFalse(ZONES[z].get('storm'))
        for rid, home in zip(ROOM_IDS, (GORGE, LAB, LAB)):
            self.assertIn(rid, WORLD['regionIds'])
            self.assertEqual(home, ROOMS[Z(rid) - OUTDOORS][0])
        grids = [zone_grid(z) for z in range(OUTDOORS)]
        self.assertEqual(len(grids), len(set(grids)))
        self.assertEqual([(4, -1), (5, -1), (5, -2)], [zone_grid(z) for z in NEW])

    def test_planned_connections(self):
        links = {(NAMES[a], NAMES[g['to']], g['name']) for a in range(OUTDOORS) for g in GATES[a] if g['kind'] == 'gate'}
        for row in [('铁道旁荒地', '雷鸣峡谷', '荒地东坡'), ('雷鸣峡谷', '断崖风道', '断崖铁索桥'),
                    ('废弃研究所外院', '断崖风道', '研究所坡道'), ('废弃研究所外院', '雷鸣峡谷', '旧电缆沟')]:
            self.assertIn(row, links)
            self.assertIn((row[1], row[0], row[2]), links)
        east = lambda a, b: zone_grid(a)[0] > zone_grid(b)[0]
        north = lambda a, b: zone_grid(a)[1] < zone_grid(b)[1]
        self.assertTrue(east(GORGE, Z('railside_waste')))
        self.assertTrue(east(CLIFF, GORGE))
        self.assertTrue(north(LAB, CLIFF))

    def test_storm_pier_to_the_clock_district(self):
        """The storm trestle from the south exit (32,41) of the cliff wind road leads to the north
        exit (32,5) of the clock district, which lies directly south of it.
        """
        clock = Z('clock_district')
        south = [g for g in GATES[CLIFF] if g['to'] == clock]
        self.assertEqual(['雷雨栈桥'], [g['name'] for g in south])
        self.assertEqual((32, 41), (south[0]['x'], south[0]['y']))
        north = [g for g in GATES[clock] if g['to'] == CLIFF]
        self.assertEqual(['雷雨栈桥'], [g['name'] for g in north])
        self.assertEqual((32, 5), (north[0]['x'], north[0]['y']))
        self.assertEqual(zone_grid(CLIFF)[0], zone_grid(clock)[0])
        self.assertEqual(zone_grid(CLIFF)[1] + 1, zone_grid(clock)[1])
        self.assertFalse([g for g in GATES[GORGE] if g['to'] == clock])
        first = GATES[CLIFF][0]
        self.assertTrue(route(center(first['x'], first['y']), center(32, 41), CLIFF, travel=True, blocked=worst(CLIFF)))

    def test_cliff_south_edge_is_kept_free(self):
        """The middle third of the south side of the cliff wind road, where the trestle joins, has
        no buildings, doors or water, and no other exit.
        """
        rows = MAPS[CLIFF]['rows']
        for y in range(38, 48):
            for x in range(21, 43):
                self.assertNotIn(rows[y][x], '~+', (x, y))
        self.assertFalse([r for r in ROOMS if r[0] == CLIFF])
        self.assertFalse(ZONES[CLIFF].get('landmarks'))
        for g in GATES[CLIFF]:
            if g['to'] != REGION_INDEX.get('clock_district'):
                self.assertFalse(g['y'] >= 38 and 21 <= g['x'] <= 42, g['name'])

    def test_looks_from_the_server(self):
        music = [WORLD['looks'][z]['music'] for z in NEW]
        self.assertEqual([dict(family='mountain', variant='thunder'), dict(family='mountain', variant='gale'),
                          dict(family='cave', variant='industrial')], music)
        audio = (Path(__file__).parents[1] / 'web/audio/scenes.js').read_text()
        places = (Path(__file__).parents[1] / 'web/places.js').read_text()
        life = (Path(__file__).parents[1] / 'web/life.js').read_text()
        # All are variants of existing families (VARIANTS in audio.js), not a new music engine.
        for v in ('thunder:', 'gale:', 'industrial:'):
            self.assertIn(v, audio)
        for rid in ROOM_IDS:
            self.assertIn(rid, places)
            self.assertIn(rid, life)

    def test_story_music_variants(self):
        """After the incident the area of the laboratory sounds bare and industrial (`bare` of
        cave), and a thunderstorm in the gorge adds drums (`thunderstorm` of mountain). The
        client picks the variant in audio.chapterMusic from trip.chapter5 and the weather.
        """
        web = Path(__file__).parents[1] / 'web'
        audio, game = ''.join((web / 'audio' / f).read_text() for f in ('scenes.js', 'composer.js')), (web / 'game/sound.js').read_text()
        for v in ('thunderstorm:', 'bare:', "case 'storm':"):
            self.assertIn(v, audio)
        self.assertIn('export function chapterMusic', audio)
        self.assertIn('chapterMusic(zoneMusic[region], regionIds[region], s.trip?.chapter5, sky)', game)
        self.assertIn('incident', json.dumps(field().ch5_view(0)['chapter5']))
        node = shutil.which('node')
        if not node:
            return
        script = ("import(process.argv[1]).then(m => console.log(JSON.stringify(['lab_yard', 'room.lab_main', "
                  "'room.lab_archive', 'thunder_gorge', 'room.gorge_gym'].map(id => [m.chapterMusic(undefined, id, "
                  "{incident: true}, '晴'), m.chapterMusic(undefined, id, {incident: false}, '雷雨')]))))")
        out = json.loads(subprocess.run([node, '-e', script, (web / 'audio.js').as_uri()], capture_output=True,
                                        text=True, check=True).stdout)
        bare, storm = dict(family='cave', variant='bare'), dict(family='mountain', variant='thunderstorm')
        self.assertEqual([[bare, None], [bare, None], [bare, None], [None, storm], [None, None]], out)


class Routes(unittest.TestCase):
    """The three new zones can be reached from Tide town without chapters one and three, even with
    every obstacle in place.
    """

    def test_reachable_from_home(self):
        start = Z('tide_town')
        seen, todo = {start}, deque([start])
        while todo:
            z = todo.popleft()
            for g in GATES[z]:
                to = g['to']
                if to < OUTDOORS and to not in seen and ZONES[to].get('chapter') in (None, 2, 5):
                    seen.add(to)
                    todo.append(to)
        self.assertTrue(set(NEW) <= seen)
        for z in NEW:
            ins = [a for a in range(OUTDOORS) for g in GATES[a] if g['to'] == z]
            self.assertGreaterEqual(len(ins), 2, NAMES[z])

    def test_every_gate_and_spot_walkable_with_all_obstacles(self):
        for z in NEW + (Z('railside_waste'),):
            for g in GATES[z]:
                if g['to'] >= OUTDOORS:
                    continue
                self.assertTrue(clear(center(*g['landing']), g['to']))
            first = GATES[z][0]
            for g in GATES[z][1:]:
                self.assertTrue(route(center(first['x'], first['y']), center(g['x'], g['y']), z, travel=True,
                                      blocked=worst(z)), (NAMES[z], first['name'], g['name']))
        for k in CH5_KEYS:
            s = places.SPOTS[k]
            if s['z'] < OUTDOORS:
                g = GATES[s['z']][0]
                self.assertTrue(route(center(g['x'], g['y']), center(s['x'], s['y']), s['z'], True,
                                      blocked=worst(s['z'])), k)
                for x, y in trails.TRAILS.get(k, ()):
                    self.assertTrue(route(center(g['x'], g['y']), center(x, y), s['z'], True, blocked=worst(s['z'])), k)
            else:
                exit = GATES[s['z']][0]
                self.assertTrue(route(center(exit['x'], exit['y']-1), center(s['x'], s['y']), s['z'], True), k)

    def test_skill_corners_stay_optional(self):
        for z in NEW:
            self.assertTrue(1 <= len(BY_ZONE[z]) <= 3, NAMES[z])
            for o in BY_ZONE[z]:
                self.assertIn(o['purpose'], ('cache', 'habitat'))

    def test_obstacle_ids_leave_room_for_chapter_four(self):
        """Obstacle ids are given in ranges per chapter: 37-39 for chapter four and 40-42 for
        chapter five. Saves refer to them, so they cannot be reused. Together they run from 0
        to 42.
        """
        from activities.skills import BY_ID, OBSTACLES
        mine = sorted(o['id'] for z in NEW for o in BY_ZONE[z])
        self.assertEqual([40, 41, 42], mine)
        ids = [o['id'] for o in OBSTACLES]
        self.assertEqual(list(range(43)), ids)
        self.assertEqual(set(ids), set(BY_ID))


class Gym(Helpers, unittest.TestCase):
    def test_badge_seven_and_levels(self):
        """The gorge gym is designed for the seventh badge: arriving with the six earlier ones,
        including the harbour gym, a win makes exactly seven, and the level cap for seven
        badges has to reach the level of the leader's first partner.
        """
        from creatures.growth import level_cap
        s = places.SPOTS[GYM]
        self.assertEqual(('峡谷徽章', 22, 'electric'), (s['badge'], s['level'], s['terrain']))
        self.assertIn(s['bench_level'], (20, 21))
        self.assertGreaterEqual(level_cap(7), s['level'])
        self.assertLess(level_cap(5), s['level'])
        others = sorted(k for k, v in places.SPOTS.items() if v.get('badge') and k != GYM)
        f = field()
        win(f, 0, *others)
        cleared_gym_staff(f,GYM)
        self.do(f, GYM, 'fight')
        self.assertIsInstance(f.fights[0], Trial)
        self.assertEqual('electric', f.fights[0].game.spec['terrain'])
        f.finish(0, 'A')
        f.close_result(0)
        self.assertEqual(len(others) + 1, f.badge_count(0))
        self.assertEqual(7, f.badge_count(0))
        self.assertIn('峡谷徽章', f.view(0)['trip']['badges'])
        # Winning again gives neither the badge nor the coins of the first win.
        coins, badges = f.life.coins[0], f.badge_count(0)
        cleared_gym_staff(f,GYM)
        self.do(f, GYM, 'fight')
        f.finish(0, 'A')
        self.assertEqual(badges, f.badge_count(0))
        self.assertEqual(coins + 4, f.life.coins[0])

    def test_early_arrival_is_hard_but_works(self):
        """It can be challenged without a badge (cap 10 against Lv22) and nothing raises. Every
        opponent of chapter five is below the cap of 1.48: this uses the formula without the
        cap, so it fails when a level is raised too far instead of relying on stat_multiplier
        to limit it.
        """
        from creatures.growth import GROWTH, stat_multiplier
        f = field()
        self.assertEqual(10, f.level_cap(0))
        cleared_gym_staff(f,GYM)
        self.do(f, GYM, 'fight')
        t = f.fights[0]
        foes = t.game.spec['parties'][1]
        self.assertEqual(places.SPOTS[GYM]['level'], foes[0]['level'])
        self.assertGreater(foes[0]['level'], f.level_cap(0) + 10)
        for team in t.game.spec['parties']:
            for u in team:
                self.assertAlmostEqual(stat_multiplier(u['level']), u['mult'])

        def raw(lv):
            until = GROWTH['until']
            return GROWTH['step']*(min(lv, until)-1) + GROWTH['late_step']*max(0, lv-until)
        levels = [places.SPOTS[k]['level'] for k in CH5_KEYS if places.SPOTS[k].get('level')]
        levels += [places.SPOTS[k].get('bench_level', 0) for k in CH5_KEYS] + [lv for _, lv in chapter5.RIVAL_TEAM]
        self.assertIn(24, levels)
        for lv in levels:
            self.assertLess(raw(lv), GROWTH['max_bonus'], lv)
        f.finish(0, 'B')
        self.assertEqual(0, f.badge_count(0))

    def test_leader_talks_before_and_after(self):
        f = field()
        self.assertEqual(chapter5.LAN['before'], self.look(f, 'lan')['text'])
        win(f, 0, GYM)
        self.assertEqual(chapter5.LAN['after'], self.look(f, 'lan')['text'])


class Lines(Helpers, unittest.TestCase):
    def test_clues_are_per_seat_and_not_shared(self):
        f = field(solo=False)
        for k in A_CLUES:
            self.do(f, k, 'take', 0)
            self.assertEqual([], self.look(f, k, 0)['buttons'])
        for k in B_CLUES:
            self.do(f, k, 'take', 1)
        self.assertEqual([list(A_CLUES), list(B_CLUES)], f.ch5['evidence'])
        self.assertTrue(f.ch5_a_done(0) and not f.ch5_b_done(0))
        self.assertTrue(f.ch5_b_done(1) and not f.ch5_a_done(1))
        self.assertTrue(f.ch5_lines_done())
        # Evidence is not stored as `evidence:` records in seen, so "share a clue" in the journal
        # cannot take any of it along.
        for i in (0, 1):
            self.assertFalse(any(k.startswith('evidence:') for k in f.seen[i]))
            self.assertEqual('', f.last_clue(i))
            before = json.dumps(f.log[1 - i], ensure_ascii=False)
            f.act(i, 'share', None)
            self.assertNotIn('shared', f.seen[1 - i])
            after = json.dumps(f.log[1 - i], ensure_ascii=False)
            self.assertEqual(before, after)
            self.assertEqual('', f.view(1 - i)['trip']['clue'])
        # Double presses and repeated messages do not record it twice.
        f.act(0, 'resolve', [1, 'take'])
        f.ch5_resolve(0, 'a_nest', 'take')
        self.assertEqual(list(A_CLUES), f.ch5['evidence'][0])
        self.assertEqual(1, sum(chapter5.CLUE_LOG['a_nest'] in line for line in map(str, f.log[0])))

    def test_solo_rival_brings_the_b_summary_once(self):
        f = field()
        collect(f, 0, A_CLUES[:2])
        self.assertFalse(f.ch5['summary'])
        self.do(f, A_CLUES[2], 'take')
        self.assertTrue(f.ch5['summary'] and f.ch5_b_done(0) and f.ch5_lines_done())
        log = json.dumps(f.log[0], ensure_ascii=False)
        self.assertEqual(1, log.count('皱巴巴的本子'))
        f.tick(.1)
        f.ch5_solo_summary()
        self.assertEqual(1, json.dumps(f.log[0], ensure_ascii=False).count('皱巴巴的本子'))
        # Whoever finished line B first does not need the summary from the rival any more.
        g = field()
        collect(g, 0, B_CLUES + A_CLUES)
        self.assertFalse(g.ch5['summary'])

    def test_any_order_and_goals(self):
        f = field()
        self.assertEqual(GOALS, f.ch5_goals(0))
        self.assertEqual('a_nest', f.ch5_goal_spot(0, 'xm_camp'))
        collect(f, 0, B_CLUES)
        self.assertEqual('a_nest', f.ch5_goal_spot(0, 'xm_camp'))
        collect(f, 0, ('a_tag', 'a_ring', 'a_nest'))
        self.assertEqual('xm_camp', f.ch5_goal_spot(0, 'xm_camp'))
        self.assertEqual(['xm_camp', 'rival3', GYM, BOSS], f.ch5_goals(0))
        f.players[0].update(region=GORGE, pos=center(30, 28))
        self.assertEqual('xm_camp', f.goal(0)['id'])


class Incident(Helpers, unittest.TestCase):
    def test_only_after_both_lines_and_only_once(self):
        f = field(solo=False)
        self.assertEqual([], self.look(f, 'xm_camp')['buttons'])
        collect(f, 0, A_CLUES)
        self.assertEqual([], self.look(f, 'xm_camp')['buttons'])
        f.ch5_resolve(0, 'xm_camp', 'tell')
        self.assertIsNone(f.ch5['incident'])
        collect(f, 1, B_CLUES)
        self.do(f, 'xm_camp', 'tell', 0)
        self.assertEqual(dict(egg='taken', files=1), f.ch5['incident'])
        self.assertEqual(dict(state='taken', holder=None), f.ch1['eggs']['xiaoman'])
        self.assertIn('好友带走了研究所的资料', json.dumps(f.log[0], ensure_ascii=False))
        self.assertIn('你带走了研究所的资料', json.dumps(f.log[1], ensure_ascii=False))
        # The friend (number 1) presses again or repeats it: no second incident, and evidence and
        # egg stay the same.
        self.assertEqual([], self.look(f, 'xm_camp', 1)['buttons'])
        logs = [len(f.log[i]) for i in (0, 1)]
        f.ch5_resolve(1, 'xm_camp', 'tell')
        f.act(1, 'resolve', [f.panel[1][1], 'tell'])
        self.assertEqual(logs, [len(f.log[i]) for i in (0, 1)])
        self.assertEqual(dict(state='taken', holder=None), f.ch1['eggs']['xiaoman'])
        # The shelter's egg, the other one, is not affected.
        self.assertEqual(fresh_state_ch1_shelter(), f.ch1['eggs']['shelter']['state'])

    def test_solo_the_rival_takes_the_files(self):
        f = field()
        collect(f, 0, A_CLUES)
        self.do(f, 'xm_camp', 'tell')
        self.assertEqual(dict(egg='taken', files=1), f.ch5['incident'])
        self.assertIn('劲敌带走了研究所的资料', json.dumps(f.log[0], ensure_ascii=False))
        self.assertEqual(chapter5.AFTER_CAMP, self.look(f, 'xm_camp')['text'])


class Aftermath(Helpers, unittest.TestCase):
    """When the summary appears in solo play, the progress of the camp for two, and saving at once
    at key moments.
    """

    def test_solo_summary_fits_the_moment(self):
        f = field()
        collect(f, 0, A_CLUES)
        self.assertIn(chapter5.SOLO_SUMMARY, f.log[0])
        self.assertLess(f.log[0].index(chapter5.A_DONE), f.log[0].index(chapter5.SOLO_SUMMARY))
        # The summary appears the moment line A is finished. It may no longer say "once you have
        # looked into the missing people", but has to point to the camp, and so does the signpost.
        self.assertNotIn('等你查完', chapter5.SOLO_SUMMARY)
        self.assertIn('营地', chapter5.SOLO_SUMMARY)
        self.assertEqual('xm_camp', f.ch5_goal_spot(0, 'xm_camp'))

    def test_duo_camp_shows_each_seat(self):
        f = field(solo=False)
        collect(f, 0, A_CLUES)
        collect(f, 1, B_CLUES)
        text = self.look(f, 'xm_camp', 0)['text']
        self.assertIn('A 线（查失踪）：你 3 / 3，好友 0 / 3', text)
        self.assertIn('B 线（查实验）：你 0 / 3，好友 3 / 3', text)
        self.assertIn(chapter5.CAMP_READY.strip(), text)
        other = self.look(f, 'xm_camp', 1)['text']
        self.assertIn('B 线（查实验）：你 3 / 3，好友 0 / 3', other)

    def test_key_moments_ask_for_an_immediate_save(self):
        f = field(solo=False)
        f.want_save = False
        self.do(f, 'a_nest', 'take', 0)
        self.assertTrue(f.want_save)
        f.want_save = False
        self.do(f, 'fusebox', 'cut', 0)
        self.assertTrue(f.want_save)
        g = field()
        g.want_save = False
        self.do(g, BOSS, 'fight')
        g.finish(0, 'A')
        self.assertEqual('won', g.ch5['boss'])
        self.assertTrue(g.want_save)


def fresh_state_ch1_shelter():
    from stories import chapter1
    return chapter1.fresh_state()['eggs']['shelter']['state']


class Rival(Helpers, unittest.TestCase):
    def duel(self, f, outcome, host=0):
        self.do(f, 'rival3', 'duel', host)
        if not f.solo:
            v = f.invite
            self.assertTrue(v['rival3'])
            f.act(1 - host, 'reply', [v['ticket'], True])
        trial = f.fights[host]
        self.assertTrue(trial.duel and trial.rival3)
        f.finish(host, outcome)
        for i in trial.seats:
            f.close_result(i)
        return trial

    def test_win_lose_draw_all_advance(self):
        for outcome, result in (('A', 'victory'), ('B', 'loss'), ('draw', 'draw')):
            f = field()
            self.duel(f, outcome)
            r = f.ch5['rival']
            self.assertEqual(('done', result), (r['state'], r['result'][0]))
            self.assertTrue(f.ch5_goal_done(0, 'rival3'))
            self.assertEqual([], self.look(f, 'rival3')['buttons'])
            log = json.dumps(f.log, ensure_ascii=False)
            self.assertIn(f.ch5_word(chapter5.RIVAL_RESULT[result]), log)
            # In solo play the AI rival is not called "friend" in the result, at the thunder stone
            # on the bridge rail, or in the panel.
            panel = self.look(f, 'rival3')['text']
            for text in (log, panel):
                self.assertNotIn('好友', text)
            self.assertIn('劲敌', panel)
            self.assertTrue(f.want_save)

    def test_duo_wording_and_tone_after_the_incident(self):
        """With two players it is still "friend"; after the incident the duel at the iron bridge
        uses its more serious version.
        """
        f = field(solo=False)
        self.assertEqual(chapter5.RIVAL_READY.format(friend='好友'), self.look(f, 'rival3')['text'])
        collect(f, 0, A_CLUES)
        collect(f, 1, B_CLUES)
        f.ch5_incident(0)
        self.assertEqual(chapter5.RIVAL_READY_AFTER.format(friend='好友'), self.look(f, 'rival3')['text'])
        g = field()
        collect(g, 0, A_CLUES)
        g.ch5_incident(0)
        text = self.look(g, 'rival3')['text']
        self.assertEqual(g.ch5_word(chapter5.RIVAL_READY_AFTER), text)
        self.assertNotIn('好友', text)

    def test_solo_rival_uses_the_canyon_team(self):
        f = field()
        self.do(f, 'rival3', 'duel')
        t = f.fights[0]
        foes = t.game.spec['parties'][1]
        self.assertEqual(['stormwolf', 'voltfinch', 'electabuzz'], [u['family'] for u in foes])
        self.assertEqual([lv for _, lv in chapter5.RIVAL_TEAM], [u['level'] for u in foes])
        self.assertTrue(all(20 <= lv <= 23 for _, lv in chapter5.RIVAL_TEAM))
        self.assertEqual('stormwolf', t.foe['form'])
        self.assertEqual([0, 1, 2], t.slots[1])
        # Running a few frames of the battle does not go out of range although the rival used to
        # have a single partner.
        f.finish(0, 'A')
        self.assertEqual('done', f.ch5['rival']['state'])

    def test_duo_results_follow_the_host(self):
        f = field(solo=False)
        self.duel(f, 'B', host=1)
        self.assertEqual(['victory', 'loss'], f.ch5['rival']['result'])

    def test_retreat_decline_expire_and_ordinary_duels_do_not_count(self):
        f = field(solo=False)
        self.do(f, 'rival3', 'duel', 0)
        f.act(1, 'reply', [f.invite['ticket'], False])
        self.assertIsNone(f.invite)
        f.request(1, 'duel')
        self.assertFalse(f.invite['rival3'])
        f.act(0, 'reply', [f.invite['ticket'], True])
        f.finish(1, 'A')
        for i in (0, 1):
            f.close_result(i)
        self.assertEqual('waiting', f.ch5['rival']['state'])
        self.do(f, 'rival3', 'duel', 0)
        f.now = f.invite['until'] + 1
        f.tick(.1)
        self.assertIsNone(f.invite)
        f.act(0, 'duel', None)
        f.act(1, 'reply', [f.invite['ticket'], True])
        self.assertFalse(f.fights[0].rival3)
        f.finish(0, 'A')
        for i in (0, 1):
            f.close_result(i)
        self.assertEqual('waiting', f.ch5['rival']['state'])
        self.do(f, 'rival3', 'duel', 0)
        f.act(1, 'reply', [f.invite['ticket'], True])
        f.finish(0, 'retreat')
        self.assertEqual('waiting', f.ch5['rival']['state'])
        # A disconnect (error) does not count either, and it can be arranged again.
        for i in (0, 1):
            f.close_result(i)
        self.do(f, 'rival3', 'duel', 0)
        f.act(1, 'reply', [f.invite['ticket'], True])
        f.finish(0, 'error')
        self.assertEqual('waiting', f.ch5['rival']['state'])

    def test_away_rival_blocks_the_solo_duel(self):
        f = field()
        f.ch3['rival'].update(state='done', away_until=f.now + 100)
        self.assertEqual(chapter5.RIVAL_AWAY, self.look(f, 'rival3')['text'])
        f.ch5_resolve(0, 'rival3', 'duel')
        self.assertIsNone(f.fights[0])


class Boss(Helpers, unittest.TestCase):
    def test_cutting_the_power_lets_it_escape(self):
        f = field(solo=False)
        self.assertIn('fight', [c for c, _ in self.look(f, BOSS)['buttons']])
        self.do(f, 'fusebox', 'cut', 1)
        self.assertEqual('cut', f.ch5['boss'])
        self.assertFalse(f.visible_spot(places.SPOTS[BOSS]))
        self.assertNotIn(BOSS, self.ids(f, Z('room.lab_archive')))
        self.assertIn('电纹鼠', chapter5.CUT_NOTE)
        self.assertTrue(f.ch5_goal_done(0, BOSS) and f.ch5_goal_done(1, BOSS))
        logs = [len(f.log[i]) for i in (0, 1)]
        f.ch5_resolve(0, 'fusebox', 'cut')
        self.assertEqual(logs, [len(f.log[i]) for i in (0, 1)])
        self.assertEqual(chapter5.FUSEBOX_CUT, self.look(f, 'fusebox')['text'])

    def test_a_win_ends_it_and_the_fuse_stays(self):
        f = field()
        self.do(f, BOSS, 'fight')
        f.finish(0, 'A')
        f.close_result(0)
        self.assertEqual('won', f.ch5['boss'])
        self.assertEqual(chapter5.FUSEBOX_WON, self.look(f, 'fusebox')['text'])
        self.assertIn('befriend', [c for c, _ in self.look(f, BOSS)['buttons']])

    def test_no_cut_while_someone_fights_it(self):
        f = field(solo=False)
        # The switch cannot be pulled while an invitation against number 07 is waiting, or
        # accepting would start a battle with a partner that already fled.
        self.do(f, BOSS, 'coop', 0)
        self.assertEqual(BOSS, f.invite['id'])
        self.assertEqual(chapter5.FUSEBOX_BUSY, self.look(f, 'fusebox', 1)['text'])
        f.ch5_resolve(1, 'fusebox', 'cut')
        self.assertIsNone(f.ch5['boss'])
        f.act(1, 'reply', [f.invite['ticket'], False])
        f.panel[1] = None
        self.do(f, BOSS, 'fight', 0)
        self.assertEqual(chapter5.FUSEBOX_BUSY, self.look(f, 'fusebox', 1)['text'])
        f.ch5_resolve(1, 'fusebox', 'cut')
        self.assertIsNone(f.ch5['boss'])
        f.finish(0, 'B')
        self.assertIsNone(f.ch5['boss'])


class Legend(unittest.TestCase):
    def storm(self, f):
        for t in range(0, 20000, 10):
            if f.sky_at(t) == '雷雨':
                return t
        self.fail('no storm')

    def bounds(self, f):
        """Start and end of the first thunderstorm, sampled with sky_at every 10 seconds."""
        t = self.storm(f)
        end = t
        while f.sky_at(end) == '雷雨':
            end += 10
        return t, end

    def test_needs_line_a_and_a_storm_and_stays(self):
        f = field()
        t, end = self.bounds(f)
        f.now, f.sky = t, '雷雨'
        self.assertFalse(f.ch5_legend_ready())
        collect(f, 0, A_CLUES)
        self.assertTrue(f.ch5_legend_ready())
        self.assertTrue(f.visible_spot(places.SPOTS[LEGEND]))
        # It stays at least LEGEND_STAY seconds, and LEGEND_MARGIN seconds after the storm has
        # ended.
        want = max(t + chapter5.LEGEND_STAY, end + chapter5.LEGEND_MARGIN)
        self.assertEqual(want, f.ch5_legend_end())
        f.now, f.sky = end + 60, f.sky_at(end + 60)
        self.assertNotEqual('雷雨', f.sky)
        self.assertTrue(f.ch5_legend_ready())
        f.now = want - 1
        self.assertTrue(f.ch5_legend_ready())
        f.now = want
        f.sky = f.sky_at(want)
        self.assertFalse(f.ch5_legend_ready())
        # Not there before the storm either.
        f.now = t - 10
        self.assertFalse(f.ch5_legend_ready())
        # Without a thunderstorm it does not appear.
        g = field()
        collect(g, 0, A_CLUES)
        g.now, g.sky = t - 100, '晴'
        self.assertFalse(g.ch5_legend_ready())

    def test_arriving_after_the_storm_with_nobody_watching(self):
        """Nobody was in the gorge during the storm, so ch5_legend_ready was never called.
        Arriving 100 seconds after the rain, Thundrel is still there.
        """
        f = field(solo=False)
        t, end = self.bounds(f)
        collect(f, 0, A_CLUES)
        for now in range(0, end + 100, 30):
            f.now = now
            f.tick(.1)
        f.now = end + 100
        f.sky = f.sky_at(f.now)
        self.assertNotEqual('雷雨', f.sky)
        self.assertTrue(f.ch5_legend_ready())
        # The next round of weather is worked out the same way.
        from world.sky import SKY_SPAN
        f.now = t + sum(SKY_SPAN) + 10
        self.assertTrue(f.ch5_legend_ready())

    def test_level_and_per_seat_challenge(self):
        s = places.SPOTS[LEGEND]
        f = field(solo=False)
        self.assertEqual(24, f.spot_level(0, s))
        collect(f, 0, A_CLUES)
        f.now, f.sky = self.storm(f), '雷雨'
        for i in (0, 1):
            f.players[i].update(region=s['z'], pos=center(s['x'], s['y']))
            f.panel[i] = None
            f.act(i, 'site', LEGEND)
        buttons = [[c for c, _ in f.view(i)['trip']['point']['buttons']] for i in (0, 1)]
        self.assertIn('fight', buttons[0])
        self.assertEqual([], buttons[1])
        self.assertEqual(chapter5.LEGEND_WAIT, f.view(1)['trip']['point']['text'])


class LegendJoin(Helpers, unittest.TestCase):
    """A companion who has not finished line A cannot join the challenge of Thundrel by inviting,
    accepting or being played by the AI while offline, and gets neither the win nor the reward.
    """

    def ready(self):
        f = field(solo=False)
        collect(f, 0, A_CLUES)
        f.now = next(t for t in range(0, 20000, 10) if f.sky_at(t) == '雷雨')
        f.sky = '雷雨'
        return f

    def test_cannot_invite_a_partner_without_line_a(self):
        f = self.ready()
        # The panel shows no "invite a friend", and a request sent directly is refused.
        buttons = [c for c, _ in self.look(f, LEGEND, 0)['buttons']]
        self.assertIn('fight', buttons)
        self.assertNotIn('coop', buttons)
        f.request(0, LEGEND, True)
        self.assertIsNone(f.invite)
        self.assertIsNone(f.fights[0])
        self.assertIn(chapter5.PARTNER_WAIT, json.dumps(f.view(0)['notice'], ensure_ascii=False))

    def test_accepting_a_stale_invite_is_refused(self):
        f = self.ready()
        self.look(f, LEGEND, 0)
        # An old invitation that got past the check, for example because the companion's state
        # changed afterwards, is checked again when accepted.
        f.ticket += 1
        f.invite = dict(host=0, id=LEGEND, ticket=f.ticket, until=f.now + 35, rival2=False, rival3=False, name='共同挑战')
        coins = f.life.coins[1]
        f.act(1, 'reply', [f.ticket, True])
        self.assertEqual([None, None], f.fights)
        self.assertIsNone(f.invite)
        self.assertNotEqual('胜利', f.seen[1].get(LEGEND))
        self.assertEqual(coins, f.life.coins[1])

    def test_offline_partner_does_not_ride_along(self):
        f = self.ready()
        f.offline[1] = True
        self.look(f, LEGEND, 0)
        coins = f.life.coins[1]
        f.request(0, LEGEND, True)
        t = f.fights[0]
        self.assertIsInstance(t, Trial)
        self.assertEqual([0], t.seats)
        self.assertIsNone(f.fights[1])
        f.finish(0, 'A')
        self.assertEqual('胜利', f.seen[0][LEGEND])
        self.assertNotEqual('胜利', f.seen[1].get(LEGEND))
        self.assertEqual(coins, f.life.coins[1])
        # Later number 1 finishes line A: without having fought, "make friends" is not offered.
        f.offline[1] = False
        f.close_result(0)
        collect(f, 1, A_CLUES)
        self.assertNotIn('befriend', [c for c, _ in self.look(f, LEGEND, 1)['buttons']])

    def test_a_partner_with_line_a_can_join(self):
        f = self.ready()
        collect(f, 1, A_CLUES)
        self.do(f, LEGEND, 'coop', 0)
        self.assertEqual(LEGEND, f.invite['id'])
        self.look(f, LEGEND, 0)
        f.act(1, 'reply', [f.invite['ticket'], True])
        self.assertEqual([0, 1], f.fights[0].seats)


class Saves(Helpers, unittest.TestCase):
    def room(self, folder):
        r = Room()
        r.path = Path(folder) / 'CH5STORY.gz'
        r.tokens = ['Alice', 'Bob']
        g = r.game
        for i in (0, 1):
            g.act(i, dict(rev=g.revision, action='ok', value=dict(name='小' + str(i), look=i)))
        for i in (0, 1):
            g.choose(i, [i])
        return r

    def restored(self, r):
        back = Room()
        back.path = r.path
        self.assertTrue(saves.restore(back, 'Alice'))
        return back.game.field

    def write(self, r, raw):
        r.path.write_bytes(gzip.compress(json.dumps(raw).encode()))

    def test_round_trip_and_bad_data(self):
        with tempfile.TemporaryDirectory() as folder:
            r = self.room(folder)
            f = r.game.field
            collect(f, 0, A_CLUES)
            collect(f, 1, B_CLUES[:2] + B_CLUES[2:])
            f.ch5['rival'].update(state='done', result=['loss', 'victory'])
            f.ch5['boss'] = 'cut'
            f.ch5_incident(0)
            saves.checkpoint(r)
            raw = json.loads(gzip.decompress(r.path.read_bytes()))
            self.assertEqual(2, raw['version'])
            back = self.restored(r)
            self.assertEqual(f.ch5, back.ch5)
            self.assertEqual(dict(state='taken', holder=None), back.ch1['eggs']['xiaoman'])
            # Saving and loading twice duplicates neither the egg nor the evidence.
            saves.checkpoint(r)
            again = self.restored(r)
            self.assertEqual(f.ch5, again.ch5)
            self.assertEqual(1, sum(1 for k in ('shelter', 'xiaoman') if again.ch1['eggs'][k]['state'] == 'taken'))
            # Broken data falls back to defaults item by item.
            raw['chapter5'] = {'evidence': [['a_nest', 'a_nest', 'evil', 5, 'b_log'], 'x', ['a_tag']],
                               'summary': 'yes', 'rival': {'state': 'done', 'result': ['victory', 7]},
                               'boss': 'exploded', 'incident': {'egg': 'taken', 'files': 9}}
            self.write(r, raw)
            back = self.restored(r)
            self.assertEqual([['a_nest', 'b_log'], []], back.ch5['evidence'])
            self.assertEqual(dict(state='done', result=['victory', None]), back.ch5['rival'])
            self.assertEqual((False, None, None), (back.ch5['summary'], back.ch5['boss'], back.ch5['incident']))
            # An incident that does not fit (the two lines are not finished, or files is wrong) is
            # dropped, and the egg returns to Xiaoman.
            self.assertEqual(dict(state='carried', holder='小满'), back.ch1['eggs']['xiaoman'])
            # Chapter one says that the egg was taken away, chapter five had no incident: chapter
            # five decides, so Xiaoman still has it.
            raw['chapter5'] = fresh_state()
            raw['chapter1']['eggs']['xiaoman'] = {'state': 'taken', 'holder': None}
            self.write(r, raw)
            self.assertEqual(dict(state='carried', holder='小满'), self.restored(r).ch1['eggs']['xiaoman'])
            # The other way round: the incident happened but chapter one still says carried (only
            # that part was rolled back): by chapter five the egg is gone.
            raw['chapter5'] = f.ch5_state()
            raw['chapter1']['eggs']['xiaoman'] = {'state': 'carried', 'holder': '小满'}
            self.write(r, raw)
            self.assertEqual(dict(state='taken', holder=None), self.restored(r).ch1['eggs']['xiaoman'])
            # A save from before chapter five has no chapter5 and loads as the initial state, and
            # so does garbage.
            for bad in (None, 'garbage', 7, [1, 2], {'evidence': None, 'rival': 'x', 'incident': []}):
                if bad is None:
                    raw.pop('chapter5', None)
                else:
                    raw['chapter5'] = bad
                raw['chapter1']['eggs']['xiaoman'] = {'state': 'carried', 'holder': '小满'}
                self.write(r, raw)
                self.assertEqual(fresh_state(), self.restored(r).ch5, bad)

    def test_restart_in_the_middle_of_the_legend_window(self):
        """Save and reopen the room while Thundrel is there: it is still there after loading, with
        the same end time.
        """
        with tempfile.TemporaryDirectory() as folder:
            r = self.room(folder)
            f = r.game.field
            collect(f, 0, A_CLUES)
            t = next(t for t in range(0, 20000, 10) if f.sky_at(t) == '雷雨')
            end = t
            while f.sky_at(end) == '雷雨':
                end += 10
            f.now = end + 30
            f.sky = f.sky_at(f.now)
            self.assertTrue(f.ch5_legend_ready())
            want = f.ch5_legend_end()
            saves.checkpoint(r)
            back = self.restored(r)
            self.assertEqual(f.now, back.now)
            self.assertTrue(back.ch5_legend_ready())
            self.assertEqual(want, back.ch5_legend_end())
            # The repair on loading (load_ch5) does not change the time window either.
            back.load_ch5(back.ch5_state())
            self.assertTrue(back.ch5_legend_ready())

    def test_solo_summary_needs_line_a(self):
        with tempfile.TemporaryDirectory() as folder:
            r = self.room(folder)
            f = r.game.field
            f.solo = True
            saves.checkpoint(r)
            raw = json.loads(gzip.decompress(r.path.read_bytes()))
            raw['chapter5'] = {'summary': True, 'evidence': [[], ['b_log']]}
            self.write(r, raw)
            back = self.restored(r)
            self.assertFalse(back.ch5['summary'])
            self.assertIsNone(back.ch5['incident'])


class NothingEscapes(Helpers, unittest.TestCase):
    def test_tick_act_view_survive_bad_state(self):
        f = field(solo=False)
        collect(f, 0, A_CLUES)
        calls = []
        real = f._ch5_resolve

        def spy(i, key, cmd):
            calls.append((key, cmd))
            return real(i, key, cmd)
        with patch.object(f, '_ch5_resolve', side_effect=spy):
            for k in sorted(STORY):
                a = self.look(f, k, 1)
                for cmd, _ in a['buttons']:
                    f.panel[1] = None
                    self.look(f, k, 1)
                    f.act(1, 'resolve', [f.panel[1][1], cmd])
                    f.invite = None
            acted = {k for k, _ in calls}
            for k in sorted(STORY):
                for cmd in ('take', 'tell', 'cut', 'duel', 'bogus', None, 3, [1], {'x': 1}):
                    f.ch5_resolve(0, k, cmd)
                    f.ch5_resolve(1, k, cmd)
        # The round with panel buttons really entered _ch5_resolve.
        self.assertTrue({*B_CLUES, 'fusebox', 'rival3'} <= acted, acted)
        self.assertTrue(any(cmd in (None, 3, 'bogus') for _, cmd in calls))
        for k in (GYM, BOSS, LEGEND):
            f.act(0, 'site', k)
        for broken in (None, 5, {'evidence': 'x'}, {'rival': None}, {'evidence': [[], []], 'summary': 1, 'boss': 'odd',
                       'rival': dict(state='odd', result=[]), 'incident': 'egg'}):
            f.ch5 = broken
            f.tick(.1)
            f.view(0)
            f.view(1)
            self.assertEqual(fresh_state(), f.ch5)
        # An error inside story panels, results or battle endings does not get out.
        f.ch5 = fresh_state()
        with patch.object(f, 'ch5_line', side_effect=RuntimeError('boom')):
            self.assertEqual('', f.ch5_panel(0, 'xm_camp', 1)['text'])
            f.ch5_after_trial(Trial(f, 0, places.SPOTS[BOSS], False), 'A')
            f.ch5_view(0)
            f.ch5_legend_ready()
        with patch.object(f, 'record', side_effect=RuntimeError('boom')):
            f.ch5_resolve(0, 'a_nest', 'take')
            f.tick(.1)


class Text(unittest.TestCase):
    """No text, client string or data of chapter five mentions Shirakawa or ten years, or how the
    experiment went wrong.
    """

    def texts(self):
        out = []
        for name in dir(chapter5):
            v = getattr(chapter5, name)
            if isinstance(v, (str, dict, tuple)) and name.isupper():
                out.append(json.dumps(v, ensure_ascii=False))
        for k in CH5_KEYS:
            out.append(json.dumps(places.SPOTS[k], ensure_ascii=False))
            for table in (places.CLUES, places.AFTER, places.DETAIL, elites.TRAIL_TEXT, places.LEGENDS):
                if k in table:
                    out.append(json.dumps(table[k], ensure_ascii=False))
        for z in NEW:
            out.append(json.dumps({k: v for k, v in ZONES[z].items() if isinstance(v, (str, list, tuple, dict))},
                                  ensure_ascii=False))
        for row in ROOM_TABLE:
            if row[0] in ROOM_IDS:
                out.append(json.dumps(row, ensure_ascii=False))
                out.append(json.dumps(FURNITURE[ROOM_TABLE.index(row)], ensure_ascii=False))
        for g in (g for z in NEW for g in GATES[z]):
            out.append(g['name'])
        out.append((ROOT / 'data/i18n/chapter5.json').read_text())
        out.append((ROOT / 'data/chapter5/creatures.json').read_text())
        # Identities in the Pokedex: the 7 original families of chapter five.
        for key in sorted(CHAPTER5_ORIGINAL):
            out.append((ROOT / f'data/identity/{key}.json').read_text())
        # Lines of the shared field modules that mention chapter five, rival3 or one of its
        # places.
        marks = ('ch5', 'chapter5', 'rival3', *CH5_KEYS)
        for path in sorted((Path(__file__).parents[1] / 'server/field').glob('*.py')):
            for line in path.read_text().splitlines():
                if any(m in line for m in marks):
                    out.append(line)
        # The client: every script of the page, which holds the scenery, music and drawings of
        # chapter five.
        for path in sorted((Path(__file__).parents[1] / 'web').rglob('*.js')):
            out.append(path.read_text())
        return out

    def test_no_forbidden_words(self):
        texts = self.texts()
        self.assertGreater(len(texts), 40)
        joined = '\n'.join(texts)
        self.assertIn('小满', joined)
        self.assertIn('实验', joined)
        for word in FORBIDDEN:
            self.assertNotIn(word, joined)

    def test_goals_cover_the_chapter(self):
        self.assertTrue(set(GOALS) <= set(places.SPOTS))
        self.assertTrue(set(CLUES) <= set(GOALS))
        self.assertTrue(STORY <= set(places.SPOTS))


if __name__ == '__main__':
    unittest.main()
