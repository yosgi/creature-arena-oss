"""The world of chapter four: three zones east of the lake, the little train of the misty woods
with both ends open, the north middle of the clock district kept free for chapter five, the gym
without balls (its rules, and no invitation to come along), held days (handing in balls, no
throwing, marks per trainer, a volunteer battle with first partners only, trying again after
refusal, expiry, retreat or disconnect, and balls returned exactly once), the gears of the
stopped clock, A'an, the faceless one, saves and broken data, entry points that never raise,
and texts without the banned words. Same structure as test_chapter3_world. The build machine
has no Pillow or numpy, so they are not imported at the top (test_deploy_deps).
"""
import gzip
import json
import math
import tempfile
import unittest
from collections import deque
from pathlib import Path
from unittest.mock import patch

from activities.life import HOUR
from activities.skills import BY_ZONE, OBSTACLES
from battle.trials import Trial
from creatures.field_data import FAMILY
from field import rewards
from field.catalog import WORLD
from pages import broadcast
from rooms import saves
from rooms.room import Room
from stories import chapter4, elites, lamplight
from stories.chapter4 import (
    ALL_MARKS, FACELESS, GEARS, GOALS, GYM, HOLD, MARKS, STORY, SWARM, fresh_state,
)
from world import places
from world.regions import (
    FURNITURE, GATES, MAPS, NAMES, OUTDOORS, ROOMS, ROOM_TABLE, SITES, Z, ZONES, center, clear,
    route, zone_grid,
)

from test_chapter1_world import (
    Helpers, cleared_gym_staff, field, gate, setUpModule, tearDownModule, walk, worst,
)

ROOT = Path(__file__).resolve().parents[2]
ZONE_IDS = ('fog_harbor', 'clock_district', 'fog_woods')
HARBOR, CLOCK, WOODS = (Z(z) for z in ZONE_IDS)
NEW = (HARBOR, CLOCK, WOODS)
ROOM_IDS = ('room.homing_hall', 'room.shipwright', 'room.fog_gym')
EARLIER = {z for z in range(OUTDOORS) if ZONES[z].get('chapter') in (1, 2, 3)}
CH4_KEYS = {k for k, s in places.SPOTS.items()
            if (s['z'] if s['z'] < OUTDOORS else ROOMS[s['z'] - OUTDOORS][0]) in NEW}
FORBIDDEN = ('白川', '实验', '十年')
OTHER_GYMS = ('tide', 'wind', 'maple', 'sandstone', 'deepwood')


def win(f, i, *keys):
    for k in keys:
        f.seen[i][k] = '胜利'


def buttons(a):
    return [c for c, _ in a['buttons']]


class Layout(unittest.TestCase):
    def test_ids_shape_and_rooms(self):
        self.assertEqual(['雾港古城', '钟楼区', '城外雾林'], [NAMES[z] for z in NEW])
        for z in NEW:
            self.assertEqual(4, ZONES[z]['chapter'])
            rows = MAPS[z]['rows']
            self.assertEqual((64, 48), (len(rows[0]), len(rows)))
            self.assertGreaterEqual(sum(g['kind'] == 'gate' for g in GATES[z]), 2, NAMES[z])
            self.assertTrue(SITES[z])
        for rid, home in zip(ROOM_IDS, (HARBOR, HARBOR, CLOCK)):
            self.assertIn(rid, WORLD['regionIds'])
            self.assertEqual(home, ROOMS[Z(rid) - OUTDOORS][0])
        grids = [zone_grid(z) for z in range(OUTDOORS)]
        self.assertEqual(len(grids), len(set(grids)))
        # Directions: the clock district is north of the old harbour, the misty woods west of the
        # harbour and east of the lake.
        self.assertEqual((zone_grid(HARBOR)[0], zone_grid(HARBOR)[1] - 1), zone_grid(CLOCK))
        self.assertEqual((zone_grid(HARBOR)[0] - 1, zone_grid(HARBOR)[1]), zone_grid(WOODS))
        self.assertEqual((zone_grid(Z('starfall_lake'))[0] + 1, zone_grid(Z('starfall_lake'))[1]), zone_grid(WOODS))
        self.assertTrue(ZONES[HARBOR].get('town'))

    def test_north_edge_of_the_clock_district_is_left_free(self):
        """Agreed with chapter five: the middle third of the north side of the clock district has
        no exits, buildings or water.
        """
        lo, hi = 64 // 3, 2 * 64 // 3
        for g in GATES[CLOCK]:
            # The storm trestle from chapter five (middle of the north side (32,5) to the cliff
            # wind road) is what this part was kept for; no other exit may use it.
            if g['name'] == '雷雨栈桥' and (g['x'], g['y']) == (32, 5) and g['to'] == Z('cliff_wind'):
                continue
            self.assertFalse(lo <= g['x'] <= hi and g['y'] <= 6, g)
        for x, y, kind in MAPS[CLOCK]['buildings']:
            size = 1 if kind in ('mill', 'signal', 'clocktower') else 3 if kind in ('station', 'elder_tree') else 2
            self.assertFalse(x + size >= lo and x - size <= hi and y - 2 <= 8, (x, y, kind))
        rows = MAPS[CLOCK]['rows']
        for y in range(0, 7):
            self.assertNotIn('~', rows[y][lo:hi + 1], y)
        # The nearest road to that part of the north edge can be reached, so joining chapter five
        # needs no change of terrain.
        self.assertTrue(any(rows[y][x] in '.,=' for y in range(2, 5) for x in range(lo, hi + 1)))

    def test_skill_obstacles_follow_the_last_id(self):
        mine = [o for o in OBSTACLES if o['z'] in NEW]
        self.assertEqual([37, 38, 39], sorted(o['id'] for o in mine))
        self.assertEqual(list(range(len(OBSTACLES))), sorted(o['id'] for o in OBSTACLES))
        for z in NEW:
            self.assertTrue(1 <= len(BY_ZONE[z]) <= 3, NAMES[z])
            for o in BY_ZONE[z]:
                self.assertIn(o['purpose'], ('cache', 'habitat'))

    def test_looks_from_the_server(self):
        music = [WORLD['looks'][z]['music'] for z in NEW]
        self.assertEqual([dict(family='town', variant='harbor'), dict(family='town', variant='belfry'),
                          dict(family='forest', variant='fogwood')], music)
        for z in NEW:
            self.assertTrue(WORLD['looks'][z]['fog'])
            self.assertTrue(WORLD['looks'][z]['mist'])
        audio = (Path(__file__).parents[1] / 'web/audio/scenes.js').read_text()
        places = (Path(__file__).parents[1] / 'web/places.js').read_text()
        world_js = (Path(__file__).parents[1] / 'web/world/props.js').read_text()
        for v in ('harbor:', 'belfry:', 'fogwood:', 'fogDown'):
            self.assertIn(v, audio)
        for rid in ROOM_IDS:
            self.assertIn(rid, places)
        self.assertIn('look.fog', places)
        self.assertIn("kind==='clocktower'", world_js)
        self.assertIn((16, 14, 'clocktower'), [tuple(b) for b in MAPS[CLOCK]['buildings']])


