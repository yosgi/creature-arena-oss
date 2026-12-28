"""Fishing: false bites, the bite window, the server's replay of the reeling game, the catch
table, and partners pulled ashore, which have to be fought before a ball works.
"""
import json
import math
import shutil
import subprocess
import unittest
from pathlib import Path
from random import Random
from unittest.mock import patch

from activities import casting, fishing
from activities.fishing import HOOK_STAY, KEYS, Reel, outcome, schedule, tap_ok
from field.capture import BALL_RESTS
from field.wild import Field
from world.regions import MAPS, OUTDOORS, ZONES, Z, cell, center, clear



class ReelTest(unittest.TestCase):
    def test_sequence_and_difficulty(self):
        for tier, beats in [('loot', 4), ('common', 4), ('rare', 5), ('very-rare', 6)]:
            sim = Reel(Random(13), tier, False, 5)
            self.assertEqual(len(sim.keys), beats)
            self.assertEqual(len(set(sim.keys[:4])), 4)
            self.assertTrue(all(a != b for a, b in zip(sim.keys, sim.keys[1:])))
            self.assertTrue(set(sim.keys) <= set(KEYS))
            self.assertGreater(Reel(Random(13), tier, True, 5).window, sim.window)
            for i, key in enumerate(sim.keys):
                self.assertEqual(sim.key, key)
                sim.advance(5 + i * .3, key)
            self.assertEqual(sim.result, 'win')

    def test_wrong_key_and_timeout(self):
        sim = Reel(Random(5), 'rare', False, 0)
        key = sim.key
        wrong = next(k for k in KEYS if k != key)
        sim.advance(.1, wrong)
        self.assertEqual((sim.done, sim.mistakes, sim.turn, sim.key), (0, 1, 1, key))
        sim.advance(.2, key)
        self.assertEqual(sim.done, 1)
        sim.advance(.3, key)
        self.assertEqual(sim.result, 'lose')
        sim = Reel(Random(5), 'common', False, 0)
        sim.advance(sim.deadline + fishing.TABLE['grace'] - .01)
        self.assertEqual(sim.mistakes, 0)
        for _ in range(2):
            sim.advance(sim.deadline + fishing.TABLE['grace'] + .01)
        self.assertEqual(sim.result, 'timeout')

    def test_schedule(self):
        rng = Random(1)
        for _ in range(500):
            nibbles, bite, window = schedule(rng, False)
            self.assertTrue(1 <= len(nibbles) <= 3)
            self.assertEqual(nibbles, sorted(nibbles))
            self.assertGreater(bite, nibbles[-1] + .8)
            self.assertEqual(window, fishing.TABLE['window'])
        self.assertEqual(schedule(rng, True)[2], fishing.TABLE['window_bait'])

    def test_outcome_table(self):
        for bait, rare_rate in ((False, .03), (True, .10)):
            rng = Random(11)
            draws = [outcome(rng, bait, False, False) for _ in range(20000)]
            tiers = [d[0] for d in draws]
            self.assertAlmostEqual(tiers.count('very-rare') / 20000, rare_rate, delta=.01)
            self.assertAlmostEqual(tiers.count('common') / 20000, .35, delta=.015)
            self.assertAlmostEqual(tiers.count('loot') / 20000, 1 - .35 - rare_rate, delta=.015)
            items = {d[1] for d in draws if d[0] == 'loot'}
            self.assertEqual(items, {'coins', 'bait', 'bread', 'balls'})
            self.assertEqual({d[1] for d in draws if d[0] == 'common'}, {'wooper', 'marill'})
            self.assertEqual({d[1] for d in draws if d[0] == 'very-rare'}, {'dratini'})
        rng = Random(2)
        self.assertEqual({outcome(rng, True, True, True)[1] for _ in range(3000)} - {'shellder', 'kabuto', 'coins', 'bait', 'bread', 'balls'},
                         {'lapras'})

    def test_approved_regional_pools_and_weights(self):
        regions = {
            'tide_town': (('shellder','krabby','squirtle'),('shellder','seel','kabuto')),
            'windmill_meadow': (('magikarp','slowpoke','mudkip'),('marill','slowpoke','mudkip')),
            'starfall_lake': (('psyduck','totodile','dratini'),('wooper','totodile','dratini')),
        }
        for region, days in regions.items():
            for night, species in enumerate(days):
                for bait in (False, True):
                    expected = [45,35,15,5] if bait else [60,30,8,2]
                    if region == 'starfall_lake' and night:
                        expected[0] -= 1
                        expected[-1] += 1
                    rng = Random(23)
                    catches = [outcome(rng,bait,region=='tide_town',bool(night),region) for _ in range(12000)]
                    for tier, rate in zip(fishing.TIERS,expected):
                        selection = [d for d in catches if d[0]==tier]
                        self.assertAlmostEqual(len(selection)/12000,rate/100,delta=.015)
                        if tier != 'loot':
                            self.assertEqual({d[1] for d in selection},{species[fishing.TIERS.index(tier)-1]})
        self.assertEqual(13,len({key for days in regions.values() for pool in days for key in pool}))

    def test_tap_ok(self):
        self.assertTrue(tap_ok([1, 0, 'a']))
        for bad in ([True, 0, 'a'], [1, 0.0, 'b'], [1, 0, 'z'], [1, 0, {}],
                    [1, 0, 'x', 0], [], None, 'win', {'key': 'y'}):
            self.assertFalse(tap_ok(bad), bad)


