"""星落湖里游着的鱼群：客户端按这张表画（web/swimmers.js），在鱼群附近下竿，更容易钓到看见的那种。

每群鱼沿一个椭圆绕圈，整圈都在水里（test_swimmers.py 逐点检查）。form 物种，tier 稀有档（对应 fishing.TIERS），
x / y 圈心（格），rx / ry 半径（格），n 几只，speed 每秒转多少弧度，when 只在白天 day 或夜里 night 出来。
"""
import math

from world.regions import Z

SCHOOLS = [
    dict(form='magikarp', tier='common', x=23, y=16, rx=6, ry=2.6, n=7, speed=.22),
    dict(form='goldeen', tier='common', x=40, y=16, rx=5, ry=2.6, n=6, speed=-.26, when='day'),
    dict(form='poliwag', tier='common', x=16, y=27, rx=2.4, ry=1, n=4, speed=.5),
    dict(form='horsea', tier='rare', x=26, y=32, rx=2.6, ry=.6, n=3, speed=-.4),
    dict(form='staryu', tier='rare', x=40, y=17, rx=4.5, ry=2, n=5, speed=.16, when='night'),
    dict(form='horsea', tier='rare', x=48, y=28, rx=1.2, ry=2, n=2, speed=.45),
    dict(form='dratini', tier='very-rare', x=27, y=19, rx=3, ry=1.6, n=1, speed=.3),
]
for row in SCHOOLS:
    row['zone'] = Z('starfall_lake')
# 浮漂离鱼群的圈多近（格）算「就在旁边」。
REACH = 5


def active(zone, night):
    """这片水里此刻看得见的鱼群下标。"""
    return [n for n, s in enumerate(SCHOOLS) if s['zone'] == zone and s.get('when') in (None, 'night' if night else 'day')]


def near(zone, x, y, night):
    """浮漂旁边的鱼：[(稀有档, 物种键)]。"""
    out = []
    for n in active(zone, night):
        s = SCHOOLS[n]
        gap = math.hypot(max(0, abs(x-s['x'])-s['rx']), max(0, abs(y-s['y'])-s['ry']))
        if gap <= REACH:
            out.append((s['tier'], s['form']))
    return out