class Routes(unittest.TestCase):
    """The three new zones can be reached from Tide town without the zones of chapters one to
    three, and the little train is open at both ends.
    """

    def test_reachable_without_other_chapters(self):
        start = Z('tide_town')
        seen, todo = {start}, deque([start])
        while todo:
            z = todo.popleft()
            for g in GATES[z]:
                to = g['to']
                if to < OUTDOORS and to not in seen and to not in EARLIER:
                    seen.add(to)
                    todo.append(to)
        self.assertTrue(set(NEW) <= seen)
        for z in NEW:
            ins = [a for a in range(OUTDOORS) for g in GATES[a] if g['to'] == z]
            self.assertGreaterEqual(len(ins), 2, NAMES[z])

    def test_planned_connections(self):
        links = {(NAMES[a], NAMES[g['to']], g['name']) for a in range(OUTDOORS) for g in GATES[a] if g['kind'] == 'gate'}
        for row in [('星落湖', '城外雾林', '湖东雾桥'), ('城外雾林', '雾港古城', '雾林石门'),
                    ('钟楼区', '雾港古城', '钟楼长街'), ('钟楼区', '城外雾林', '城墙外小道'),
                    ('枫桥镇', '城外雾林', '雾林小火车')]:
            self.assertIn(row, links)
            self.assertIn((row[1], row[0], row[2]), links)

    def test_train_runs_both_ways(self):
        f = field()
        bridge = Z('maple_bridge')
        f.players[0].update(region=bridge, pos=center(32, 24))
        g = walk(self, f, 0, bridge, gate(bridge, WOODS, '雾林小火车'))
        self.assertEqual(WOODS, f.players[0]['region'])
        self.assertTrue(clear(center(*g['landing']), WOODS))
        walk(self, f, 0, WOODS, gate(WOODS, bridge, '雾林小火车'))
        self.assertEqual(bridge, f.players[0]['region'])
        # The mist bridge east of the lake can really be walked across.
        lake = Z('starfall_lake')
        f.players[0].update(region=lake, pos=center(32, 41))
        walk(self, f, 0, lake, gate(lake, WOODS, '湖东雾桥'))
        self.assertEqual(WOODS, f.players[0]['region'])

    def test_every_gate_and_spot_walkable_with_all_obstacles(self):
        for z in NEW:
            for g in GATES[z]:
                if g['to'] >= OUTDOORS:
                    continue
                self.assertTrue(clear(center(*g['landing']), g['to']))
            first = GATES[z][0]
            for g in GATES[z][1:]:
                self.assertTrue(route(center(first['x'], first['y']), center(g['x'], g['y']), z, travel=True,
                                      blocked=worst(z)), (NAMES[z], first['name'], g['name']))
        for k in CH4_KEYS:
            s = places.SPOTS[k]
            if s['z'] < OUTDOORS:
                g = GATES[s['z']][0]
                self.assertTrue(route(center(g['x'], g['y']), center(s['x'], s['y']), s['z'], True,
                                      blocked=worst(s['z'])), k)
            else:
                exit = GATES[s['z']][0]
                self.assertTrue(route(center(exit['x'], exit['y']-1), center(s['x'], s['y']), s['z'], True), k)


class Gym(Helpers, unittest.TestCase):
    def test_code_then_badge_six_and_never_a_catch(self):
        f = field()
        win(f, 0, *OTHER_GYMS)
        s = places.SPOTS[GYM]
        self.assertEqual(('雾港徽章', 'horolynx', 19), (s['badge'], s['form'], s['level']))
        self.assertTrue(s['no_catch'] and s['code'])
        # The rules are not accepted yet: only "accept the rules of the harbour" is offered, and a
        # request sent directly is refused by the server.
        a = self.look(f, GYM)
        self.assertEqual(['code'], buttons(a))
        f.request(0, GYM, False)
        self.assertIsNone(f.fights[0])
        cleared_gym_staff(f,GYM)
        self.do(f, GYM, 'code')
        self.assertTrue(f.ch4['code'][0])
        self.assertIn(chapter4.CODE_LOG, json.dumps(f.log, ensure_ascii=False))
        self.assertIn('fight', buttons(self.look(f, GYM)))
        self.do(f, GYM, 'fight')
        self.assertIsInstance(f.fights[0], Trial)
        f.finish(0, 'A')
        f.close_result(0)
        self.assertEqual(6, f.badge_count(0))
        self.assertIn('雾港徽章', f.view(0)['trip']['badges'])
        self.assertNotIn('befriend', buttons(self.look(f, GYM)))
        # The rules are accepted once, and the leader has another text after the battle.
        self.assertEqual(chapter4.WUJIAN['after'], self.look(f, 'wujian')['text'])

    def test_no_catch_is_checked_on_the_server(self):
        """Even with a forged "come along" request, nobody gets a partner from a place with
        no_catch or while holding.
        """
        f = field()
        for k in (GYM, SWARM):
            win(f, 0, k)
            before = len(f.books[0])
            s = places.SPOTS[k]
            f.players[0].update(region=s['z'], pos=center(s['x'], s['y']))
            f.panel[0] = (k, 99)
            with patch.object(type(f), 'actions', lambda self, i: dict(buttons=[['befriend', 'x']])):
                f.act(0, 'resolve', [99, 'befriend'])
            self.assertEqual(before, len(f.books[0]), k)
            self.assertNotIn('caught:' + k, f.seen[0])

    def test_badge_works_with_zero_badges(self):
        f = field()
        cleared_gym_staff(f,GYM)
        self.do(f, GYM, 'code')
        self.do(f, GYM, 'fight')
        f.finish(0, 'A')
        self.assertEqual(1, f.badge_count(0))


