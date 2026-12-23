"""野生伙伴的性格（temperament）：决定它在野外看到训练家时怎么动。

纯函数模块：不读写全局状态，不碰网络和磁盘。wild.py 的 wander() 每到 m['next']
调用一次 decide(m, player, ctx)，按返回的 Action 设置速度、表情和下一次决策时间。

每个物种一种性格（TEMPER），个体的 nature（谨慎 / 好奇 / 活泼 / 悠闲）只做微调，
物种性格优先。攻击型的状态（感叹号预警、冲锋、冷却）存在 m['temper_state']，
只放字符串和数字，能随存档一起 JSON 序列化。

攻击型安全规则（任何情况都成立）：
- 城镇、室内、玩家忙（对话/菜单/对战/结算）、战后保护期、玩家潜行：不预警、不冲锋、不接战；
- 等级碾压（带头伙伴高 CRUSH_GAP 级以上）：改为逃跑；
- 冲锋前一定先有至少 TELEGRAPH 秒的 ! 预警；冲锋超过 CHARGE_MAX 秒就放弃回家；
- 只有在冲锋中贴身（≤ ENGAGE_RANGE）才返回 'engage'。
"""
import math
from typing import NamedTuple, Optional

from creatures.field_data import SKITTISH, CURIOUS, CHAPTER1_TEMPER, CHAPTER2_TEMPER, CHAPTER3_TEMPER, CHAPTER4_TEMPER, CHAPTER5_TEMPER

# 与 field_data.CRUSH_GAP 保持一致（测试里有断言）。
CRUSH_GAP = 3

# 表情编码：放进网络视图元组的一个小整数，0 = 没有表情。web/emotes.js 用同一张表。
EMOTE_CODES = {None: 0, 'heart': 1, 'question': 2, 'alert': 3, 'sleep': 4, 'note': 5}

KINDS = ('idle', 'wander', 'flee', 'approach', 'follow', 'charge', 'engage', 'sleep', 'hop', 'chase')

# ---- 调参 ----------------------------------------------------------------
LEASH = 54            # 普通性格离家超过这么远就回家（与原 wander() 一致）
LEASH_SOCIAL = 130    # 友好 / 好奇 允许跟着玩家走得更远
LEASH_CHARGE = 220    # 冲锋最多追离家这么远
SHY_RADIUS = 73       # 胆小：非潜行玩家进入这个距离就逃（薄雾里 42）
SHY_RADIUS_MIST = 42
SIGHT = 120           # 攻击型视野半径（薄雾里 75）
SIGHT_MIST = 75
TELEGRAPH = .6        # ! 预警时长，之后才冲锋
CHARGE_MAX = 2.4      # 冲锋最长秒数，超过就放弃回家
CHARGE_SPEED = 92     # 低于玩家跑步 106，能跑掉；高于潜行 53，但潜行会直接让它放弃
ENGAGE_RANGE = 20     # 贴身距离：冲锋中进入这个距离就接战
COOL_AFTER_ENGAGE = 8
COOL_AFTER_GIVEUP = 5
COOL_AFTER_ABORT = 3
FRIEND_RANGE = 140
FRIEND_LINGER = 28
CURIOUS_NEAR, CURIOUS_FAR, CURIOUS_RANGE = 60, 90, 170
LAZY_WAKE = 30        # 非潜行玩家走到这么近会吵醒
LAZY_BUMP = 18        # 潜行也挡不住：撞到就醒
LAZY_AWAKE = 6        # 醒着多少秒后再睡
PLAY_RANGE = 100
BUDDY_RANGE = 120

