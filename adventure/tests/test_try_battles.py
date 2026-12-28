"""tools/try_battles.py: both kinds of battle start for one and for two, and no save is touched."""
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'tools'))
import try_battles  # noqa: E402


class TryBattles(unittest.TestCase):
    def test_a_wild_and_a_gym_battle_start_alone_and_together(self):
        with tempfile.TemporaryDirectory() as folder, mock.patch.dict(os.environ):
            stage, _ = try_battles.make(folder)['try']
            for solo in (True, False):
                with self.subTest(solo=solo):
                    f = try_battles.ready(stage, solo)
                    self.assertTrue(all(mon['level'] == 6 for i in (0, 1) for mon in (f.books[i][n] for n in f.party[i][:3])))
                    try_battles.begin(stage, True)
                    self.assertEqual('geodude', f.fights[0].target['key'])
                    self.assertTrue(f.fights[1] is f.fights[0])
                    f = try_battles.ready(stage, solo)
                    try_battles.begin(stage, False)
                    self.assertEqual('tide', f.fights[0].game.spec['gym'])
                    self.assertEqual(not solo, f.fights[1] is f.fights[0])
            self.assertEqual(folder, os.environ['PROLOGUE_DATA'])


if __name__ == '__main__':
    unittest.main()