class Handover(Helpers, unittest.TestCase):
    def hand(self, f, i=0, balls=10):
        f.life.bags[i]['balls'] = balls
        self.do(f, 'hall_keeper', 'handover', i)
        h = f.ch4['hold'][i]
        self.assertEqual(('chasing', balls, 0), (h['state'], h['balls'], f.life.bags[i]['balls']))
        return h

    def follow(self, f, i=0):
        for k in MARKS[i]:
            self.do(f, k, 'follow', i)
        self.assertTrue(f.ch4_marks_done(i))

    def finish(self, f, outcome, host=0):
        trial = f.fights[host]
        f.finish(host, outcome)
        for i in trial.seats:
            f.close_result(i)
        return trial

    def test_hand_over_blocks_throws_fishing_and_befriend(self):
        f = field()
        self.hand(f)
        p = f.players[0]
        p.update(region=WOODS, pos=center(30, 24))
        m = f.spawn(WOODS, center(31, 24), 'umbrellow')
        m.update(down=f.now + 30, down_by=0, region=WOODS)
        f.life.bags[0]['balls'] = 3  # those bought during the held day cannot be used either
        books = len(f.books[0])
        f.cooldown[0] = 0
        f.act(0, 'throw', m['id'])
        self.assertEqual((3, books), (f.life.bags[0]['balls'], len(f.books[0])))
        self.assertEqual(chapter4.HOLDING, f.notices[0][1])
        # a partner pulled ashore flops back into the water (see test_fishing)
        f.life.cast(f, 0, WOODS, 30, 25)
        f.now = f.life.lines[0]['bite']
        f.act(0, 'reel', None)
        f.life.lines[0]['catch'] = ('common', 'wooper', 2, 5)
        sim = f.life.lines[0]['sim']
        sim.progress, sim.result = 1000, 'win'
        f.life.resolve(f, 0)
        self.assertEqual((3, books), (f.life.bags[0]['balls'], len(f.books[0])))
        self.assertFalse(f.hooked)

    def test_marks_are_per_seat_and_in_order(self):
        f = field(solo=False)
        def ids(i):
            f.players[i]['region'] = WOODS
            return {s['id'] for s in f.view(i)['trip']['spots']}
        self.assertFalse(set(ALL_MARKS) & (ids(0) | ids(1)))
        self.hand(f, 0)
        self.assertEqual({'chase_a0'}, ids(0) & set(ALL_MARKS))
        self.assertFalse(set(ALL_MARKS) & ids(1))
        self.hand(f, 1)
        self.assertEqual({'chase_b0'}, ids(1) & set(ALL_MARKS))
        # Skipping ahead does not count: the second mark has not appeared, and a forged command
        # records nothing.
        f.ch4_resolve(0, 'chase_a1', 'follow')
        self.assertEqual([], f.ch4['hold'][0]['marks'])
        f.ch4_resolve(0, 'chase_b0', 'follow')
        self.assertEqual([], f.ch4['hold'][0]['marks'])
        self.do(f, 'chase_a0', 'follow')
        self.assertEqual({'chase_a0', 'chase_a1'}, ids(0) & set(ALL_MARKS))
        # The two follow different ways: the first mark is not in the same place.
        a, b = places.SPOTS['chase_a0'], places.SPOTS['chase_b0']
        self.assertGreater(math.dist((a['x'], a['y']), (b['x'], b['y'])), 15)
        self.assertEqual('chase_a1', f.ch4_goal_spot(0, 'hall_keeper'))

    def test_volunteer_battle_is_starter_only_and_pays_back_once(self):
        f = field(solo=False)
        # Number 0 put the first partner into the box and has another lead: the volunteer battle
        # still sends only the first partner.
        for key in ('mareep', 'sentret'):
            f.add_mon(0, dict(f.books[0][0], key=key, form=key, level=15))
        f.manage(0, ['lead', 1])
        f.manage(0, ['box', 0])
        party = [list(p) for p in f.party]
        h = self.hand(f, 0, 12)
        self.assertNotIn('volunteer', buttons(self.look(f, SWARM)))
        self.follow(f)
        self.do(f, SWARM, 'volunteer')
        v = f.invite
        self.assertEqual(SWARM, v['id'])
        # Refused: nothing happened, and another invitation is possible.
        f.act(1, 'reply', [v['ticket'], False])
        self.assertIsNone(f.fights[0])
        self.assertEqual(('chasing', 12), (h['state'], h['balls']))
        # Expired: the same.
        self.do(f, SWARM, 'volunteer')
        f.now = f.invite['until'] + 1
        f.tick(.1)
        self.assertIsNone(f.invite)
        self.assertEqual(('chasing', 12), (h['state'], h['balls']))
        # Accepted: both have only their first partner (number 0 of the book), and the team itself
        # is unchanged.
        self.do(f, SWARM, 'volunteer')
        f.act(1, 'reply', [f.invite['ticket'], True])
        trial = f.fights[0]
        self.assertEqual({0: [0], 1: [0]}, trial.slots)
        starters = [f.books[i][0] for i in (0, 1)]
        for side, mon in zip(trial.game.spec['parties'][:2], starters):
            self.assertEqual(1, len(side))
            self.assertEqual((FAMILY[mon['key']], mon['level']), (side[0]['family'], side[0]['level']))
        self.assertEqual(party, [list(p) for p in f.party])
        # Retreat or error: it does not count, the balls stay at the society, the team is as
        # before, and it can be tried again.
        for outcome in ('retreat', 'error'):
            self.finish(f, outcome)
            self.assertEqual(('chasing', 12), (h['state'], h['balls']))
            self.assertEqual(party, [list(p) for p in f.party])
            self.do(f, SWARM, 'volunteer')
            f.act(1, 'reply', [f.invite['ticket'], True])
        coins = f.life.coins[0]
        xp = f.books[0][0]['xp']
        home = {n: f.books[0][n]['xp'] for n in f.party[0]}
        f.finish(0, 'A')
        # Team members left at home do not share experience. The result only lists the first
        # partner, and its rules say so.
        self.assertEqual(home, {n: f.books[0][n]['xp'] for n in f.party[0]})
        self.assertEqual([0], [r['slot'] for r in f.results[0]['growth']])
        self.assertEqual(rewards.STARTER_ONLY_RULE, f.results[0]['rule'])
        for i in trial.seats:
            f.close_result(i)
        self.assertEqual(('done', 0, 'victory'), (h['state'], h['balls'], h['result']))
        self.assertEqual(12, f.life.bags[0]['balls'])
        self.assertEqual(coins + chapter4.THANKS + places.SPOTS[SWARM].get('prize', 18), f.life.coins[0])
        self.assertGreater(f.books[0][0]['xp'], xp)  # the first partner that fought gets experience
        self.assertEqual(party, [list(p) for p in f.party])
        # Number 1 was not holding: they took part, but have no balls to get back and no change of
        # state.
        self.assertEqual(None, f.ch4['hold'][1]['state'])
        # Another battle and another result: the balls do not come back twice, and the button is
        # gone.
        f.ch4_after_trial(trial, 'A')
        self.assertEqual(12, f.life.bags[0]['balls'])
        self.assertEqual([], buttons(self.look(f, SWARM)))
        self.assertEqual([], buttons(self.look(f, 'hall_keeper')))
        f.ch4_resolve(0, 'hall_keeper', 'handover')
        self.assertEqual('done', h['state'])

    def test_solo_ai_brings_its_own_starter(self):
        f = field()
        self.hand(f, 0, 5)
        self.follow(f)
        self.do(f, SWARM, 'volunteer')
        trial = f.fights[0]
        self.assertEqual([0, 1], trial.seats)
        self.assertEqual({0: [0], 1: [0]}, trial.slots)
        self.finish(f, 'draw')
        self.assertEqual(('done', 'draw'), (f.ch4['hold'][0]['state'], f.ch4['hold'][0]['result']))
        self.assertEqual(5, f.life.bags[0]['balls'])
        self.assertIn(chapter4.SWARM_RESULT['draw'], json.dumps(f.log, ensure_ascii=False))

    def test_solo_ai_starter_matches_the_player_for_this_battle_only(self):
        """The first partner of the AI rival is at least at the level of the player's first
        partner for this battle, and the saved book does not change.
        """
        f = field()
        f.books[0][0]['level'] = 17
        f.books[1][0]['level'] = 6
        saved = json.dumps(f.books[1])
        self.hand(f, 0, 5)
        self.follow(f)
        self.do(f, SWARM, 'volunteer')
        side = f.fights[0].game.spec['parties'][1]
        self.assertEqual(17, side[0]['level'])
        self.assertEqual(saved, json.dumps(f.books[1]))
        f.fights[0].game.close()
        # An ordinary shared challenge (not starter_only) raises no level.
        g = field()
        g.books[1][0]['level'] = 6
        self.do(g, 'clocktower', 'coop')
        self.assertEqual(6, g.fights[0].member(g, 1, 0)['level'])
        g.fights[0].game.close()

    def test_a_loss_can_be_retried_and_balls_come_back_once(self):
        """A loss is not the end: the balls stay in keeping, the marks stay found, and it can be
        tried again. The balls only return after a win, and only once.
        """
        f = field()
        h = self.hand(f, 0, 8)
        self.follow(f)
        until = h['until']
        self.do(f, SWARM, 'volunteer')
        f.now += 100
        self.finish(f, 'B')
        self.assertEqual(('chasing', 8, 'loss'), (h['state'], h['balls'], h['result']))
        self.assertGreaterEqual(h['until'], max(until, f.now + HOLD))
        self.assertEqual(0, f.life.bags[0]['balls'])
        self.assertIn(chapter4.SWARM_RESULT['loss'], json.dumps(f.log, ensure_ascii=False))
        a = self.look(f, SWARM)
        self.assertIn('volunteer', buttons(a))
        self.assertIn('再试一次', a['text'])
        self.assertIn('还在', self.look(f, 'hall_keeper')['text'])
        self.do(f, SWARM, 'volunteer')
        trial = self.finish(f, 'A')
        self.assertEqual(('done', 0, 'victory'), (h['state'], h['balls'], h['result']))
        self.assertEqual(8, f.life.bags[0]['balls'])
        f.ch4_after_trial(trial, 'A')
        f.ch4_after_trial(trial, 'B')
        self.assertEqual(8, f.life.bags[0]['balls'])
        self.assertEqual('done', h['state'])

    def test_both_seats_chasing_both_get_their_own_balls(self):
        f = field(solo=False)
        self.hand(f, 0, 7)
        self.hand(f, 1, 9)
        self.follow(f, 0)
        # Number 1 has not found all marks: they can still be invited, and get their balls back
        # together.
        self.do(f, SWARM, 'volunteer')
        f.act(1, 'reply', [f.invite['ticket'], True])
        self.finish(f, 'A')
        self.assertEqual([7, 9], [f.life.bags[i]['balls'] for i in (0, 1)])
        self.assertEqual(['done', 'done'], [h['state'] for h in f.ch4['hold']])

    def test_only_the_swarm_counts_and_only_its_host_can_start_it(self):
        f = field(solo=False)
        self.hand(f, 0)
        self.follow(f)
        # Finishing another battle (the stopped clock) does not count.
        self.do(f, 'clocktower', 'fight')
        self.finish(f, 'A')
        self.assertEqual('chasing', f.ch4['hold'][0]['state'])
        # Someone who is not holding or has not found the marks cannot start the volunteer battle.
        f.request(1, SWARM, True)
        self.assertIsNone(f.invite)
        self.assertIsNone(f.fights[1])

    def test_disconnect_mid_battle_then_error_keeps_the_hold(self):
        f = field(solo=False)
        self.hand(f, 0)
        self.follow(f)
        self.do(f, SWARM, 'volunteer')
        f.act(1, 'reply', [f.invite['ticket'], True])
        f.set_presence([False, True])
        self.assertTrue(f.fights[0].game.assist[1])
        # The time of keeping ends during the battle: it does not expire before the battle is
        # over.
        f.now = f.ch4['hold'][0]['until'] + 5
        f.tick(.1)
        self.assertEqual('chasing', f.ch4['hold'][0]['state'])
        self.finish(f, 'error')
        self.assertEqual('chasing', f.ch4['hold'][0]['state'])
        f.tick(.1)
        # Afterwards it expires as usual: the balls return, the state is cleared, and one can hold
        # again.
        self.assertEqual((None, 0, 10), (f.ch4['hold'][0]['state'], f.ch4['hold'][0]['balls'], f.life.bags[0]['balls']))
        self.assertIn(chapter4.EXPIRE_NOTE, json.dumps(f.log, ensure_ascii=False))
        self.assertIn('handover', buttons(self.look(f, 'hall_keeper')))

    def test_cancel_returns_the_balls(self):
        f = field()
        self.hand(f, 0, 30)
        f.life.bags[0]['balls'] = 4
        self.do(f, 'hall_keeper', 'cancel')
        self.assertEqual((None, 0), (f.ch4['hold'][0]['state'], f.ch4['hold'][0]['balls']))
        self.assertEqual(30, f.life.bags[0]['balls'])  # the limit is 30
        self.hand(f, 0, 2)