class Float(unittest.TestCase):
    """Where the float lands (activities/casting.py)."""
    def setUp(self):
        self.f = Field([dict(partner=0), dict(partner=1)], False, seed=42)
        for local in self.f.local:
            local.clear()
        self.f.wild.clear()

    def shores(self):
        """Every place at the water: (region, cell)."""
        for z in range(OUTDOORS):
            rows = MAPS[z]['rows']
            if ZONES[z].get('lava'):
                continue
            for y, row in enumerate(rows):
                for x, c in enumerate(row):
                    if (clear(center(x, y), z) and any(
                            casting.water(z, u, v) for u in range(x-1, x+2) for v in range(y-1, y+2))):
                        yield z, (x, y)

    def test_on_visible_water_and_on_nobody_wherever_it_is_offered(self):
        f, places, none = self.f, 0, 0
        # In Shipwreck Bay nobody fishes while the village burns (tests/test_bay_director.py).
        f.flags.update(bay='x', bay_rain='x', bay_bye='x', bay_sent='x', bay_day='0')
        for n, (z, at) in enumerate(self.shores()):
            for i in (0, 1):
                pos = center(*at)
                # the friend a step to the side, or on the other bank
                other = [pos[0]+(30, -30, 0, 60)[n % 4], pos[1]+(0, 6, 34, -50)[n % 4]]
                f.players[i].update(region=z, pos=pos, face=n % 8)
                f.players[1-i].update(region=z, pos=other)
                spot = casting.landing(f, i)
                places, none = places+1, none+(spot is None)
                if spot:
                    u, v = center(*spot)
                    self.assertTrue(casting.seen(z, *spot))
                    for x, y in (pos, other, *(r.pos for r in f.life.residents if r.z == z)):
                        self.assertFalse(abs(u-x) < 22 and -50 < v-y < 14, (z, at, spot))
        self.assertGreater(places, 3000)
        self.assertLess(none, places*.03)

    def test_no_float_on_what_a_story_shows_in_the_water(self):
        """The line went over the net in which Lapras was caught."""
        f, moved = self.f, 0
        for z, at in list(self.shores())[::40]:
            f.players[0].update(region=z, pos=center(*at))
            f.players[1]['region'] = -1
            spot = casting.landing(f, 0)
            if not spot:
                continue
            u, v = center(*spot)
            box = (u-30, v-30, u+30, v+30)
            with patch.object(casting, 'kept_clear', lambda f, z: [box]):
                other = casting.landing(f, 0)
            self.assertNotEqual(spot, other)
            if other:
                moved += 1
                a, b = center(*other)
                self.assertFalse(box[0] < a < box[2] and box[1] < b < box[3])
        self.assertTrue(moved)

    def test_never_on_a_boat_or_behind_something(self):
        """Whichever way one looks, the drawn float is in sight: not on the roof of the ferry, not behind reeds."""
        f, shut_in = self.f, 0
        for z, at in self.shores():
            boxes = casting.screens(z)
            if not boxes:
                continue
            pos = center(*at)
            f.players[1]['region'] = -1
            for face in range(8):
                f.players[0].update(region=z, pos=pos, face=face)
                spot = casting.landing(f, 0)
                if not spot:
                    continue
                u, v = casting.drawn(pos, *spot)
                shut_in += any(a-60 < u < c+60 and b-60 < v < d+60 for a, b, c, d in boxes)
                self.assertFalse([q for q in boxes if q[0] < u < q[2] and q[1] < v < q[3]], (z, at, face, spot))
        self.assertGreater(shut_in, 500)

    def test_the_boats_hidden_from_the_float_are_those_one_swims_around(self):
        from world import seas
        for rid, rows in seas.MOORED.items():
            for u, v, w, h in rows:
                if (rid, u) != ('tide_town', 1262):  # the slip on the shore, where nothing floats
                    self.assertTrue(any(a < u < c and b < v < d+2*h for a, b, c, d in seas.HULLS[rid]), (rid, u, v))

    def test_the_button_casts_at_once_or_is_not_there(self):
        """Without a place the view says so; a press that comes late anyway does nothing at all."""
        f = self.f
        for z, at in ((Z('windmill_meadow'), (8, 41)), (Z('starfall_lake'), next(
                a for r, a in self.shores() if r == Z('starfall_lake')))):
            pos = center(*at)
            f.players[0].update(region=z, pos=list(pos), face=4)
            f.life.lines[0], f.notices[0] = None, None
            spot = f.life.view(f, 0)['cast']
            f.interact(0, 'cast')
            line = f.life.lines[0]
            self.assertEqual(spot, line and (line['x'], line['y']))
            self.assertEqual(pos, f.players[0]['pos'])
            self.assertIsNone(f.notices[0])
        f.life.lines[0] = None
        f.players[0].update(region=Z('tide_town'), pos=center(32, 28))
        self.assertIsNone(f.life.view(f, 0)['cast'])
        f.interact(0, 'cast')
        self.assertIsNone(f.life.lines[0])
        self.assertIsNone(f.notices[0])

    def test_first_what_was_pulled_ashore_then_the_next_cast(self):
        f, z = self.f, Z('windmill_meadow')
        pos = center(8, 41)
        f.players[0].update(region=z, pos=pos, face=4)
        self.assertIsNotNone(casting.landing(f, 0))
        m = f.spawn(z, [pos[0]+20, pos[1]+20], 'magikarp')
        m['hooked'] = f.now+20
        self.assertIsNone(casting.landing(f, 0))

    def test_two_floats_keep_apart(self):
        f, z = self.f, Z('starfall_lake')
        for at in [a for r, a in self.shores() if r == z][::9]:
            f.life.lines = [None, None]
            for i in (0, 1):
                f.players[i].update(region=z, pos=[center(*at)[0]+i*24, center(*at)[1]], face=4)
                spot = casting.landing(f, i)
                if spot:
                    f.life.cast(f, i, z, *spot)
            a, b = f.life.lines
            if a and b:
                self.assertGreaterEqual(math.dist((a['x'], a['y']), (b['x'], b['y'])), 1.25)


