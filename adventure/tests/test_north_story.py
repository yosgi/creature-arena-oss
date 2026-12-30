""""The broken bridge" on the north mountain: three games, building the bridge, Skarmory,
crossing, the final choice and old saves. Can be finished alone and together without getting
stuck.
"""
import json
import subprocess
import unittest
from math import dist
from pathlib import Path
from types import SimpleNamespace

from activities.life import HOUR
from battle.encounter import member
from field.beside import covers, in_way
from field.spacing import battle_cells
from rooms.room import Room
from rooms.sending import Sending
from rooms.session import Adventure
from stories import north, north_data, north_games
from stories.north_data import (
    ACT, ARON, BIRD, CHOICE, DEN, ENDING, GATE, GO, HOME, MACHAMP, MATERIALS, MEET, MUBO, NUAN,
    PETS, QIU, SHEEP, SOUP, STAY, STEP, TANG, TIE, TRAIL, TUFTS, WIND,
)
from stories.north_games import wind_at
from world import north_map as nm
from world.maps import north_wind as ground
from world.places import SPOTS
from world.regions import GATES, MAPS, Z, cell, center, clear, neighbours, route

DT = 1/20
WEB = Path(__file__).resolve().parents[1]/'web'


def make(solo=True, at=(32, 20)):
    return played(solo, at)[1]


def message(game, i, language='zh'):
    """The message that the page of this seat gets."""
    room = Room()
    room.game = game
    room.clients[i] = SimpleNamespace(language=language, closed=False)
    return Sending(room, i).message()


def played(solo=True, at=(32, 20)):
    game = Adventure()
    game.solo = solo
    game.open_picker()
    game.choose(0, [0])
    game.choose(1, [1])
    f = game.field
    for i, p in enumerate(f.players):
        p.update(region=WIND, pos=center(at[0]+i, at[1]), name='甲乙'[i])
        f.panel[i] = None
        f.seen[i][MEET] = 1
    f.flags['north_met'] = 1
    f.tide_story['active'] = False
    return game, f


def run(f, seconds, each=None):
    for _ in range(int(seconds/DT)):
        if each:
            each()
        f.tick(DT)


def put(f, i, x, y):
    f.stop(i)
    f.players[i]['pos'] = center(x, y)


def tap(f, i, key=ACT):
    f.trip_action(i, 'site', key)


def verb(f, i):
    return next((s['label'] for s in f.trip_view(i)['spots'] if s['id'] == ACT), '')


def pick(f, i, cmd):
    f.resolve(i, [f.panel[i][1], cmd])


def finish_gather(f):
    for k in MATERIALS:
        f.flags[k] = '有了'
    f.flags[HOME] = '012'


def win(f, i, key=BIRD, outcome='A', team=False):
    f.request(i, key, team)
    trial = f.fights[i]
    f.finish_trial(trial, outcome)
    for n in trial.seats:
        if f.results[n]:
            f.close_result(n)