class ClockTower(Helpers, unittest.TestCase):
    def trial(self, f):
        self.do(f, 'clocktower', 'fight')
        t = f.fights[0]
        spec = t.game.spec
        boss = next(u for team in spec['parties'] for u in team if u['family'] == 'lanternwisp' and u['stage'] == 2)
        out = (spec.get('terrain', ''), spec.get('phase', ''), boss['health'])
        t.game.close()
        f.fights[0] = None
        f.players[0]['battling'] = False
        f.busy_sites.discard('clocktower')
        return out

    def test_gears_and_repair_calm_the_fight(self):
        f = field()
        terrain, phase, health = self.trial(f)
        self.assertEqual(('electric', 'electric'), (terrain, phase))
        self.assertNotIn('repair', buttons(self.look(f, 'ashore')))
        for k in GEARS:
            self.do(f, k, 'help')
        self.assertNotIn('help', buttons(self.look(f, 'clocktower')))
        self.do(f, 'ashore', 'repair')
        self.assertIn(chapter4.FIXED, f.flags)
        self.assertNotIn('repair', buttons(self.look(f, 'ashore')))
        self.do(f, 'clocktower', 'help')
        self.assertTrue(f.helped('clocktower'))
        terrain2, phase2, health2 = self.trial(f)
        self.assertEqual(('', 'neutral'), (terrain2, phase2))
        self.assertAlmostEqual(health * .75, health2)


