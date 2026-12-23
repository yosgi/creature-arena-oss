"""场景技能：资格、碰撞、重新长出、共享的大石头、校验、存档，以及障碍绝不挡住主线。"""
import tempfile
import unittest
from collections import deque
from pathlib import Path

from rooms import saves
from battle.encounter import member
from field.journey import SPOTS, TRAILS
from activities.life import PEOPLE, PIERS, PASSAGES
from world.regions import Z, GATES, MAPS, OUTDOORS, SITES, HOME, center, cell, clear, neighbours, route
from rooms.room import Room
from activities.skills import BY_ZONE, DAY, OBSTACLES, REACH, SKILLS, able, qualified
from field.wild import Field
from stories.valley import VALLEY


def everything(z):
    """最坏情况：所有障碍都在，大石头原位和推过去的位置同时挡着。"""
    out = set()
    for o in BY_ZONE[z]:
        out.add((o['x'], o['y']))
        if 'to' in o:
            out.add(tuple(o['to']))
    return out


def reach(z, blocked, start=None):
    start = start or cell(HOME)
    seen = {start}
    todo = deque(seen)
    while todo:
        for q in neighbours(*todo.popleft()):
            if q not in seen and clear(center(*q), z, blocked):
                seen.add(q)
                todo.append(q)
    return seen


def steps(z, a, b, blocked):
    d = {a: 0}
    todo = deque([a])
    while todo:
        q = todo.popleft()
        if q == b:
            return d[q]
        for n in neighbours(*q):
            if n not in d and clear(center(*n), z, blocked):
                d[n] = d[q]+1
                todo.append(n)
    return 10**6


def needed(z):
    """Every cell the story, routes and tests depend on in region z."""
    out = {}
    for n, g in enumerate(GATES[z]):
        out['gate %s %s' % (n, g['name'])] = (g['x'], g['y'])
    for src in GATES:
        for g in src:
            if g['to'] == z:
                out['landing ' + g['name']] = tuple(g['landing'])
    for k, s in SPOTS.items():
        if s['z'] == z:
            out['spot ' + k] = (s['x'], s['y'])
    for k, pts in TRAILS.items():
        if SPOTS[k]['z'] == z:
            for n, q in enumerate(pts):
                out['trail %s %d' % (k, n)] = tuple(q)
    if z in PIERS:
        x, y = PIERS[z]
        out['pier'] = (x, y-1)
    for name, a, b, _ in PASSAGES:
        for r, x, y in (a, b):
            if r == z:
                out['passage ' + name] = next(q for q in neighbours(x, y) if clear(center(*q), z))
    for person in PEOPLE:
        r, x, y = person[3]
        if r == z:
            out['resident ' + person[0]] = (x, y)
    return out


