"""Temperaments of wild partners as pure functions, without a server or network."""
import json
import unittest
from collections import Counter
from random import Random

from creatures import field_data
from creatures.field_data import CURIOUS, POOLS, SKITTISH
from creatures.temperament import (
    CHARGE_MAX, CRUSH_GAP, EMOTE_CODES, ENGAGE_RANGE, KINDS, TELEGRAPH, TEMPER, Action, Ctx,
    decide, temper,
)

ALL = set().union(*POOLS) | {'scyther'}


def mon(key, pos=(100, 100), level=5, nature='', **kw):
    m = dict(id=1, key=key, level=level, rank=1, region=0, nature=nature, pos=list(pos),
             home=list(pos), velocity=(0, 0), until=0, next=0, down=0)
    m.update(kw)
    return m


def ctx(now=10.0, seed=1, **kw):
    kw.setdefault('lead_level', 5)
    return Ctx(now=now, rng=Random(seed), **kw)


def player(x, y, sneak=False):
    return dict(pos=[x, y], sneak=sneak)


def run_until(m, p, start, end, step=.1, **kw):
    """Plays the caller: decide again whenever hold is over, and return a list of (time, Action)."""
    out, now, rng = [], start, Random(7)
    next_at = start
    while now <= end + 1e-9:
        if now >= next_at - 1e-9:
            kw.setdefault('lead_level', 5)
            a = decide(m, p, Ctx(now=now, rng=rng, **kw))
            out.append((round(now, 3), a))
            next_at = now + a.hold
        now += step
    return out


class Table(unittest.TestCase):
    def test_every_species_has_a_temperament(self):
        missing = ALL - set(TEMPER)
        self.assertFalse(missing, missing)
        for key in ALL:
            self.assertIn(temper(key),
                          ('shy', 'friendly', 'curious', 'aggressive', 'lazy', 'playful', 'calm'))
        self.assertEqual(temper('not-a-species'), 'calm')

    def test_reuses_existing_sets_and_mix(self):
        for key in SKITTISH:
            self.assertEqual(temper(key), 'shy', key)
        for key in CURIOUS:
            self.assertEqual(temper(key), 'curious', key)
        counts = Counter(temper(k) for k in ALL)
        share = counts['aggressive'] / len(ALL)
        self.assertTrue(.15 <= share <= .20, share)
        self.assertGreaterEqual(len(counts), 6)

    def test_constants_agree(self):
        self.assertEqual(CRUSH_GAP, field_data.CRUSH_GAP)
        self.assertEqual(EMOTE_CODES[None], 0)
        self.assertEqual(len(set(EMOTE_CODES.values())), len(EMOTE_CODES))


class Shy(unittest.TestCase):
    def test_flees_from_runner_not_sneaker(self):
        m = mon('pichu')
        a = decide(m, player(140, 100), ctx())
        self.assertEqual(a.kind, 'flee')
        self.assertLess(a.dx, 0)  # away from the player, who is on the right
        b = decide(mon('pichu'), player(140, 100, sneak=True), ctx())
        self.assertNotEqual(b.kind, 'flee')

    def test_mist_shrinks_radius(self):
        self.assertNotEqual(decide(mon('eevee'), player(160, 100), ctx(sky='薄雾')).kind, 'flee')


