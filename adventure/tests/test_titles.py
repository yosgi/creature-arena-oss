"""进地图的小标题：表、第几话的数法、每人只放一次、开场对话留到卡收起、旧存档不补放、坏数据，还有两边合用一张。"""
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

from world import titles
from field import wild
from world.regions import OUTDOORS, REGION_IDS, TOWN, Z
from transport.resources import FILES
from rooms.session import Adventure
from test_fog_story import Helpers
from test_saves import restored, room

WEB = Path(__file__).parents[1]/'web'


def node(script):
    out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
    assert out.returncode == 0, out.stderr
    return json.loads(out.stdout)


class Table(unittest.TestCase):
    def test_rows(self):
        scenes = set(node(f"import {{sceneNames}} from '{(WEB/'titles.js').as_uri()}';console.log(JSON.stringify(sceneNames))"))
        for key, row in titles.TITLES.items():
            with self.subTest(key):
                self.assertIn(key, REGION_IDS[:OUTDOORS])
                self.assertEqual({'title', 'hint', 'art', 'done'}, set(row))
                self.assertTrue(2 <= len(row['title']) <= 9 and 0 < len(row['hint']) <= 20)
                self.assertIn(row['art'], scenes)
                self.assertIsInstance(row['done'], tuple)  # 写成字符串会按单个字去查

    def test_served(self):
        self.assertEqual(WEB/'titles.js', FILES['/titles.js'])
        sent = json.loads(json.dumps(wild.WORLD))['titles']
        self.assertEqual(len(titles.TITLES), len(sent))
        self.assertEqual('等待归来的电龙', sent[str(TOWN)]['title'])
        self.assertNotIn('done', sent[str(TOWN)])

    def test_two_seats_share_one_card(self):
        base = "zone:3,seat:%d,start:%d,end:%d,live:%s"
        def way(mine, other, merged=True, now=1000):
            return node(f"import {{together}} from '{(WEB/'titles.js').as_uri()}';"
                        f"console.log(JSON.stringify(together({mine},{other},{str(merged).lower()},{now})))")
        waiting = '{zone:3,seat:2,start:0,end:0}'
        showing = '{'+base % (1, 900, 4000, 'true')+'}'
        self.assertEqual('share', way(waiting, showing))
        self.assertEqual('', way(waiting, showing, merged=False))      # 分屏时各放各的
        self.assertEqual('', way(waiting.replace('zone:3', 'zone:4'), showing))
        self.assertEqual('skip', way(waiting, '{'+base % (1, 100, 900, 'false')+'}'))
        self.assertEqual('', way(waiting, '{'+base % (1, 100, 900, 'false')+'}', now=100000))
        # 同一刻开始：只留 1P 的。
        one, two = ('{'+base % (s, 900, 4000, 'true')+'}' for s in (1, 2))
        self.assertEqual(['', 'share'], [way(one, two), way(two, one)])


class Cards(Helpers):
    def test_numbers_follow_the_route(self):
        f = self.f
        f.flags.pop('ranch_fraud')
        f.flags.pop('road')
        self.tick()
        self.put(0, (30, 30), Z('ranch'))
        self.tick()
        self.assertEqual([[2, True], [1, True]], [f.title_view(0), f.title_view(1)])
        self.put(1, (32, 30), Z('windmill_meadow'))
        self.tick()
        self.assertEqual([3, True], f.title_view(1))
        self.put(1, (30, 30), Z('ranch'))          # 后到的人看到的话数一样
        self.tick()
        self.assertEqual(f.title_view(0)[0], f.title_view(1)[0])
        self.put(0, (30, 24), Z('rocky_shore'))    # 没有故事的地图不占话数
        self.tick()
        self.assertIsNone(f.title_view(0))
        self.assertEqual(['tide_town', 'ranch', 'windmill_meadow'], f.title_order)

    def test_once_for_each_player(self):
        f = self.f
        self.tick()
        self.g.act(0, dict(rev=self.g.revision_for(0), action='title', value=['seen', 'tide_town']))
        self.assertEqual([[1, False], [1, True]], [f.title_view(0), f.title_view(1)])

    def test_finished_story_has_no_card(self):
        self.put(0, (30, 30), Z('ranch'))
        self.f.flags['ranch_fraud'] = 'done'
        self.tick()
        self.assertFalse(self.f.title_view(0)[1])

    def test_bad_reports(self):
        f = self.f
        self.tick()
        for value in (None, 'seen', [], ['seen'], ['seen', None], ['seen', []], ['seen', 'nowhere'], ['seen', 'north_wind'], {'seen': 1}):
            f.act(0, 'title', value)
        self.assertEqual([set(), set()], f.title_seen)

    def test_opening_waits_while_walking(self):
        f = self.f
        self.tick()
        f.act(0, 'title', ['hold', 'tide_town'])
        f.panel[0] = 'tide_opening'
        f.act(0, 'axis', [1, 0])
        self.assertEqual('tide_opening', f.panel[0])
        f.act(0, 'axis', [0, 0])
        f.act(0, 'title', ['seen', 'tide_town'])
        f.act(0, 'axis', [1, 0])                   # 卡收起后照旧：走开就收起对话
        self.assertIsNone(f.panel[0])

    def test_hold_expires(self):
        f = self.f
        self.tick()
        f.act(0, 'title', ['hold', 'tide_town'])
        f.act(0, 'title', ['hold', 'ranch'])       # 不在那张地图上：不算
        self.assertLessEqual(f.title_until[0], f.now+titles.CARD_HOLD)
        f.now = f.title_until[0]
        f.panel[0] = 'tide_opening'
        f.act(0, 'axis', [1, 0])
        self.assertIsNone(f.panel[0])

    def test_state_round_trip_and_bad_data(self):
        f = self.f
        f.title_order, f.title_seen = ['tide_town', 'ranch'], [{'tide_town'}, set()]
        kept = json.loads(json.dumps(f.title_state()))
        f.load_titles(kept)
        self.assertEqual(kept, f.title_state())
        for bad in ({}, {'order': 3, 'seen': 'x'}, {'order': [1, None, [], 'nowhere', 'ranch', 'ranch'], 'seen': [[1, {}, 'ranch'], 5, []]}):
            f.load_titles(bad)
            self.assertLessEqual(set(f.title_order), titles.TITLES.keys())
            self.assertEqual(len(set(f.title_order)), len(f.title_order))
            json.dumps(f.title_state())


class Saves(unittest.TestCase):
    def test_kept_over_a_reload(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            r.game.field.tick(.1)
            r.game.field.act(0, 'title', ['seen', 'tide_town'])
            r.save()
            f = restored(r.path).game.field
            self.assertEqual([[1, False], [1, True]], [f.title_view(0), f.title_view(1)])

    def test_old_save(self):
        """没有 titles 的旧存档：老家、现在站着的地方、做完的地图都不补放；没做完的别处下次到了还放。"""
        g = Adventure()
        g.start_solo(g.revision, dict(name='小林', look=0))
        g.choose(0, [0])
        f = g.field
        f.visited[0] = [TOWN, Z('ranch'), Z('windmill_meadow'), Z('starfall_lake')]
        f.players[0]['region'] = Z('ranch')
        f.flags['road'] = 'clear'
        f.load_titles(None)
        self.assertEqual([False, False, False, True], [f.title_first(0, k) for k in ('tide_town', 'ranch', 'windmill_meadow', 'starfall_lake')])
        self.assertEqual(['tide_town', 'ranch', 'windmill_meadow', 'starfall_lake'], f.title_order)


del Helpers
if __name__ == '__main__':
    unittest.main()
