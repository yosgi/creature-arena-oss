import json
import tempfile
import unittest
import gzip
from pathlib import Path

from field.wild import Field, WORLD, TOWN, OUTDOORS, GATES, MAPS, center, clear, route, HOME
from field.journey import SPOTS
from world.regions import SIGNS, NAMES, ZONES, sign_landing, next_gate, Z
from field.signs import sign_center, migrate_signs, GOALS
from battle.encounter import member
from rooms.room import Room
from rooms import saves


class SignTest(unittest.TestCase):
    def setUp(self):
        self.f = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], False, seed=3)
        self.a, self.b = self.f.players

    def run_until_idle(self, seat, steps=500):
        for _ in range(steps):
            self.f.tick(.075)
            if not self.f.walk_to[seat]:
                break

    def place(self, seat, z, cell_xy):
        self.f.players[seat].update(region=z, pos=center(*cell_xy))

    def test_signs_layout(self):
        self.assertEqual(len(SIGNS), OUTDOORS)
        self.assertEqual(WORLD['signs'][TOWN][0], TOWN)
        for z, x, y, name in SIGNS:
            self.assertTrue(name.startswith(NAMES[z]))
            self.assertIn(MAPS[z]['rows'][y][x], '.,=' if ZONES[z].get('town') else '.,')   # 大城镇的路牌立在广场的石板上
            # 站位格能从区域中心走到，且不在任何出入口上。
            landing = sign_landing(z)
            self.assertTrue(clear(center(*landing), z))
            self.assertTrue(route(HOME, center(*landing), z, travel=True))
            self.assertFalse(any((g['x'], g['y']) == (x, y) for g in GATES[z]))

    def test_town_unlocked_at_start(self):
        self.assertEqual(self.f.signs, [{TOWN}, {TOWN}])
        self.assertEqual(self.f.view(0)['signs'], [TOWN])

    def test_unlock_by_walking_and_reading(self):
        f = self.f
        self.place(0, 5, (32, 24))
        f.act(0, 'sign', 5)
        self.assertEqual(f.walk_to[0][1], ('sign', 5))
        self.run_until_idle(0)
        self.assertIn(5, f.signs[0])
        self.assertTrue(f.want_save)
        self.assertNotIn(5, f.signs[1])
        self.assertIn('风车草原路牌', f.log[0][-1])
        self.assertEqual(f.view(0)['signs'], [5, TOWN])
        # 第二次查看：显示本区进度和下一处提示。
        f.act(0, 'sign', 5)
        text = f.view(0)['notice'][1]
        self.assertIn('已调查', text)
        self.assertIn('物种', text)
        self.assertIn('下一处', text)

    def test_cannot_read_sign_of_another_region(self):
        f = self.f
        f.act(0, 'sign', 5)       # 人在潮汐镇
        self.assertIsNone(f.walk_to[0])
        for bad in (-1, 12, 99, '5', None, [5], 5.0):
            f.act(0, 'sign', bad)
            f.act(0, 'warp', bad)
        self.assertEqual(f.signs[0], {TOWN})
        self.assertEqual(self.a['region'], TOWN)

    def test_warp_to_unlocked_sign(self):
        f = self.f
        f.signs[0].add(7)
        self.place(0,TOWN,sign_landing(TOWN))
        before = f.warped[0]
        f.act(0, 'warp', 7)
        self.assertEqual(self.a['region'], 7)
        self.assertEqual(self.a['pos'], center(*sign_landing(7)))
        self.assertGreaterEqual(f.grace[0], f.now + 3 - 1e-9)
        self.assertEqual(f.warped[0], before + 1)
        self.assertEqual(self.b['region'], TOWN)   # 联机时好友不跟着走
        self.assertIn('星落湖', f.view(0)['notice'][1])

    def test_warp_rejections(self):
        f = self.f
        # 没解锁
        f.act(0, 'warp', 3)
        self.assertEqual(self.a['region'], TOWN)
        self.assertEqual(f.notices[0][1], '现在走不开')
        f.signs[0].add(3)
        # 室内
        self.a.update(region=OUTDOORS, pos=center(5, 7))
        f.act(0, 'warp', 3)
        self.assertEqual(self.a['region'], OUTDOORS)
        self.a.update(region=TOWN, pos=HOME.copy())
        f.act(0,'warp',3)
        self.assertEqual(self.a['region'],TOWN)
        self.assertIn('靠近',f.notices[0][1])
        self.place(0,TOWN,sign_landing(TOWN))
        # 忙：在对话、钓鱼、走路线中
        f.life.talk[0] = 1
        f.act(0, 'warp', 3)
        self.assertEqual(self.a['region'], TOWN)
        f.life.talk[0] = None
        f.walk_to[0] = (HOME, ('gate', GATES[TOWN][0]))
        f.act(0, 'warp', 3)
        self.assertEqual(self.a['region'], TOWN)
        f.walk_to[0] = None
        # 结算画面开着：act 只接受 ok
        f.results[0] = dict(kind='wildResult')
        f.act(0, 'warp', 3)
        self.assertEqual(self.a['region'], TOWN)
        f.results[0] = None
        # 好友在对战不影响自己
        self.b['battling'] = True
        f.act(0, 'warp', 3)
        self.assertEqual(self.a['region'], 3)

    def test_warp_during_battle_is_ignored(self):
        f = self.f
        f.signs[0].add(3)
        m = next(m for m in f.local[TOWN].values())
        m['pos'] = [self.a['pos'][0] + 20, self.a['pos'][1]]
        f.start(0, m)
        f.act(0, 'warp', 3)
        self.assertEqual(self.a['region'], TOWN)
        f.fights[0].game.close()

    def test_solo_companion_follows(self):
        f = Field([dict(partner=0), dict(partner=1)], True, seed=4)
        f.signs[0].add(6)
        f.players[0].update(region=TOWN,pos=center(*sign_landing(TOWN)))
        f.act(0, 'warp', 6)
        self.assertEqual([p['region'] for p in f.players], [6, 6])
        self.assertNotEqual(f.players[0]['pos'], f.players[1]['pos'])
        self.assertTrue(all(clear(p['pos'], 6) for p in f.players))
        for _ in range(20):
            f.tick(.075)

    def test_goal_view(self):
        f = self.f
        g = f.view(0)['goal']
        self.assertEqual(g['id'], GOALS[0])
        # 海音搬进了灯塔边的道馆：箭头先指镇上的馆门。
        self.assertEqual(g['z'], SPOTS['tide']['z'])
        self.assertEqual(GATES[TOWN][g['via']]['to'], SPOTS['tide']['z'])
        f.seen[0]['tide'] = '胜利'
        g = f.view(0)['goal']
        # 山路上的鼾声还没拾起竹笛：先指向竹笛。
        self.assertEqual((g['id'], g['z']), ('flute', 5))
        self.assertEqual(g['via'], next_gate(TOWN, 5))
        self.assertEqual(GATES[TOWN][g['via']]['to'], 5)
        f.flags['road'] = 'done'
        self.assertEqual(f.view(0)['goal']['id'], 'wind')
        # 室内：经由出门
        self.a.update(region=OUTDOORS, pos=center(5, 7))
        self.assertEqual(f.view(0)['goal']['via'], 0)
        for k in GOALS:
            f.seen[0][k] = 'done' if k == 'lamplight' else '胜利'
        # 旧校舍不看胜负，看放学以后的结局（school_story.py）。
        f.flags['school_end'] = 'stay'
        f.flags['village'] = '散去幻境'  # 赤岩谷只看最后的决定
        # 家乡的目标都做完了：接着指向枫桥双人道馆。
        self.assertEqual(f.view(0)['goal']['id'], 'maple')
        # 好友的进度不影响自己的目标
        self.assertEqual(f.view(1)['goal']['id'], 'tide')

    def test_after_the_woods_the_story_goes_in_order(self):
        """雾林之后按剧本一站一站指，不会因为雾林旧时算第四章就跳到枫桥；等级也不往回掉。"""
        f = self.f
        f.tide_story.update(active=True, accepted=True, met=True, heard=True, choice=['give','give'])
        f.visited = [set(range(OUTDOORS))]*2
        for p in f.players: p.update(region=Z('fog_woods'), pos=center(30, 25))
        f.fog_goal = f.tide_goal = lambda i: None
        f.flags.update(road='done')
        f.seen[0]['tide'] = '胜利'
        order = []
        while (g := f.goal(0)) and len(order) < 9 and g['id'] != 'maple':
            k = next(k for k in GOALS if not f.goal_done(0, k))
            order.append(k)
            f.seen[0][k] = '胜利'
            f.flags[k] = 'done'
            f.flags['school_end'] = 'stay' if k == 'school' else f.flags.get('school_end')
            if f.flags['school_end'] is None: f.flags.pop('school_end')
        self.assertEqual(['wind', 'bay', 'village', 'school', 'bridge'], order)
        self.assertEqual('maple', f.goal(0)['id'])
        levels = [SPOTS[k]['level'] for k in order+['maple']]
        self.assertEqual(sorted(levels), levels)

    def test_next_gate_reaches(self):
        for z in range(len(MAPS)):
            for dest in range(OUTDOORS):
                n = next_gate(z, dest)
                if z == dest:
                    self.assertIsNone(n)
                else:
                    self.assertIsNotNone(n)

    def test_map_view_data(self):
        f = self.f
        v = f.view(0)
        for key in ('signs', 'goal', 'warped'):
            self.assertIn(key, v)
        json.dumps(v, ensure_ascii=False)
        self.assertEqual(len(WORLD['signs']), OUTDOORS)

    def test_migrate_signs(self):
        # 去过潮汐镇、风车草原和照相馆（室内不算）；读过灯塔和矿工避难所（补发所在的野外）。
        got = migrate_signs([[9, 5, Z('room.photo_studio')], [9]], [{Z('room.lighthouse'), Z('room.miner_shelter')}, set()],
                            [{'bay': 'x', 'evidence:room.lighthouse': 'y'}, {}])
        self.assertEqual(got[0], {9, 5, 9, 2, 11})
        self.assertEqual(got[1], {9})