class FishingField(unittest.TestCase):
    def setUp(self):
        self.f = Field([dict(partner=0), dict(partner=1)], False, seed=42)
        self.life = self.f.life
        self.z = 9
        self.x, self.y = 43, 39  # the wide dock: room for two, too far apart to help each other
        for i, p in enumerate(self.f.players):
            p.update(region=self.z, pos=center(self.x + i * 3, self.y - 1))

    def cast(self, i=0, bait=False):
        self.life.bags[i]['bait'] = int(bait)
        self.life.cast(self.f, i, self.z, self.x + i * 3, self.y)
        return self.life.lines[i]

    def hook(self, i=0, catch=('loot', 'coins', 5), tier=None, bait=False):
        line = self.cast(i, bait)
        self.f.now = line['bite']
        self.f.act(i, 'reel', None)
        self.assertEqual(line['phase'], 'fight')
        line['catch'] = catch
        line['sim'] = Reel(Random(1), tier or catch[0], bait, self.f.now)
        return line, line['sim'].keys

    def play(self, i, line, inputs, step=.25):
        sim = line['sim']
        for key in inputs:
            if self.life.lines[i] is not line:
                break
            self.f.now += step
            self.f.act(i, 'fish', [line['id'], sim.turn, key])
        return sim.result

    def test_early_reel_preserves_line(self):
        line = self.cast()
        for t in (line['cast'] + .2, line['nibbles'][0] + .1):
            self.f.now = t
            self.f.act(0, 'reel', None)
            self.assertIs(self.life.lines[0], line)
            self.assertIn('等浮漂', self.f.notices[0][1])
        self.assertEqual(len(self.f.books[0]), 1)

    def test_a_page_a_little_ahead_may_pull_at_the_bite_it_shows(self):
        # Normally a few hundredths of a second, up to half a second after the server stood still.
        for ahead in (.057, .4, .49):
            line = self.cast()
            self.f.now = line['bite'] - ahead
            self.f.act(0, 'reel', None)
            self.assertEqual(line['phase'], 'wait')
            self.f.act(0, 'reel', 'bite')
            self.assertEqual(line['phase'], 'fight')
            self.life.lines[0] = None
        line = self.cast()
        for t in (line['nibbles'][-1] + .1, line['bite'] - .52):
            self.f.now = t
            self.f.act(0, 'reel', 'bite')
            self.assertEqual(line['phase'], 'wait')
        self.f.now = line['bite'] - .1
        for odd in ('nibble', 'cut', '', 0, 1, True, .5, [], ['bite'], {}, {'bite': 1}):
            self.f.act(0, 'reel', odd)
            self.assertEqual(line['phase'], 'wait', odd)
        self.f.now = line['end']  # too late stays too late
        self.f.act(0, 'reel', 'bite')
        self.assertIsNone(self.life.lines[0])

    @unittest.skipUnless(shutil.which('node'), 'node is needed')
    def test_the_page_says_bite_only_when_it_shows_one(self):
        web = Path(__file__).resolve().parents[1]/'web'
        # The last news came `before` seconds ahead of the bite; the page looks `after` seconds later.
        # The server then gets the pull with its clock still where it stood.
        for before, after, shown in ((.05, .057, True), (.05, .03, False), (.4, .6, True),
                                     (.499, .6, True), (.6, .6, False)):
            line = self.cast()
            self.f.now = line['bite'] - before
            script = '''
              globalThis.document={documentElement:{hasAttribute:()=>false,dataset:{},lang:'zh',classList:{contains:()=>false}},getElementById:()=>null}
              globalThis.requestAnimationFrame=()=>1
              let clock=5000; Object.defineProperty(globalThis,'performance',{value:{now:()=>clock},configurable:true})
              const F=await import(%s); F.mount(()=>{},()=>{},{}); F.update(%s,null); clock+=%f
              console.log(F.biting())''' % (json.dumps((web/'fishing.js').as_uri()),
                                            json.dumps(self.f.view(0)['lines'][0]), after*1000)
            run = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True)
            self.assertEqual(run.returncode, 0, run.stderr)
            self.assertEqual(json.loads(run.stdout), shown, (before, after))
            self.f.act(0, 'reel', 'bite' if shown else None)
            self.assertEqual(line['phase'], 'fight' if shown else 'wait', (before, after))
            self.life.lines[0] = None
        # Every way to pull (keys, controller, a finger on the button or the float) goes through one place.
        field = (web/'field.js').read_text(encoding='utf-8')
        self.assertIn("function pullUp() { send('reel',fishing.biting()?'bite':null) }", field)
        self.assertIn("$('reel').onclick=pullUp", field)
        self.assertNotIn("send('reel')", field)

    def test_bite_window_and_grace(self):
        for bait, window in ((False, fishing.TABLE['window']), (True, fishing.TABLE['window_bait'])):
            line = self.cast(bait=bait)
            self.assertEqual(line['window'], window)
            self.f.now = line['bite'] + window + fishing.TABLE['grace'] - .01
            self.f.act(0, 'reel', None)
            self.assertEqual(line['phase'], 'fight')
            self.f.act(0, 'reel', 'cut')
            line = self.cast(bait=bait)
            self.f.now = line['bite'] + window + fishing.TABLE['grace']
            self.f.act(0, 'reel', None)
            self.assertIsNone(self.life.lines[0])
        # Not reeling in: the float rises again when the window has passed.
        line = self.cast()
        self.f.now = line['end']
        self.f.tick(.075)
        self.assertIsNone(self.life.lines[0])

    def test_view_sends_schedule_and_game(self):
        line = self.cast()
        self.f.now += .5
        v = self.f.view(0)['lines'][0]
        self.assertEqual(v['phase'], 'wait')
        self.assertAlmostEqual(v['t'], .5)
        self.assertAlmostEqual(v['bite'], line['bite'] - line['cast'], places=2)
        self.assertNotIn('game', v)
        self.f.now = line['bite']
        self.f.act(0, 'reel', None)
        v = self.f.view(0)['lines'][0]
        self.assertEqual(v['game']['key'], line['sim'].key)
        self.assertEqual(v['game']['turn'], 0)
        self.assertEqual(v['game']['done'], 0)
        self.assertNotIn('keys', v['game'])
        # The friend sees the float moving but not the current prompt; the server keeps the catch.
        other = self.f.view(1)['lines'][0]
        self.assertEqual(other['phase'], 'fight')
        self.assertNotIn('game', other)
        self.assertNotIn('catch', str(self.f.view(0)['lines']))

    def test_win_loot_once(self):
        line, inputs = self.hook(catch=('loot', 'bait', 1))
        self.assertEqual(self.play(0, line, inputs), 'win')
        self.assertIsNone(self.life.lines[0])
        self.assertEqual(self.life.bags[0]['bait'], 1)
        haul = self.f.view(0)['haul']
        self.assertEqual(haul[2:5], ['loot', 'bait', 1])
        # Sending it again or reeling again gives nothing more.
        for _ in range(3):
            self.f.act(0, 'fish', [line['id'], 0, 'a'])
            self.f.act(0, 'reel', None)
        self.assertEqual(self.life.bags[0]['bait'], 1)
        coins = self.life.coins[0]
        line, inputs = self.hook(catch=('loot', 'coins', 4))
        self.play(0, line, inputs)
        self.assertEqual(self.life.coins[0], coins + 4)
        # A full bag turns it into coins.
        self.life.bags[0]['bread'] = 3
        line, inputs = self.hook(catch=('loot', 'bread', 1))
        self.play(0, line, inputs)
        self.assertEqual((self.life.bags[0]['bread'], self.life.coins[0]), (3, coins + 7))

    def test_lose_and_timeout_give_nothing(self):
        line, _ = self.hook(catch=('common', 'wooper', 2, 5), tier='rare')
        sim = line['sim']
        wrong = next(k for k in KEYS if k != sim.key)
        self.assertEqual(self.play(0, line, [wrong, wrong]), 'lose')
        line, _ = self.hook(catch=('common', 'wooper', 2, 5))
        for _ in range(2):
            self.f.now = line['sim'].deadline + fishing.TABLE['grace'] + .01
            self.f.tick(.075)
        self.assertIsNone(self.life.lines[0])
        self.assertEqual(line['sim'].result, 'timeout')
        self.assertFalse(self.f.hooked)
        self.assertEqual(len(self.f.books[0]), 1)

    def test_cheating_input_rejected(self):
        line, inputs = self.hook(catch=('rare', 'dratini', 2, 5))
        sim = line['sim']
        for bad in ([line['id'], 0, float('nan')], [line['id'], 0, True], [line['id'] + 1, 0, 'a'],
                    [line['id'], 99, 'a'], [line['id'], -1, 'a'], list(range(5000)), {'result': 'win'},
                    'win', None, [str(line['id']), 0, 'a']):
            self.f.act(0, 'fish', bad)
            self.f.act(0, 'reel', bad)
        self.assertEqual((sim.done, line['phase']), (0, 'fight'))
        self.f.act(0, 'fish', [line['id'], 0, sim.key])
        self.assertEqual(sim.done, 1)
        self.f.act(0, 'fish', [line['id'], 0, sim.key])
        self.assertEqual(sim.done, 1)
        # Walking, fighting and talking neither interrupt reeling nor take effect.
        pos = list(self.f.players[0]['pos'])
        for action, value in (('axis', [1, 0]), ('move', [100, 100]), ('interact', 'pier'), ('challenge', max(self.f.wild))):
            self.f.act(0, action, value)
        self.assertIs(self.life.lines[0], line)
        self.assertIsNone(self.f.fights[0])
        self.f.tick(.3)
        self.assertEqual(self.f.players[0]['pos'], pos)

    def test_forced_battle_drops_the_line(self):
        # The story pulls someone into a battle (an ambush, for example): the line is gone, and no
        # catch follows afterwards.
        line, inputs = self.hook(catch=('loot', 'coins', 6))
        coins = self.life.coins[0]
        m = self.f.wild[max(self.f.wild)]
        self.f.start(0, m)
        self.f.tick(.075)
        self.assertIsNone(self.life.lines[0])
        self.f.finish(0, 'retreat')
        self.f.tick(15)
        self.assertEqual(self.life.coins[0], coins)

    def test_tick_never_raises_on_garbage(self):
        line, _ = self.hook()
        for bad in ([None] * 4, [line['id'], None, 1, 0], [line['id'], 0, 1, [1]], [{}] * 4, [line['id'], 0, 1, 1e308]):
            self.f.act(0, 'fish', bad)
        self.f.tick(.075)
        self.f.view(0)
        self.f.view(1)

    def land_creature(self, i=0, key='wooper', tier='common'):
        catch = (tier, key, 2, 5)
        line, inputs = self.hook(i, catch=catch)
        self.assertEqual(self.play(i, line, inputs), 'win')
        m = next(m for m in self.f.wild.values() if m.get('hooked') and m['owner'] == i)
        return m

    def test_hooked_creature_needs_battle(self):
        population = sum(map(len, self.f.local))
        respawn = list(self.f.respawn)
        m = self.land_creature()
        p = self.f.players[0]
        # It lands nearby with a level no higher than the partner's (a new trainer has level 1).
        self.assertLess(math.dist(m['pos'], p['pos']), 40)
        self.assertEqual(m['level'], 1)
        self.assertEqual(len(self.f.books[0]), 1)
        self.assertEqual(self.f.view(0)['haul'][2:4], ['mon', 'wooper'])
        entry = next(w for w in self.f.view(0)['wild'] if w[0] == m['id'])
        self.assertEqual(entry[17], 1)
        # Even a level advantage allows no direct throw; it has to be fought first.
        self.f.books[0][0]['level'] = 10
        self.assertEqual(self.f.capture(0, m).reason, '先对战')
        with patch.object(self.f.rng, 'randrange', return_value=0) as roll:
            self.f.act(0, 'throw', m['id'])
            roll.assert_not_called()
        self.assertEqual(self.life.bags[0]['balls'], 10)
        self.assertEqual('先对战', self.f.capture(1, m).reason)
        # After a loss it returns to the shore; after a win it lies down, a ball catches it, and
        # the large reward is shown (events 10 to 14).
        self.f.act(0, 'challenge', m['id'])
        self.assertIsNotNone(self.f.fights[0])
        self.f.tick(HOOK_STAY + 5)
        self.f.finish(0, 'loss')
        self.f.close_result(0)
        self.assertIn(m['id'], self.f.wild)
        self.assertGreater(m['hooked'], self.f.now)
        self.f.act(0, 'challenge', m['id'])
        self.f.finish(0, 'victory')
        self.f.close_result(0)
        self.assertTrue(self.f.capture(0, m).down)
        self.f.cooldown[0] = 0
        with patch.object(self.f.rng, 'randrange', return_value=0):
            self.f.act(0, 'throw', m['id'])
        self.assertEqual(len(self.f.books[0]), 2)
        event = self.f.events[0]
        self.assertEqual(event[1], 'caught')
        self.assertTrue(event[10])
        self.assertFalse(event[14])
        self.assertNotIn(m['id'], self.f.wild)
        # It takes no place among the wild partners and causes no refill.
        self.assertEqual(sum(map(len, self.f.local)), population)
        self.assertEqual(self.f.respawn, respawn)
        self.f.tick(.2)
        self.assertFalse(self.f.hooked)
        # Catching with a ball does not record the gain twice, because the throw shows its own
        # reward.
        self.assertIsNone(self.f.gains[0])

    def test_very_rare_catch_flags_big_reward(self):
        m = self.land_creature(key='dratini', tier='very-rare')
        self.assertEqual(m['rank'], 5)
        self.assertEqual(self.f.view(0)['haul'][6],'very-rare')
        self.f.act(0, 'challenge', m['id'])
        self.f.finish(0, 'victory')
        self.f.close_result(0)
        self.f.cooldown[0] = 0
        with patch.object(self.f.rng, 'randrange', return_value=0):
            self.f.act(0, 'throw', m['id'])
        self.assertTrue(self.f.events[0][14])
        self.assertEqual('very-rare',self.f.events[0][15])

    def test_rare_catch_stays_blue(self):
        m = self.land_creature(key='krabby',tier='rare')
        self.assertEqual(3,m['rank'])
        self.assertEqual('rare',self.f.view(0)['haul'][6])
        self.f.act(0,'challenge',m['id'])
        self.f.finish(0,'victory')
        self.f.close_result(0)
        self.f.cooldown[0]=0
        with patch.object(self.f.rng,'randrange',return_value=0):
            self.f.act(0,'throw',m['id'])
        self.assertEqual('caught',self.f.events[0][1])
        self.assertFalse(self.f.events[0][14])
        self.assertEqual('rare',self.f.events[0][15])

    def test_no_balls_still_fights(self):
        self.life.bags[0]['balls'] = 0
        m = self.land_creature()
        self.assertIn('没球', self.f.view(0)['haul'][5])
        self.f.act(0, 'challenge', m['id'])
        self.assertIsNotNone(self.f.fights[0])
        self.f.finish(0, 'victory')
        self.assertEqual(self.f.results[0]['refill'], 1)

    def test_hooked_lands_away_from_battle_cells(self):
        # A partner pulled ashore never lands within one cell of a battle place
        # (spacing.battle_cells). The cell left of the player is taken for one here.
        from unittest.mock import patch
        from field import population
        cx, cy = cell(self.f.players[0]['pos'])
        with patch.object(population, 'battle_cells', lambda z: frozenset({(cx-1, cy)})):
            m = self.land_creature()
        q = cell(m['pos'])
        self.assertGreater(max(abs(q[0]-(cx-1)), abs(q[1]-cy)), 1)

    def test_shop_ball_counts_as_having_a_ball(self):
        # Without normal balls but with a feather ball selected (shop.py) the hint is still to
        # beat it and then throw.
        self.life.bags[0].update(balls=0, ball_feather=3, ballPick='ball_feather')
        self.land_creature()
        self.assertEqual(self.f.view(0)['haul'][5], '打倒它再投球')

    def test_hold_splashes_away(self):
        with patch.object(Field, 'ch4_holding', lambda f, i: i == 0):
            coins = self.life.coins[0]
            line, inputs = self.hook(catch=('common', 'wooper', 2, 5))
            self.play(0, line, inputs)
        self.assertFalse(self.f.hooked)
        self.assertFalse(any(m.get('hooked') for m in self.f.wild.values()))
        self.assertEqual(self.life.coins[0], coins + 5)
        self.assertIn('跳回水里', self.f.notices[0][1])
        self.assertEqual(self.f.view(0)['haul'][2], 'gone')

    def test_ignored_creature_despawns(self):
        respawn = list(self.f.respawn)
        population = sum(map(len, self.f.local))
        m = self.land_creature()
        self.assertEqual(sum(map(len, self.f.local)), population + 1)
        self.f.tick(HOOK_STAY - 5)
        self.assertIn(m['id'], self.f.wild)
        self.f.tick(6)
        self.assertNotIn(m['id'], self.f.wild)
        self.assertFalse(self.f.hooked)
        self.assertEqual(sum(map(len, self.f.local)), population)
        self.assertEqual(self.f.respawn, respawn)
        self.assertIn('跳回了水里', self.f.notices[0][1])

    def test_knocked_down_hooked_creature_gets_up_without_respawn(self):
        m = self.land_creature()
        respawn = list(self.f.respawn)
        self.f.act(0, 'challenge', m['id'])
        self.f.finish(0, 'victory')
        self.f.close_result(0)
        self.f.tick(30)
        self.assertNotIn(m['id'], self.f.wild)
        self.assertEqual(self.f.respawn, respawn)

    def beside(self):
        self.f.players[1]['pos'] = [self.f.players[0]['pos'][0]+30, self.f.players[0]['pos'][1]]

    def test_the_friend_may_fight_and_catch_a_hooked_partner(self):
        f = self.f
        m = self.land_creature()
        self.beside()
        f.players[1]['pos'] = list(f.players[0]['pos'])
        f.act(1, 'challenge', m['id'])
        self.assertIsNotNone(f.fights[1])
        f.act(0, 'challenge', m['id'])  # gone from the shore while they fight
        self.assertIsNone(f.fights[0])
        f.finish(1, 'victory')
        f.close_result(1)
        self.assertTrue(all(f.capture(i, m).down and not f.capture(i, m).reason for i in (0, 1)))
        # Both throw in the same moment: one catches it, the other keeps the ball.
        f.cooldown[:] = [0, 0]
        for i in (0, 1):
            self.life.bags[i]['balls'] = 5
        with patch.object(f.rng, 'randrange', return_value=0):
            f.act(0, 'throw', m['id'])
            f.act(1, 'throw', m['id'])
        self.assertEqual([2, 1], [len(b) for b in f.books])
        self.assertEqual([4, 5], [self.life.bags[i]['balls'] for i in (0, 1)])
        f.now += BALL_RESTS  # told once the ball lies still
        f.tick_caught()
        self.assertIn('收服了', f.notices[1][1])

    def test_two_reel_in_together_and_both_get_a_share(self):
        f = self.f
        line, keys = self.hook(0, catch=('loot', 'coins', 5))
        self.assertNotIn('game', f.view(1)['lines'][0])  # too far away
        self.assertNotIn('mate', f.view(0)['lines'][0]['game'])
        self.beside()
        views = [f.view(i)['lines'][0]['game'] for i in (0, 1)]
        self.assertEqual([keys[0]]*2, [v['key'] for v in views])
        self.assertEqual([True, False], [v['mine'] for v in views])  # they take turns
        sim = line['sim']
        wrong = next(k for k in KEYS if k != sim.key)
        f.act(1, 'fish', [line['id'], sim.turn, wrong])
        self.assertEqual((0, 0), (sim.mistakes, sim.done))  # helping never harms
        # Both press the right key in the same tick: it counts once.
        turn = sim.turn
        for i in (1, 0):
            f.act(i, 'fish', [line['id'], turn, keys[0]])
        self.assertEqual((1, 0), (sim.done, sim.mistakes))
        self.assertEqual([False, True], [f.view(i)['lines'][0]['game']['mine'] for i in (0, 1)])
        coins = self.life.coins[:]
        self.assertEqual('win', self.play(0, line, keys[1:]))
        f.act(1, 'fish', [line['id'], sim.turn, keys[-1]])
        f.tick(.1)
        self.assertEqual([c+5 for c in coins], self.life.coins)
        self.assertEqual([5, 5], [f.view(i)['haul'][4] for i in (0, 1)])

    def test_a_friend_who_only_watches_gets_no_share(self):
        self.beside()
        line, keys = self.hook(0, catch=('loot', 'coins', 5))
        coins = self.life.coins[1]
        self.assertEqual('win', self.play(0, line, keys))
        self.assertEqual(coins, self.life.coins[1])
        self.assertIsNone(self.life.hauls[1])

    def test_a_fish_landed_by_two_lies_there_once(self):
        f = self.f
        self.beside()
        line, keys = self.hook(0, catch=('common', 'wooper', 2, 5))
        f.act(1, 'fish', [line['id'], 0, keys[0]])
        self.assertEqual('win', self.play(0, line, keys[1:]))
        self.assertEqual(1, sum(bool(m.get('hooked')) for m in f.wild.values()))
        self.assertEqual(['mon', 'mon'], [f.view(i)['haul'][2] for i in (0, 1)])

    def test_a_helper_can_walk_away(self):
        f = self.f
        self.beside()
        line, keys = self.hook(0)
        f.act(1, 'axis', [1, 0])
        f.tick(.2)
        self.assertNotIn('game', f.view(1)['lines'][0])
        f.act(1, 'fish', [line['id'], 0, keys[0]])
        self.assertEqual(0, line['sim'].done)

    def test_coop_seats_fish_independently(self):
        a, _ = self.hook(0, catch=('loot', 'coins', 3))
        b = self.cast(1)
        # While number 0 is reeling, the float of number 1 goes on and they can walk.
        self.f.now = b['bite']
        self.f.act(1, 'reel', None)
        self.assertEqual(b['phase'], 'fight')
        self.assertEqual(a['phase'], 'fight')
        # Number 1 has a line of their own and cannot answer for number 0.
        self.f.act(1, 'fish', [a['id'], 0, a['sim'].key])
        self.assertEqual(a['sim'].done, 0)
        self.f.act(1, 'reel', 'cut')
        self.f.act(1, 'axis', [0, -1])
        y = self.f.players[1]['pos'][1]
        self.f.tick(.3)
        self.assertLess(self.f.players[1]['pos'][1], y)
        self.assertIs(self.life.lines[0], a)
        # Disconnecting only loses one's own line and gives nothing.
        self.f.stop(0)
        self.assertIsNone(self.life.lines[0])
        self.assertIsNone(self.f.view(0)['haul'])

    def test_save_round_trip_keeps_hooked(self):
        from rooms import saves
        from rooms.room import Room
        import tempfile, pathlib
        m = self.land_creature()
        with tempfile.TemporaryDirectory() as d:
            r = Room()
            r.game.field = self.f
            r.game.solo = False
            r.tokens = ['a', 'b']
            r.path = pathlib.Path(d) / 'X.gz'
            snap = saves.snapshot(r)
            back = [w for w in snap['monsters'] if w['id'] == m['id']]
            self.assertTrue(back and back[0]['hooked'])


    def test_release_waits_for_the_line(self):
        # Releasing is refused while a line is out (waiting or reeling) with the hint to reel in
        # first; line and bait stay. After reeling in it works.
        from battle.encounter import member
        for n in range(3):
            self.f.add_mon(0, member('pichu', 3, 9))
        extra = len(self.f.books[0]) - 1
        for phase in ('wait', 'fight'):
            line = self.cast(0, bait=True) if phase == 'wait' else self.hook(0, bait=True)[0]
            self.assertEqual(phase, line['phase'])
            self.assertEqual(0, self.life.bags[0]['bait'])
            self.f.act(0, 'team', ['release', [extra]])
            self.assertFalse(self.f.books[0][extra].get('released'), phase)
            self.assertEqual('先收线。', self.f.notices[0][1], phase)
            self.f.tick(.075)
            self.assertIs(line, self.life.lines[0], phase)
            # The quote gives the reason as well, so the dialog does not stay at "estimating".
            self.f.act(0, 'team', ['quote', [extra], self.f.party[0].copy(), 3])
            self.assertEqual('先收线。', self.f.quotes[0]['error'])
            self.f.stop(0)
        self.f.act(0, 'team', ['release', [extra]])
        self.assertTrue(self.f.books[0][extra].get('released'))

    def test_restart_refunds_the_bait_of_a_dropped_line(self):
        # Lines are not saved. Bait used by a line that is still in the water comes back on
        # loading; a line without bait returns nothing.
        import tempfile, pathlib
        from rooms import saves
        from rooms.room import Room
        self.life.bags[0]['bait'] = 3
        self.life.cast(self.f, 0, self.z, self.x, self.y)
        self.assertTrue(self.life.lines[0]['bait'])
        self.assertEqual(2, self.life.bags[0]['bait'])
        line, _ = self.hook(1, bait=True)  # seat 2: with bait, reeling
        self.assertEqual(0, self.life.bags[1]['bait'])
        with tempfile.TemporaryDirectory() as d:
            r = Room()
            r.game.field = self.f
            r.game.solo = False
            r.tokens = ['a', 'b']
            r.path = pathlib.Path(d) / 'X.gz'
            r.save()
            # The live room is not affected: the line is there, and the bag keeps the reduced
            # number.
            self.assertEqual([2, 0], [b['bait'] for b in self.life.bags])
            back = Room()
            back.path = r.path
            self.assertTrue(saves.restore(back, 'a'))
            life = back.game.field.life
            self.assertEqual([None, None], life.lines)
            self.assertEqual([3, 1], [b['bait'] for b in life.bags])
            # A full bag stays at its limit, and a line without bait returns nothing.
            from activities.life import ITEMS
            self.f.stop(0)
            self.f.stop(1)
            self.life.bags[0].update(bait=ITEMS['bait'][1], autoBait=True)
            self.life.lines[0] = dict(self.life.lines[1] or {}, bait=True)
            self.life.bags[1].update(bait=0, autoBait=False)
            self.life.cast(self.f, 1, self.z, self.x + 3, self.y)
            self.assertFalse(self.life.lines[1]['bait'])
            self.assertEqual([ITEMS['bait'][1], 0], [b['bait'] for b in self.life.saved_bags()])

    def test_restore_drops_hooked_with_a_bad_owner(self):
        # A partner pulled ashore whose owner is missing or not 0 or 1 in the save is dropped on
        # loading, and view and tick do not raise.
        import gzip, json, tempfile, pathlib
        from rooms import saves
        from rooms.room import Room
        m = self.land_creature()
        with tempfile.TemporaryDirectory() as d:
            r = Room()
            r.game.field = self.f
            r.game.solo = False
            r.tokens = ['a', 'b']
            r.path = pathlib.Path(d) / 'X.gz'
            r.save()
            v = json.loads(gzip.decompress(r.path.read_bytes()))
            for bad in ('gone', None, 'x', [], {}, True, 2, -1, 10 ** 400, 1):
                for w in v['monsters']:
                    if w['id'] == m['id']:
                        if bad == 'gone': w.pop('owner', None)
                        else: w['owner'] = bad
                r.path.write_bytes(gzip.compress(json.dumps(v).encode()))
                back = Room()
                back.path = r.path
                self.assertTrue(saves.restore(back, 'a'))
                f = back.game.field
                kept = m['id'] in f.wild
                # Only the integer 1 stays (True equals 1, but is not a seat number).
                self.assertEqual(kept, type(bad) is int and bad == 1, repr(bad))
                self.assertEqual(kept, m['id'] in f.hooked, repr(bad))
                f.view(0)
                f.view(1)
                f.now += HOOK_STAY + 1
                f.tick(.075)


