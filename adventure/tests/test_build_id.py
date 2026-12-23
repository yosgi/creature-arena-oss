"""The build id handshake: where the server and the client get their ids, the fallback for local
work, and when the client reloads without ending in a loop (web/build.js).
"""
import importlib.util
import json
import shutil
import subprocess
import tempfile
import unittest
from collections import Counter
from pathlib import Path
from unittest.mock import patch

from rooms.room import join
from transport import build_id
from transport.build_id import client_build, files_hash, server_build
from transport.resources import FILES

from test_growth import Peer

WEB = Path(__file__).parents[1] / 'web'


class Sources(unittest.TestCase):
    def test_dev_fallback_is_the_same_on_both_sides(self):
        with tempfile.TemporaryDirectory() as folder:
            # Local work: without an environment variable and .deploy_commit both sides hash the
            # web files, and the result is stable.
            a = server_build(FILES, env={}, project=Path(folder))
            self.assertEqual(a, client_build(FILES, env={}))
            self.assertEqual(a, server_build(FILES, env={}, project=Path(folder)))
            self.assertTrue(a.startswith('dev-'))

    def test_hash_only_follows_served_web_files(self):
        h = files_hash(FILES)
        self.assertEqual(h, files_hash({k: v for k, v in FILES.items() if not str(v).endswith('.png')}))
        with tempfile.TemporaryDirectory() as folder:
            fake = Path(folder) / 'x.js'
            fake.write_text('1')
            # Files outside web/ do not count.
            self.assertEqual(h, files_hash(dict(FILES, **{'/x.js': fake})))

    def test_deploy_commit_matches_the_pages_build(self):
        sha = 'a' * 40
        with tempfile.TemporaryDirectory() as folder:
            (Path(folder) / '.deploy_commit').write_text(sha + '\n')
            self.assertEqual(sha, server_build(FILES, env={}, project=Path(folder)))
            self.assertEqual(sha, client_build(FILES, env={'ARENA_SOURCE_COMMIT': sha}))
            # The environment variable wins; bad values (with spaces, or "unknown") count as none.
            self.assertEqual('b1', server_build(FILES, env={'PROLOGUE_BUILD_ID': 'b1'}, project=Path(folder)))
            self.assertEqual(sha, server_build(FILES, env={'PROLOGUE_BUILD_ID': 'x y'}, project=Path(folder)))
        self.assertEqual(files_hash(FILES), client_build(FILES, env={'ARENA_SOURCE_COMMIT': 'unknown'}))

    def test_build_script_stamps_the_commit(self):
        script = (Path(__file__).resolve().parents[2] / 'tools' / 'cloudflare' / 'build.sh').read_text()
        self.assertIn('ARENA_SOURCE_COMMIT="$source_commit" python3 adventure/server/package_web.py', script)


class JoinPacket(unittest.IsolatedAsyncioTestCase):
    async def test_join_reply_carries_the_server_build(self):
        with tempfile.TemporaryDirectory() as folder, patch.dict('os.environ', PROLOGUE_DATA=folder):
            app = dict(rooms={}, creates=Counter(), direct=None, build='abc123')
            host = Peer()
            await join(app, host, dict(code=''), 'one')
            self.assertEqual('abc123', host.data['build'])

    def test_production_worker_sends_the_build(self):
        # Online rooms run Godot and worker.py without server.py, so the worker has to send the
        # build id as well.
        src = (Path(__file__).parents[1] / 'server/worker.py').read_text(encoding='utf-8')
        self.assertIn('build=server_build(FILES)', src)

    # The build step of the deployment only has the standard library. server.py needs aiohttp, so
    # skip without it.
    @unittest.skipUnless(importlib.util.find_spec('aiohttp'), 'aiohttp not installed')
    async def test_dev_info_and_join_agree(self):
        import server
        app = server.make_app()
        self.assertEqual(server_build(FILES), app['build'])


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class ClientHandshake(unittest.TestCase):
    def run_node(self, body):
        script = "const b=await import(%s);%s" % (json.dumps((WEB / 'build.js').as_uri()), body)
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual('', out.stderr)
        return json.loads(out.stdout)

    STORE = "const m=new Map(),s={getItem:k=>m.has(k)?m.get(k):null,setItem:(k,v)=>m.set(k,String(v)),removeItem:k=>m.delete(k)};"

    def test_match_and_dev(self):
        r = self.run_node(self.STORE + "console.log(JSON.stringify([b.decide('x','x',s), b.decide('dev-1','dev-1',s), b.decide('x','',s), b.decide('',null,s), m.size]))")
        self.assertEqual([{'action': 'ok'}]*4 + [0], r)

    def test_mismatch_reloads_once_then_backs_off(self):
        r = self.run_node(self.STORE + """
          const out=[]
          for(let k=0;k<7;k++) out.push(b.decide('old','new',s))
          // Another server build id: may reload at once again.
          out.push(b.decide('old','newer',s))
          // A match clears the counter.
          b.settle('new',s); out.push(b.decide('old','new',s))
          console.log(JSON.stringify(out.map(v=>[v.action,v.delay,v.text])))""")
        self.assertEqual(['reload', 0, '游戏已更新，正在刷新…'], r[0])
        self.assertEqual([['wait', d * 1000, '更新中，请稍候'] for d in (15, 30, 60, 120, 240, 240)], r[1:7])
        self.assertEqual('reload', r[7][0])
        self.assertEqual('reload', r[8][0])

    def test_broken_storage_never_loops_fast(self):
        r = self.run_node("""
          const bad={getItem(){throw 1},setItem(){throw 1},removeItem(){throw 1}}
          console.log(JSON.stringify([b.decide('a','b',bad).action, b.decide('a','b',null).action]))""")
        # Without storage it cannot remember whether it reloaded: always wait 15 seconds, never
        # reload in a row, and never raise.
        self.assertEqual(['wait', 'wait'], r)

    def test_couch_frames_reload_the_whole_page(self):
        r = self.run_node("""
          const top={location:{origin:'o'}}; top.top=top
          const frame={top,location:{origin:'o'}}
          const other={top:{get location(){throw 1}},location:{origin:'o'}}
          console.log(JSON.stringify([b.reloadTarget(frame)===top, b.reloadTarget(top)===top, b.reloadTarget(other)===other]))""")
        self.assertEqual([True, True, True], r)


class Wiring(unittest.TestCase):
    def test_game_checks_the_build_before_acting(self):
        src = ''.join((WEB / 'game' / f).read_text(encoding='utf-8') for f in ('session.js', 'connection.js'))
        self.assertIn("if (socket !== ws || stale) return", src)
        self.assertIn("build.decide(clientBuild, data.build, tabStorage())", src)
        self.assertIn("clientBuild = data.build || ''", src)
        self.assertIn('/build.js', FILES)