class Map(unittest.TestCase):
    def test_every_gate_is_reachable_while_the_bridge_is_broken(self):
        f = make()
        walls = f.walls(0, WIND)
        self.assertTrue(nm.BRIDGE <= walls)
        for g in GATES[WIND]:
            self.assertTrue(route(center(32, 24), center(g['x'], g['y']), WIND, True, walls),
                            g['name'])
        for k, s in SPOTS.items():
            if s['z'] == WIND and k != ACT:
                # Nobody walks into a person; there is a place beside them instead.
                at = (s['x'], s['y'])
                goals = neighbours(*at) if at in f.people_cells(WIND) or at == tuple(f.north_machamp()) else [at]
                self.assertTrue(any(route(center(32, 24), center(*q), WIND, True, walls) for q in goals), k)

    def test_nobody_stands_before_the_face_of_machamp_and_nobody_is_shut_in(self):
        f = make()
        here = tuple(f.north_machamp())
        self.assertIn(here, f.walls(0, WIND))
        put(f, 0, *here)
        self.assertNotIn(here, f.walls(0, WIND))

    def test_whoever_speaks_to_mubo_at_once_still_sees_the_opening_first(self):
        """The way "go now" leads: straight to him, with the button pressed again and again on arrival."""
        for solo in (True, False):
            for wait in (0, 3, 6.5):
                with self.subTest(solo=solo, wait=wait):
                    f = make(solo, at=(35, 18))
                    f.flags.pop('north_met')
                    for i in (0, 1):
                        f.seen[i].pop(MEET)
                    run(f, wait)
                    pages = []
                    for _ in range(100):
                        if f.panel[0]:
                            pages.append(f.panel[0][0])
                            break
                        f.act(0, 'site', MUBO)
                        run(f, .1)
                    self.assertEqual([MEET], pages)
                    f.act(0, 'dismiss', None)
                    f.act(1, 'dismiss', None)
                    run(f, 1)
                    f.act(0, 'site', MUBO)
                    run(f, 1)
                    self.assertIn('还差', str(f.actions(0)['text']))

    def test_no_button_for_mubo_while_machamp_tries_once_more(self):
        """It was lit for four seconds, and pressing it did nothing."""
        for solo in (True, False):
            f = make(solo, at=(35, 18))
            f.flags.pop('north_met')
            for i in (0, 1):
                f.seen[i].pop(MEET)
            lit = lambda: any(s['id'] == MUBO for s in f.trip_view(0)['spots'])
            shown = 0
            while not f.panel[0]:
                f.tick(.1)
                self.assertLess(shown, 80)
                if f.n_show:
                    shown += 1
                    self.assertFalse(lit())
            self.assertGreater(shown, 30)
            for i in (0, 1):
                f.panel[i], f.unread[i] = None, []
            run(f, .2)
            self.assertTrue(lit())

    def test_the_way_to_machamp_ends_beside_it_and_opens_the_talk(self):
        f = make(at=(32, 20))
        f.trip_action(0, 'site', MACHAMP)
        run(f, 6)
        self.assertIn(tuple(cell(f.players[0]['pos'])), {(29, 16), (31, 16)})
        self.assertEqual(MACHAMP, f.panel[0][0])

    def test_machamp_ends_the_walk_where_nobody_stands(self):
        for at, friend in (((32, 8), (31, 17)), ((31, 17), (32, 8)), ((30, 7), (34, 7)), ((30, 8), (35, 8)), ((31, 7), (33, 7))):
            f = make(False)
            f.flags.update({STEP: 'walk', 'north_nest': 1})
            put(f, 0, *at)
            put(f, 1, *friend)
            f.n_walk = 22.3
            run(f, 2)  # time for whoever still goes out of the way
            rest = f.north_machamp()
            for p in f.players:
                self.assertGreaterEqual(dist(p['pos'], center(*rest)), 48, (at, friend, rest))
            self.assertEqual(rest, tuple(f.trip_view(0)['north']['rest']))
            self.assertIn(rest, f.walls(0, WIND))
            self.assertTrue(route(center(32, 8), center(32, 6), WIND, True, f.walls(0, WIND)))

    def test_nobody_stands_where_the_three_walk(self):
        """Every place at the two bridge heads, alone and for two: before they start the way is free (field/beside.py)."""
        from field.beside import off_line
        from stories.north_stage import CROSSING
        for solo in (True, False):
            for at, friend in (((32, 14), (33, 14)), ((32, 14), (32, 8)), ((32, 15), (32, 14)), ((30, 15), (35, 17)), ((36, 17), (33, 7)), ((33, 8), (35, 6)), ((29, 16), (30, 15))):
                f = make(solo)
                f.flags.update({STEP: 'walk', 'north_nest': 1})
                put(f, 0, *at)
                put(f, 1, *friend)
                begun = 0
                while not f.n_walk:
                    f.tick(DT)
                    begun += DT
                    self.assertLess(begun, 4.5, (at, friend))
                self.assertIn(f.north_step(), 'walk')
                run(f, 2)
                for p in f.players[:1 if solo else 2]:
                    for line in CROSSING:
                        for a, b in zip(line, line[1:]):
                            self.assertGreaterEqual(off_line(p['pos'], a, b), 22, (solo, at, friend, p['pos']))

    def test_the_eleventh_snowman_stays_once_it_is_rolled(self):
        f = make()
        seen = []
        for step in ('gather', 'rope', 'bird', 'beam', 'nail', 'walk', 'soup', 'done'):
            f.flags[STEP] = step
            seen.append(f.north_snowmen())
        self.assertEqual([9, 9, 9, 10, 10, 10, 11, 11], seen)

    def test_the_gorge_cannot_be_entered_and_the_bridge_opens(self):
        f = make()
        rows = MAPS[WIND]['rows']
        for y, row in enumerate(rows):
            for x, kind in enumerate(row):
                if kind == 'V':
                    self.assertFalse(clear(center(x, y), WIND))
        long = len(route(center(32, 16), center(32, 7), WIND, True, f.walls(0, WIND)))
        f.flags[STEP] = 'soup'
        short = len(route(center(32, 16), center(32, 7), WIND, True, f.walls(0, WIND)))
        self.assertLess(short, long)
        self.assertTrue(nm.BRIDGE <= f.wild_walls(WIND))

    def test_quiet_zones_have_no_wild_spawns(self):
        from world.regions import SITES
        self.assertFalse([s for s in SITES[WIND] if ground.quiet(*cell(s))])
        self.assertIn((30, 15), battle_cells(WIND))


class Sheep(unittest.TestCase):
    def herd(self, f, seats):
        """Herd like a person: go around the farthest sheep and push it towards the gate, call for
        the gate when the sheep is there, and have it closed once the sheep is in.
        """
        player = f.players[seats[0]]
        for n in range(int(240/DT)):
            if QIU in f.flags:
                return n*DT
            out = [s for s in f.n_sheep if not f.north_penned(s['pos'])]
            if out:
                s = min(out, key=lambda s: dist(s['pos'], north_data.HATCH))
                a = north_games.toward(north_data.HATCH, s['pos'])
                goal = north_games.step(s['pos'], a, 52)
                p = player['pos']
                if dist(p, goal) > 6:
                    # Straight there, and round whoever stands in the way.
                    for turn in (0, .8, -.8, 1.6, -1.6):
                        ahead = north_games.step(p, north_games.toward(p, goal)+turn, 90*DT)
                        if clear(ahead, WIND, f.walls(0, WIND)):
                            player['pos'] = ahead
                            break
            want = any(dist(s['pos'], north_data.HATCH) < 90 for s in out)
            if want != f.n_gate and f.now-f.n_gate_at > .8:
                if len(seats) > 1:
                    tap(f, seats[1], GATE)
                else:
                    tap(f, 0, ACT if verb(f, 0) else GATE)
            f.tick(DT)
        return None

    def test_one_player_can_herd_with_a_partner_at_the_gate(self):
        f = make(at=(24, 18))
        self.assertEqual('喊开门', verb(f, 0))
        f.flags[QIU+'_met'] = 1
        took = self.herd(f, [0])
        self.assertIsNotNone(took, [s['pos'] for s in f.n_sheep])
        self.assertEqual(QIU, f.panel[0][0])
        self.assertTrue(f.visible_spot(SPOTS[SHEEP]))

    def test_nobody_is_asked_to_shout_at_the_bridge_or_the_crossroads(self):
        for at in ((29, 17), (32, 14), (32, 22)):
            self.assertNotEqual('喊开门', verb(make(at=at), 0), at)

    def test_two_players_split_the_work(self):
        f = make(False, at=(24, 18))
        put(f, 1, 19, 17)
        self.assertEqual('', verb(f, 0))
        self.assertIsNotNone(self.herd(f, [0, 1]))

    def test_a_long_wild_fight_does_not_scatter_the_sheep(self):
        f = make()
        f.n_sheep[0]['pos'] = center(15, 17)
        f.fights[0] = object()
        for _ in range(int(20/DT)):
            f.tick_north(DT)
        f.fights[0] = None
        self.assertTrue(f.north_penned(f.n_sheep[0]['pos']))

    def test_an_open_gate_lets_a_sheep_out(self):
        f = make(at=(30, 21))
        f.n_sheep[0]['pos'] = center(15, 17)
        f.north_gate()
        run(f, 5)
        self.assertTrue(f.north_penned(f.n_sheep[0]['pos']))
        out = set()
        run(f, 21, lambda: out.add(f.north_penned(f.n_sheep[0]['pos'])))
        self.assertIn(False, out)  # quiet for a while first, but not for ever (it may stroll back in)

    def test_leaving_starts_the_household_again(self):
        f = make(at=(24, 18))
        f.n_sheep[0]['pos'] = center(15, 17)
        for p in f.players:
            p['region'] = 9
            p['pos'] = center(32, 24)
        run(f, 11)
        self.assertEqual(center(*north_data.SHEEP_START[0]), f.n_sheep[0]['pos'])


    def test_she_tells_how_to_herd_before_they_can_call_for_the_gate(self):
        f = make(at=(20, 22))
        self.assertEqual('', verb(f, 0))
        put(f, 0, 24, 18)
        self.assertEqual('喊开门', verb(f, 0))
        put(f, 0, 20, 22)
        tap(f, 0, QIU)
        self.assertEqual(QIU, f.panel[0][0])
        f.panel[0] = None
        self.assertEqual('喊开门', verb(f, 0))