class Layout(unittest.TestCase):
    def test_count_and_spread(self):
        self.assertGreaterEqual(len(OBSTACLES), 18)
        # 家乡 12 片约 20 处；第一、二章每片各 1–2 处。
        self.assertLessEqual(len(OBSTACLES), 2*OUTDOORS)
        for z in range(OUTDOORS):
            self.assertTrue(1 <= len(BY_ZONE[z]) <= 3, z)
        self.assertEqual({'cut', 'smash', 'strength'}, {o['kind'] for o in OBSTACLES})
        self.assertEqual({'shortcut', 'cache', 'habitat'}, {o['purpose'] for o in OBSTACLES})

    def test_obstacles_sit_on_open_ground_off_the_road(self):
        for o in OBSTACLES:
            rows = MAPS[o['z']]['rows']
            for x, y in [(o['x'], o['y'])] + ([tuple(o['to'])] if 'to' in o else []):
                self.assertIn(rows[y][x], '.,', o)
            self.assertFalse(any(cell(s) == (o['x'], o['y']) for s in SITES[o['z']]), o)

    def test_nothing_needed_is_blocked(self):
        """从镇上出发，所有障碍都在，也能走到每片野外的每个出口、门、地点和足迹。"""
        for z in range(OUTDOORS):
            walls = everything(z)
            base = reach(z, ())
            now = reach(z, walls)
            for name, q in needed(z).items():
                if z == Z('starfall_lake') and name in ('spot lake_island','spot suicune'):
                    from world.regions import LAKE_ISLAND
                    self.assertNotIn(q,base)
                    self.assertIn(q,reach(z,walls,LAKE_ISLAND))
                    continue
                self.assertIn(q, base, (z, name))
                self.assertIn(q, now, (z, name, 'blocked by an obstacle'))
                # 用现成的寻路代码再确认一次。
                if q != cell(HOME):
                    self.assertTrue(route(HOME, center(*q), z, travel=True, blocked=walls), (z, name))
            # 障碍只挡住它身后的小角落，挡掉的格子里没有路面。
            rows = MAPS[z]['rows']
            lost = base - now - walls
            self.assertFalse({q for q in lost if rows[q[1]][q[0]] in '=+'}, z)
            self.assertLess(len(lost), 40, z)

    def test_town_reaches_every_zone(self):
        """跨区：每个出口和落脚点都连着，镇上能走到全部 12 片野外。"""
        connected, todo = {9}, deque([9])
        while todo:
            z = todo.popleft()
            inside = reach(z, everything(z)) if z < OUTDOORS else None
            for g in GATES[z]:
                if g['to'] >= OUTDOORS or g['to'] in connected:
                    continue
                self.assertIn((g['x'], g['y']), inside)
                self.assertIn(tuple(g['landing']), reach(g['to'], everything(g['to'])))
                connected.add(g['to'])
                todo.append(g['to'])
        self.assertEqual(set(range(OUTDOORS)), connected)

    def test_purposes_match_the_map(self):
        for o in OBSTACLES:
            z = o['z']
            walls = everything(z) | {(o['x'], o['y'])}
            if o['purpose'] in ('cache', 'habitat'):
                # 角落和栖息地只能从障碍那一格进去。
                self.assertNotIn(tuple(o['inside']), reach(z, walls), o)
                self.assertIn(tuple(o['inside']), reach(z, walls - {(o['x'], o['y'])}), o)
            else:
                # 近路：拿掉障碍，两侧之间少绕至少十几步。
                around = [q for q in neighbours(o['x'], o['y']) if clear(center(*q), z)]
                far = max(steps(z, a, b, walls) for a in around for b in around if a != b)
                self.assertGreaterEqual(far, 14, o)