class Aggressive(unittest.TestCase):
    def test_telegraph_precedes_charge(self):
        m = mon('houndour')
        p = player(180, 100)
        a = decide(m, p, ctx(now=10))
        self.assertEqual((a.kind, a.emote), ('idle', 'alert'))
        self.assertAlmostEqual(a.hold, TELEGRAPH)
        self.assertEqual(a.speed, 0)
        # No charge before the warning is over.
        self.assertNotEqual(decide(m, p, ctx(now=10.3)).kind, 'charge')
        c = decide(m, p, ctx(now=10 + TELEGRAPH))
        self.assertEqual(c.kind, 'charge')
        self.assertEqual(c.emote, 'alert')
        self.assertGreater(c.dx, 0)

    def test_never_charges_without_alert_first(self):
        # Before every charge, with cooldown or strolling in between, the last other decision is a
        # "!" warning that lasted TELEGRAPH seconds.
        m = mon('mankey')
        trace = run_until(m, player(170, 120), 0, 20)
        self.assertIn('charge', [a.kind for _, a in trace])
        prev = None
        for t, a in trace:
            if a.kind == 'charge' and (prev is None or prev[1].kind != 'charge'):
                self.assertIsNotNone(prev)
                self.assertEqual((prev[1].kind, prev[1].emote), ('idle', 'alert'))
                self.assertGreaterEqual(t - prev[0] + 1e-6, TELEGRAPH)
            # The wild partner does not move in this simulation, never touches the player, and so
            # must not start a battle.
            self.assertNotEqual(a.kind, 'engage')
            prev = (t, a)

    def test_unsafe_contexts_never_charge(self):
        cases = [dict(zone_is_town=True), dict(indoor=True), dict(player_busy=True),
                 dict(grace_until=99.0), dict(has_line_of_sight=False)]
        for extra in cases:
            m = mon('zubat')
            for _, a in run_until(m, player(150, 100), 10, 16, **extra):
                self.assertNotIn(a.kind, ('charge', 'engage'), extra)
                self.assertNotEqual(a.emote, 'alert', extra)
        m = mon('zubat')
        for _, a in run_until(m, player(150, 100, sneak=True), 10, 16):
            self.assertNotIn(a.kind, ('charge', 'engage'))

    def test_crush_flees(self):
        m = mon('pinsir', level=4)
        a = decide(m, player(150, 100), ctx(lead_level=4 + CRUSH_GAP))
        self.assertEqual(a.kind, 'flee')
        self.assertLess(a.dx, 0)
        for _, a in run_until(mon('pinsir', level=4), player(150, 100), 10, 16, lead_level=7):
            self.assertNotIn(a.kind, ('charge', 'engage'))
        # Two levels are not enough of an advantage, so it still warns.
        self.assertEqual(decide(mon('pinsir', level=4), player(150, 100), ctx(lead_level=6)).emote,
                         'alert')

    def test_charge_aborts_when_it_becomes_unsafe(self):
        m = mon('rhyhorn')
        p = player(180, 100)
        decide(m, p, ctx(now=10))
        self.assertEqual(decide(m, p, ctx(now=10 + TELEGRAPH)).kind, 'charge')
        self.assertNotIn(decide(m, player(180, 100, sneak=True), ctx(now=10.8)).kind,
                         ('charge', 'engage'))
        self.assertEqual(m['temper_state']['mode'], 'cool')

    def test_engage_only_at_contact_after_charge(self):
        # Close but not charging: warn first, no battle.
        m = mon('sableye')
        a = decide(m, player(110, 100), ctx(now=10))
        self.assertNotEqual(a.kind, 'engage')
        # Charging but not close: keep charging.
        m = mon('sableye')
        decide(m, player(180, 100), ctx(now=10))
        self.assertEqual(decide(m, player(180, 100), ctx(now=10 + TELEGRAPH)).kind, 'charge')
        m['pos'] = [100 + 180 - 100 - ENGAGE_RANGE - 5, 100]
        self.assertEqual(decide(m, player(180, 100), ctx(now=10.8)).kind, 'charge')
        m['pos'] = [180 - ENGAGE_RANGE, 100]
        e = decide(m, player(180, 100), ctx(now=11.0))
        self.assertEqual(e.kind, 'engage')
        # After starting a battle it cools down and does not start another at once.
        self.assertNotEqual(decide(m, player(180, 100), ctx(now=11.2)).kind, 'engage')

    def test_charge_gives_up_and_goes_home(self):
        m = mon('skarmory')
        p = player(200, 100)
        decide(m, p, ctx(now=10))
        decide(m, p, ctx(now=10 + TELEGRAPH))
        late = decide(m, p, ctx(now=10 + TELEGRAPH + CHARGE_MAX + .01))
        self.assertNotIn(late.kind, ('charge', 'engage'))
        self.assertEqual(m['temper_state']['mode'], 'cool')
        # After chasing too far it gives up and walks home.
        m = mon('skarmory')
        decide(m, p, ctx(now=10))
        decide(m, p, ctx(now=10 + TELEGRAPH))
        m['pos'] = [400, 100]
        back = decide(m, player(430, 100), ctx(now=10.8))
        self.assertEqual(back.kind, 'wander')
        self.assertLess(back.dx, 0)

    def test_simulated_chase_reaches_engage(self):
        """From start to end with a player who stands still: "!" first, then the charge, then the
        battle.
        """
        m = mon('mankey')
        p = player(190, 100)
        now, seen, rng = 10.0, [], Random(3)
        next_at = now
        while now < 16 and (not seen or seen[-1] != 'engage'):
            if now >= next_at - 1e-9:
                a = decide(m, p, Ctx(now=now, rng=rng, lead_level=5))
                seen.append(a.kind)
                next_at = now + a.hold
                v = (a.dx, a.dy, a.speed)
            if v[2] and seen[-1] in ('charge',):
                n = max(.01, (v[0] ** 2 + v[1] ** 2) ** .5)
                m['pos'] = [m['pos'][0] + v[0] / n * v[2] * .05,
                            m['pos'][1] + v[1] / n * v[2] * .05]
            now += .05
        self.assertEqual(seen[0], 'idle')
        self.assertIn('charge', seen)
        self.assertEqual(seen[-1], 'engage')
        self.assertLess(seen.index('idle'), seen.index('charge'))