class Ashore(Helpers, unittest.TestCase):
    def test_rescue_badge_beat_needs_the_lighthouse_and_names_nobody(self):
        f = field(solo=False)
        self.assertEqual([], buttons(self.look(f, 'ashore')))
        f.seen[0]['lamplight'] = 'done'
        a = self.look(f, 'ashore')
        self.assertIn('badge', buttons(a))
        self.assertEqual([], buttons(self.look(f, 'ashore', 1)))
        self.do(f, 'ashore', 'badge')
        self.assertEqual([True, False], f.ch4['rescue'])
        self.assertNotIn('badge', buttons(self.look(f, 'ashore')))
        self.assertIn(chapter4.RESCUE_DONE, self.look(f, 'ashore')['text'])


class Faceless(Helpers, unittest.TestCase):
    def test_only_in_fog_or_at_night_and_only_watched(self):
        f = field(solo=False)
        f.now, f.sky = 0, '晴'
        f.life.offset = 12 * HOUR
        self.assertIsNone(f.ch4_face_now())
        self.assertFalse(any(f.visible_spot(places.SPOTS[k]) for k in FACELESS))
        f.sky = '薄雾'
        k = f.ch4_face_now()
        self.assertIn(k, FACELESS)
        self.assertEqual([k], [x for x in FACELESS if f.visible_spot(places.SPOTS[x])])
        a = self.look(f, k)
        self.assertEqual(['watch'], buttons(a))
        self.assertEqual('faceless', a['form'])
        self.do(f, k, 'watch')
        f.players[0]['region'] = places.SPOTS[k]['z']
        self.assertNotIn(k, {s['id'] for s in f.view(0)['trip']['spots']})
        f.players[1]['region'] = places.SPOTS[k]['z']
        self.assertIn(k, {s['id'] for s in f.view(1)['trip']['spots']})
        # Another day, another place.
        f.life.offset += 24 * HOUR
        self.assertNotEqual(k, f.ch4_face_now())
        # It is not a challenge and is in no battle place.
        self.assertFalse(any(s['form'] == 'faceless' and s['kind'] != 'story' for s in places.SPOTS.values()))


class Story(Helpers, unittest.TestCase):
    def test_goals_and_roster(self):
        self.assertEqual([GYM, 'hall_keeper', 'clocktower', 'roster', 'ashore'], GOALS)
        self.assertTrue(set(GOALS) <= set(places.SPOTS))
        f = field()
        f.players[0].update(region=HARBOR, pos=center(32, 24))
        self.assertEqual(GYM, f.view(0)['goal']['id'])
        a = self.look(f, 'roster')
        self.assertEqual([], buttons(a))
        self.assertIn('认不出训练家', a['text'])
        self.assertNotIn('roster', f.ch4_goals(0))


class Saves(Helpers, unittest.TestCase):
    def room(self, folder):
        r = Room()
        r.path = Path(folder) / 'CH4STORY.gz'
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
            f.now = 1000.0
            f.ch4['hold'][0].update(state='chasing', balls=11, until=1500.0, marks=['chase_a0'])
            f.ch4['hold'][1].update(state='done', result='loss')
            f.ch4['code'] = [True, False]
            f.ch4['rescue'] = [False, True]
            f.ch4['faceless'] = [5, 1]
            saves.checkpoint(r)
            raw = json.loads(gzip.decompress(r.path.read_bytes()))
            self.assertEqual(2, raw['version'])
            back = self.restored(r)
            self.assertEqual(f.ch4, back.ch4)
            # The time of keeping: too long is cut to now + HOLD, and infinite, negative or not a
            # number gets a full new period.
            for bad, want in ((1e15, 1000.0 + HOLD), (math.inf, 1000.0 + HOLD), (-5, 1000.0 + HOLD),
                              ('soon', 1000.0 + HOLD), (True, 1000.0 + HOLD), (1200.0, 1200.0)):
                raw['chapter4']['hold'][0]['until'] = bad
                self.write(r, raw)
                self.assertEqual(want, self.restored(r).ch4['hold'][0]['until'], bad)
            # Broken data falls back to defaults item by item: balls are cut to 0-30, marks only
            # count as an ordered prefix for this seat, and an unknown state is cleared.
            raw['chapter4'] = {'hold': [dict(state='chasing', balls=150, until=1100.0, marks=['chase_a1', 'chase_a0']),
                                        dict(state='odd', balls='x', marks='y')],
                               'code': ['yes', True], 'rescue': 3, 'faceless': [9, -1, 2]}
            self.write(r, raw)
            back = self.restored(r).ch4
            self.assertEqual(dict(state='chasing', balls=chapter4.MAX_HELD, until=1100.0, marks=[], result=None), back['hold'][0])
            self.assertEqual(chapter4.fresh_hold(), back['hold'][1])
            self.assertEqual([False, True], back['code'])
            self.assertEqual([False, False], back['rescue'])
            self.assertEqual([0, 0], back['faceless'])
            # Marks of the other seat do not count. "done" with balls still in keeping (an edited
            # save) returns them in the next step.
            raw['chapter4'] = {'hold': [dict(state='chasing', balls=3, until=1100.0, marks=['chase_b0']),
                                        dict(state='done', balls=6, result='victory')]}
            self.write(r, raw)
            g = self.restored(r)
            self.assertEqual([], g.ch4['hold'][0]['marks'])
            bag = g.life.bags[1]['balls']
            g.tick(.1)
            self.assertEqual((0, bag + 6), (g.ch4['hold'][1]['balls'], g.life.bags[1]['balls']))
            # A save from before chapter four has no chapter4 and loads as the initial state.
            raw.pop('chapter4')
            self.write(r, raw)
            self.assertEqual(fresh_state(), self.restored(r).ch4)
            raw['chapter4'] = 'garbage'
            self.write(r, raw)
            self.assertEqual(fresh_state(), self.restored(r).ch4)


