"""Score and schedule-integrity regression, no Godot dependency."""
import importlib.util
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
MODULE = ROOT / 'tools/balance/round_robin.py'
if not MODULE.exists():
    MODULE = Path(__file__).with_name('round_robin.py')
spec = importlib.util.spec_from_file_location('round_robin', MODULE)
rr = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rr)


class RoundRobinScoring(unittest.TestCase):
    def setUp(self):
        self.families = ['a', 'b', 'mew']
        self.rows = [dict(a=a, b=b, winner=w, seed=709) for a,b,w in [
            ('a','b','a'), ('b','a','draw'), ('a','mew','b'),
            ('mew','a','a'), ('b','mew','b'), ('mew','b','draw')]]

    def test_complete_seat_swapped_seed(self):
        rr.validate_pairs(self.rows, self.families, 1, 709)
        rr.validate_pairs([r for r in self.rows if 'a' in (r['a'], r['b'])], self.families, 1, 709, 'a')

    def test_half_draw_and_exemption_keeps_rare_opponents(self):
        rates, games = rr.summarize(self.rows)
        self.assertEqual(rates, dict(a=.375, b=.25, mew=.875))
        self.assertEqual(games, dict(a=4, b=4, mew=4))
        goal = rr.target_summary(rates, excluded=('mew',))
        self.assertEqual((goal['lines'], goal['low'], goal['high']), (2,2,0))
        self.assertAlmostEqual(goal['mean_gap_pp'], 16.75)

    def test_inclusive_target_edges(self):
        self.assertEqual(rr.target_summary(dict(a=.48, b=.58))['in_band'], 2)

    def test_missing_or_wrong_seed_rejected(self):
        for rows in (self.rows[:-1], [{**r, 'seed': 0} for r in self.rows]):
            with self.assertRaises(ValueError):
                rr.validate_pairs(rows, self.families, 1, 709)

    def test_duplicate_not_counted_twice(self):
        with self.assertRaises(ValueError):
            rr.validate_pairs(self.rows + self.rows[:1], self.families, 1, 709)

    def test_unknown_outcome_is_not_a_draw(self):
        with self.assertRaises(ValueError):
            rr.validate_pairs([{**self.rows[0], 'winner': 'opponent'}] + self.rows[1:], self.families, 1, 709)

    def test_unknown_focus_rejected(self):
        with self.assertRaises(ValueError):
            rr.validate_pairs(self.rows, self.families, 1, 709, 'missing')


if __name__ == '__main__':
    unittest.main()