# ---- 物种性格表 -------------------------------------------------------------
# 胆小、好奇沿用 field_data 里原有的 SKITTISH / CURIOUS。
_GROUPS = {
    'shy': sorted(SKITTISH | {'cyndaquil'}),
    'curious': sorted(CURIOUS | {'ditto', 'beldum', 'aron'}),
    # 攻击型约 18%：好斗、领地意识强或者喜欢埋伏的物种。
    'aggressive': ['mankey', 'pinsir', 'houndour', 'zubat', 'sableye', 'scyther', 'skarmory',
                   'rhyhorn', 'nidoran-m', 'kangaskhan', 'trapinch', 'gastly'],
    'lazy': ['snorlax', 'wooper', 'shellder', 'kabuto', 'geodude', 'onix', 'shroomish'],
    'friendly': ['igglybuff', 'lapras', 'chikorita', 'bulbasaur', 'mareep', 'espeon', 'torchic',
                 'farfetchd'],
    'playful': ['totodile', 'jolteon', 'ponyta', 'treecko', 'charmander', 'squirtle', 'magby',
                'misdreavus', 'shuppet', 'vulpix'],
    'calm': ['larvitar', 'machop', 'mawile', 'heracross', 'umbreon', 'flareon', 'weedle',
             'caterpie'],
}
TEMPER = {key: kind for kind, keys in _GROUPS.items() for key in keys}
assert sum(map(len, _GROUPS.values())) == len(TEMPER), 'species listed twice'
# 第一章原创物种的性格来自 field_data.CHAPTER1_TEMPER；胆小、好奇已经并进 SKITTISH / CURIOUS。
# 第三、四章（原创和借用的物种）同样以 field_data.CHAPTER3_TEMPER / CHAPTER4_TEMPER 为准。
for _key, _kind in [*CHAPTER1_TEMPER.items(), *CHAPTER3_TEMPER.items(), *CHAPTER4_TEMPER.items()]:
    assert TEMPER.get(_key, _kind) == _kind, _key
    TEMPER[_key] = _kind
# 第二章同理（field_data.CHAPTER2_TEMPER，含沿用的波波、小磁怪等）；第五章（field_data.CHAPTER5_TEMPER）也一样。
for _key, _kind in [*CHAPTER2_TEMPER.items(), *CHAPTER5_TEMPER.items()]:
    assert TEMPER.get(_key, _kind) == _kind, _key
    TEMPER[_key] = _kind
TEMPERAMENTS = tuple(_GROUPS)


def temper(key):
    """物种的性格；表里没有的默认 'calm'（随机闲逛）。"""
    return TEMPER.get(key, 'calm')


class Action(NamedTuple):
    kind: str
    dx: float = 0.0
    dy: float = 0.0
    speed: float = 0.0
    emote: Optional[str] = None
    hold: float = 1.0


class Ctx(NamedTuple):
    """decide() 的环境。调用方也可以传 dict 或任何有这些属性的对象。"""
    now: float
    rng: object
    sky: str = ''
    zone_is_town: bool = False
    indoor: bool = False
    player_busy: bool = False
    grace_until: float = 0.0
    lead_level: int = 0
    has_line_of_sight: bool = True
    buddy: Optional[tuple] = None   # 可选：最近另一只野生伙伴的位置，给 playful 追着玩


def _get(ctx, name, default=None):
    if isinstance(ctx, dict):
        return ctx.get(name, default)
    return getattr(ctx, name, default)


def _state(m):
    s = m.get('temper_state')
    if not isinstance(s, dict):
        s = m['temper_state'] = {'mode': '', 'since': 0.0, 'until': 0.0}
    return s


def _set(s, mode, since=0.0, until=0.0):
    s.update(mode=mode, since=float(since), until=float(until))


def _pace(m):
    """nature 只微调节奏：活泼更快更勤，悠闲更慢更懒。返回 (速度倍率, 间隔倍率)。"""
    nature = m.get('nature')
    if nature == '活泼':
        return 1.15, .75
    if nature == '悠闲':
        return .85, 1.4
    return 1.0, 1.0


def _act(m, kind, dx=0.0, dy=0.0, speed=0.0, emote=None, hold=1.0):
    sp, hp = _pace(m)
    # 攻击型冲锋 / 接战的速度和节奏不受 nature 影响，保证预警和判定稳定。
    if kind in ('charge', 'engage'):
        sp = hp = 1.0
    return Action(kind, float(dx), float(dy), round(speed * sp, 3), emote, round(max(.05, hold * hp), 3))


def _wander(m, rng):
    """原来的随机闲逛：走一小段或停一会儿。"""
    if rng.random() < .55:
        return _act(m, 'wander', rng.uniform(-1, 1), rng.uniform(-1, 1), 12, None, rng.uniform(.6, 1.4))
    return _act(m, 'idle', hold=rng.uniform(1.0, 2.6))