class RoomFaultIsolation(unittest.IsolatedAsyncioTestCase):
    async def test_one_room_tick_error_closes_only_that_room(self):
        # A room whose tick raises in rooms.loop is logged and closed (disconnected, not saved),
        # and the other rooms go on.
        import asyncio, tempfile
        from collections import Counter
        from rooms.room import join, loop
        from test_growth import Peer
        with tempfile.TemporaryDirectory() as d, patch.dict('os.environ', PROLOGUE_DATA=d):
            app = dict(rooms={}, creates=Counter(), lan=None, direct=None)
            peers = [Peer(), Peer()]
            seats = [await join(app, p, dict(code=''), 'ip%d' % n) for n, p in enumerate(peers)]
            for s in seats:
                g = s.room.game
                g.solo = True
                g.act(0, dict(rev=g.revision, action='ok', value=dict(name='小', look=0)))
                g.choose(0, [0])
            bad, good = (s.room for s in seats)
            saved = []
            bad.save = lambda *a, **k: saved.append(1)
            ticks = []
            def boom(dt):
                raise TypeError('broken state')
            bad.game.tick = boom
            real = good.game.tick
            good.game.tick = lambda dt: (ticks.append(dt), real(dt))[1]
            task = asyncio.create_task(loop(app))
            try:
                with self.assertLogs(level='ERROR') as logs:
                    for _ in range(40):
                        await asyncio.sleep(.02)
                        if ticks and bad not in app['rooms'].values():
                            break
                n = len(ticks)
                await asyncio.sleep(.2)
            finally:
                task.cancel()
                await asyncio.gather(task, return_exceptions=True)
            self.assertNotIn(bad, app['rooms'].values())
            self.assertIn(good, app['rooms'].values())
            self.assertTrue(peers[0].closed)
            self.assertFalse(peers[1].closed)
            self.assertEqual([None, None], bad.clients)
            self.assertEqual([], saved)
            self.assertGreater(len(ticks), n)
            self.assertTrue(any('Room tick failed' in line for line in logs.output))


