"""陆地坐骑：烈焰马。设计见 story_mounts.md。

和水面坐骑（mounts.py）共用 p['ride'] / p['moor'] 和同一个动作键；这里只管陆地上不一样的地方：
从哪里跑过来、怎么跑、跳矮栅栏、过门、什么时候自己让人下来。mounts.py 在几处按 kind 分到 steed_* 来。
p['ride'] 里陆地多出来的：
  rear  急停扬蹄的次数；hop [第几次, x0, y0, x1, y1, 用时] 正在跳；jumps 这一趟跳过几次；
  ball  1 是从球里出来的（四周太窄，跑不过来）；lent 铃野借的（1–3 是教到第几步，4 是随便骑），见 reins_story.py
走路判定和人一样（同一个 clear / walls），所以骑着能去的地方走着也能去；跳过去的那一格也必须是走得到的。"""
import math
from collections import deque

from world import map_detail
from world.regions import FENCES, GATES, HEIGHT, MAPS, OUTDOORS, SIGNS, TILE, TOWN, WIDTH, Z, center, cell, clear, route, visible

# 能跳过去的矮东西：低栅栏（横、竖）和倒木。高的围栏、树篱、石头都不行。
LOW = ('lowrail', 'siderail', 'fallen')
JUMPS = {}
for _rid, _props in map_detail.PROPS.items():
    for _kind, _x, _y, *_ in _props:
        if _kind in LOW:
            JUMPS.setdefault(Z(_rid), set()).update(map_detail.footprint(_kind, _x, _y))
JUMPS.setdefault(TOWN, set()).update((_x+_n, _y) for _x, _y, _k in FENCES for _n in range(_k))

ON_TIME, OFF_TIME = 1.35, .5
GLIDE, GLIDE_MIN = 180, 64       # 从多远跑过来；连这么一段空地都没有就从球里出来
STOP_NEAR = 100                  # 要做的事离得比这远，先骑过去再下来
WALK_HOME = 104                  # 借来的那匹自己走回去的快慢（客户端 steeds.js 同一个数）
REAR_TIME, REAR_REST = .5, 2.2   # 扬蹄时站着不走多久、隔多久才会再扬一次
GROUND = {'=': 1, '+': 1, '.': .94, ',': .86}      # 路上最快，长草里慢一点
# 骑着也照做、不用下来的操作。
SEATED = {'team', 'use', 'buy', 'bye', 'resolve', 'dismiss', 'reply', 'mark', 'share', 'lead', 'ok', 'duel', 'gymReady'}


def wide(a, b, z, walls, half=7):
    """从 a 到 b 一路上，马身子的左右两边都过得去。"""
    d = math.dist(a, b) or 1
    u, v = (a[1]-b[1])/d*half, (b[0]-a[0])/d*half
    return all(visible((a[0]+u*k, a[1]+v*k), (b[0]+u*k, b[1]+v*k), z, walls) for k in (-1, 0, 1))


def smooth(way, z, walls):
    """把一格一格的路拉直，只留拐弯的地方。"""
    out, k = [way[0]], 0
    while k < len(way)-1:
        n = next((m for m in range(min(len(way)-1, k+40), k+1, -1) if wide(way[k], way[m], z, walls, 6)), k+1)
        out.append([round(v, 1) for v in way[n]])
        k = n
    return out