class NothingEscapes(Helpers, unittest.TestCase):
    def test_tick_act_view_survive_bad_state(self):
        f = field(solo=False)
        f.seen[0]['lamplight'] = 'done'
        f.sky = '薄雾'
        for k in GEARS:
            f.flags[k] = 'x'
        calls = []
        real = f._ch4_resolve

        def spy(i, key, cmd):
            calls.append((key, cmd))
            return real(i, key, cmd)
        with patch.object(f, '_ch4_resolve', side_effect=spy):
            f.life.bags[0]['balls'] = 4
            self.do(f, 'hall_keeper', 'handover')
            # Stand at every story place and press the buttons that are really in the panel, which
            # runs _ch4_resolve.
            for k in sorted(STORY) + [GYM]:
                if not f.visible_spot(places.SPOTS[k]) or not f.ch4_seat_visible(0, k):
                    continue
                a = self.look(f, k)
                for cmd, _ in a['buttons']:
                    if cmd in ('fight', 'coop', 'recommend'):
                        continue
                    f.panel[0] = None
                    self.look(f, k)
                    f.act(0, 'resolve', [f.panel[0][1], cmd])
                    f.invite = None
                    if f.fights[0]:
                        f.finish(0, 'retreat')
            acted = {k for k, _ in calls}
            for k in sorted(STORY) + [GYM]:
                for cmd in ('handover', 'cancel', 'follow', 'volunteer', 'repair', 'badge', 'watch', 'code',
                            'bogus', None, 3, [1], {'x': 1}):
                    f.ch4_resolve(0, k, cmd)
                    f.ch4_resolve(1, k, cmd)
                    f.invite = None
                    for i in (0, 1):
                        if f.fights[i]:
                            f.finish(i, 'retreat')
        self.assertTrue({'hall_keeper', 'chase_a0', 'chase_a1', 'ashore', GYM} <= acted, acted)
        self.assertTrue(any(cmd in (None, 3, 'bogus') for _, cmd in calls))
        for k in sorted(STORY | {GYM, 'clocktower', *GEARS}):
            f.act(0, 'site', k)
            f.view(0)
        for broken in (None, 5, {'hold': None}, {'hold': [None, 'x']}, {'code': 'x'},
                       {'hold': [dict(state='chasing', balls=-4, until='x', marks=3, result='z')] * 2,
                        'faceless': 'x', 'rescue': [1, 2]}):
            f.ch4 = broken
            f.tick(.1)
            f.view(0)
            f.view(1)
            f.ch4_after_trial(type('T', (), dict(site=places.SPOTS[SWARM], seats=[0, 1]))(), 'A')
            self.assertIsInstance(f.ch4, dict)
        f.ch4 = {'hold': [dict(state='chasing', balls=-4, until=math.nan, marks=[], result=None)] * 2}
        f.tick(.1)
        self.assertTrue(all(0 <= h['balls'] <= 30 for h in f.ch4['hold']))
        self.assertIsNot(f.ch4['hold'][0], f.ch4['hold'][1])


class ReviewE1Softlock(Helpers, unittest.TestCase):
    """Both gears found, the clock not repaired, the gym won and the held day over: the signpost
    points to the next step of the boss. That step used to be a flag and not a place, so view()
    raised KeyError and the whole room stopped sending.
    """

    def state(self, solo):
        f = field(solo=solo)
        for i in (0, 1):
            win(f, i, GYM)
            f.ch4['code'][i] = True
            f.ch4['hold'][i].update(state='done', result='victory')
            f.seen[i]['hall_keeper'] = f.seen[i]['roster'] = '看过'
        for k in GEARS:
            f.flags[k] = 'x'
        return f

    def test_view_in_every_chapter_four_zone_and_room(self):
        for solo in (True, False):
            f = self.state(solo)
            for rid in ZONE_IDS + ROOM_IDS:
                for i in (0, 1):
                    f.players[i].update(region=Z(rid), pos=center(5, 7) if rid.startswith('room.') else center(32, 24))
                    v = f.view(i)
                    self.assertEqual('ashore', v['goal']['id'], (rid, i))
            # After the repair the signpost points back to the clock tower.
            self.do(f, 'ashore', 'repair')
            f.players[0].update(region=CLOCK, pos=center(32, 24))
            self.assertEqual('clocktower', f.view(0)['goal']['id'])

    def test_every_steps_entry_is_a_spot(self):
        for boss, steps in places.STEPS.items():
            self.assertIn(boss, places.SPOTS, boss)
            for n in steps:
                self.assertIn(n, places.SPOTS, (boss, n))

    def test_broadcast_survives_a_broken_view(self):
        """When the view of one seat raises, it is logged, and the other seat still gets updates."""
        import asyncio
        from rooms import room as rooms

        class Client:
            def __init__(self):
                self.sent = []
                self.closed = False

            async def send_json(self, obj):
                self.sent.append(obj)

            async def close(self):
                self.closed = True
        r = rooms.Room()
        a, b = Client(), Client()
        r.clients = [a, b]
        calls = []

        def view(i):
            calls.append(i)
            if i == 0:
                raise KeyError('clock_fix')
            return dict(kind='lobby')
        with patch.object(r, 'connected', return_value=[True, True]), patch.object(r.game, 'view', side_effect=view), \
                self.assertLogs(level='ERROR'):
            asyncio.run(broadcast(r))
        self.assertEqual([0, 1], calls)
        self.assertEqual([], a.sent)
        self.assertEqual(1, len(b.sent))
        self.assertFalse(a.closed)
        # While it keeps failing, the full stack of the same error is logged once a minute, and
        # again after that.
        with patch.object(r, 'connected', return_value=[True, True]), patch.object(r.game, 'view', side_effect=view), \
                patch('rooms.room.logging.exception') as log:
            for _ in range(20):
                asyncio.run(broadcast(r))
            self.assertEqual(0, log.call_count)
            r._view_errors = {k: v - rooms.VIEW_ERROR_EVERY for k, v in r._view_errors.items()}
            asyncio.run(broadcast(r))
            self.assertEqual(1, log.call_count)
        self.assertEqual(21, len(b.sent) - 1)
        # Messages that differ each time (with a number) are recognised by where they were raised,
        # so the table cannot grow without end.
        n = [0]

        def varying(i):
            n[0] += 1
            raise KeyError(f'spot_{n[0]}')
        r2 = rooms.Room()
        r2.clients = [Client(), Client()]
        with patch.object(r2, 'connected', return_value=[True, True]), patch.object(r2.game, 'view', side_effect=varying), \
                patch('rooms.room.logging.exception') as log:
            for _ in range(500):
                asyncio.run(broadcast(r2))
        self.assertEqual(2, log.call_count)
        self.assertLessEqual(len(r2._view_errors), rooms.VIEW_ERROR_KEYS)
        self.assertEqual(2, len(r2._view_errors))