class Others(unittest.TestCase):
    def test_lazy_sleeps_and_wakes(self):
        m = mon('snorlax')
        a = decide(m, player(300, 100), ctx())
        self.assertEqual((a.kind, a.emote), ('sleep', 'sleep'))
        # Sneaking close without touching: it sleeps on.
        self.assertEqual(decide(m, player(125, 100, sneak=True), ctx()).kind, 'sleep')
        # Touched: it wakes up.
        self.assertNotEqual(decide(m, player(110, 100, sneak=True), ctx()).kind, 'sleep')
        # After a while awake it falls asleep again.
        self.assertEqual(decide(m, player(300, 100), ctx(now=30)).kind, 'sleep')

    def test_friendly_approaches_with_heart(self):
        a = decide(mon('igglybuff'), player(180, 100), ctx())
        self.assertEqual((a.kind, a.emote), ('approach', 'heart'))
        self.assertGreater(a.dx, 0)
        self.assertNotEqual(decide(mon('igglybuff'), player(180, 100), ctx(player_busy=True)).kind,
                            'approach')

    def test_curious_keeps_distance(self):
        far = decide(mon('meowth'), player(230, 100), ctx())
        self.assertEqual(far.kind, 'follow')
        self.assertGreater(far.dx, 0)
        near = decide(mon('meowth'), player(130, 100), ctx())
        self.assertEqual(near.kind, 'follow')
        self.assertLess(near.dx, 0)

    def test_playful_hops_and_chases(self):
        kinds = {decide(mon('totodile'), player(160, 100), ctx(seed=s)).kind for s in range(20)}
        self.assertIn('hop', kinds)
        kinds = {decide(mon('totodile'), None, ctx(seed=s, buddy=(150, 120))).kind
                 for s in range(40)}
        self.assertIn('chase', kinds)

    def test_calm_nature_nudge(self):
        a = decide(mon('machop', nature='谨慎'), player(140, 100), ctx())
        self.assertEqual(a.kind, 'flee')
        # The temperament of the species comes first: a friendly one does not flee, even with a
        # cautious nature.
        self.assertNotEqual(decide(mon('igglybuff', nature='谨慎'), player(140, 100), ctx()).kind,
                            'flee')

    def test_downed_monsters_stay_still(self):
        a = decide(mon('houndour', down=99), player(150, 100), ctx())
        self.assertEqual((a.kind, a.speed, a.emote), ('idle', 0, None))

    def test_leash_returns_home(self):
        m = mon('machop')
        m['pos'] = [200, 100]
        a = decide(m, None, ctx())
        self.assertEqual(a.kind, 'wander')
        self.assertLess(a.dx, 0)


class Contract(unittest.TestCase):
    def test_actions_are_well_formed_and_state_serialisable(self):
        for key in sorted(ALL):
            m = mon(key)
            for nature in ('', '谨慎', '好奇', '活泼', '悠闲'):
                m['nature'] = nature
                for x in (102, 115, 150, 200, 400):
                    for t in (0, .3, .6, 1.0, 3.0):
                        a = decide(m, player(x, 100), ctx(now=10 + t, seed=x))
                        self.assertIsInstance(a, Action)
                        self.assertIn(a.kind, KINDS)
                        self.assertIn(a.emote, EMOTE_CODES)
                        self.assertGreater(a.hold, 0)
                        self.assertGreaterEqual(a.speed, 0)
                state = m.get('temper_state')
                self.assertEqual(json.loads(json.dumps(state)), state)
        # A ctx given as a dict works as well.
        decide(mon('zubat'), player(150, 100), dict(now=1, rng=Random(1), lead_level=1))

    def test_deterministic_with_seeded_rng(self):
        def trace(seed):
            out = []
            for key in sorted(ALL):
                m = mon(key)
                for step in range(12):
                    a = decide(m, player(100 + step * 15, 110),
                               ctx(now=10 + step * .3, seed=seed + step, buddy=(130, 90)))
                    out.append(a)
                out.append(json.dumps(m.get('temper_state'), sort_keys=True))
            return out
        self.assertEqual(trace(5), trace(5))
        self.assertNotEqual(trace(5), trace(6))


if __name__ == '__main__':
    unittest.main()
