"""A shared challenge is two trainers against one boss, and the switch list of a wild battle only
shows one's own partners. referee.gd used to apply the stage and level factor of the lead
(field[i]) to every partner of the seat. After the lead had evolved, a reserve Pichu or Gastly
became Raichu or Gengar in battle, a form the player had never caught. In solo play an
aggressive wild partner could also attack the AI rival in the second seat, which opened a
battle nobody loaded. Shared challenges, including those with the AI companion, have a single
stronger boss, no partner cards, and one main partner for each trainer.
"""
import json
import os
import subprocess
import unittest

from battle.bridge import PROJECT
from battle.encounter import member
from battle.formation import effect, types
from battle.trials import COOP_HEALTH, COOP_STRENGTH, COOP_TUNING, POWER, TWINS, coop_budget
from creatures.roster import PARTNERS
from field.wild import Field
from rooms.session import companion_pick
from world.places import SPOTS


def game(solo=False):
    return Field([dict(partner=0), dict(partner=1)], solo, seed=1)


GODOT = os.environ.get('PROLOGUE_GODOT', 'godot')


def referee(spec, ticks, assist=(True, True)):
    """Run one battle of referee.gd directly and return the packets of every frame (like
    bridge.Match, but synchronous, for tests).
    """
    proc = subprocess.Popen([GODOT, '--headless', '--path', str(PROJECT), '-s',
                             'adventure/battle/referee.gd'], stdin=subprocess.PIPE,
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    frames = []
    try:
        proc.stdin.write(json.dumps(spec)+'\n')
        for n in range(ticks):
            proc.stdin.write(json.dumps(dict(cards=[], assist=list(assist),
                                             delta=.075 if n else 0))+'\n')
            proc.stdin.flush()
            while True:
                raw = proc.stdout.readline()
                if not raw:
                    return frames
                if raw.startswith('@battle'):
                    break
            reply = json.loads(raw[7:])
            frames.append(reply)
            if reply['winner']:
                break
    finally:
        proc.stdin.close()
        proc.wait(30)
        proc.stdout.close()
    return frames


def coop_trial(key, solo=False, host=0):
    f = game(solo)
    for i in range(2):
        for form in ['pichu', 'gastly']:
            f.add_mon(i, member(form, 8, 9))
    # Thundrel in chapter five needs a companion who finished line A (ch5_partner_blocked); here
    # both count as finished.
    f.ch5_a_done = lambda i: True
    f.begin_trial(host, key, True)
    return f, f.fights[host]


# Challenges that can be shared: bosses, legends and gyms, including the twin gym. The panel of an
# elite has no "invite", and the server refuses the request (CoopBoss.test_elites_are_solo_only).
# Elites are included here to check that Trial builds teams by the same rule without errors.
COOP_SPOTS = [k for k, s in SPOTS.items() if s['kind'] in ('boss', 'legend', 'gym', 'elite')]


class WildPicker(unittest.TestCase):
    def test_wild_battle_bench_keeps_its_own_stage(self):
        # The lead is Charizard (stage 3), the reserves are a Pichu and a Gastly at level 5. They
        # have to stay what they are in battle instead of borrowing the stage of the lead.
        f = game(True)
        f.books[0][0] = dict(member('charmander', 20, 9), form='charizard')
        for form in ['pichu', 'gastly']:
            f.add_mon(0, member(form, 5, 9))
        f.start(0, next(iter(f.wild.values())))
        fight = f.fights[0]
        spec = json.loads(json.dumps(fight.game.spec))
        fight.game.close()
        frames = referee(spec, 1, (False, False))
        self.assertTrue(frames, 'referee exited')
        units = frames[0]['packets'][0]['state']['units']
        self.assertEqual(3, units['player_0']['evolution_stage'])
        self.assertEqual(1, units['player_1']['evolution_stage'])
        self.assertEqual(1, units['player_2']['evolution_stage'])
        # The level factor also follows each partner's own level: a reserve at level 5 has far
        # less health than a lead at level 20.
        self.assertLess(units['player_1']['max_hp'], units['player_0']['max_hp']*.7)
        # The wild side is unchanged and only has itself.
        self.assertEqual(['opponent_0'], [u for u in units if u.startswith('opponent')])

    def test_each_seat_only_sees_its_own_team(self):
        # Frames of a shared challenge: each seat (a1, a2) has its own team, and the switch list
        # only contains that team.
        for host in (0, 1):
            f, t = coop_trial('wind', host=host)
            spec = json.loads(json.dumps(t.game.spec))
            t.game.close()
            frames = referee(spec, 1, (False, False))
            packets = frames[0]['packets']
            for i in (0, 1):
                side = t.seats.index(i)
                state = packets[side]['state']
                mine = [state['units'][u]['creature_id']
                        for u in state['teams'][packets[side]['side']]]
                own = [spec['parties'][side][j]['family'] for j in range(len(t.slots[i]))]
                self.assertEqual(own, mine, (host, i))
                self.assertEqual(['charmander', 'squirtle'][i], mine[0])

    def test_solo_rival_is_never_pulled_into_a_wild_battle(self):
        # In solo play the second seat is the AI rival. An aggressive wild partner attacking her
        # would open a battle that nobody loads and whose result never closes.
        f = game(True)
        m = next(iter(f.wild.values()))
        for p in f.players:
            p['region'] = m['region']
        f.players[1]['pos'] = list(m['pos'])
        f.players[0]['pos'] = [m['pos'][0]+200, m['pos'][1]]
        f.now = 100
        f.engage(1, m)
        self.assertIsNone(f.fights[1])
        self.assertTrue(f.busy(1))
        # The human in the first seat is attacked as usual.
        f.players[0]['pos'] = list(m['pos'])
        f.engage(0, m)
        self.assertIsNotNone(f.fights[0])
        f.fights[0].game.close()


class CoopBoss(unittest.TestCase):
    def test_elites_can_be_fought_together(self):
        elites = [k for k, s in SPOTS.items() if s['kind'] == 'elite']
        self.assertTrue(elites)
        for solo in (False, True):
            f = game(solo)
            f.add_mon(0, member('pichu', 8, 9))
            f.trail_stage = lambda i, key: 4
            f.nearest = lambda i, key: dict(SPOTS[key], stage=4)
            for k in elites:
                f.panel[0] = (k, 1)
                buttons = [b[0] for b in f.actions(0)['buttons']]
                self.assertIn('fight', buttons, k)
                self.assertIn('coop', buttons, k)

    def test_every_coop_trial_is_two_trainers_against_one_boss(self):
        for k in COOP_SPOTS:
            for solo in (False, True):
                f, t = coop_trial(k, solo)
                spec = t.game.spec
                t.game.close()
                self.assertTrue(t.coop, k)
                if k in TWINS:  # the twin gym is two against two, see test_maple_gym.py
                    self.assertEqual((4, 2, 4),
                                     (len(spec['parties']), len(spec['opponents']),
                                      len(spec['gates'])), k)
                    self.assertTrue(all(len(p) == 1 for p in spec['parties'][2:]), k)
                    self.assertIs(False, spec['partner_cards'], k)
                    continue
                self.assertEqual(3, len(spec['parties']), k)
                self.assertEqual(1, len(spec['opponents']), k)
                self.assertEqual([[spec['parties'][2][0]['family']]], spec['opponents'], k)
                self.assertEqual(1, len(spec['parties'][2]), k)
                self.assertIs(False, spec['partner_cards'], k)
                self.assertEqual(3, len(spec['gates']), k)
                # The stronger boss: health is the budget (boss + reserves + the former helper of
                # the second seat) times the place's factor for two, and the attack follows
                # COOP_STRENGTH.
                s = SPOTS[k]
                power = s.get('power', POWER[s['kind']])*(.75 if f.helped(k) else 1)
                boss = spec['parties'][2][0]
                self.assertAlmostEqual(coop_budget(s, power)*s.get('coop_health', COOP_TUNING.get(k, COOP_HEALTH)),
                                       boss['health'], msg=k)
                self.assertGreater(boss['health'], power, k)
                self.assertAlmostEqual(s.get('coop_strength', COOP_STRENGTH), boss['strength'],
                                       msg=k)

    def test_coop_multiplier_makes_the_boss_stronger(self):
        self.assertGreater(COOP_HEALTH, 1)
        self.assertGreater(COOP_STRENGTH, 1)
        # Every boss, legend and gym that allows an invitation was tuned with balance_report. The
        # Weezing can only be fought alone (team=False in stories/fog.py).
        for k, s in SPOTS.items():
            if (s['kind'] in ('boss', 'legend', 'gym') and k not in ('bench_duel', 'fog_lead')
                and not s.get('stand')):
                self.assertIn(k, COOP_TUNING, k)

    def test_the_first_gym_eases_for_two_in_health_and_attack(self):
        for key in ('tide', 'gym_staff:tide:0'):
            f, seen = game(), []
            for losses in range(6):
                f.tries[key] = losses
                f.begin_trial(0, key, True)
                boss = f.fights[0].game.spec['parties'][2][0]
                seen.append((boss['health'], boss['strength']))
                f.finish_trial(f.fights[0], 'retreat')
                f.results = [None, None]
            for n in (0, 1):
                self.assertLess(seen[2][n], .8*seen[0][n], (key, n))
                self.assertLess(seen[1][n], seen[0][n])
                self.assertGreater(seen[5][n], .3*seen[0][n], 'never a walkover')

    def test_the_solo_companion_does_not_fear_water(self):
        """The first gym is met with these two first partners."""
        for n in range(len(PARTNERS)):
            other = companion_pick(n)
            self.assertNotEqual(n, other)
            self.assertLessEqual(effect('water', types(PARTNERS[other]['id'])), 1)

    def test_solo_trials_are_unchanged(self):
        # Alone: 1v1 against the boss and the reserves of the place, with the usual factors and
        # partner cards.
        for k in ('tide', 'wind', 'bay', 'sandstone', 'stele', 'fog_gym', 'canyon_gym', 'thundrel'):
            f = game(True)
            for form in ['pichu', 'gastly']:
                f.add_mon(0, member(form, 8, 9))
            s = SPOTS[k]
            f.begin_trial(0, k, False)
            t = f.fights[0]
            spec = t.game.spec
            t.game.close()
            self.assertFalse(t.coop)
            self.assertEqual([0], t.seats)
            self.assertEqual([], spec['opponents'])
            self.assertEqual(2, len(spec['parties']), k)
            foes = spec['parties'][1]
            self.assertEqual(1+len(s.get('bench', [])), len(foes), k)
            self.assertAlmostEqual(s.get('power', POWER[s['kind']]), foes[0]['health'], msg=k)
            # Only the first gym has an attack of its own (home_gyms.FIRST_GYM).
            self.assertEqual(s.get('strength'), foes[0].get('strength'), k)
            self.assertEqual(k == 'tide', 'strength' in foes[0], k)
            self.assertNotIn('partner_cards', spec)
            self.assertTrue(spec['solo'])
            self.assertFalse(spec['coop'])

    def test_story_hooks_and_xp_rows_still_work(self):
        # Winning together: both get a row for each partner in the result, those who fought get
        # the full amount, and story hooks run by place id as usual.
        f, t = coop_trial('road')
        t.used[0].add(t.slots[0][1])
        f.finish(0, 'A')
        self.assertIn('road', f.flags)
        for i in (0, 1):
            r = f.results[i]
            self.assertEqual('victory', r['result'])
            rows = r['growth']
            self.assertEqual(len(f.party[i]), len(rows))
            self.assertTrue(rows[0]['lead'])
            self.assertTrue(all(row['gained'] > 0 for row in rows))
        fought = [row for row in f.results[0]['growth'] if row['fought']]
        self.assertEqual(2, len(fought))

    def test_fog_swarm_keeps_the_starters_and_one_boss(self):
        # The volunteer battle of chapter four (coop_only + starter_only): both send their first
        # partner against one Koffing. In solo play the first partner of the AI rival is raised to
        # the same level.
        f = game(True)
        f.books[0][0] = dict(f.books[0][0], level=17)
        f.begin_trial(0, 'fog_swarm', True)
        t = f.fights[0]
        spec = t.game.spec
        t.game.close()
        self.assertEqual({0: [0], 1: [0]}, t.slots)
        self.assertEqual([1, 1, 1], [len(p) for p in spec['parties']])
        self.assertEqual(17, spec['parties'][1][0]['level'])
        self.assertEqual('koffing', spec['parties'][2][0]['family'])

    def test_boss_phase_terrain_and_calm_survive(self):
        f, t = coop_trial('stele')
        spec = t.game.spec
        t.game.close()
        self.assertEqual('sand', spec['phase'])
        self.assertEqual('sand', spec['terrain'])
        f.flags['stele'] = 'done'
        f, t = coop_trial('clocktower')
        spec = t.game.spec
        t.game.close()
        self.assertEqual('electric', spec['terrain'])
        self.assertEqual('electric', spec['phase'])


class CoopReferee(unittest.TestCase):
    def test_field_cap_and_no_partner_cards(self):
        # With the real referee and AI in both seats: never more than one partner per trainer and
        # one boss, no partner cards in hand, and nobody calls a partner.
        f, t = coop_trial('wind')
        spec = json.loads(json.dumps(t.game.spec))
        t.game.close()
        frames = referee(spec, 900)
        self.assertGreater(len(frames), 100)
        sides = set()
        for reply in frames:
            for packet in reply['packets']:
                state = packet['state']
                self.assertEqual(['a1', 'a2', 'b1'], sorted(state['teams']))
                self.assertEqual(1, len(state['teams']['b1']))
                self.assertFalse(any(c['kind'] == 'partner' for c in state['hand']))
                for e in packet['events']:
                    self.assertNotEqual('partner_summoned', e['type'])
                on_field = {}
                for uid, u in state['units'].items():
                    if u['state'] not in ('benched', 'fainted'):
                        on_field[u['side']] = on_field.get(u['side'], 0)+1
                for side, n in on_field.items():
                    self.assertLessEqual(n, 1, (side, on_field))
                sides.add(packet['side'])
        self.assertEqual({'a1', 'a2'}, sides)

    def test_old_two_seat_rooms_still_run(self):
        # An old room with two opposing seats stays 2v2, and without the partner_cards field
        # partner cards are dealt as before.
        f, t = coop_trial('wind')
        spec = json.loads(json.dumps(t.game.spec))
        t.game.close()
        spec['parties'].append([dict(spec['parties'][2][0], family='pikachu', stage=1)])
        spec['opponents'].append(['pikachu'])
        spec['gates'].append(spec['gates'][0])
        del spec['partner_cards']
        frames = referee(spec, 2, (False, False))
        state = frames[0]['packets'][0]['state']
        self.assertEqual(['a1', 'a2', 'b1', 'b2'], sorted(state['teams']))
        self.assertTrue(any(c['kind'] == 'partner' for c in state['hand']))


if __name__ == '__main__':
    unittest.main()