class Rules(unittest.TestCase):
    def setUp(self):
        self.f = Field([dict(partner=0), dict(partner=1)], False, seed=3)   # 小火龙、杰尼龟
        self.f.grace = [1e9, 1e9]

    def stand(self, i, o):
        """Put player i on the open side, right beside the obstacle."""
        f, p = self.f, self.f.players[i]
        z = o['z']
        p['region'] = z
        outside = reach(z, f.walls(i, z))
        x, y = f.boulder(o)
        q = next(q for q in neighbours(x, y) if q in outside)
        p['pos'] = center(*q)
        return q

    def first(self, kind, purpose=None):
        return next(o for o in OBSTACLES if o['kind'] == kind and (purpose is None or o['purpose'] == purpose))

    def test_eligibility(self):
        self.assertTrue(able('charmander', 'cut'))      # 爪子
        self.assertTrue(able('bulbasaur', 'cut'))       # 草
        self.assertTrue(able('caterpie', 'cut'))        # 虫
        self.assertFalse(able('squirtle', 'cut'))
        for form in ('machop', 'geodude', 'larvitar', 'marshtomp'):
            self.assertTrue(able(form, 'smash'), form)
        self.assertFalse(able('pichu', 'smash'))
        self.assertTrue(able('machop', 'strength'))     # 格斗
        self.assertTrue(able('snorlax', 'strength'))    # 很重
        self.assertFalse(able('geodude', 'strength'))
        self.assertFalse(able('pichu', 'strength'))
        for rule in SKILLS.values():
            self.assertTrue(rule['move'] and rule['hint'] and rule['tip'])
        book = [member('squirtle', 3, 9), member('pichu', 3, 9), member('machop', 3, 9), member('geodude', 3, 9)]
        self.assertEqual('machop', qualified(book, [0, 1, 2, 3], 'smash'))
        self.assertEqual('geodude', qualified(book, [0, 3, 2], 'smash'))
        self.assertIsNone(qualified(book, [0, 1], 'smash'))
        self.assertIsNone(qualified(book, [], 'cut'))

    def test_collision_before_and_after_cut(self):
        f = self.f
        o = self.first('cut', 'cache')
        z, spot = o['z'], (o['x'], o['y'])
        self.stand(0, o)
        self.assertIn(spot, f.walls(0, z))
        self.assertFalse(clear(center(*spot), z, f.walls(0, z)))
        self.assertNotIn(tuple(o['inside']), reach(z, f.walls(0, z), cell(f.players[0]['pos'])))
        # 点角落里面：走不进去。
        f.act(0, 'move', center(*o['inside']))
        for _ in range(60):
            f.tick(.075)
            self.assertNotIn(cell(f.players[0]['pos']), (spot, tuple(o['inside'])))
        # 用摇杆硬往里走也进不去。
        for _ in range(30):
            dx, dy = spot[0]*24+12-f.players[0]['pos'][0], spot[1]*24+12-f.players[0]['pos'][1]
            n = max(1, abs(dx)+abs(dy))
            f.act(0, 'axis', [dx/n, dy/n])
            f.tick(.075)
        self.assertNotEqual(spot, cell(f.players[0]['pos']))
        self.stand(0, o)
        view = f.view(0)['obstacles']
        self.assertEqual('小火龙', next(v for v in view if v['id'] == o['id'])['who'])
        f.act(0, 'skill', o['id'])
        self.assertIn(o['id'], f.cleared[0])
        self.assertIn('居合斩', f.notices[0][1])
        self.assertNotIn(spot, f.walls(0, z))
        # 只对自己打开：好友那边树还在。
        self.assertIn(spot, f.walls(1, z))
        self.assertTrue(f.skill_events[0])
        # 走进去，捡到角落的道具。
        before = (f.life.coins[0], dict(f.life.bags[0]))
        f.act(0, 'move', center(*o['inside']))
        self.assertTrue(f.paths[0])
        for _ in range(200):
            f.tick(.075)
            if o['id'] in f.caches[0]:
                break
        self.assertIn(o['id'], f.caches[0])
        self.assertNotEqual(before, (f.life.coins[0], f.life.bags[0]))
        self.assertIn('找到了', f.notices[0][1])

    def test_interact_walks_up_then_uses(self):
        f = self.f
        o = self.first('cut')
        q = self.stand(0, o)
        # 从几格外点障碍：先走过去，到了再砍。
        outside = reach(o['z'], f.walls(0, o['z']))
        far = next(c for c in sorted(outside, key=lambda c: abs(c[0]-q[0])+abs(c[1]-q[1]))
                   if abs(c[0]-q[0])+abs(c[1]-q[1]) >= 4)
        f.players[0]['pos'] = center(*far)
        f.act(0, 'interact', {'skill': o['id']})
        self.assertTrue(f.walk_to[0])
        for _ in range(300):
            f.tick(.075)
            if not f.walk_to[0]:
                break
        self.assertIn(o['id'], f.cleared[0])

    def test_regrowth(self):
        f = self.f
        o = self.first('cut')
        self.stand(0, o)
        f.act(0, 'skill', o['id'])
        self.assertIn(o['id'], f.cleared[0])
        f.now += DAY+1
        f.tick_skills()
        # 人还在这片野外：先不长，免得把人关在角落里。
        self.assertIn(o['id'], f.cleared[0])
        f.players[0]['region'] = (o['z']+1) % OUTDOORS
        f.tick_skills()
        self.assertNotIn(o['id'], f.cleared[0])
        self.assertIn((o['x'], o['y']), f.walls(0, o['z']))

    def test_reward_under_the_meadow_boulder(self):
        """风车草原的大石头：推开前看不见道具；推开后两人各能拿一次，不会重复拿。"""
        f = self.f
        o = next(o for o in OBSTACLES if o['z'] == Z('windmill_meadow') and o['kind'] == 'strength')
        item, qty = o['reward']
        self.assertEqual((o['x'], o['y']), tuple(o['inside']))
        shown = lambda i: next(v for v in f.view(i)['obstacles'] if v['id'] == o['id'])['cache']
        f.add_mon(0, member('machop', 4, o['z']))
        self.stand(0, o)
        f.players[0]['pos'] = center(o['x']-1, o['y'])      # 往东推，站在西边
        self.assertIsNone(shown(0))
        f.act(0, 'skill', o['id'])
        self.assertIn('下面好像压着什么东西', f.notices[0][1])
        f.players[1]['region'] = o['z']
        for i in (0, 1):
            self.assertEqual(o['inside'], shown(i))
            before = f.life.bags[i].get(item, 0)
            f.players[i]['pos'] = center(*o['inside'])
            f.tick_skills()
            self.assertEqual(before+qty, f.life.bags[i][item])
            self.assertIn('在大石头下面找到了', f.notices[i][1])
            self.assertIsNone(shown(i))
            f.tick_skills()
            self.assertEqual(before+qty, f.life.bags[i][item])

    def test_overflow_becomes_coins_instead_of_vanishing(self):
        f = self.f
        bag, coins = f.life.bags[0], f.life.coins
        for have, qty, left, paid in ((8, 10, 15, 15), (15, 10, 15, 50), (15, 1, 15, 10), (5, 10, 15, 0)):
            bag['ball_crown'], coins[0] = have, 0
            text = f.stow(0, 'ball_crown', qty)
            self.assertEqual((left, paid), (bag['ball_crown'], coins[0]), (have, qty))
            self.assertEqual(paid > 0, '金币' in text)

    def test_town_corner_holds_ten_crown_balls(self):
        """潮汐镇右上角那圈树：砍开之前就看得见球，每人进去捡 10 个金冠球，只有一次。"""
        f = self.f
        o = next(o for o in OBSTACLES if o['z'] == Z('tide_town'))
        self.assertEqual(['ball_crown', 10], o['reward'])
        for i in (0, 1):
            f.players[i]['region'] = o['z']
            view = next(v for v in f.view(i)['obstacles'] if v['id'] == o['id'])
            self.assertEqual(('ball_crown', o['inside'], False), (view['ball'], view['cache'], view['open']))
            f.players[i]['pos'] = center(*o['inside'])
            f.tick_skills()
            f.tick_skills()
            self.assertEqual(10, f.life.bags[i]['ball_crown'])
            self.assertIn('金冠球 ×10', f.notices[i][1])

    def test_shared_boulder(self):
        f = self.f
        o = self.first('strength')
        f.add_mon(0, member('machop', 4, o['z']))
        self.stand(0, o)
        f.players[1]['region'] = 9
        f.act(0, 'skill', o['id'])
        self.assertEqual(tuple(o['to']), f.pushed[o['id']])
        for i in (0, 1):
            walls = f.walls(i, o['z'])
            self.assertNotIn((o['x'], o['y']), walls)
            self.assertIn(tuple(o['to']), walls)
        self.assertIn('好友推开了', f.notices[1][1])
        self.assertIn('怪力', f.notices[0][1])
        # 永久：过多久都不回去。
        f.players[0]['region'] = 9
        f.now += 10*DAY
        f.tick_skills()
        self.assertIn(o['id'], f.pushed)
        # 点「推」时自动走到石头的另一侧，不会站到石头要去的格子上。
        g = Field([dict(partner=0), dict(partner=1)], False, seed=3)
        g.grace = [1e9, 1e9]
        g.add_mon(0, member('machop', 4, o['z']))
        self.f, keep = g, f
        self.stand(0, o)
        g.act(0, 'interact', {'skill': o['id']})
        for _ in range(200):
            g.tick(.075)
            if not g.walk_to[0]:
                break
        self.assertIn(o['id'], g.pushed)
        self.f = f = keep
        # 推开以后不再有提示。
        f.players[1]['region'] = o['z']
        self.assertTrue(next(v for v in f.view(1)['obstacles'] if v['id'] == o['id'])['open'])

    def test_every_obstacle_can_be_cleared_by_walking_up(self):
        for o in OBSTACLES:
            f = self.f = Field([dict(partner=0), dict(partner=1)], False, seed=3)
            f.grace = [1e9, 1e9]
            f.seen[0]['valley_enter'] = 1  # 走进赤岩谷的村子会先弹一段对话
            f.add_mon(0, member('machop', 4, o['z']))
            f.party[0] = [1, 0] if o['kind'] != 'cut' else [0, 1]
            self.stand(0, o)
            f.act(0, 'interact', {'skill': o['id']})
            for _ in range(200):
                f.tick(.075)
                if not f.walk_to[0]:
                    break
            self.assertTrue(f.is_open(0, o), o)
            self.assertNotIn((o['x'], o['y']), f.walls(0, o['z']), o)

    def test_rejections(self):
        f = self.f
        o = self.first('cut')
        # 杰尼龟不能砍树：只给提示，手记里留一次。
        self.stand(1, o)
        f.act(1, 'skill', o['id'])
        self.assertNotIn(o['id'], f.cleared[1])
        self.assertEqual(SKILLS['cut']['hint'], f.notices[1][1])
        self.assertEqual('', next(v for v in f.view(1)['obstacles'] if v['id'] == o['id'])['who'])
        f.act(1, 'skill', o['id'])
        self.assertEqual(1, sum(SKILLS['cut']['tip'] in line for line in f.log[1]))
        # 太远：小火龙够格也不行。
        q = self.stand(0, o)
        f.players[0]['pos'] = [f.players[0]['pos'][0]+(q[0]-o['x'])*REACH, f.players[0]['pos'][1]+(q[1]-o['y'])*REACH]
        f.act(0, 'skill', o['id'])
        self.assertNotIn(o['id'], f.cleared[0])
        # 不在这片野外、编号不对、类型不对，都不理。
        self.stand(0, o)
        f.players[0]['region'] = (o['z']+1) % OUTDOORS
        f.act(0, 'skill', o['id'])
        # 障碍 id 允许空号（按章节分段），所以「编号不对」取比最大 id 还大的那个，而不是 len(OBSTACLES)。
        for bad in (-1, max(o['id'] for o in OBSTACLES) + 1, 10**6, True, '0', 1.0, None, [0], {'x': 1}):
            f.act(0, 'skill', bad)
            f.act(0, 'interact', {'skill': bad})
        self.assertFalse(f.cleared[0])
        # 碎岩、怪力：小火龙都不行。
        for kind in ('smash', 'strength'):
            r = self.first(kind)
            self.stand(0, r)
            f.act(0, 'skill', r['id'])
            self.assertEqual(SKILLS[kind]['hint'], f.notices[0][1])
        self.assertFalse(f.pushed)

    def test_wild_cannot_cross(self):
        f = self.f
        o = self.first('smash')
        f.add_mon(0, member('geodude', 4, o['z']))
        self.stand(0, o)
        f.act(0, 'skill', o['id'])
        self.assertIn(o['id'], f.cleared[0])
        self.assertIn((o['x'], o['y']), f.wild_walls(o['z']))

    def test_habitat_calls_a_rare_partner_once_a_day(self):
        f = self.f
        o = self.first('smash', 'habitat')
        f.add_mon(0, member('machop', 4, o['z']))
        self.stand(0, o)
        count = len(f.local[o['z']])
        f.act(0, 'skill', o['id'])
        self.assertEqual(count+1, len(f.local[o['z']]))
        m = f.wild[f.serial]
        self.assertEqual(center(*o['inside']), m['home'])
        self.assertGreaterEqual(m['rank'], 4)
        f.cleared[0].clear()
        f.act(0, 'skill', o['id'])
        self.assertEqual(count+1, len(f.local[o['z']]))

    def test_habitat_works_again_after_the_rare_one_leaves(self):
        # 评审发现：稀有伙伴被抓走后原地补了普通伙伴，栖息地从此不再叫稀有的。
        f = self.f
        o = self.first('smash', 'habitat')
        f.add_mon(0, member('machop', 4, o['z']))
        self.stand(0, o)
        f.act(0, 'skill', o['id'])
        m = f.wild[f.serial]
        self.assertEqual(m['habitat'], o['id'])
        f.take(m)
        f.remove(0, m, True)
        self.assertFalse(any(q[2] == m['home'] for q in f.respawn))
        f.now += DAY + 1
        f.cleared[0].clear()
        f.act(0, 'skill', o['id'])
        self.assertTrue(any(q.get('habitat') == o['id'] for q in f.wild.values()))

    def test_corner_items_are_one_time(self):
        f = self.f
        o = next(o for o in OBSTACLES if 'reward' in o)
        f.caches[0][o['id']] = f.now
        f.now += DAY * 3
        f.tick_skills()
        self.assertIn(o['id'], f.caches[0])

    def test_boulder_not_pushed_onto_a_wild_partner(self):
        f = self.f
        o = self.first('strength', 'shortcut')
        f.add_mon(0, member('machop', 4, o['z']))
        self.stand(0, o)
        m = next(iter(f.local[o['z']].values()))
        m['pos'] = list(center(*o['to']))
        f.act(0, 'skill', o['id'])
        self.assertNotIn(o['id'], f.pushed)

    def test_old_save_player_on_obstacle_is_moved(self):
        f = self.f
        o = self.first('cut', 'habitat')
        f.players[0].update(region=o['z'], pos=list(center(o['x'], o['y'])))
        f.unstick()
        self.assertNotIn(tuple(cell(f.players[0]['pos'])), f.walls(0, o['z']))
        f.players[0]['pos'] = list(center(*o['inside']))
        f.unstick()
        self.assertNotEqual(cell(f.players[0]['pos']), tuple(o['inside']))

    def test_solo_companion_shares_the_path(self):
        f = Field([dict(partner=0), dict(partner=1)], True, seed=3)
        o = next(o for o in OBSTACLES if o['kind'] == 'cut')
        f.players[0].update(region=o['z'])
        self.f = f
        self.stand(0, o)
        f.act(0, 'skill', o['id'])
        self.assertNotIn((o['x'], o['y']), f.walls(1, o['z']))

    def test_errors_never_escape(self):
        f = self.f
        f.cleared = None     # 状态坏了也不能把房间打崩
        with self.assertLogs(level='ERROR'):
            f.tick_skills()
            f.use_skill(0, 0)
            self.assertEqual([], f.skills_view(0)['obstacles'])