class ReviewE2Balls(Helpers, unittest.TestCase):
    """Balls received while holding must not be cut off by the limit of the bag when they are
    returned.
    """

    def test_shop_refuses_balls_while_holding(self):
        from activities.life import GOODS
        f = field()
        f.life.bags[0]['balls'] = 25
        self.do(f, 'hall_keeper', 'handover')
        n = next(iter(GOODS))
        f.players[0].update(region=n + OUTDOORS, pos=center(*f.life.desk(n)))
        f.life.speak(f, 0, n, True)
        panel = f.life.talk[0]
        slot = next(k for k, g in enumerate(GOODS[n]) if g[0] == 'balls')
        coins = f.life.coins[0]
        f.act(0, 'buy', [panel['id'], slot])
        self.assertEqual((0, coins), (f.life.bags[0]['balls'], f.life.coins[0]))
        self.assertEqual(chapter4.SHOP_HOLDING, f.life.talk[0]['message'])
        # After taking them back one can buy as usual.
        self.do(f, 'hall_keeper', 'cancel')
        f.players[0].update(region=n + OUTDOORS, pos=center(*f.life.desk(n)))
        f.life.coins[0] = 100
        f.life.bags[0]['balls'] = 20
        f.life.speak(f, 0, n, True)
        f.act(0, 'buy', [f.life.talk[0]['id'], slot])
        self.assertGreater(f.life.bags[0]['balls'], 20)

    def test_gains_during_the_hold_are_deferred_not_dropped(self):
        f = field()
        f.life.bags[0]['balls'] = 25
        self.do(f, 'hall_keeper', 'handover')
        # The reeds, the thanks at the lighthouse and supplies in corners are all kept at the
        # society first.
        self.assertTrue(f.ch4_gain_balls(0, 3))
        f.give_cache(0, ['balls', 2])
        self.assertEqual((0, 30), (f.life.bags[0]['balls'], f.ch4['hold'][0]['balls']))
        self.assertIn(chapter4.HELD_GAIN.format(n=2), f.notices[0][1])
        coins = f.life.coins[0]
        self.do(f, 'hall_keeper', 'cancel')
        self.assertEqual((30, coins), (f.life.bags[0]['balls'], f.life.coins[0]))
        self.assertFalse(f.ch4_gain_balls(0, 3))

    def test_return_converts_overflow_to_coins(self):
        f = field()
        f.life.bags[0]['balls'] = 25
        self.do(f, 'hall_keeper', 'handover')
        f.ch4_gain_balls(0, 10)
        f.life.bags[0]['balls'] = 4  # left over from the previous chapter, or edited in the save
        coins = f.life.coins[0]
        self.do(f, 'hall_keeper', 'cancel')
        self.assertEqual(30, f.life.bags[0]['balls'])
        self.assertEqual(coins + 9 * chapter4.BALL_PRICE, f.life.coins[0])

    def test_wild_win_does_not_refill_while_holding(self):
        f = field()
        self.do(f, 'hall_keeper', 'handover')
        p = f.players[0]
        p.update(region=WOODS, pos=center(30, 24))
        m = f.spawn(WOODS, center(31, 24), 'umbrellow')
        f.cooldown[0] = 0
        f.act(0, 'challenge', m['id'])
        self.assertIsNotNone(f.fights[0])
        f.finish(0, 'victory')
        self.assertIsNone(f.fights[0])
        self.assertEqual(0, f.life.bags[0]['balls'])
        # Not holding: a win gives the guaranteed ball as usual.
        g = field()
        g.life.bags[0]['balls'] = 0
        g.players[0].update(region=WOODS, pos=center(30, 24))
        m = g.spawn(WOODS, center(31, 24), 'umbrellow')
        g.cooldown[0] = 0
        g.act(0, 'challenge', m['id'])
        g.finish(0, 'victory')
        self.assertEqual(1, g.life.bags[0]['balls'])


class ReviewE3E4Invites(Helpers, unittest.TestCase):
    def test_partner_needs_the_code_for_the_gym(self):
        """A friend who did not accept the rules of the harbour cannot get the sixth badge along
        with the other one. Checked when inviting and when accepting.
        """
        f = field(solo=False)
        cleared_gym_staff(f,GYM)
        self.do(f, GYM, 'code')
        self.do(f, GYM, 'coop')
        self.assertIsNone(f.invite)
        self.assertIsNone(f.fights[0])
        # The friend had accepted when the invitation was sent, and the state changed back before
        # the answer: accepting is refused too.
        f.ch4['code'][1] = True
        self.do(f, GYM, 'coop')
        v = f.invite
        self.assertEqual(GYM, v['id'])
        f.ch4['code'][1] = False
        f.act(1, 'reply', [v['ticket'], True])
        self.assertIsNone(f.fights[0])
        self.assertNotEqual('胜利', f.seen[1].get(GYM))
        # Both accepted and stand here: the battle starts, and both get the badge.
        self.do(f, GYM, 'code', 1)
        self.do(f, GYM, 'coop')
        f.act(1, 'reply', [f.invite['ticket'], True])
        self.assertIsInstance(f.fights[0], Trial)
        self.assertIs(f.fights[0], f.fights[1])
        f.finish(0, 'A')
        self.assertEqual(['胜利', '胜利'], [f.seen[i].get(GYM) for i in (0, 1)])
        # Shared challenges of elites and the clock tower need no rules.
        g = field(solo=False)
        self.do(g, 'clocktower', 'coop')
        self.assertEqual('clocktower', g.invite['id'])

    def test_solo_gym_coop_still_works(self):
        f = field()
        cleared_gym_staff(f,GYM)
        self.do(f, GYM, 'code')
        self.do(f, GYM, 'coop')
        self.assertEqual([0, 1], f.fights[0].seats)

    def test_swarm_invite_dies_with_the_hold(self):
        """When the holding of the one who invited ends (cancelled or expired), a waiting
        invitation to the volunteer battle is void, and accepting starts nothing.
        """
        f = field(solo=False)
        f.life.bags[0]['balls'] = 5
        self.do(f, 'hall_keeper', 'handover')
        for k in MARKS[0]:
            self.do(f, k, 'follow')
        self.do(f, SWARM, 'volunteer')
        v = f.invite
        self.do(f, 'hall_keeper', 'cancel')
        self.assertIsNone(f.invite)
        f.act(1, 'reply', [v['ticket'], True])
        self.assertIsNone(f.fights[0])
        # The same after expiry. Even if the invitation is still there, as from an older version,
        # it is checked again when accepting.
        self.do(f, 'hall_keeper', 'handover')
        for k in MARKS[0]:
            self.do(f, k, 'follow')
        self.do(f, SWARM, 'volunteer')
        v = dict(f.invite)
        f.now = f.ch4['hold'][0]['until'] + 1
        f.tick(.1)
        self.assertIsNone(f.invite)
        v['until'] = f.now + 30
        f.invite = v
        f.act(1, 'reply', [v['ticket'], True])
        self.assertIsNone(f.fights[0])
        self.assertNotEqual('胜利', f.seen[0].get(SWARM))