class SaveTest(unittest.TestCase):
    def start(self, folder):
        r = Room()
        r.path = Path(folder) / 'save.gz'
        r.tokens = ['Alice', 'Bob']
        g = r.game
        for i in (0, 1):
            g.act(i, dict(rev=g.revision, action='ok', value=dict(name='小' + str(i), look=i)))
        for i in (0, 1):
            g.choose(i, [i])
        return r

    def test_signs_survive_checkpoint(self):
        with tempfile.TemporaryDirectory() as folder:
            r = self.start(folder)
            f = r.game.field
            f.signs[0].update({3, 7})
            r.save()
            back = Room()
            back.path = r.path
            self.assertTrue(saves.restore(back, 'Alice'))
            self.assertEqual(back.game.field.signs, [{3, 7, TOWN}, {TOWN}])
            back.game.field.tick(.075)

    def test_old_save_grants_visited_signs(self):
        with tempfile.TemporaryDirectory() as folder:
            r = self.start(folder)
            f = r.game.field
            f.visited[0] += [5, 6]
            f.finds[1].add(OUTDOORS + 9)   # 矿工避难所在月见洞
            r.save()
            v = json.loads(gzip.decompress(r.path.read_bytes()))
            del v['signs']
            r.path.write_bytes(gzip.compress(json.dumps(v, ensure_ascii=False).encode()))
            back = Room()
            back.path = r.path
            self.assertTrue(saves.restore(back, 'Bob'))
            ff = back.game.field
            self.assertEqual(ff.signs[0], {TOWN, 5, 6})
            self.assertEqual(ff.signs[1], {TOWN, 2})
            self.assertIn('goal', back.game.view(0)['scene'])


