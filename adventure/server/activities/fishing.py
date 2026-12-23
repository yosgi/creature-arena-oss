"""钓鱼的咬钩时间表、收线按键提示和收获表。房间时间与输入由服务端判定。"""
import json
from pathlib import Path

TABLE = json.loads((Path(__file__).resolve().parents[2]/'data/progression.json').read_text(encoding='utf-8'))['fishing']

TIERS = ('loot', 'common', 'rare', 'very-rare')
RANKS = {'common': 2, 'rare': 3, 'very-rare': 5}
KEYS = ('a', 'b', 'x', 'y')
# 浮漂旁边有看得见的鱼时，这一档有多大几率就是它。
FAVOUR = .7


class Reel:
    """按当前提示键推进一拍。普通收获三拍，稀有收获四拍。"""

    def __init__(self, rng, tier, bait, now):
        rules = TABLE['reel']
        self.window = rules[tier]['seconds'] + (rules['bait_bonus'] if bait else 0)
        self.keys = tuple(rng.sample(KEYS, rules[tier]['beats']))
        self.done = 0
        self.turn = 0
        self.mistakes = 0
        self.deadline = now + self.window
        self.result = None

    @property
    def key(self):
        return self.keys[self.done]

    def advance(self, now, key=None):
        if self.result:
            return
        expired = now >= self.deadline + TABLE['grace']
        if key is None and not expired:
            return
        if not expired and key == self.key:
            self.done += 1
            if self.done == len(self.keys):
                self.result = 'win'
                return
        else:
            self.mistakes += 1
            if self.mistakes > TABLE['reel']['retries']:
                self.result = 'timeout' if expired else 'lose'
                return
        # 轮次随每次反馈递增，上一轮的重发输入不能算到新提示里。
        self.turn += 1
        self.deadline = now + self.window

    def view(self, now):
        return dict(turn=self.turn, key=self.key, done=self.done, total=len(self.keys),
                    left=round(max(0,self.deadline-now),3), window=self.window,
                    retries=TABLE['reel']['retries']-self.mistakes)


def tap_ok(value):
    return (isinstance(value,list) and len(value)==3 and type(value[0]) is int
            and type(value[1]) is int and isinstance(value[2],str) and value[2] in KEYS)


def schedule(rng, bait):
    """抛竿后的时间表（相对抛竿时刻的秒数）：假咬钩列表、真咬钩时刻、能提竿的窗口长度。"""
    n = rng.randint(*TABLE['nibbles'])
    nibbles = [round(rng.uniform(*TABLE['first']), 2)]
    for _ in range(n - 1):
        nibbles.append(round(nibbles[-1] + rng.uniform(*TABLE['gap']), 2))
    bite = round(nibbles[-1] + rng.uniform(*TABLE['bite']), 2)
    return nibbles, bite, TABLE['window_bait' if bait else 'window']


def outcome(rng, bait, coast, night, region=None, nearby=()):
    """咬钩时决定收获：('loot', 道具, 数量) 或 ('common' / 'rare' / 'very-rare', 物种键, 等级下限, 等级上限)。

    nearby：浮漂旁边看得见的鱼 [(稀有档, 物种键)]。各档几率不变，只是这一档更可能是看见的那种。"""
    pool = TABLE['regions'].get(region, {}).get('night' if night else 'day')
    if pool:
        weights = pool.get('weights', TABLE['regional_weights'])['bait' if bait else 'plain']
    else:
        weights = TABLE['outcomes_bait' if bait else 'outcomes']
    tier = rng.choices(TIERS, [weights[t] for t in TIERS])[0]
    if tier == 'loot':
        rows = TABLE['loot']
        item, low, high, _ = rng.choices(rows, [r[3] for r in rows])[0]
        return tier, item, rng.randint(low, high)
    if pool:
        key = pool[tier]
    elif tier == 'common':
        key = rng.choice(TABLE['common']['coast' if coast else 'inland'])
    else:
        key = TABLE['very-rare'][('coast' if coast else 'inland') + ('_night' if night else '_day')]
    seen = [form for rank, form in nearby if rank == tier]
    if seen and rng.random() < FAVOUR:
        key = rng.choice(seen)
    return tier, key, *TABLE['levels']