class GainTest(unittest.TestCase):
    def test_befriend_and_gifts_report_a_gain(self):
        f = Field([dict(partner=0), dict(partner=1)], True, seed=3)
        f.add_mon(0, dict(f.books[0][0], key='wooper', form='wooper', level=3), source='befriend', rare=True)
        g = f.view(0)['gain']
        self.assertEqual(g[2:4], ['wooper', 3])
        self.assertTrue(g[5])
        self.assertEqual(g[8:], ['befriend', True, 'very-rare', len(f.books[0])-1])  # the last: which partner the card is about
        serial = g[0]
        f.add_mon(0, dict(f.books[0][0], key='wooper', form='wooper', level=2))
        g = f.view(0)['gain']
        self.assertGreater(g[0], serial)
        self.assertFalse(g[5])
        f.now += 9
        self.assertIsNone(f.view(0)['gain'])


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class HaulCardPerRoom(unittest.TestCase):
    def test_room_switch_resets_the_haul_baseline(self):
        # Catches are numbered per room. After changing rooms the first view sets the baseline
        # again: the old room's catch is not shown, and the first one of the new room is not lost.
        web = Path(__file__).parents[1] / 'web'
        script = """
          let shown=0
          const node=()=>({textContent:''})
          const card={dataset:{},offsetWidth:1,classList:{add:k=>{if(k==='show')shown++},remove(){}},querySelector:node}
          globalThis.document={getElementById:id=>id==='haulCard'?card:null,createElement:()=>card,body:{appendChild(){}}}
          const f=await import(%s)
          const h=n=>[n,0,'loot','coins',1,'x']
          const out=[]
          f.update(null,h(5)); out.push(shown)      // just connected: the baseline
          f.update(null,h(6)); out.push(shown)      // new catch: shown
          f.forget()                                 // switch to another save
          f.update(null,h(2)); out.push(shown)      // an old catch there: not shown
          f.update(null,h(3)); out.push(shown)      // the first new catch there: shown
          console.log(JSON.stringify(out))
        """ % json.dumps((web / 'fishing.js').as_uri())
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual('', out.stderr)
        self.assertEqual([0, 1, 1, 2], json.loads(out.stdout))
        field = (web / 'field.js').read_text(encoding='utf-8')
        body = field[field.index('export function room('):field.index('export function reset(')]
        self.assertIn('fishing.forget()', body)
        self.assertRegex(body, r'\blastGain=(\w+=)*null')
        self.assertIn('field.room(code)', (web / 'game/connection.js').read_text(encoding='utf-8'))


if __name__ == '__main__':
    unittest.main()


class JournalWhileReeling(unittest.TestCase):
    """While reeling neither the button nor the J key opens the journal: Esc would cut the line
    without closing the journal.
    """

    def test_journal_is_locked_while_fishing(self):
        web = Path(__file__).resolve().parents[1] / 'web'
        field = (web / 'field.js').read_text(encoding='utf-8')
        game = (web / 'game/keyboard.js').read_text(encoding='utf-8')
        self.assertIn("$('fieldMenu').disabled=$('atlas').disabled=$('journalQuick').disabled=!!cast", field)
        keyboard = game.index('if (field.reelActive())')
        self.assertLess(keyboard, game.index("MENU_KEYS[k] && $('fieldMenu')", keyboard))
        self.assertIn("if (k === 'escape') tapIf('cutLine')", game[keyboard:])