if __name__ == '__main__':
    unittest.main()


class NoGoalArrow(unittest.TestCase):
    """任务线索只在手记显示，画面边缘的箭头只指向离开视野的真人队友。"""

    def test_field_draws_no_edge_arrow_to_the_goal(self):
        src = (Path(__file__).resolve().parents[1] / 'web/field.js').read_text(encoding='utf-8')
        # 画面（含队友箭头）在 world.js；两份一起查，箭头只能有一处、只指向队友。
        world = (Path(__file__).resolve().parents[1] / 'web/world.js').read_text(encoding='utf-8')
        calls = [line for line in (src + world).splitlines() if 'edgeArrow(' in line and 'import' not in line]
        self.assertEqual(1, len(calls), calls)
        self.assertIn('队友', calls[0])
        for text in (src, world):
            self.assertNotIn('goalBadge(', text)
            self.assertNotIn('goalMarker', text)
            self.assertNotIn('journalLocalMap', text)
        self.assertIn('journalHint(goal)', src)
        life = (Path(__file__).resolve().parents[1] / 'web/life.js').read_text(encoding='utf-8')
        self.assertNotIn('goalBadge(', life)
        signs = (Path(__file__).resolve().parents[1] / 'web/signs.js').read_text(encoding='utf-8')
        self.assertNotIn('regionGoalPin', signs)


class NoFakeCreatures(unittest.TestCase):
    """天气层不画假的伙伴：下雨时潮汐镇灯塔门口、风车草原那三只摆设皮卡丘点不了、也不是野生个体，玩家看了困惑。
    雨天真正的皮丘由服务端（wild.py 的 rain_pichu）赶到那一格，照常能挑战、能抓。"""

    def test_weather_layer_draws_no_decorative_pikachu(self):
        src = (Path(__file__).resolve().parents[1] / 'web/life.js').read_text(encoding='utf-8')
        self.assertNotIn('ids.pikachu', src)
        self.assertNotIn('rainPichu', src)