def _home(m, speed=20):
    hx, hy = m['home']
    x, y = m['pos']
    return _act(m, 'wander', hx - x, hy - y, speed, None, 1.0)


def decide(m, player, ctx):
    """为一只野生伙伴做一次行为决策。

    m：野生伙伴 dict（pos, home, key, level, nature, down …），可能被写入 m['temper_state']。
    player：最近的训练家 dict（pos, sneak），没有就传 None。
    ctx：见 Ctx。只用 ctx.rng 取随机数，给定相同 rng 状态结果确定。
    返回 Action；dx, dy 是方向（不必归一化），speed 是像素/秒，hold 是到下次决策的秒数。
    """
    now = float(_get(ctx, 'now', 0.0))
    rng = _get(ctx, 'rng')
    s = _state(m)
    kind = temper(m.get('key'))
    if m.get('down', 0) > now:
        _set(s, '')
        return Action('idle', 0.0, 0.0, 0.0, None, 1.0)
    x, y = m['pos']
    mist = _get(ctx, 'sky', '') == '薄雾'
    if player is not None:
        px, py = player['pos']
        tx, ty = px - x, py - y          # 指向玩家
        d = math.hypot(tx, ty)
        sneak = bool(player.get('sneak'))
    else:
        tx = ty = 0.0
        d = math.inf
        sneak = False
    away = math.dist(m['home'], m['pos'])

    if kind == 'aggressive':
        return _aggressive(m, s, ctx, now, rng, tx, ty, d, sneak, mist, away, player is not None)
    if s.get('mode') in ('alert', 'charge'):
        _set(s, '')   # 物种被改过（比如 ditto 变身）时不要残留冲锋状态

    if kind == 'calm':
        # 只有普通性格的个体才让 nature 决定行为倾向。
        if m.get('nature') == '谨慎':
            kind = 'shy'
        elif m.get('nature') == '好奇':
            kind = 'curious'

    leash = LEASH_SOCIAL if kind in ('friendly', 'curious') else LEASH
    if kind == 'lazy':
        return _lazy(m, s, ctx, now, rng, tx, ty, d, sneak, away)
    if away > leash:
        return _home(m)

    busy = bool(_get(ctx, 'player_busy', False))
    if kind == 'shy':
        radius = SHY_RADIUS_MIST if mist else SHY_RADIUS
        if d < radius and not sneak:
            return _act(m, 'flee', -tx, -ty, 40, None, rng.uniform(.6, 1.0))
        return _wander(m, rng)

    if kind == 'friendly':
        if d < FRIEND_RANGE and not busy:
            if d > FRIEND_LINGER:
                return _act(m, 'approach', tx, ty, 24, 'heart', rng.uniform(.8, 1.2))
            if rng.random() < .3:
                return _act(m, 'hop', rng.uniform(-1, 1), rng.uniform(-1, 1), 10, 'heart', .5)
            return _act(m, 'idle', emote='heart', hold=rng.uniform(1.2, 2.0))
        return _wander(m, rng)

    if kind == 'curious':
        if d < CURIOUS_RANGE and not busy:
            q = 'question' if rng.random() < .6 else None
            if d > CURIOUS_FAR:
                return _act(m, 'follow', tx, ty, 18, q, rng.uniform(.7, 1.1))
            if d < CURIOUS_NEAR:
                return _act(m, 'follow', -tx, -ty, 14, q, rng.uniform(.5, .9))
            return _act(m, 'idle', emote=q, hold=rng.uniform(.8, 1.4))
        return _wander(m, rng)

    if kind == 'playful':
        buddy = _get(ctx, 'buddy')
        if buddy is not None and rng.random() < .25:
            bx, by = buddy[0] - x, buddy[1] - y
            if 12 < math.hypot(bx, by) < BUDDY_RANGE:
                return _act(m, 'chase', bx, by, 34, 'note', rng.uniform(.6, 1.0))
        if d < PLAY_RANGE and not busy:
            # 绕着玩家转：切向为主，稍微往玩家方向收，保持一个圈。
            side = 1 if rng.random() < .5 else -1
            pull = (d - 50) / max(d, 1)
            return _act(m, 'hop', -ty * side + tx * pull, tx * side + ty * pull, 28,
                        'note' if rng.random() < .5 else None, rng.uniform(.4, .8))
        if rng.random() < .35:
            return _act(m, 'hop', rng.uniform(-1, 1), rng.uniform(-1, 1), 26,
                        'note' if rng.random() < .3 else None, rng.uniform(.3, .6))
        return _wander(m, rng)

    return _wander(m, rng)


