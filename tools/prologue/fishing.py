"""钓鱼：假咬钩、真咬钩的时间表，拉线小游戏，咬钩后的收获表。

参数都在 progression.json 的 fishing 一节，这里只负责读表和计算，不碰房间状态（life.py 管）。

拉线小游戏全部用整数运算（xorshift32 随机数），浏览器（web/fishing.js）和服务端跑出来一模一样：
服务端在咬钩时选好收获和种子，把种子和参数发给客户端；客户端本地模拟、按 tick 回传「按住 / 松开」，
服务端用同一份输入重放，结果只认服务端算的。
"""
import json
from pathlib import Path

TABLE = json.loads((Path(__file__).resolve().parent/'progression.json').read_text(encoding='utf-8'))['fishing']

# 拉线小游戏：每秒 20 拍，条高 1000，最长 200 拍（10 秒）。
DT = .05
BAR = 1000
MAX_TICKS = 200
START = 300
FULL = 1000
# 按住时捕捉框每拍加速、松开时每拍下落，速度上限（单位：条高 / 拍）。
LIFT, GRAVITY, VMAX = 3, 3, 36
# 服务端最多比墙钟多收这么多拍（服务端时钟每拍 75 ms，跳着走）。
LEAD = 8
# 客户端一直不回传（切后台、网络卡住）时，墙钟过了 MAX_TICKS 再等这么久就按「松开」补齐判定。
SLACK = 2.5
# 一个输入包最多带的拍数（24 拍 = 1.2 秒）。
BATCH = 24
TIERS = ('loot', 'common', 'rare')
# 拉线输入的令牌桶：每座位最多攒 BUDGET 个包，每秒补 REFILL 个（客户端每 0.2 秒发一个）。
BUDGET, REFILL = 8, 12
MASK = 0xffffffff


def xorshift(x):
    x ^= (x << 13) & MASK
    x ^= x >> 17
    x ^= (x << 5) & MASK
    return x & MASK


def params(tier, bait):
    """这一档的小游戏参数，按发给客户端的顺序排好（web/fishing.js 按同样顺序读）。"""
    r = TABLE['reel'][tier]
    zone = r['zone'] + (TABLE['reel']['bait_zone'] if bait else 0)
    return [r['speed'], r['dart'], r['retarget'][0], r['retarget'][1], zone, r['gain'], r['drain'],
            LIFT, GRAVITY, VMAX, MAX_TICKS, START]


class Reel:
    """拉线小游戏的确定性模拟。step(hold) 每次推进一拍，result 是 None / 'win' / 'lose' / 'timeout'。"""

    def __init__(self, seed, p):
        (self.speed, self.dart, self.rmin, self.rmax, self.size, self.gain, self.drain,
         self.lift, self.gravity, self.vmax, self.limit, start) = p
        self.x = (seed & MASK) or 1
        self.fish = BAR // 2
        self.target = self.fish
        self.wait = 0
        self.fast = False
        self.zone = 0
        self.vel = 0
        self.progress = start
        self.t = 0
        self.result = None
        # 服务端已经算过的每一拍按没按（'0' / '1'），客户端拿到视图时照着补齐画面（只补开局后的这几拍；
        # 中途断线、刷新时服务端直接断线，不会让客户端接着打）。
        self.holds = []

    def rand(self, n):
        self.x = xorshift(self.x)
        return self.x % n

    def step(self, hold):
        if self.result:
            return self.result
        if self.wait <= 0:
            self.target = self.rand(BAR + 1)
            self.wait = self.rmin + self.rand(self.rmax - self.rmin + 1)
            self.fast = self.rand(100) < self.dart
        self.wait -= 1
        s = self.speed * (2 if self.fast else 1)
        self.fish += max(-s, min(s, self.target - self.fish))
        self.holds.append('1' if hold else '0')
        self.vel = max(-self.vmax, min(self.vmax, self.vel + (self.lift if hold else -self.gravity)))
        self.zone += self.vel
        if self.zone < 0:
            self.zone, self.vel = 0, 0
        elif self.zone > BAR - self.size:
            self.zone, self.vel = BAR - self.size, 0
        inside = self.zone <= self.fish <= self.zone + self.size
        self.progress = max(0, min(FULL, self.progress + (self.gain if inside else -self.drain)))
        self.t += 1
        if self.progress >= FULL:
            self.result = 'win'
        elif self.progress <= 0:
            self.result = 'lose'
        elif self.t >= self.limit:
            self.result = 'timeout'
        return self.result


def schedule(rng, bait):
    """抛竿后的时间表（相对抛竿时刻的秒数）：假咬钩列表、真咬钩时刻、能提竿的窗口长度。"""
    n = rng.randint(*TABLE['nibbles'])
    nibbles = [round(rng.uniform(*TABLE['first']), 2)]
    for _ in range(n - 1):
        nibbles.append(round(nibbles[-1] + rng.uniform(*TABLE['gap']), 2))
    bite = round(nibbles[-1] + rng.uniform(*TABLE['bite']), 2)
    return nibbles, bite, TABLE['window_bait' if bait else 'window']


def outcome(rng, bait, coast, night):
    """咬钩时决定收获：('loot', 道具, 数量) 或 ('common' / 'rare', 物种键, 等级下限, 等级上限)。"""
    weights = TABLE['outcomes_bait' if bait else 'outcomes']
    tier = rng.choices(TIERS, [weights[t] for t in TIERS])[0]
    if tier == 'loot':
        rows = TABLE['loot']
        item, low, high, _ = rng.choices(rows, [r[3] for r in rows])[0]
        return tier, item, rng.randint(low, high)
    if tier == 'common':
        key = rng.choice(TABLE['common']['coast' if coast else 'inland'])
    else:
        key = TABLE['rare'][('coast' if coast else 'inland') + ('_night' if night else '_day')]
    return tier, key, *TABLE['levels']


def seed(rng):
    return rng.randrange(1, 1 << 31)


def bits_ok(value):
    """输入包 [id, 起始拍, 拍数, 位图] 的类型和范围检查（不看 id 对不对）。"""
    return (isinstance(value, list) and len(value) == 4 and all(type(v) is int for v in value) and
            0 <= value[1] <= MAX_TICKS and 1 <= value[2] <= BATCH and 0 <= value[3] < (1 << value[2]))


def bot(seed_, p, react=3, noise=None):
    """测试用的「普通玩家」：看 react 拍之前的鱼，按框的刹车距离决定按不按。返回 (结果, 输入列表)。"""
    sim = Reel(seed_, p)
    seen = [sim.fish] * (react + 1)
    inputs = []
    while not sim.result:
        fish = seen[0]
        # 框中心加上现在速度下的刹车距离，还在鱼下面就按住。
        brake = sim.vel * abs(sim.vel) // (2 * (sim.gravity if sim.vel > 0 else sim.lift))
        hold = sim.zone + sim.size // 2 + brake < fish
        if noise and noise.random() < .1:
            hold = not hold
        inputs.append(int(hold))
        sim.step(hold)
        seen = seen[1:] + [sim.fish]
    return sim.result, inputs


