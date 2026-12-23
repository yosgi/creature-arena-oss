"""路牌、快速旅行和故事目标。Field 混入这一组方法；服务端说了算，客户端只负责显示。"""
from math import dist

from world.regions import (SIGNS, ROOMS, NAMES, OUTDOORS, TOWN, GATES, center, clear, sign_landing,
                     next_gate, route)
from creatures.field_data import POOLS, CRUSH_GAP
from field.journey import SPOTS, STEPS, heading
from world.regions import ZONES
from stories.lake import LAKE
from stories.fog import WOODS
from stories import chapter2
from stories import chapter3
from stories import chapter4
from stories import chapter5
from stories.north import SPOT_KEYS as NORTH_SPOTS
from activities.shop import equipped

# 站在路牌这么近（像素）就能直接查看，否则先走过去。
SIGN_REACH = 46
# 传送落地后几秒内好斗的野生伙伴不会扑上来（和战后保护同一个机制）。
WARP_GRACE = 3
# 故事目标的先后顺序：先镇上的道馆，再沿着各区的霸主往外走，最后回灯塔陪小灯。
# 按故事顺序（STORY.md「开路之后」）；首领等级跟着这个顺序往上走。
GOALS = ['tide', 'road', 'wind', 'bay', 'village', 'school', 'bridge', 'lamplight']


def sign_center(z):
    _, x, y, _ = SIGNS[z]
    return center(x, y)


def migrate_signs(visited, finds, seen):
    """旧存档没有路牌：去过的区域、调查过的屋子和地点所在的区域都补发，潮汐镇总是解锁。"""
    out = []
    for i in range(2):
        got = {TOWN}
        got.update(z for z in (visited[i] if i < len(visited) else []) if type(z) is int and 0 <= z < OUTDOORS)
        got.update(ROOMS[r-OUTDOORS][0] for r in (finds[i] if i < len(finds) else [])
                   if type(r) is int and OUTDOORS <= r < OUTDOORS+len(ROOMS))
        got.update(SPOTS[k]['z'] for k in (seen[i] if i < len(seen) else {}) if k in SPOTS)
        out.append(got)
    return out