class Trail(unittest.TestCase):
    def test_follow_the_bites_then_lure_with_the_pot(self):
        f = make()
        put(f, 0, 55, 19)
        tap(f, 0, TIE)
        self.assertEqual(TIE, f.panel[0][0])
        f.panel[0] = None
        for n, key in enumerate(TRAIL):
            s = SPOTS[key]
            put(f, 0, s['x'], s['y'])
            tap(f, 0, key)
            self.assertEqual(5 if n == 3 else n+2, f.north_trail())
        self.assertEqual('放下铁锅', verb(f, 0))
        # Grabbing it: it runs to the next crack in the rock.
        put(f, 0, *north_data.NOOKS[0])
        tap(f, 0, DEN)
        self.assertEqual('dash', f.n_aron['mode'])
        run(f, 4)
        put(f, 0, 49, 30)
        tap(f, 0)
        self.assertEqual('拿起铁锅', verb(f, 0))
        run(f, 3)
        self.assertEqual('hide', f.n_aron['mode'])  # too close, so it does not come out
        put(f, 0, 49, 25)
        run(f, 14)
        self.assertEqual('full', f.n_aron['mode'])
        self.assertEqual(north_data.NAILS, len(f.n_loot))
        for nail in list(f.n_loot):
            self.assertTrue(clear(nail[:2], WIND, f.walls(0, WIND)))
            f.players[0]['pos'] = nail[:2]
            run(f, .2)
        self.assertEqual(6, f.north_trail())
        self.assertIn(['aron', 0, 1.33, 88], f.trip_view(0)['escorts'])
        put(f, 0, 55, 19)
        tap(f, 0, TIE)
        pick(f, 0, 'back')
        self.assertIn(TIE, f.flags)
        self.assertTrue(f.visible_spot(SPOTS[ARON]))


class Pot(unittest.TestCase):
    """Where Aron eats nobody stands in the pot: neither a trainer, nor the companion, nor a partner."""

    def eating(self, solo):
        f = make(solo)
        f.flags['north_trail'] = 5
        put(f, 0, 49, 30)
        f.n_pot = list(f.players[0]['pos'])
        f.n_aron.update(mode='eat', t=f.now, pos=[f.n_pot[0]+15, f.n_pot[1]], moving=False)
        return f

    def test_trainers_step_out_of_it(self):
        for solo in (True, False):
            for off in ((0, 0), (6, -4)):
                f = self.eating(solo)
                for i in (0, 1):
                    f.stop(i)
                    f.players[i]['pos'] = [f.n_pot[0]+off[0]*(1-2*i), f.n_pot[1]+off[1]]
                run(f, 2.5)
                self.assertEqual('eat', f.n_aron['mode'])
                aside = f.asides['north_pot'][1]
                for i in (0, 1):
                    self.assertFalse(in_way(f.players[i]['pos'], aside), (solo, off, i, f.players[i]['pos'], f.n_pot))

    def test_partners_leave_it_too_and_only_while_it_eats(self):
        for solo in (True, False):
            f = self.eating(solo)
            run(f, .5)
            keep = f.clear_view(WIND)
            u, v = f.n_pot
            self.assertEqual([[], [[[round(u), round(v)], [round(u+15), round(v)]]]], keep)
            code = """
import { kept, step } from '%s'
const own = %s, pot = %s, out = []
for (const from of [pot, [pot[0] + 8, pot[1] + 2], [pot[0] + 20, pot[1]]]) {
  let g = {pos: from, anchor: own, trail: [own], length: 40, face: 0, moving: false, motionTime: 0, headingAt: from, walkPhase: 0, idlePhase: 0}
  const {at, near} = kept(%s, own)
  for (let k = 0; k < 150; k++) g = step(0, at, own, false, g, [], near, () => true, .033) || g
  out.push(Math.min(...[at, ...near].map(q => Math.hypot(g.pos[0] - q[0], g.pos[1] - q[1]))))
}
console.log(JSON.stringify(out))""" % ((WEB/'world/aside.js').as_uri(), json.dumps([u-50, v]), json.dumps([u, v]), json.dumps(keep))
            out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True)
            self.assertEqual(0, out.returncode, out.stderr[-800:])
            for gap in json.loads(out.stdout):
                self.assertGreater(gap, 18)
            f.n_aron['mode'] = 'full'
            run(f, 2)
            self.assertIsNone(f.clear_view(WIND))