def _lazy(m, s, ctx, now, rng, tx, ty, d, sneak, away):
    awake = s.get('mode') == 'awake' and now < s.get('until', 0)
    woke = d <= LAZY_BUMP or (d < LAZY_WAKE and not sneak)
    if woke and not awake:
        _set(s, 'awake', now, now + LAZY_AWAKE)
        return _act(m, 'idle', emote='question', hold=.8)
    if woke:
        s['until'] = float(now + LAZY_AWAKE)
    if awake or woke:
        if away > LEASH:
            return _home(m, 12)
        if rng.random() < .4:
            return _act(m, 'wander', rng.uniform(-1, 1), rng.uniform(-1, 1), 8, None, rng.uniform(.8, 1.4))
        return _act(m, 'idle', hold=rng.uniform(1.0, 2.0))
    _set(s, 'sleep', s.get('since', now) if s.get('mode') == 'sleep' else now)
    return _act(m, 'sleep', emote='sleep', hold=rng.uniform(1.6, 2.4))


def _aggressive(m, s, ctx, now, rng, tx, ty, d, sneak, mist, away, has_player):
    unsafe = (not has_player or sneak
              or bool(_get(ctx, 'zone_is_town', False)) or bool(_get(ctx, 'indoor', False))
              or bool(_get(ctx, 'player_busy', False)) or now < float(_get(ctx, 'grace_until', 0) or 0))
    crush = has_player and int(_get(ctx, 'lead_level', 0) or 0) - int(m.get('level', 0)) >= CRUSH_GAP
    los = bool(_get(ctx, 'has_line_of_sight', True))
    sight = SIGHT_MIST if mist else SIGHT
    if m.get('nature') == '谨慎':
        sight *= .8
    mode = s.get('mode', '')

    if mode == 'charge':
        if unsafe or crush:
            _set(s, 'cool', now, now + COOL_AFTER_ABORT)
            if crush and not sneak and d < sight:
                return _act(m, 'flee', -tx, -ty, 50, None, .8)
            return _home(m, 28)
        if d <= ENGAGE_RANGE:
            _set(s, 'cool', now, now + COOL_AFTER_ENGAGE)
            return Action('engage', float(tx), float(ty), 0.0, 'alert', .5)
        if now >= s.get('until', 0) or away > LEASH_CHARGE:
            _set(s, 'cool', now, now + COOL_AFTER_GIVEUP)
            return _home(m, 28)
        return _act(m, 'charge', tx, ty, CHARGE_SPEED, 'alert', .15)

    # 被碾压：一被发现就逃，不预警也不冲锋。
    if crush and not sneak and d < sight and los:
        _set(s, '')
        return _act(m, 'flee', -tx, -ty, 50, None, rng.uniform(.6, 1.0))

    if mode == 'alert':
        if unsafe or crush or not los or d > sight * 1.3:
            _set(s, '')
            return _act(m, 'idle', hold=.4)
        left = s.get('since', now) + TELEGRAPH - now
        if left <= 1e-9:
            _set(s, 'charge', now, now + CHARGE_MAX)
            return _act(m, 'charge', tx, ty, CHARGE_SPEED, 'alert', .15)
        # 预警期间站住盯着玩家，hold 正好到预警结束。
        return Action('idle', float(tx), float(ty), 0.0, 'alert', round(max(.05, left), 3))

    if mode == 'cool' and now < s.get('until', 0):
        if away > LEASH:
            return _home(m, 20)
        return _wander(m, rng)

    if away > LEASH:
        _set(s, '')
        return _home(m)
    if not unsafe and not crush and los and d < sight:
        _set(s, 'alert', now, now + TELEGRAPH)
        return Action('idle', float(tx), float(ty), 0.0, 'alert', TELEGRAPH)
    _set(s, '')
    return _wander(m, rng)
