"""The stage tool (tools/stage): who may give it commands, and which processes it counts and ends."""
import importlib.util
import json
import os
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from unittest import mock

STAGE = Path(__file__).resolve().parents[1]/'tools/stage'
STUB = '''
const any = new Proxy(function () {}, { get: (_, k) => k === 'then' ? undefined : any, apply: () => Promise.resolve(any) })
module.exports = { chromium: any }
'''


def tool():
    spec = importlib.util.spec_from_file_location('stage_tool', STAGE/'stage.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def free_port():
    with socket.socket() as probe:
        probe.bind(('127.0.0.1', 0))
        return probe.getsockname()[1]


def ask(port, path, body, **headers):
    headers = {'Content-Type': 'text/plain', **{k.replace('_', '-'): v for k, v in headers.items()}}
    request = urllib.request.Request('http://127.0.0.1:%d%s' % (port, path), body.encode(), headers)
    for _ in range(150):
        try:
            with urllib.request.urlopen(request, timeout=20) as answer:
                return answer.status
        except urllib.error.HTTPError as problem:
            problem.close()
            return problem.code
        except OSError:
            time.sleep(.2)
    raise AssertionError('it did not start')


class Commands(unittest.TestCase):
    def start(self, line, **env):
        process = subprocess.Popen(line, env=dict(os.environ, STAGE_SECRET='right', **env),
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(process.wait)
        self.addCleanup(process.kill)

    def refuses_strangers(self, port, path, body):
        self.assertEqual(200, ask(port, path, body, X_Stage='right'))
        self.assertEqual(403, ask(port, path, body), 'a page of another origin')
        self.assertEqual(403, ask(port, path, body, X_Stage='1'))
        self.assertEqual(403, ask(port, path, body, X_Stage='right', Host='evil.example:%d' % port))

    def test_the_browser_only_obeys_its_stage(self):
        with tempfile.TemporaryDirectory() as folder:
            stub, port = Path(folder)/'stub.cjs', free_port()
            stub.write_text(STUB)
            self.start(['node', str(STAGE/'browser.cjs'), str(port), '1', folder, '{}'],
                       STAGE_PLAYWRIGHT=str(stub))
            self.refuses_strangers(port, '/', '[]')

    def test_the_server_only_runs_code_of_its_stage(self):
        with tempfile.TemporaryDirectory() as folder:
            port = free_port()
            self.start([sys.executable, str(STAGE/'server.py'), '--port', str(port), '--data', folder])
            self.refuses_strangers(port, '/stage', '1+1')


    def test_the_egg_of_the_tests_is_only_there_on_request(self):
        for more in ([], ['--egg']):
            with tempfile.TemporaryDirectory() as folder:
                port = free_port()
                self.start([sys.executable, str(STAGE/'server.py'), '--port', str(port), '--data', folder, *more])
                self.assertEqual(200, ask(port, '/stage', '1', X_Stage='right'))
                code = "from stories import eggs\nprint('sample_fire' in eggs.TABLE)\ns.scene('egg-notice')"
                request = urllib.request.Request('http://127.0.0.1:%d/stage' % port, code.encode(), {'X-Stage': 'right'})
                with urllib.request.urlopen(request, timeout=60) as answer:
                    got = json.load(answer)
                self.assertEqual((bool(more), str(bool(more))), (got['ok'], got['out'].split()[0]), got['out'])
                self.assertEqual(not more, '--egg' in got['out'])

    def test_what_the_stage_changes_in_the_page_is_there(self):
        source = (STAGE/'browser.cjs').read_text()
        web = STAGE.parents[1]/'web'
        for name, text in (('art.js', 'const fieldZoom = (s, me, w, h) => '), ('warmup.js', 'if (local && !engine.loaded()')):
            self.assertIn("'%s'" % text, source)
            self.assertIn(text, (web/name).read_text())

    def test_everybody_put_somewhere_has_a_direction(self):
        with tempfile.TemporaryDirectory() as folder:
            port = free_port()
            self.start([sys.executable, str(STAGE/'server.py'), '--port', str(port), '--data', folder])
            self.assertEqual(200, ask(port, '/stage', '1', X_Stage='right'))
            code = "s.new()\nfor p in s.f.players: p.pop('face', None)\ns.at('windmill_meadow', 28, 27)\nprint([p.get('face') for p in s.f.players])"
            request = urllib.request.Request('http://127.0.0.1:%d/stage' % port, code.encode(), {'X-Stage': 'right'})
            with urllib.request.urlopen(request, timeout=60) as answer:
                self.assertEqual('[0, 0]', json.load(answer)['out'].strip())


class Places(unittest.TestCase):
    def setUp(self):
        folder = self.enterContext(tempfile.TemporaryDirectory())
        self.stage = tool()
        self.stage.BASE, self.stage.HOME = Path(folder), Path(folder)/'mine'

    def test_close_leaves_a_stranger_with_an_old_number_alone(self):
        other = subprocess.Popen(['sleep', '60'])
        self.addCleanup(other.wait)
        self.addCleanup(other.kill)
        self.stage.HOME.mkdir()
        (self.stage.HOME/'stage.json').write_text(json.dumps(dict(pids=[other.pid], game=5, control=6)))
        self.assertEqual([], self.stage.running())
        self.stage.close()
        time.sleep(.2)
        self.assertIsNone(other.poll())

    def test_close_ends_its_own(self):
        script = self.stage.BASE/'server.py'
        script.write_text('import signal, time\nsignal.signal(signal.SIGTERM, signal.SIG_IGN)\ntime.sleep(60)')
        mine = subprocess.Popen([sys.executable, str(script), '--port', '4567'])
        self.addCleanup(mine.wait)
        self.addCleanup(mine.kill)
        time.sleep(.5)
        self.stage.HOME.mkdir()
        self.stage.save(dict(pids=[mine.pid], game=4567, control=6, secret='x'))
        self.assertEqual(0o600, (self.stage.HOME/'stage.json').stat().st_mode & 0o777)
        self.assertEqual(['mine'], self.stage.running())
        # Reap it as soon as it ends, as init does for a real stage.
        threading.Thread(target=mine.wait, daemon=True).start()
        self.stage.close()
        self.assertIsNotNone(mine.poll())

    def test_two_at_once_never_take_the_same_last_place(self):
        code = '''if 1:
            import importlib.util, sys, time
            from pathlib import Path
            spec = importlib.util.spec_from_file_location('stage_tool', sys.argv[1])
            stage = importlib.util.module_from_spec(spec); spec.loader.exec_module(stage)
            stage.BASE, stage.HOME, stage.LIMIT = Path(sys.argv[2]), Path(sys.argv[2])/sys.argv[3], 2
            print(int(stage.reserve(dict(game=1, control=2, secret='x'))), flush=True)
            time.sleep(30)'''
        rows = [subprocess.Popen([sys.executable, '-c', code, str(STAGE/'stage.py'), str(self.stage.BASE), 's%d' % n],
                                 stdout=subprocess.PIPE, text=True) for n in range(6)]
        try:
            self.assertEqual(2, sum(int(row.stdout.readline()) for row in rows))
        finally:
            for row in rows:
                row.kill()
                row.communicate()


if __name__ == '__main__':
    unittest.main()