class Tufts(unittest.TestCase):
    def escort(self, f, shield):
        """Lead the three back to the tea stall. shield: stand on the windward side before each
        gust.
        """
        blown = 0
        for n, key in enumerate(TUFTS):
            for _ in range(int(150/DT)):
                if n in f.north_homed():
                    break
                t = f.n_tufts[n]
                phase, dx, dy, *_ = f.north_wind()
                p = f.players[0]
                if t['mode'] == 'roam':
                    p['pos'] = [t['pos'][0]+20, t['pos'][1]]
                    tap(f, 0, key)
                elif phase in ('warn', 'gust'):
                    if shield and t['mode'] != 'blown':
                        p['pos'] = [t['pos'][0]-dx*26, t['pos'][1]-dy*26]
                else:
                    way = f.north_route = route(p['pos'], center(*nm.TEA), WIND, True,
                                                f.walls(0, WIND))
                    if way:
                        p['pos'] = north_games.step(p['pos'], north_games.toward(p['pos'], way[-1]),
                                                    min(dist(p['pos'], way[-1]), 80*DT))
                before = t['mode']
                f.tick(DT)
                blown += before != 'blown' and t['mode'] == 'blown'
            self.assertIn(n, f.north_homed())
        return blown

    def test_standing_upwind_keeps_them_in_place(self):
        f = make(at=(16, 32))
        self.assertEqual(0, self.escort(f, True))
        run(f, 4)
        self.assertIn(NUAN, f.flags)
        self.assertEqual(NUAN, f.panel[0][0])
        self.assertTrue(f.visible_spot(SPOTS[PETS]))

    def test_without_shelter_they_are_blown_but_still_get_home(self):
        self.assertGreater(self.escort(make(at=(16, 32)), False), 0)

    def test_wind_warns_before_it_hits(self):
        seen = [wind_at(n/10)[0] for n in range(0, 220)]
        first = seen.index('gust')
        self.assertEqual('warn', seen[first-1])
        self.assertGreaterEqual(seen[:first].count('warn'), 24)
        self.assertEqual({'calm'}, {wind_at(n/10, True)[0] for n in range(220)})


