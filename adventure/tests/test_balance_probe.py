"""The balance probe (tools/balance_probe.gd) begins a battle with the same cards as the real referee."""
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from real_battle import started

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'tools'))
import balance_report  # noqa: E402
import try_battles  # noqa: E402


class SameCards(unittest.IsolatedAsyncioTestCase):
    async def test_a_final_form_has_its_ultimate_from_the_start_on_both_sides(self):
        """Without it the probe measured every battle of grown creatures without ultimates."""
        with tempfile.TemporaryDirectory() as folder, mock.patch.dict(os.environ):
            stage, _ = try_battles.make(folder)['try']
            f = try_battles.ready(stage, False)
            for seat, team in enumerate((('blastoise', 'venusaur'), ('charizard', 'raichu'))):
                for form in reversed(team):
                    stage.lead(form, 24, seat)
            f.begin_trial(0, 'canyon_gym', True)
            game = f.fights[0].game
            for seat in (0, 1):
                f.act(seat, 'load', None)
            await started(self, f, 0, game)
            real = {side: row['hand_count'] for side, row in game.frames[0]['state']['sides'].items()}
            parties = game.spec['parties']

        def hands(parties):
            case = dict(name='same', seeds=1, parties=parties, partner_cards=False)
            return balance_report.run_battles(make=lambda seeds: [case])[0]['hands']

        self.assertEqual(real, hands(parties))
        young = [[dict(m, stage=1) for m in party] for party in parties]
        # Two grown ones in the party of each trainer, and the boss.
        self.assertEqual({'a1': 2, 'a2': 2, 'b1': 1}, {s: real[s]-n for s, n in hands(young).items()})


if __name__ == '__main__':
    unittest.main()
