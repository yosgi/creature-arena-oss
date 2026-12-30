"""tools/try_battles.py: every kind of battle starts for one and for two, and no save is touched."""
import os
import signal
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'tools'))
import try_battles  # noqa: E402


class Page(unittest.IsolatedAsyncioTestCase):
    async def test_the_page_opens_and_starts_a_game(self):
        from aiohttp.test_utils import TestClient, TestServer
        with tempfile.TemporaryDirectory() as folder, mock.patch.dict(os.environ):
            app = try_battles.make(folder)
            async with TestClient(TestServer(app)) as client:
                self.assertIn('STAGE222', await (await client.get('/try')).text())
                self.assertEqual(200, (await client.get('/')).status)
                self.assertEqual(200, (await client.post('/try/start?solo=1')).status)
                self.assertTrue(app['try'][1]['on'] and app['try'][0].solo)
                own = 'http://127.0.0.1:%d' % client.port
                for status, headers in ((200, {'Origin': own}), (403, {'Origin': 'http://evil.example'}), (403, {'Origin': 'null'}),
                                        (403, {'Origin': 'http://127.0.0.1:1'}), (403, {'Host': 'evil.example'})):
                    game = app['try'][0].f
                    self.assertEqual(status, (await client.post('/try/start?solo=0', headers=headers)).status, headers)
                    self.assertEqual(status == 200, app['try'][0].f is not game, headers)


@unittest.skipUnless(hasattr(signal, 'SIGHUP'), 'no terminals to close here')
class Closing(unittest.TestCase):
    def test_every_way_of_ending_it_removes_its_folder(self):
        for end in (signal.SIGHUP, signal.SIGINT, signal.SIGTERM):
            with self.subTest(end), tempfile.TemporaryDirectory() as folder:
                run = subprocess.Popen([sys.executable, try_battles.__file__, '--no-browser', '--port', '0'], stdout=subprocess.PIPE,
                                       stderr=subprocess.DEVNULL, env=dict(os.environ, TMPDIR=folder), text=True)
                try:
                    self.assertIn('Ctrl-C', run.stdout.readline())
                    self.assertTrue(list(Path(folder).glob('try-battles-*')))
                    run.send_signal(end)
                    run.wait(30)
                finally:
                    run.kill()
                    run.wait()
                    run.stdout.close()
                self.assertEqual([], list(Path(folder).glob('try-battles-*')))


class TryBattles(unittest.TestCase):
    def test_every_battle_starts_alone_and_together(self):
        with tempfile.TemporaryDirectory() as folder, mock.patch.dict(os.environ):
            stage, _ = try_battles.make(folder)['try']
            from battle.encounter import reward
            from creatures.field_data import LINES
            for solo in (True, False):
                with self.subTest(solo=solo):
                    f = try_battles.ready(stage, solo)
                    self.assertTrue(all(mon['level'] == 6 for i in (0, 1) for mon in (f.books[i][n] for n in f.party[i][:3])))
                    for i in (0, 1):
                        for mon in (f.books[i][n] for n in f.party[i][:3]):
                            self.assertEqual(mon['form'], reward(mon, dict(key='geodude', level=6, rank=1), LINES[mon['key']])['form'])
                    try_battles.begin(stage, 'wild')
                    self.assertEqual('geodude', f.fights[0].target['key'])
                    self.assertTrue(f.fights[1] is f.fights[0])
                    f = try_battles.ready(stage, solo)
                    try_battles.begin(stage, 'tide')
                    self.assertEqual('tide', f.fights[0].game.spec['gym'])
                    self.assertEqual(not solo, f.fights[1] is f.fights[0])
                    f = try_battles.ready(stage, solo)
                    try_battles.begin(stage, 'wind_rematch')
                    self.assertEqual([f.books[0][f.party[0][0]]['form'], f.books[1][f.party[1][0]]['form']], list(try_battles.GROWN))
                    self.assertEqual(not solo, f.fights[1] is f.fights[0])
            self.assertEqual(folder, os.environ['PROLOGUE_DATA'])


if __name__ == '__main__':
    unittest.main()