class Bridge(unittest.TestCase):
    def test_solo_from_materials_to_a_partner(self):
        f = make(at=(31, 16))
        finish_gather(f)
        tap(f, 0, MACHAMP)
        pick(f, 0, 'begin')
        self.assertEqual('rope', f.north_step())
        put(f, 0, 32, 15)
        self.assertEqual('抛绳', verb(f, 0))
        self.assertEqual('build', f.trip_view(0)['north']['helper'][4])
        run(f, .75)
        tap(f, 0)
        run(f, 1.6)
        self.assertEqual('tie', f.trip_view(0)['north']['rope'][0])  # it winds itself round the post first
        run(f, 2)
        self.assertEqual('bird', f.north_step())
        self.assertIsNone(f.panel[0])  # nobody is stopped by a page while they build
        put(f, 0, 32, 20)
        tap(f, 0, BIRD)
        self.assertIn('fight', [b[0] for b in f.actions(0)['buttons']])
        win(f, 0, outcome='B')
        self.assertEqual('bird', f.north_step())
        self.assertLess(f.north_site(dict(SPOTS[BIRD]))['power'], north_data.POWER)
        win(f, 0)
        self.assertEqual('beam', f.north_step())
        self.assertIsNone(f.panel[0])
        put(f, 0, 32, 15)
        run(f, 1)
        self.assertEqual('nest', f.trip_view(0)['north']['show'][0])
        self.assertEqual('', verb(f, 0))  # the nest is looked at first
        run(f, north_data.NEST_TIME)
        self.assertIn('north_nest', f.flags)
        run(f, 20)
        self.assertEqual('beam', f.north_step())  # the last bit takes a hand of theirs
        tap(f, 0)
        run(f, 25)  # a tilted one still goes up, only slowly
        self.assertIn(f.north_step(), ('nail', 'walk', 'soup'))
        for _ in range(80):
            if f.north_step() != 'nail':
                break
            tap(f, 0)
            run(f, .5)
        self.assertEqual('walk', f.north_step())
        self.assertTrue(nm.BRIDGE <= f.walls(0, WIND))
        run(f, 6)
        self.assertGreater(f.trip_view(0)['north']['walk'], 5)
        run(f, north_data.WALK_TIME-5)
        self.assertEqual('soup', f.north_step())
        self.assertIn('bridge', f.flags)
        self.assertTrue(f.open_track('bridge'))
        self.assertFalse(nm.BRIDGE & f.walls(0, WIND))
        put(f, 0, 46, 6)
        tap(f, 0, SOUP)
        pick(f, 0, GO)
        self.assertEqual(ENDING, f.panel[0][0])
        self.assertEqual(1, sum(m.get('bond') == 'bridge' for m in f.books[0]))
        f.north_join(0)
        self.assertEqual(1, sum(m.get('bond') == 'bridge' for m in f.books[0]))
        self.assertFalse(f.visible_spot(SPOTS[MACHAMP]))
        self.assertTrue(f.keepsake(0, 'north_scarf'))

    def test_the_bridge_waits_for_a_hand_of_theirs(self):
        """Alone, whoever only stood beside Machamp saw the bridge finish itself."""
        for solo, seats in ((True, [(31, 16)]), (True, [(32, 8)]), (False, [(32, 14), (32, 8)]), (False, [(31, 16), (10, 40)])):
            with self.subTest(solo=solo, seats=seats):
                f, told = make(solo), []
                finish_gather(f)
                f.flags.update({STEP: 'beam', 'north_nest': 1})
                f.north_reset()
                for i, q in enumerate(seats):
                    put(f, i, *q)
                notice = f.notice
                f.notice = lambda i, text, *a: (told.append((i, str(text))), notice(i, text, *a))
                run(f, 60)
                self.assertEqual('beam', f.north_step())
                self.assertIn((0, north_games.BEAM_HINT), told)
                self.assertLess(len(told), 14)  # now and then
                tap(f, 0)
                run(f, 30)
                self.assertEqual('nail', f.north_step())
                done = f.n_nail['done']
                run(f, 60)
                self.assertEqual('nail', f.north_step())
                self.assertLessEqual(f.n_nail['done'], done+1)  # at most the one of the partner
                self.assertIn((0, north_games.NAIL_HINT), told)
                for _ in range(200):
                    if f.north_step() != 'nail':
                        break
                    tap(f, 0)  # the friend may just stand there: Machamp helps out for them
                    run(f, .5)
                self.assertEqual('walk', f.north_step())

    def test_whoever_presses_gets_on_from_either_side(self):
        """The first nail is one of the south: whoever pressed in the north, beside a friend who only looked round,
        got nowhere for ever, and the friend was never told."""
        for step, limit in (('beam', 30), ('nail', 40)):
            for hand in (0, 1):
                with self.subTest(step=step, hand=hand):
                    f, told = make(False), []
                    finish_gather(f)
                    f.flags.update({STEP: step, 'north_nest': 1})
                    f.north_reset()
                    put(f, 0, 31, 16)
                    put(f, 1, 32, 8)
                    notice = f.notice
                    f.notice = lambda i, text, *a: (told.append((i, str(text))), notice(i, text, *a))
                    for _ in range(limit*2):
                        if f.north_step() != step:
                            break
                        f.pressed_at = [f.now]*2  # the friend is there, and moves
                        tap(f, hand)
                        run(f, .5)
                    self.assertNotEqual(step, f.north_step())
                    if step == 'nail':
                        self.assertIn((1-hand, north_games.NAIL_HINT), told)
                        self.assertNotIn((hand, north_games.NAIL_HINT), told)  # it is not their turn

    def test_only_whoever_has_the_turn_is_told(self):
        f, told = make(False), []
        finish_gather(f)
        f.flags.update({STEP: 'nail', 'north_nest': 1})
        f.north_reset()
        put(f, 0, 31, 16)
        put(f, 1, 32, 8)
        notice = f.notice
        f.notice = lambda i, text, *a: (told.append((i, str(text))), notice(i, text, *a))
        run(f, 40)
        self.assertEqual({(0, north_games.NAIL_HINT)}, set(told))
        self.assertIn(len(told), (2, 3))
        tap(f, 0)
        told.clear()
        run(f, 6)
        self.assertEqual([(1, north_games.NAIL_HINT)], told)

    def test_your_turn_is_taken_back_when_the_turn_passes_on(self):
        for how in ('friend', 'partner'):  # who is told may also not have hammered themselves
            with self.subTest(how=how):
                f = make(False)
                finish_gather(f)
                f.flags.update({STEP: 'nail', 'north_nest': 1})
                f.north_reset()
                put(f, 0, 31, 16)
                put(f, 1, 32, 8 if how == 'friend' else 16)
                run(f, 5)
                self.assertEqual(north_games.NAIL_HINT, f.notices[0][1])
                if how == 'friend':
                    f.n_nail.update(done=1, t=f.now)
                else:
                    self.assertEqual(north_games.NAIL_HINT, f.notices[1][1])
                    tap(f, 1)
                f.tick(.05)
                self.assertNotEqual(north_games.NAIL_HINT, f.notices[0][1])

    def test_both_see_whose_blow_is_next(self):
        """One arrow in the colour of 1P went from side to side, and both buttons looked the same."""
        for south in (0, 1):
            with self.subTest(south=south):
                f = make(False)
                finish_gather(f)
                f.flags.update({STEP: 'nail', 'north_nest': 1})
                f.north_reset()
                put(f, south, 31, 16)
                put(f, 1-south, 32, 8)
                run(f, .3)
                for blow in range(4):
                    now = south if blow % 2 == 0 else 1-south
                    self.assertEqual(blow, f.n_nail['done'])
                    self.assertEqual('敲一下', str(verb(f, now)))
                    self.assertEqual('等%s敲' % f.players[now]['name'], str(verb(f, 1-now)))
                    self.assertEqual([now]*2, [f.trip_view(i)['north']['turn'] for i in (0, 1)])
                    tap(f, now)
                    run(f, .4)

    def test_who_hammers_at_an_empty_end_is_named(self):
        f = make()
        finish_gather(f)
        f.flags.update({STEP: 'nail', 'north_nest': 1})
        f.north_reset()
        put(f, 0, 31, 16)
        run(f, .3)
        tap(f, 0)
        self.assertEqual(('等小火龙敲', -1), (str(verb(f, 0)), f.trip_view(0)['north']['turn']))
        put(f, 0, 32, 8)
        run(f, 2)
        if f.trip_view(0)['north']['turn'] == 0:
            tap(f, 0)
        self.assertEqual('等怪力敲', str(verb(f, 0)))

    def herd(self, solo):
        f = make(solo)
        f.flags.update({north_data.QIU+'_met': 1, 'north_met': 1, STEP: 'gather'})
        f.north_reset()
        put(f, 0, 25, 18)
        if not solo:
            put(f, 1, 27, 20)
        run(f, .2)
        f.n_sheep[0].update(pos=center(14, 18))
        f.n_gate, f.n_gate_at = True, f.now
        return f

    def test_a_sheep_in_the_pen_stays_quiet_for_a_while(self):
        """With the gate open the ones inside were out again within seconds."""
        for solo, calm in ((True, 20), (False, 9)):
            with self.subTest(solo=solo):
                f = self.herd(solo)
                run(f, calm-1.5)
                self.assertFalse(f.n_sheep[0]['slip'])
                self.assertTrue(f.north_penned(f.n_sheep[0]['pos']))
                run(f, 4)
                self.assertTrue(f.n_sheep[0]['slip'] or not f.north_penned(f.n_sheep[0]['pos']))  # but not for ever

    def test_the_partner_stays_at_the_gate_and_hears_the_call(self):
        """It went off to play when its trainer was a little away, and the button went with it."""
        f = self.herd(True)
        for x, y in ((21, 20), (29, 21), (30, 16), (32, 19)):
            put(f, 0, x, y)
            run(f, .1)
            self.assertEqual('gate', (f.trip_view(0)['north'].get('helper') or [0]*5)[4], (x, y))
            self.assertEqual('喊关门', str(verb(f, 0)), (x, y))
        for k in (MUBO, 'stone', TUFTS[1]):  # but beside somebody or something the button is theirs
            put(f, 0, SPOTS[k]['x'], SPOTS[k]['y']+1)
            self.assertNotEqual('喊关门', str(verb(f, 0)), k)
        put(f, 0, 29, 21)
        tap(f, 0)
        self.assertFalse(f.n_gate)
        self.assertEqual('gate', f.trip_view(0)['north']['helper'][4])  # a sheep is in: it goes on

    def test_the_journal_leads_to_the_work_and_not_to_who_asked_for_it(self):
        f = make()
        f.flags.update({north_data.QIU+'_met': 1, 'north_met': 1, STEP: 'gather'})
        self.assertEqual('north_pen', north.goal_location(f, 0, north_data.QIU)['id'])
        f.flags[NUAN+'_met'] = 1
        self.assertIn(north.goal_location(f, 0, NUAN)['id'], north_data.TUFTS)
        f.n_tufts[0].update(mode='follow', seat=0)
        self.assertEqual(NUAN, north.goal_location(f, 0, NUAN)['id'])  # it follows: back to the tea house
        finish_gather(f)
        for step in ('rope', 'beam', 'nail'):
            f.flags[STEP] = step
            goal = f.view(0)['goal'] if hasattr(f, 'view') else f.travel_view(0)['goal']
            self.assertEqual(('north_bridge', north.cell(north.SOUTH)), (goal['id'], (goal['x'], goal['y'])))

    def test_the_rope_does_not_tie_itself_when_one_page_is_back_first(self):
        """After a reload Machamp threw three times and the third was caught, all without a key."""
        for why in ('offline', 'away'):
            with self.subTest(why):
                f = make(False)
                finish_gather(f)
                f.flags[STEP] = 'rope'
                f.north_reset()
                put(f, 0, 31, 16)
                put(f, 1, 32, 8)
                for _ in range(600):  # one minute
                    f.offline[0] = why == 'offline'
                    f.pressed_at[:] = [f.now if why == 'offline' else -999, f.now]
                    run(f, .1)
                self.assertEqual('rope', f.north_step())
                for _ in range(80):  # the next one lies at their feet: their own key takes it
                    f.pressed_at[1] = f.now
                    if str(verb(f, 1)) == '接住':
                        tap(f, 1)
                    run(f, .1)
                self.assertEqual('bird', f.north_step())

    def test_the_last_blow_does_not_open_the_old_post(self):
        """The key of the last blow opened the carving over the bridge while Mubo walked across it."""
        f = make(False)
        finish_gather(f)
        put(f, 0, 29, 9)
        for step, seen in (('beam', True), ('nail', False), ('walk', False), ('soup', True), ('done', True)):
            f.flags[STEP] = step
            self.assertEqual(seen, f.north_visible(north_data.CARVE), step)

    def test_two_players_catch_and_take_turns(self):
        f = make(False)
        finish_gather(f)
        put(f, 0, 32, 15)
        put(f, 1, 33, 16)
        f.flags[STEP] = 'rope'
        run(f, .1)
        # Both in the south: the partner in front runs over, so nobody has to wait for a friend to walk round.
        self.assertEqual('抛绳', verb(f, 0))
        self.assertEqual('build', f.trip_view(0)['north']['helper'][4])
        put(f, 1, 32, 8)
        run(f, .5)
        f.n_rope['t'] = f.now-.75
        tap(f, 0)
        run(f, .6)
        self.assertEqual('接住', verb(f, 1))
        self.assertNotIn('helper', f.trip_view(0)['north'])
        tap(f, 1)
        run(f, 2)
        self.assertEqual('bird', f.north_step())
        f.panel[:] = [None, None]
        f.flags[STEP] = 'nail'
        f.north_reset()
        run(f, .4)
        tap(f, 1)
        self.assertEqual(0, f.n_nail['done'])  # hammering too early only hits a finger
        tap(f, 0)
        run(f, .4)
        tap(f, 1)
        self.assertEqual(2, f.n_nail['done'])

    def test_a_missed_throw_never_blocks(self):
        f = make()
        finish_gather(f)
        f.flags[STEP] = 'rope'
        put(f, 0, 32, 15)
        for _ in range(3):
            f.n_rope['t'] = f.now
            tap(f, 0)
            run(f, 4.5)
        self.assertEqual('bird', f.north_step())

    def test_walk_waits_for_someone_to_watch(self):
        f = make()
        f.flags[STEP] = 'walk'
        put(f, 0, 32, 16)
        run(f, 8)
        put(f, 0, 32, 40)
        run(f, 2)
        self.assertEqual(0, f.n_walk)
        self.assertNotIn('bridge', f.flags)

    def test_the_two_must_agree_and_may_change_their_minds(self):
        f = make(False, at=(45, 6))
        f.flags.update({STEP: 'soup', 'bridge': '通了'})
        for i in (0, 1):
            put(f, i, 45+i*2, 6)
            tap(f, i, SOUP)
        pick(f, 0, GO)
        pick(f, 1, STAY)
        self.assertEqual('soup', f.north_step())
        tap(f, 0, SOUP)
        pick(f, 0, STAY)
        self.assertEqual((STAY, 'done'), (f.flags[CHOICE], f.north_step()))
        self.assertFalse(f.shared_story_claimed('bridge'))
        f.panel[:] = [None, None]
        run(f, .3)
        x, y = f.north_machamp()
        put(f, 1, x, y+1)
        tap(f, 1, MACHAMP)
        self.assertEqual({'pat', 'fight', 'coop', 'join'}, {b[0] for b in f.actions(1)['buttons']})
        pick(f, 1, 'join')
        self.assertTrue(f.story_claimed(1, 'bridge'))
        self.assertEqual(GO, f.flags[CHOICE])