class Saves(unittest.TestCase):
    def room(self, folder):
        r = Room()
        r.path = Path(folder)/'save.gz'
        r.tokens = ['Alice', 'Bob']
        g = r.game
        for i in (0, 1):
            g.act(i, dict(rev=g.revision, action='ok', value=dict(name='小'+str(i), look=i)))
        for i in (0, 1):
            g.choose(i, [i])
        return r

    def test_save_and_restore(self):
        with tempfile.TemporaryDirectory() as folder:
            r = self.room(folder)
            f = r.game.field
            boulder = next(o for o in OBSTACLES if o['kind'] == 'strength')
            f.cleared[0][0] = f.now
            f.cleared[1][5] = f.now-3
            f.pushed[boulder['id']] = tuple(boulder['to'])
            f.caches[1][6] = f.now
            f.habitats[2] = f.now
            r.save()
            restored = Room()
            restored.path = r.path
            self.assertTrue(saves.restore(restored, 'Alice'))
            ff = restored.game.field
            self.assertEqual(f.cleared, ff.cleared)
            self.assertEqual(f.pushed, ff.pushed)
            self.assertEqual(f.caches, ff.caches)
            self.assertEqual(f.habitats, ff.habitats)
            self.assertIn(tuple(boulder['to']), ff.walls(1, boulder['z']))
            ff.tick(.075)
            restored.game.view(0)

    def test_old_save_without_skills_loads(self):
        with tempfile.TemporaryDirectory() as folder:
            r = self.room(folder)
            r.game.field.cleared[0][0] = 1
            snapshot = saves.snapshot

            def old(room):
                v = snapshot(room)
                del v['skills']
                v.pop('tideStory', None)  # 此夹具模拟新剧情开放前的存档。
                return v
            saves.snapshot = old
            try:
                r.save()
            finally:
                saves.snapshot = snapshot
            restored = Room()
            restored.path = r.path
            self.assertTrue(saves.restore(restored, 'Alice'))
            ff = restored.game.field
            self.assertEqual([{}, {}], ff.cleared)
            self.assertEqual({}, ff.pushed)
            for z in sorted(set(range(OUTDOORS))-ff.roadworks):
                works = {(g['x']+n, g['y']) for g in GATES[z] if g['kind'] == 'gate' and ff.under_works(z, g['to']) for n in (-1, 0, 1)}
                village = ff.valley_walls() if z == VALLEY else set()
                # 北风山的断桥和羊圈的矮门也挡路（north_story），和障碍分开算。
                self.assertEqual(len(BY_ZONE[z]), len(ff.walls(0, z)-works-village-ff.bay_walls(z)-set(ff.north_walls(z))))
            ff.tick(.075)

    def test_bad_skill_data_is_ignored(self):
        f = Field([dict(partner=0), dict(partner=1)], False, seed=3)
        f.load_skills(dict(cleared=[[[999, 1], [0, 2]]], pushed=[[0, [1, 1]], [999, [1, 1]]], habitats=[[-5, 1]]))
        self.assertEqual([{0: 2}, {}], f.cleared)
        self.assertEqual({}, f.pushed)       # 0 号不是大石头
        self.assertEqual({}, f.habitats)


if __name__ == '__main__':
    unittest.main()


class SignsAndObstacles(unittest.TestCase):
    def test_no_obstacle_near_a_signpost(self):
        # 路牌和场景技能分两条分支做：障碍（含石头推开后的位置）不能压在路牌周围 2 格内。
        from world.regions import SIGNS
        from activities.skills import BY_ZONE
        for z,x,y,_ in SIGNS:
            for o in BY_ZONE[z]:
                cells=[(o['x'],o['y'])]+([tuple(o['to'])] if o.get('to') else [])
                for cx,cy in cells:
                    self.assertGreater(max(abs(cx-x),abs(cy-y)),2,(z,o))
