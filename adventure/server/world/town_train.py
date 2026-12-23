"""枫桥镇的环线小火车和枫树林里路过的火车：车在哪儿只由时间决定。

服务端用 Field.now 算，客户端用同一份时刻表和同一个钟自己算（web/town.js 的 trainAt 是这里的翻译），
所以两位玩家、两半屏幕看到的是同一列车，断线重连、读档回来车也在它该在的地方。
这个文件只有纯函数，不碰存档和玩家。
"""
from math import cos, hypot, sin

from world import town_map
from world.town_map import DWELL, LENGTH, SPEED, STATIONS, STOPS, TILE, WOOD_RAIL, at

EASE = 1.5                 # 起步、进站各用多少秒
# 车头中心在停车点；后面每节车厢的中心依次往后隔 CAR 像素。
CAR = 46
CARS = 4                   # 车头 + 三节车厢；凑齐八枚印章后再多挂一节
HALF = (22, 13)            # 一节车的半长、半宽
WHISTLE_BEFORE = 1.6       # 出站前多久鸣笛


def legs():
    """[(出站时刻, 到下一站的时刻, 起点距离, 路程)]，从中央站停稳那一刻开始算一圈。"""
    out, t = [], 0
    for n, here in enumerate(STOPS):
        gap = (STOPS[(n+1) % len(STOPS)]-here) % LENGTH
        go = t+DWELL
        t = go+gap/SPEED+EASE
        out.append((go, t, here, gap))
    return out


LEGS = legs()
LAP = LEGS[-1][1]


def travelled(t, gap):
    """出站 t 秒后走了多远：匀加速起步，匀速，匀减速进站。"""
    total = gap/SPEED+EASE
    if t <= 0:
        return 0
    if t >= total:
        return gap
    if t < EASE:
        return SPEED/EASE/2*t*t
    if t > total-EASE:
        return gap-SPEED/EASE/2*(total-t)**2
    return SPEED*(t-EASE/2)


def state(now):
    """(车头走到环线哪儿, 停在哪一站或 None, 下一站, 还有几秒出站 / 到站)。"""
    t = now % LAP
    for n, (go, arrive, start, gap) in enumerate(LEGS):
        if t < go:
            return start, n, n, go-t
        if t < arrive:
            return start+travelled(t-go, gap), None, (n+1) % len(LEGS), arrive-t
    return STOPS[0], 0, 0, 0


def eta(now, station):
    """离这一站下一次停稳还有几秒；正停着就是 0。"""
    if state(now)[1] == station:
        return 0
    stop = LEGS[station-1][1] % LAP
    return (stop-now) % LAP


def car(now, n):
    """第 n 节（0 是车头）中心的位置和朝向。"""
    return at(state(now)[0]-n*CAR)


# ---- 枫树林里那列过路的火车 ----
WOOD_EVERY, WOOD_SPEED, WOOD_CARS = 44, 150, 5
WOOD_LENGTH = 64*TILE


def wood_cars(now):
    """过路火车每节的 (x, y, 朝向)；不在图上时是空的。双数趟往东，单数趟往西。"""
    n, t = divmod(now, WOOD_EVERY)
    head = t*WOOD_SPEED-60
    if head-WOOD_CARS*CAR > WOOD_LENGTH+60:
        return []
    y = WOOD_RAIL*TILE+12
    if n % 2:
        return [(WOOD_LENGTH-head+k*CAR, y, 3.141592653589793) for k in range(WOOD_CARS)]
    return [(head-k*CAR, y, 0) for k in range(WOOD_CARS)]


def nudge(pos, cars, clear, step):
    """站在车跟前的往旁边让：返回新位置；没碰着返回 None。只往能站的地方推，推不动就先不动。"""
    x, y = pos
    for cx, cy, a in cars:
        dx, dy = x-cx, y-cy
        if hypot(dx, dy) > 60:
            continue
        along, across = dx*cos(a)+dy*sin(a), -dx*sin(a)+dy*cos(a)
        if abs(along) > HALF[0]+6 or abs(across) >= HALF[1]+5:
            continue
        side = 1 if across >= 0 else -1
        for s in (side, -side):
            # 先看那一侧的落脚处能不能站，再一步一步挪过去。
            goal = HALF[1]+7
            gx, gy = cx+cos(a)*along-sin(a)*s*goal, cy+sin(a)*along+cos(a)*s*goal
            if not clear([gx, gy]):
                continue
            far = hypot(gx-x, gy-y)
            k = min(1, step/max(.01, far))
            return [x+(gx-x)*k, y+(gy-y)*k]
    return None


def public():
    """给客户端的时刻表（WORLD['town']['train']）。"""
    return dict(track=[[k, round(size, 3), list(p), round(a, 6)] for k, size, p, a in town_map.TRACK], length=LENGTH,
                speed=SPEED, ease=EASE, lap=LAP, car=CAR, cars=CARS, radius=town_map.RADIUS*TILE,
                legs=[list(v) for v in LEGS], stops=[dict(name=s['name'], x=s['wait'][0], y=s['wait'][1]) for s in STATIONS],
                wood=[WOOD_EVERY, WOOD_SPEED, WOOD_CARS, WOOD_RAIL*TILE+12, WOOD_LENGTH])