class SuggestedTeam(unittest.TestCase):
    def test_whoever_presses_it_before_skarmory_changes_only_their_own_team(self):
        for seat in (0, 1):
            with self.subTest(seat=seat):
                f = make(False)
                f.flags.update(dict.fromkeys(MATERIALS, '1'), north_met=1, north_step='bird')
                f.north_reset()
                for i in (0, 1):
                    for root in ('charmander', 'mareep', 'machop'):
                        f.add_mon(i, member(root, 20, WIND))
                    f.party[i][:] = [0]
                    f.sync_lead(i)
                at = SPOTS[BIRD]
                put(f, 0, at['x'], at['y']+2)
                put(f, 1, at['x']+1, at['y']+2)
                f.act(0, 'site', BIRD)
                run(f, 1)
                self.assertEqual([BIRD]*2, [p and p[0] for p in f.panel])  # the friend reads the same page
                self.assertIn('recommend', [cmd for cmd, *_ in f.point_of(seat)['buttons']])
                mine, theirs, lead = list(f.party[seat]), list(f.party[1-seat]), f.players[1-seat]['lead']
                f.act(seat, 'resolve', [f.panel[seat][1], 'recommend'])
                self.assertNotEqual(mine, f.party[seat])
                self.assertEqual((theirs, lead), (f.party[1-seat], f.players[1-seat]['lead']))