class Signposts:
    def init_signs(self):
        self.signs = [{TOWN}, {TOWN}]
        # 每次传送加一，客户端看到变化就淡入一下（同区传送不会换图，也要有过渡）。
        self.warped = [0, 0]

    # ---- 查看路牌 ----
    def walk_sign(self, i, z):
        p = self.players[i]
        if type(z) is not int or not 0 <= z < OUTDOORS or p['region'] != z:
            return
        if dist(p['pos'], sign_center(z)) <= SIGN_REACH:
            self.stop(i)
            return self.read_sign(i, z)
        dest = center(*sign_landing(z))
        self.stop(i)
        # 场景技能的障碍（未砍的树、未推的石头）也要绕开。
        self.paths[i] = route(p['pos'], dest, z, travel=True, blocked=self.walls(i, z))
        if self.paths[i]:
            self.walk_to[i] = (dest, ('sign', z))

    def read_sign(self, i, z):
        p = self.players[i]
        if p['region'] != z or dist(p['pos'], sign_center(z)) > SIGN_REACH+8:
            return
        x, y = sign_center(z)
        if y < p['pos'][1]-4:
            p['face'] = 4
        if z not in self.signs[i]:
            self.signs[i].add(z)
            # 解锁路牌是关键时刻：rooms.py 看到 want_save 就立刻存一次档。
            self.want_save = True
            # 解锁卡片由客户端根据 signs 的变化弹出，这里只记进手记。
            self.record(i, '解锁了' + SIGNS[z][3] + '，可以在石碑处快速旅行。')
            self.changes[i] += 1
            return
        self.notice(i, self.sign_report(i, z))

    def sign_report(self, i, z):
        # 只是一时出现的剧情地点（绕圈的小枫、脚印、林中的小满）不算进调查进度。
        places = [s for s in SPOTS.values() if s['z'] == z and s['kind'] not in ('legend', 'elite')
                  and not s.get('transient')]
        rooms = [n+OUTDOORS for n, r in enumerate(ROOMS) if r[0] == z]
        done = sum(s['id'] in self.seen[i] for s in places) + sum(r in self.finds[i] for r in rooms)
        pool = set(POOLS[z])
        owned = {b.get('key') for b in self.books[i]} | {b.get('form') for b in self.books[i]}
        lines = [NAMES[z] + '　已调查 %d/%d　物种 %d/%d' % (done, len(places)+len(rooms),
                                                         len(pool & owned), len(pool))]
        if ZONES[z].get('chapter'):
            lines.append(self.crush_note(i, z))
        hint = self.sign_hint(i, z)
        if hint:
            lines.append('下一处 · ' + hint)
        return '\n'.join(lines)

    def crush_note(self, i, z):
        """第一章路牌如实说明碾压直投的门槛：随行伙伴比野生的高 CRUSH_GAP 级才能不打直接投。"""
        lead = self.books[i][self.players[i]['slot']]['level']
        low, high = ZONES[z]['wild']
        top = lead - CRUSH_GAP
        if top < low:
            return '碾压直投 · 随行 Lv%d，这里的野生伙伴（Lv%d–%d）都要先对战' % (lead, low, high)
        if top >= high:
            return '碾压直投 · 随行 Lv%d，Lv%d 以下的都能直接投球（稀有的仍要先对战）' % (lead, high)
        return '碾压直投 · 随行 Lv%d，只有 Lv%d–%d 的能直接投球，更高的要先对战' % (lead, low, top)

    def sign_hint(self, i, z):
        here = (SIGNS[z][1], SIGNS[z][2])
        todo = [s for s in self.spots_for(i, z) if not s.get('hidden') and s['id'] not in self.seen[i]
                and s['kind'] not in ('legend', 'elite')]
        if todo:
            s = min(todo, key=lambda s: dist(here, (s['x'], s['y'])))
            return s['name'] + '（' + heading(here, (s['x'], s['y'])) + '边）'
        for n, r in enumerate(ROOMS):
            if r[0] == z and n+OUTDOORS not in self.finds[i]:
                return r[4] + '（' + heading(here, (r[1], r[2])) + '边）'
        for g in GATES[z]:
            if g['kind'] == 'gate' and g['to'] not in self.visited[i] and self.gate_open(z,g['to']):
                return '沿' + g['name'] + '去' + NAMES[g['to']]
        return '这一带都走遍了'

    # ---- 快速旅行 ----
    def warp_refusal(self, i, z, flying=False):
        """现在能不能传送过去：能就返回 None，不能就返回要说的话（乱填的地图号不用说，返回空）。"""
        if type(z) is not int or not 0 <= z < OUTDOORS:
            return ''
        p = self.players[i]
        if z not in self.story_regions() or z not in self.signs[i] or self.busy(i) or p['region'] >= OUTDOORS or p.get('battling'):
            return '现在走不开'
        origin = p['region']
        if flying:
            if not equipped(self,i,'fly'):
                return '需要佩戴白羽翅膀才能从地图飞行。'
        elif not self.town_platform(i) and (origin not in self.signs[i] or dist(p['pos'], sign_center(origin)) > SIGN_REACH):
            return '靠近已解锁的石碑才能快速旅行。'

    def warp(self, i, z, flying=False):
        why = self.warp_refusal(i, z, flying)
        if why is not None:
            return why and self.notice(i, why)
        self.warp_go(i, z)

    def warp_go(self, i, z):
        """已经查过能去，直接过去。"""
        x, y = sign_landing(z)
        # 单人模式的同伴跟着一起走，和过出入口一样。
        for seat in ([0, 1] if self.solo else [i]):
            if seat != i and (self.fights[seat] or self.players[seat].get('battling')):
                continue
            self.stop(seat)
            q = self.players[seat]
            spot = center(x, y)
            if seat != i:
                spot = self.companion_landing(spot,z,seat)
            q.update(region=z, pos=spot, face=4, moving=False)
            self.grace[seat] = max(self.grace[seat], self.now+WARP_GRACE)
            self.warped[seat] += 1
            self.events[seat] = None
            self.changes[seat] += 1
        self.notice(i, '来到了' + SIGNS[z][3])

    def sign_act(self, i, action, value):
        if action == 'sign':
            return self.walk_sign(i, value)
        if action in ('warp','fly'):
            return self.warp(i, value, flying=action=='fly')

    # ---- 故事目标 ----
    def goal_done(self, i, k):
        if self.tide_story['active'] and k == 'lamplight':
            return True  # 新旅程的电龙目标由 tide_goal 单独管理。
        if k == 'lamplight':
            return self.seen[i].get(k) == 'done'
        if k == 'school':
            return self.school_over()
        if k == 'village':
            return k in self.flags  # 打赢不算完：两种结局都只看最后的决定。
        if SPOTS[k]['kind'] == 'gym':
            return self.seen[i].get(k) == '胜利'
        return k in self.flags or self.seen[i].get(k) == '胜利'

    def goal(self, i):
        """下一个故事目标：{id, name, z, x, y}，目标不在本区时带 via（本区该走的出入口下标）。

        在第一章的区域（含道馆）里时，先指第一章的目标（枫桥道馆）；家乡的目标都做完了也接着指它。
        第二章的区域里先指第二章的目标；第三章的区域（含两座道馆）里先指第三章的目标；第四章同理。"""
        z = self.players[i]['region']
        home = z if z < OUTDOORS else ROOMS[z-OUTDOORS][0]
        ch1, ch2, ch3 = self.ch1_goals(i), self.ch2_goals(i), self.ch3_goals(i)
        ch4, ch5 = self.ch4_goals(i), self.ch5_goals(i)
        if self.roadworks:  # 第二到第五章的故事还没重新做，路封着：不往那边指。
            ch2, ch3, ch4, ch5 = [], [], [], []
        chapter = ZONES[home].get('chapter')
        # 本章区域里先指本章的目标；都没有再按家乡 → 第一章 → 第二章 → 第三章 → 第四章 → 第五章。
        k = ch5[0] if ch5 and chapter == 5 else ch4[0] if ch4 and chapter == 4 else ch3[0] if ch3 and chapter == 3 \
            else ch2[0] if ch2 and chapter == 2 else ch1[0] if ch1 and (chapter == 1 if self.roadworks else chapter) else None
        # 救下拉普拉斯以后，下一段主线是城外雾林：在雾林里排在第四章前面，在星落湖排在灯塔的委托前面，
        # 在别的章节区域里仍先指那一章的目标。
        fog = self.fog_goal(i)
        k = self.ranch_goal(home) or self.lake_goal(i, home) or (fog if home in (LAKE, WOODS) else None) \
            or self.school_goal(home) or self.bay_goal_here(home) or self.valley_goal(home) or self.north_goal(i, home) or k or self.tide_goal(i) or fog
        revealed = self.story_regions()
        left = [k for k in GOALS if not self.goal_done(i, k)]
        # 先指地图上已经露出来的地方：指着还没露出来的，玩家只会看到「没有新线索」。
        k = k or next((k for k in left if self.goal_home(k) in revealed), None) or (left[0] if left else None) or (ch1[0] if ch1 else None) \
            or (ch2[0] if ch2 else None) or (ch3[0] if ch3 else None) or (ch4[0] if ch4 else None) \
            or (ch5[0] if ch5 else None)
        if not k:
            return None
        if k in chapter2.GOALS:
            k = self.ch2_goal_spot(i, k)
        elif k in chapter3.GOALS:
            k = self.ch3_goal_spot(i, k)
        elif k in chapter4.GOALS:
            k = self.ch4_goal_spot(i, k)
        elif k in chapter5.GOALS:
            k = self.ch5_goal_spot(i, k)
        s = self.fog_goal_location(k) or self.valley_goal_location(k) or self.school_goal_location(i, k) or self.ranch_goal_location(k) or self.tide_goal_location(k) or SPOTS[k]
        if s.get('id') in NORTH_SPOTS:
            s = self.north_point(dict(s))
        # 霸主还缺前置线索时，先指向第一处没解决的线索。
        # 只认 SPOTS 里的地点：步骤表里混进别的键（比如只是个 flag）也不能让 view 抛 KeyError。
        step = next((n for n in STEPS.get(k, []) if n not in self.flags and n in SPOTS), None)
        if step and k not in self.flags and self.seen[i].get(k) != '胜利' and not (k=='road' and self.tide_story['active'] and 'meadow_met' not in self.flags):
            s = SPOTS[step]
        if k == 'hall_keeper' and s['id'] == k:
            s = dict(s, **self.ch4_host())
        if k == 'bay':
            # 沉船湾：先指村口的海生婶，再指没救的那一处（bay_story.bay_goal）。
            step = self.bay_goal()
            s = dict(SPOTS[step['id']], **step)
        out = dict(id=s['id'], name=s['name'], z=s['z'], x=s['x'], y=s['y'])
        z = self.players[i]['region']
        if z != s['z']:
            out['via'] = next_gate(z, s['z'], self.road_ahead(revealed))
        return out

    def goal_home(self, k):
        """目标所在的野外区域（在屋里就是屋子所在的那片）。"""
        z = SPOTS[k]['z']
        return z if z < OUTDOORS else ROOMS[z-OUTDOORS][0]

    def travel_view(self, i):
        z = self.players[i]['region']
        revealed = self.story_regions()
        gates = [n for n,g in enumerate(GATES[z]) if g['kind'] != 'gate' or self.gate_open(z,g['to'],revealed)]
        goal = self.goal(i)
        if goal:
            dest = goal['z']
            home = dest if dest < OUTDOORS else ROOMS[dest-OUTDOORS][0]
            # 还没露出来、但顺着开着的路能走到的（星落湖开路以后）照样指过去。
            if home not in revealed and not (self.lake_roads_open() and goal.get('via') in gates):
                goal = None
            elif goal.get('via') not in gates:
                goal.pop('via',None)
        links = [[a,g['to']] for a in sorted(revealed) for g in GATES[a]
                 if g['kind']=='gate' and a < g['to'] and self.gate_open(a,g['to'],revealed)]
        return dict(signs=sorted(self.signs[i] & revealed), goal=goal, warped=self.warped[i],
                    revealedRegions=sorted(revealed), revealedLinks=links, openGates=gates,
                    roadworks=[n for n,g in enumerate(GATES[z]) if g['kind']=='gate' and self.under_works(z,g['to'])])