class Steeds:
    def init_steeds(self):
        self.steed_then = [None, None]     # 下来以后接着做的那件事
        self.steed_halt = [False, False]   # 正在急停
        self.steed_reared = [-9, -9]       # 上次扬蹄
        self.steed_push = [0, 0]           # 顶着栅栏推了多久
        self.steed_stuck = [0, 0]          # 自己找路时停着没动多久
        self.steed_hop_at = [0, 0]         # 起跳的时刻
        self.steed_retry = [None, None]    # 已经重新找过一次路的那个终点
        self.steed_checked = [None, None]  # 已经看过走不走得直的那个终点
        self.steed_far = {}                # (座位, 编号) -> 还没记进伙伴册的路程（格）

    # ---- 哪里能骑 ----
    def steed_country(self, i, z):
        """这片地方现在适不适合骑马：屋里不行；要摸黑、要小心走、要赶羊的故事没讲完之前也不行。"""
        if not 0 <= z < OUTDOORS:
            return False
        from stories.bay import BAY
        from stories.fog import WOODS
        from stories.north import WIND
        if z == BAY and not self.bay_calm():
            return False
        if z == WOODS and self.fog_on() and not self.fog_done():
            return False
        return z != WIND or self.north_trail() in (0, 7)

    def steed_offer(self, i):
        """现在能不能叫它过来：(编号, 伙伴)。"""
        p = self.players[i]
        if p.get('ride') or self.solo and i or self.mount_busy(i) or self.gym_held(i) or self.valley_watching(i) or \
                not self.steed_country(i, p['region']):
            return None
        found = self.mount_ready(i, kind='land')
        return found if found and cell(p['pos']) in self.dry_land(i, p['region']) else None

    def steed_beside(self, i, at, skip=(), far=26):
        """at 旁边能站人的地方：先左右，再上下，都不行就站在原处。"""
        z = self.players[i]['region']
        walls = self.walls(i, z)
        for gap in (far, far-9):
            for dx, dy in ((-1, 0), (1, 0), (0, 1), (0, -1), (-.7, .7), (.7, .7), (-.7, -.7), (.7, -.7)):
                spot = [round(at[0]+dx*gap, 1), round(at[1]+dy*gap, 1)]
                if clear(spot, z, walls) and visible(at, spot, z, walls) and all(math.dist(spot, s) > 16 for s in skip):
                    return spot
        return list(at)

    def steed_from(self, i, at):
        """它从哪里跑过来：看得见的空地里挑最长的一条直路，左右方向优先（侧着跑最好看）。太窄返回 None。"""
        z = self.players[i]['region']
        walls = self.walls(i, z)
        best = None
        for n in range(16):
            a = n*math.pi/8
            c, s = math.cos(a), math.sin(a)
            run = 0
            while run < GLIDE and clear([at[0]+c*(run+12), at[1]+s*(run+12)], z, walls):
                run += 12
            score = run*(.6+.4*abs(c))
            if run >= GLIDE_MIN and (best is None or score > best[0]):
                best = score, [round(at[0]+c*run, 1), round(at[1]+s*run, 1)]
        return best and best[1]

    # ---- 上来、下去 ----
    def steed_up(self, i):
        offer = self.steed_offer(i)
        if offer:
            n, mon = offer
            self.steed_mount(i, mon['form'], n, mon)

    def steed_mount(self, i, form, n, mon=None, start=None, lent=0):
        p = self.players[i]
        self.stop(i)
        p['sneak'] = False
        spot = self.steed_beside(i, p['pos'])
        moor = p.pop('moor', None)
        if start is None and moor and moor['form'] == form and moor['z'] == p['region'] and math.dist(moor['at'], spot) < 260:
            start = moor['at']
        start = start or self.steed_from(i, spot)
        a = math.atan2(spot[1]-start[1], spot[0]-start[0]) if start and math.dist(start, spot) > 8 else 0
        p['ride'] = self.seat(p, form, n, 0, spot, round(a, 2), mon)
        p['ride'].update(rear=0, jumps=0)
        if lent or 'reins' in self.seen[i]:
            p['ride']['rein'] = 1        # 套着铃野的缰绳
        if start:
            p['ride']['glide'] = [round(v, 1) for v in start]
        else:
            p['ride']['ball'] = 1
        if lent:
            p['ride']['lent'] = lent
        self.steed_then[i] = None
        self.steed_halt[i] = False
        if self.solo:
            # 单人模式的同伴坐到后面，不用在后头追。
            q = self.players[1]
            if q['region'] == p['region'] and not self.fights[1]:
                self.stop(1)
                if math.dist(q['pos'], p['pos']) > 100:
                    q['pos'] = self.companion_landing(p['pos'], p['region'], 1)
                q.pop('moor', None)
                q['ride'] = self.seat(q, form, None, 1, spot, p['ride']['a'], mon)
        self.want_save = True

    def steed_crew(self, i):
        """i 下来时谁跟着下来：前面的人下来，后面的也下来；后面的人可以自己先下。"""
        mate = self.rider_mate(i)
        return [i]+([mate] if mate is not None and self.players[i]['ride']['seat'] == 0 else [])

    def steed_at(self, r):
        """坐骑脚下踩得住的位置：正在跳就算跳到了对面。"""
        return list(r['hop'][3:5]) if r.get('hop') else list(r['at'])

    def steed_leave(self, i):
        """跳下来。开着的面板、走到一半的路都留着，人站稳以后接着走。"""
        r = self.players[i]['ride']
        at, taken = self.steed_at(r), []
        for seat in self.steed_crew(i):
            q = self.players[seat]
            spot = self.steed_beside(seat, at, taken)
            taken.append(spot)
            q['ride'].pop('hop', None)
            q['ride'].update(ph='off', t=self.now, k=0, v=0, at=at, to=spot)
            q['moving'] = False
        self.want_save = True

    def steed_end(self, i, moor=True):
        """马上下来（扑上来开打、掉线、传送）：没有动作，坐骑停在原地等。"""
        r = self.players[i]['ride']
        at, taken = self.steed_at(r), []
        for seat in self.steed_crew(i):
            q = self.players[seat]
            gone = q.pop('ride')
            q.update(pos=self.steed_beside(seat, at, taken), moving=False)
            taken.append(q['pos'])
            self.steed_then[seat] = None
            if moor and gone['seat'] == 0:
                q['moor'] = self.steed_wait(gone, at, q['pos'])
        self.want_save = True

    def steed_wait(self, r, at, pos):
        """人下来以后，它就站在原地等。借来的那匹自己走回铃野身边。"""
        from activities.mounts import MOOR_TIME, facing
        out = dict(form=r['form'], shiny=r['shiny'], at=list(at), a=r['a'], z=r['z'], until=self.now+MOOR_TIME, pet=0,
                   look=facing(math.atan2(pos[1]-at[1], pos[0]-at[0])), **{'from': list(at)})
        if r.get('rein'):
            out['rein'] = 1
        if r.get('lent'):
            # 借来的自己沿着能走的路小跑回去；到了以后原地那匹再接上。
            home = self.reins_home()
            way = self.steed_way(at, home, r['z'], self.walls(0, r['z']))[::-1] or [home]
            out.update(lent=1, at=home, way=smooth([list(at)]+way, r['z'], self.walls(0, r['z']))[1:])
            out['until'] = self.now+1.5+sum(math.dist(u, v) for u, v in zip([at]+out['way'], out['way']))/WALK_HOME
        return out

    def steed_down(self, i):
        """脚刚落地：接着做刚才要做的事，或者把剩下的路走完。"""
        then, self.steed_then[i] = self.steed_then[i], None
        if then and then[0]:
            return self.act(i, *then)
        if self.walk_to[i]:
            p, dest = self.players[i], self.walk_to[i][0]
            self.paths[i] = route(p['pos'], dest, p['region'], True, self.walls(i, p['region']))

    # ---- 操作 ----
    def steed_act(self, i, r, action, value):
        """骑着的时候的操作。返回 True 表示处理完了，False 表示照走路时的来（坐骑会沿着那条路跑过去）。"""
        if action in SEATED:
            return False
        if action in ('axis', 'move', 'approach'):
            if r['ph'] != 'ride' or r['seat'] and action != 'axis':
                return True
            if action == 'axis' and isinstance(value, list) and any(value[:2]):
                self.steed_then[i] = None
            return False
        if r['ph'] == 'on':
            return True
        if action == 'throw' and r['ph'] == 'ride':
            r['act'] = [r['act'][0]+1, 'wave']
            return False
        if r['ph'] == 'ride' and action in ('warp', 'fly'):
            # 前座后座都一样：去不了就照样骑着，只说一声原因。
            why = self.warp_refusal(i, value, action == 'fly')
            if why is None:
                # 下马时人会往旁边挪一点，所以不再量一遍离石碑多远。
                self.steed_end(i, False)
                self.warp_go(i, value)
            elif why:
                self.notice(i, why)
            return True
        if r['ph'] == 'ride' and not r['seat']:
            if action == 'shortcut' and r.get('lent'):
                self.sea_say(i, 'lent', '它回头朝铃野那边看了看，不肯走远。', 5)
                return True
            if action == 'shortcut':
                self.steed_carry(i, lambda seat: self.travel_track(seat, value))
                return True
            there = self.steed_target(i, action, value)
            gate = action == 'interact' and type(value) is int and 0 <= value < len(GATES[r['z']]) and GATES[r['z']][value]['kind'] == 'gate'
            if gate and r.get('lent'):
                self.sea_say(i, 'lent', '它回头朝铃野那边看了看，不肯走远。', 5)
                return True
            if action == 'meet' or gate or there and math.dist(there, r['at']) > STOP_NEAR:
                return False
        self.steed_then[i] = (action, value)
        if r['seat'] and r['ph'] == 'ride':
            self.steed_leave(i)
        return True

    def steed_target(self, i, action, value):
        """这个操作要走到哪里去做；说不准的返回 None（当场下来做）。"""
        z = self.players[i]['region']
        if action == 'site':
            s = self.nearest(i, value)
            return s and center(s['x'], s['y'])
        if action == 'sign':
            return center(*SIGNS[z][1:3])
        if action != 'interact':
            return None
        if type(value) is int and 0 <= value < len(GATES[z]):
            return center(GATES[z][value]['x'], GATES[z][value]['y'])
        if isinstance(value, dict) and type(value.get('talk')) is int and 0 <= value['talk'] < len(self.life.residents):
            here, x, y = self.life.post(value['talk'])
            return center(x, y) if here == z else None
        if isinstance(value, list) and len(value) == 2 and type(value[0]) is int and type(value[1]) is int \
                and 0 <= value[0] < WIDTH and 0 <= value[1] < HEIGHT:
            return center(*value)
        return None

    def steed_carry(self, i, go):
        """骑着过门：人先按走路的规矩过去，过得去就连坐骑一起带过去，跑着的接着跑。"""
        p = self.players[i]
        r, mate, old = p['ride'], self.rider_mate(i), p['region']
        go(i)
        if p['region'] == old:
            r['v'] = 0
            return
        z = p['region']
        door = next((g for g in GATES[z] if g['to'] == old and math.dist(center(g['x'], g['y']), p['pos']) < 90), None)
        a = math.atan2(p['pos'][1]-center(0, door['y'])[1], p['pos'][0]-center(door['x'], 0)[0]) if door else r['a']
        r.update(z=z, at=list(p['pos']), a=round(a, 3))
        r.pop('hop', None)
        if mate is not None:
            q = self.players[mate]
            if not self.solo:
                go(mate)
            if q['region'] == z:
                q['ride'].update(z=z, at=list(r['at']), a=r['a'])
                q['ride'].pop('hop', None)
                q['pos'] = list(p['pos'])
            else:
                q.pop('ride')
        from activities.mounts import facing
        p['face'] = facing(a)
        if not self.steed_country(i, z):
            self.steed_leave(i)

    # ---- 每一刻 ----
    def tick_steeds(self):
        """人在屋里、在打架，外面那匹就一直在门口等着。"""
        for i, p in enumerate(self.players):
            moor = p.get('moor')
            if moor and self.steed_kind(moor) and (p['region'] >= OUTDOORS or p.get('battling')):
                moor['until'] = max(moor['until'], self.now+4)

    def steed_kind(self, r):
        from activities.mounts import RIDES
        return bool(r) and RIDES[r['form']]['kind'] == 'land'

    def steed_mine(self, i):
        """这个座位正骑着陆地坐骑。"""
        return self.steed_kind(self.players[i].get('ride'))

    def steed_fighting(self, i):
        return bool(self.fights[i] or self.results[i] or self.players[i].get('battling') or self.lake_rides[i] or self.bay_held(i))

    def tick_steed(self, i, dt):
        from activities.mounts import RIDES, TURN_BACK, facing, wrap
        p = self.players[i]
        r = p['ride']
        if self.steed_fighting(i):
            return self.steed_end(i)
        if self.ride_phase(i, r):
            return
        mate = self.rider_mate(i)
        if self.mount_busy(i) or self.valley_watching(i) or not self.steed_country(i, r['z']):
            return self.steed_leave(i)
        if self.offline[i] and mate is None and r.get('lent'):
            return self.steed_end(i)     # 借来的那匹自己回铃野身边，别占着不让好友骑
        if self.offline[i] and mate is None:
            self.stop(i)                 # 掉线、刷新页面：它自己停下来等，回来接着骑
        if r.get('hop'):
            return self.steed_fly(i, r)
        spec = RIDES[r['form']]
        z, at = r['z'], r['at']
        walls = self.walls(i, z)
        held = mate is not None and self.players[mate]['ride']['ph'] != 'ride' or self.now-self.steed_reared[i] < REAR_TIME
        # 前面的人掉线了，后面的人接手。
        pilot = mate if self.offline[i] and mate is not None and not self.solo else i
        axis = self.axis[pilot]
        want = None
        if self.steed_then[i]:
            self.paths[i].clear()
            if r['v'] < 45:
                return self.steed_leave(i)
        elif held:
            pass
        elif axis and axis[2] > self.now:
            want = axis[0], axis[1]
        elif self.paths[i] or self.walk_to[i]:
            want = self.steed_follow(i, r, walls, dt)
            if not self.players[i].get('ride') or r['ph'] != 'ride' or r['z'] != z or r['at'] is not at:
                return
        a, v = r['a'], r['v']
        speed = spec['speed']*GROUND.get(MAPS[z]['rows'][cell(at)[1]][cell(at)[0]], 1)
        if want:
            aim = self.steed_dodge(z, at, math.atan2(want[1], want[0]), a, v, walls)
            diff = wrap(aim-a)
            top = speed*min(1, math.hypot(*want))*max(.25, math.cos(min(abs(diff), 1.3)))
            self.steed_halt[i] = abs(diff) > TURN_BACK and v > speed*.5 or self.steed_halt[i] and v > 60 and abs(diff) > 1
            if self.steed_halt[i]:
                top = 0
            # 站着能原地转身，跑起来要绕一点弯。
            rate = spec['turn']*(1.9-1.05*min(1, v/spec['speed']))
            a = wrap(a+max(-rate*dt, min(rate*dt, diff)))
            v += max(-spec['brake']*dt, min(spec['accel']*dt, top-v))
        else:
            if v > spec['speed']*.72:
                self.steed_halt[i] = True
            if self.steed_halt[i] or held or self.steed_then[i]:
                v -= spec['brake']*dt
            else:
                v *= math.exp(-spec['glide']*dt)
            if v < 8:
                v = 0
        if self.steed_halt[i] and v < 48:
            # 从飞奔里刹住：前蹄扬起来。
            self.steed_halt[i] = False
            if self.now-self.steed_reared[i] > REAR_REST and not self.steed_then[i]:
                self.steed_reared[i] = self.now
                r['rear'] = r.get('rear', 0)+1
                v = 0
        r['a'] = round(a, 3)
        if v:
            v = self.steed_step(i, r, a, v, walls, dt, want)
        r['v'] = round(v, 1)
        p.update(pos=list(r['at']), face=facing(a), moving=v > 6)
        self.reins_tick(i, r)

    def steed_follow(self, i, r, walls, dt):
        """自己跑过去：点了地面、点了远处的人或门。返回要往哪边跑；到了就下来，或者直接过门。"""
        z, at, path = r['z'], r['at'], self.paths[i]
        if self.tracking[i] is not None:
            m = self.wild.get(self.tracking[i])
            if not m or math.dist(m['pos'], at) < 62 and visible(m['pos'], at, z, walls):
                self.stop(i)
                return None
        if len(path) > 1 and self.steed_over(i, z, at, path[0]):
            path[:] = [path[0]]          # 中间只隔着一道矮栅栏：不绕，直接跳过去
        while len(path) > 1 and (math.dist(at, path[-1]) < 16 or wide(at, path[-2], z, walls)):
            path.pop()
        aim = self.walk_to[i]
        gate = aim and aim[1][0] == 'gate' and aim[1][1]['kind'] == 'gate'
        if not path:
            if gate and math.dist(at, aim[0]) < 14:
                door = aim[1][1]
                self.walk_to[i] = None
                self.steed_carry(i, lambda seat: self.cross(seat, door))
            elif aim:
                self.steed_leave(i)
            return None
        if len(path) == 1 and math.dist(at, path[0]) > 60 and self.steed_checked[i] != tuple(path[0]):
            # 只剩一条直线了：看看马身子过不过得去，过不去就换成一格一格的路。
            self.steed_checked[i] = tuple(path[0])
            if not wide(at, path[0], z, walls) and not self.steed_over(i, z, at, path[0]):
                path[:] = self.steed_way(at, path[0], z, walls) or path
        u, v = path[-1]
        d = math.dist(at, (u, v))
        last = len(path) == 1
        if last and aim and not gate and d < 52:
            self.steed_leave(i)
            return None
        if d < 12 and last:
            path.pop()
            return None
        # 停着没动：重新找一次路，再不行就算了。
        self.steed_stuck[i] = self.steed_stuck[i]+dt if r['v'] < 12 else 0
        if self.steed_stuck[i] > 1.6:
            self.steed_stuck[i] = 0
            again = self.steed_way(at, path[0], z, walls)
            if not again or self.steed_retry[i] == tuple(path[0]):
                self.steed_retry[i] = None
                self.stop(i)
                return None
            self.steed_retry[i] = tuple(path[0])
            path[:] = again
        k = min(1, max(.3, d/(70 if gate else 110))) if last else 1
        return (u-at[0])/d*k, (v-at[1])/d*k

    def steed_step(self, i, r, a, v, walls, dt, want):
        """跑一步：和人走路同一套判定，会绕过拐角；正对着矮栅栏就跳过去。返回新的速度。"""
        from field.wild import round_corner, step_player
        z, (x, y) = r['z'], r['at']
        dx, dy = math.cos(a)*v*dt, math.sin(a)*v*dt
        if want and v > 95 and self.steed_jump(i, r, a, v, 27):
            return v
        slip = round_corner(x, y, dx, dy, z, walls) if want else 0
        u, w = step_player(x, y, dx, dy, z, walls, slip, True)
        r['at'] = [round(u, 2), round(w, 2)]
        gone, full = math.hypot(u-x, w-y), math.hypot(dx, dy)
        self.steed_walked(i, r, gone)
        if gone > full*.55:
            self.steed_push[i] = 0
            return v if gone > full*.9 else max(v*.97, v*gone/full)
        if v > 120:
            # 直直撞上去：吓一跳，退半步。
            r['hit'] += 1
            if self.now-self.steed_reared[i] > REAR_REST:
                self.steed_reared[i] = self.now
                r['rear'] = r.get('rear', 0)+1
            return 0
        if want:
            self.steed_push[i] += dt
            if self.steed_push[i] > .3 and self.steed_jump(i, r, a, 130, 40):
                return v
        return min(v, 44) if gone > full*.2 else min(v*.6, 30)

    def steed_jump(self, i, r, a, v, reach):
        """正前方 reach 像素以内是矮栅栏、倒木，而且对面站得住、走得到，就跳。"""
        z, (x, y) = r['z'], r['at']
        c, s = math.cos(a), math.sin(a)
        low = JUMPS.get(z)
        if not low or max(abs(c), abs(s)) < .86:
            return False
        dx, dy = (int(math.copysign(1, c)), 0) if abs(c) > abs(s) else (0, int(math.copysign(1, s)))
        cx, cy = cell((x, y))
        gap = ((cx+1)*TILE-x if dx > 0 else x-cx*TILE) if dx else ((cy+1)*TILE-y if dy > 0 else y-cy*TILE)
        land = cx+2*dx, cy+2*dy
        if gap > reach or (cx+dx, cy+dy) not in low or land not in self.dry_land(i, z):
            return False
        to = [center(land[0], 0)[0], y] if dx else [x, center(0, land[1])[1]]
        if not clear(to, z, self.walls(i, z)):
            return False
        length = round(max(.36, min(.52, math.dist((x, y), to)/max(v, 125))), 2)
        r['jumps'] = r.get('jumps', 0)+1
        r['hop'] = [r['jumps'], round(x, 1), round(y, 1), *to, length]
        r['v'] = max(r['v'], 120)
        self.steed_push[i] = 0
        self.steed_hop_at[i] = self.now
        return True

    def steed_over(self, i, z, a, b):
        """从 a 到 b 的直线上，除了一道正对着的矮栅栏，别的都走得通。"""
        low, d = JUMPS.get(z), math.dist(a, b)
        if not low or not 40 < d < 560 or max(abs(b[0]-a[0]), abs(b[1]-a[1])) < d*.9:
            return False
        walls, crossed = self.walls(i, z), set()
        for k in range(1, int(d//5)+1):
            c = cell([u+(v-u)*k*5/d for u, v in zip(a, b)])
            if c in low:
                crossed.add(c)
            elif not clear(center(*c), z, walls):
                return False
        return len(crossed) == 1 and cell(b) in self.dry_land(i, z)

    def steed_way(self, a, b, z, walls):
        """一格一格找出来的路（route 会抄斜角，马身子宽，从两棵树的夹角里钻不过去）。终点在最前面，同 route。"""
        first, goal = cell(a), cell(b)
        back, todo = {first: None}, deque([first])
        while todo:
            c = todo.popleft()
            if c == goal:
                out = [list(b)]
                while back[c]:
                    c = back[c]
                    out.append(center(*c))
                return out[:-1] or out
            for n in ((c[0]+1, c[1]), (c[0]-1, c[1]), (c[0], c[1]+1), (c[0], c[1]-1)):
                if n not in back and clear(center(*n), z, walls):
                    back[n] = c
                    todo.append(n)
        return []

    def steed_dodge(self, z, at, aim, a, v, walls):
        """跑着的马会自己绕开挡在正前方的一棵树、一个墙角：往旁边偏一点就过得去的，偏过去。
        整面墙挡着的绕不开，照旧停在墙前；矮栅栏不绕，留着跳。"""
        low, far = JUMPS.get(z, ()), 16+v*.17
        def free(turn):
            c, s = math.cos(aim+turn), math.sin(aim+turn)
            for k in range(1, int(far//6)+1):
                spot = [at[0]+c*k*6, at[1]+s*k*6]
                if not clear(spot, z, walls) and cell(spot) not in low:
                    return False
            return True
        if free(0):
            return aim
        near = 1 if math.sin(a-aim) >= 0 else -1
        for turn in (.24, .48, .74):
            for side in (near, -near):
                if free(side*turn):
                    return aim+side*(turn+.08)
        return aim

    def steed_fly(self, i, r):
        """在半空中：沿直线过去，落地接着跑。"""
        p = self.players[i]
        _, x0, y0, x1, y1, length = r['hop']
        k = min(1, (self.now-self.steed_hop_at[i])/length)
        r['at'] = [round(x0+(x1-x0)*k, 2), round(y0+(y1-y0)*k, 2)]
        if k >= 1:
            r.pop('hop')
            self.steed_walked(i, r, math.dist((x0, y0), (x1, y1)))
        p.update(pos=list(r['at']), moving=True)

    def steed_walked(self, i, r, d):
        """一起跑了多远，记在这只伙伴身上（手记的「坐骑」页用）。每 10 格记一次，免得伙伴册每帧都在变。"""
        n = r.get('n')
        if type(n) is not int:
            return
        total = self.steed_far.get((i, n), 0)+d/TILE
        if total >= 10:
            mon = self.books[i][n]
            mon['ridden'] = mon.get('ridden', 0)+10
            total -= 10
        self.steed_far[i, n] = total

    # ---- 读档 ----
    def steed_load(self, i, r):
        """存档里正骑着马：还对得上就停在原地接着骑，正在跳的落到对面。返回能不能接着骑。"""
        p = self.players[i]
        hop = r.get('hop')
        if isinstance(hop, list) and len(hop) == 6 and all(type(v) in (int, float) and math.isfinite(v) for v in hop):
            r['at'] = p['pos'] = [float(v) for v in hop[3:5]]
        z = p['region']
        return self.steed_country(i, z) and not r.get('lent') and clear(r['at'], z, self.walls(i, z)) and cell(r['at']) in self.dry_land(i, z)

    # ---- 给客户端 ----
    def steed_do(self, i):
        """骑着马时动作键上能做的事。"""
        r = self.players[i]['ride']
        if r['ph'] != 'ride' or self.steed_then[i] or r.get('hop'):
            return []
        out = [['off', '', 'land']]
        if r['v'] <= 20:
            out.append(['pet', '', r['form']])
        elif r['seat']:
            out.insert(0, ['wave', '', 'land'])
        return out