class FaceToFace(unittest.TestCase):
    def test_whoever_comes_from_below_does_not_stand_before_the_face(self):
        """The head and the name of the reader lay on the face of the one who spoke, for the whole talk."""
        for solo in (True, False):
            for key, flags in ((MUBO, {'north_met': 1}), (QIU, {}), (NUAN, {}), (north_data.TIE, {}), (north_data.TANG, {})):
                for dx, dy in ((0, 1), (0, -1), (1, 0)):
                    f = make(solo)
                    f.flags.update({'north_met': 1, **flags})
                    f.life.offset = 10*HOUR-f.now
                    run(f, .1)
                    x, y = cell(f.north_folk_of(key)['pos'])
                    at = x+dx, y+dy
                    if not clear(center(*at), WIND, f.walls(0, WIND)):
                        continue
                    with self.subTest(solo=solo, key=key, at=at):
                        put(f, 0, *at)
                        tap(f, 0, key)
                        self.assertEqual(key, f.panel[0][0])
                        run(f, 3)
                        self.assertEqual(key, f.panel[0][0])  # the page stays
                        u, v = f.north_folk_of(key)['pos']
                        self.assertFalse(covers(f.players[0]['pos'], (u-14, v-34, u+14, v+8)), f.players[0]['pos'])


class TuftsHome(unittest.TestCase):
    def test_every_side_of_the_old_lady_is_home(self):
        """At (28, 30), where "go now" leads, three of them stood beside her and nothing happened."""
        x, y = cell(center(28, 31))
        for at in ((x, y-1), (x-1, y), (x+1, y), (x, y+1), (x-1, y-1), (x+1, y-1)):
            f = make(at=(24, 28))
            if not clear(center(*at), WIND, f.walls(0, WIND)):
                continue
            with self.subTest(at):
                f.flags['north_met'] = 1
                f.n_tufts[0].update(pos=center(*at), mode='follow', seat=0)
                f.now = f.now//20*20+16  # no gust
                put(f, 0, *at)
                f.n_tufts[0]['pos'] = [center(*at)[0], center(*at)[1]-24]
                run(f, 1)
                self.assertEqual({0}, set(f.north_homed()))


class AtThePost(unittest.TestCase):
    def test_he_stays_there_while_he_tells_it(self):
        """He walked off to his stump as soon as the page opened, and Tang stood on his very place."""
        for solo in (True, False):
            for hour in (10, 16.3, 21):
                with self.subTest(solo=solo, hour=hour):
                    f = make(solo, at=(31, 8))
                    finish_gather(f)
                    f.flags.update({STEP: 'done', 'north_nest': 1, 'bridge': '1', CHOICE: STAY, 'north_met': 1, 'north_day': 0})
                    f.north_reset()
                    f.life.offset += (hour-f.life.hour(f.now)) % 24*HOUR
                    f.n_folk.clear()
                    run(f, 3)
                    self.assertEqual(north_data.TOLD, f.panel[0][0])
                    run(f, 12)
                    self.assertEqual(north_data.TOLD, f.panel[0][0])
                    mubo, tang = (f.north_folk_of(k)['pos'] for k in (MUBO, north_data.TANG))
                    self.assertEqual(nm.POST_MUBO, cell(mubo))
                    self.assertGreater(dist(mubo, tang), 48)
                    for i in (0, 1):
                        f.panel[i], f.unread[i] = None, []
                    run(f, 1)
                    self.assertNotEqual('post', f.north_folk_of(MUBO)['doing'])  # and then he goes on with his day


class LastEvening(unittest.TestCase):
    """The supper stays as it is until its last words are read, though the choice is saved at once."""
    def supper(self, solo=True):
        f = make(solo, at=(45, 6))
        f.flags.update({STEP: 'soup', 'bridge': '通了'})
        run(f, .2)
        tap(f, 0, SOUP)
        return f

    def shown(self, f, i=0):
        return f.trip_view(i)['north']

    def test_both_endings_keep_the_table_and_machamp(self):
        for choice in (GO, STAY):
            f = self.supper()
            pick(f, 0, choice)
            self.assertEqual((choice, 'done', ENDING), (f.flags[CHOICE], f.north_step(), f.panel[0][0]))
            run(f, 6)
            north = self.shown(f)
            self.assertEqual(('soup', choice, False, [50, 6]), (north['step'], north['choice'], north['gone'], north['machamp']))
            self.assertEqual({'supper'}, {who[5] for who in north['folk']})
            self.assertIsNone(f.gains[0])  # its card waits
            f.panel[0] = None
            run(f, .3)
            north = self.shown(f)
            self.assertEqual(('soup', choice == GO), (north['step'], north['gone']))
            run(f, 2)
            self.assertEqual(choice == GO, f.gains[0] is not None)

    def test_they_walk_home_one_by_one_and_the_table_stays(self):
        """Three seconds after the card of Machamp the table, the pot and five people had gone at once."""
        for choice in (GO, STAY):
            f = self.supper()
            pick(f, 0, choice)
            run(f, 1)
            f.panel[0] = None
            seated, last = [], {k: w['pos'] for k, w in f.n_folk.items()}
            for _ in range(1000):
                f.tick(.1)
                f.results[0] = None
                f.panel[0] = None
                for k, w in f.n_folk.items():
                    self.assertLess(dist(last[k], w['pos']), 12, (k, 'jumped'))
                last = {k: w['pos'] for k, w in f.n_folk.items()}
                seated.append(sum(w['doing'] == 'supper' for w in f.n_folk.values()))
            self.assertEqual(6, seated[50])
            self.assertGreaterEqual(seated[300], 3)
            self.assertEqual(sorted(seated, reverse=True), seated)
            self.assertEqual(0, seated[-1])
            self.assertEqual('soup', self.shown(f)['step'])
            self.assertTrue(nm.TABLE <= f.walls(0, WIND))
            self.assertEqual(choice == STAY, bool(f.visible_spot(SPOTS[MACHAMP])))
            f.players[0]['region'] = Z('room.north_home')
            run(f, .5)
            self.assertIn(north_data.EVENING, f.flags)  # only a look into the house
            for p in f.players:
                p.update(region=Z('maple_wood'), pos=center(32, 30))
            run(f, .5)
            self.assertNotIn(north_data.EVENING, f.flags)
            self.assertFalse(nm.TABLE & set(f.walls(0, WIND)))

    def test_it_waits_for_the_friend_who_still_reads_but_not_for_one_who_left(self):
        for leaves in (False, True):
            f = self.supper(False)
            put(f, 1, 47, 6)
            pick(f, 0, GO)
            tap(f, 1, SOUP)
            pick(f, 1, GO)
            self.assertEqual([ENDING]*2, [p[0] for p in f.panel])
            f.panel[0] = None
            f.offline[1] = leaves
            run(f, .3)
            self.assertEqual(2 if leaves else 1, f.flags[north_data.EVENING])

    def test_a_save_in_the_middle_ends_the_evening(self):
        f = self.supper()
        pick(f, 0, GO)
        f.panel[0] = None
        f.unread[0].clear()
        f.north_load()
        run(f, .3)
        self.assertFalse(f.north_supper())
        self.assertEqual('soup', self.shown(f)['step'])  # the table still stands there

    def test_a_friend_asleep_gets_no_false_promise(self):
        f = self.supper(False)
        f.pressed_at = [f.now, f.now-61]
        pick(f, 0, GO)
        self.assertEqual('done', f.north_step())
        self.assertNotIn('再商量', str(f.notices))