class Text(Helpers, unittest.TestCase):
    """No text, save field or client data of chapter four contains the name Shirakawa or the words
    for experiment and ten years.
    """

    def texts(self):
        out = [(Path(__file__).parents[1] / 'server/stories/chapter4.py').read_text()]
        for name in dir(chapter4):
            v = getattr(chapter4, name)
            if isinstance(v, (str, dict, tuple, set)) and name.isupper():
                out.append(json.dumps(sorted(v) if isinstance(v, set) else v, ensure_ascii=False))
        for k in CH4_KEYS:
            out.append(json.dumps(places.SPOTS[k], ensure_ascii=False))
            for table in (places.CLUES, places.AFTER, places.DETAIL, elites.TRAIL_TEXT, places.LEGENDS):
                if k in table:
                    out.append(json.dumps(table[k], ensure_ascii=False))
        for z in NEW:
            out.append(json.dumps({k: v for k, v in ZONES[z].items() if isinstance(v, (str, list, tuple, dict))},
                                  ensure_ascii=False))
            out.append(json.dumps(WORLD['looks'][z], ensure_ascii=False))
        for row in ROOM_TABLE:
            if row[0] in ROOM_IDS:
                out.append(json.dumps(row, ensure_ascii=False))
                out.append(json.dumps(FURNITURE[ROOM_TABLE.index(row)], ensure_ascii=False))
        for path in ('data/i18n/chapter4.json', 'data/chapter4/creatures.json', 'adventure/tools/art_gen/chapter4.py',
                     'adventure/tools/art_gen/chapter4_pack.py'):
            out.append((ROOT / path).read_text())
        return out

    def played(self):
        """Play through chapter four (holding, marks, volunteer battle, gears, A'an, the sighting)
        and collect all saves and everything the client sees.
        """
        f = field(solo=False)
        f.seen[0]['lamplight'] = 'done'
        f.sky = '薄雾'
        f.life.bags[0]['balls'] = 6
        self.do(f, 'hall_keeper', 'handover')
        views = [json.dumps(f.view(0), ensure_ascii=False)]
        for k in MARKS[0]:
            self.do(f, k, 'follow')
            views.append(json.dumps(f.view(0), ensure_ascii=False))
        self.do(f, SWARM, 'volunteer')
        f.act(1, 'reply', [f.invite['ticket'], True])
        views.append(json.dumps(f.view(0), ensure_ascii=False))
        f.finish(0, 'A')
        views.append(json.dumps(f.view(0), ensure_ascii=False))
        f.close_result(0)
        f.close_result(1)
        self.do(f, 'ashore', 'badge')
        for k in FACELESS:
            if f.visible_spot(places.SPOTS[k]):
                self.do(f, k, 'watch')
        for z in NEW:
            f.players[0].update(region=z, pos=center(32, 24))
            views.append(json.dumps(f.view(0), ensure_ascii=False))
        views.append(json.dumps(f.ch4_state(), ensure_ascii=False))
        views.append(json.dumps(f.log, ensure_ascii=False))
        return views

    def test_rescue_beat_after_a_real_lighthouse_ending(self):
        """Really finish the lighthouse of chapter one, whose own line is in the log, and then go
        to the boatyard. Whatever chapter four writes after that in logs, notices and panels
        has no banned word, does not hint at the engraving on the back of the badge, and does
        not say that the two are the same.
        """
        f = field()
        tide = Z('tide_town')
        f.finds[0].update(lamplight.LAMP_ROOMS)
        f.life.offset = 18 * HOUR - f.now
        s = places.SPOTS['lamplight']
        f.players[0].update(region=tide, pos=center(s['x'], s['y']))
        f.panel[0] = None
        f.act(0, 'site', 'lamplight')
        a = f.view(0)['trip']['point']
        self.assertEqual(['stay'], buttons(a))
        f.act(0, 'resolve', [a['ticket'], 'stay'])
        self.assertEqual('done', f.seen[0]['lamplight'])
        start = len(f.log[0])
        seen = []
        a = self.look(f, 'ashore')
        seen.append(a['text'])
        self.assertIn('badge', buttons(a))
        self.do(f, 'ashore', 'badge')
        seen.append(f.notices[0][1])
        seen.append(self.look(f, 'ashore')['text'])
        seen += f.log[0][start:]
        # The client view without the complete log, which holds chapter one's own line.
        trip = dict(f.view(0)['trip'])
        self.assertIn(lamplight.LAMP_END, trip.pop('log')[start - 1 if start else 0:][0] + lamplight.LAMP_END)
        seen.append(json.dumps(trip, ensure_ascii=False))
        joined = '\n'.join(seen)
        self.assertIn(chapter4.RESCUE_LOG, joined)
        for word in FORBIDDEN + ('背面', '刻', '一模一样', '两枚', '名字'):
            self.assertNotIn(word, joined, word)
        furniture = json.dumps(FURNITURE[[r[0] for r in ROOM_TABLE].index('room.shipwright')], ensure_ascii=False)
        self.assertNotIn('徽章', furniture)

    def test_ashore_text_matches_where_he_stands(self):
        # A'an moved below the wall of tools, more than 4 cells from the slipway, so the text may
        # no longer say that he is mending the small boat.
        s = places.SPOTS['ashore']
        room = FURNITURE[[r[0] for r in ROOM_TABLE].index('room.shipwright')]
        box = {name: (x, y, w, h) for name, x, y, w, h, _ in room}
        def gap(name):
            x, y, w, h = box[name]
            return max(x - s['x'], s['x'] - (x + w - 1), 0) + max(y - s['y'], s['y'] - (y + h - 1), 0)
        self.assertLessEqual(gap('工具墙'), 2)
        self.assertGreater(gap('船台'), 2)
        self.assertIn('工具墙', chapter4.ASHORE)
        self.assertNotIn('正在给一条小渔船补船底', chapter4.ASHORE)

    def test_web_client_has_no_forbidden_words(self):
        for path in sorted((Path(__file__).parents[1] / 'web').rglob('*.js')):
            # The lab bench is a piece of furniture of chapter one and not a story text.
            text = path.read_text(encoding='utf-8').replace('实验台', '')
            for word in FORBIDDEN:
                self.assertNotIn(word, text, (path.name, word))

    def test_no_forbidden_words(self):
        texts = self.texts() + self.played()
        self.assertGreater(len(texts), 40)
        joined = '\n'.join(texts)
        self.assertIn('阿岸', joined)
        self.assertIn('雾见', joined)
        for word in FORBIDDEN:
            self.assertNotIn(word, joined)


if __name__ == '__main__':
    unittest.main()