class OldSaves(unittest.TestCase):
    def load(self, **flags):
        f = make()
        f.flags.clear()
        f.flags.update(flags)
        return f

    def test_finished_bridge(self):
        f = self.load(bridge='山脊石桥已连通。', stone='', timber='')
        f.north_load()
        self.assertEqual(('done', STAY), (f.north_step(), f.flags[CHOICE]))
        self.assertTrue(f.visible_spot(SPOTS[MACHAMP]))

    def test_captured_partner(self):
        f = self.load()
        f.seen[1]['caught:bridge'] = True
        f.north_load()
        self.assertEqual(('done', GO), (f.north_step(), f.flags[CHOICE]))
        self.assertTrue(f.open_track('bridge'))

    def test_half_way(self):
        f = self.load(stone='石料')
        f.north_load()
        self.assertEqual([QIU, NUAN], f.north_missing())
        f = self.load(stone='石料', timber='木料')
        f.build_at = 40
        f.north_load()
        self.assertEqual([], f.north_missing())
        self.assertEqual(('gather', 0), (f.north_step(), f.build_at))
        self.assertEqual(MACHAMP, f.goal(0)['id'])

    def test_people_standing_on_new_ground_are_moved(self):
        for x, y in ((32, 11), (14, 17), (20, 8)):
            f = make()
            f.players[0]['pos'] = center(x, y)
            if MAPS[WIND]['rows'][y][x] == 'V':
                from rooms.saves import town_walkable
                f.players[0]['pos'] = town_walkable(f.players[0]['pos'], WIND)
            f.north_load()
            self.assertTrue(route(f.players[0]['pos'], center(32, 24), WIND, True,
                                  f.walls(0, WIND)))


class Views(unittest.TestCase):
    def test_every_stage_has_panels_and_goals(self):
        for step in north_data.ORDER:
            f = make()
            if step != 'gather':
                finish_gather(f)
            f.flags[STEP] = step
            if step in ('soup', 'done'):
                f.flags['bridge'] = '通了'
            if step == 'done':
                f.flags.update({CHOICE: STAY, north_data.DAY: 0})
            f.view(0)
            for key in north_data.SPOT_KEYS-{ACT, GATE, DEN, *TUFTS, *TRAIL}:
                if not f.visible_spot(SPOTS[key]):
                    continue
                f.tide_open(0, key)
                panel = f.actions(0)
                self.assertTrue(panel['text'], (step, key))
                self.assertLessEqual(len(panel['dialogue']), 3, (step, key))
                f.panel[0] = None
            goal = f.goal(0)
            self.assertTrue(step == 'done' or goal['z'] == WIND, (step, goal))

    def test_every_page_stays_open_over_every_step(self):
        """What is really sent (rooms/sending.py), for a page that was opened just before the story went on."""
        for before, after in zip(north_data.ORDER, north_data.ORDER[1:]):
            for key in sorted(north_data.SPOT_KEYS-{ACT, GATE, DEN, *TUFTS, *TRAIL})+[ENDING, MEET, north_data.TOLD]:
                game, f = played()
                finish_gather(f)
                f.flags.update({STEP: before, CHOICE: STAY, north_data.DAY: 0, 'north_nest': 1, 'bridge': '通了'})
                if key in SPOTS and not f.visible_spot(SPOTS[key]):
                    continue
                f.tide_open(0, key)
                message(game, 0)
                f.north_go(after)
                with self.subTest(key=key, after=after):
                    self.assertEqual(key in SPOTS and not f.north_visible(key), f.panel[0] is None)
                    for language in ('zh', 'en'):
                        json.dumps(message(game, 0, language))

    def test_cards_use_real_flags(self):
        for card in north_data.CARDS.values():
            for moment in card['moments']:
                self.assertIn(moment[0], {'north_met', 'north_nest', 'bridge', CHOICE, *MATERIALS})

    def test_calls_point_to_the_next_person(self):
        f = make()
        del f.flags['north_met']
        called = lambda: {s['id'] for s in f.trip_view(0)['spots'] if s.get('call')}
        self.assertIn(MUBO, called())
        f.flags['north_met'] = 1
        self.assertEqual({QIU, TIE, NUAN}, called())
        finish_gather(f)
        self.assertEqual({MACHAMP}, called())
        self.assertTrue(f.visible_spot(SPOTS[TANG]))


if __name__ == '__main__':
    unittest.main()
