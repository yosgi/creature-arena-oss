"""Temperament of wild partners: how they move when they see a trainer.
Pure functions without global state, network or disk. wander() in field/wild_moves.py calls
decide(m, player, ctx) whenever m['next'] is due and applies the returned Action (speed, emote,
time of the next decision).
Each species has one temperament (TEMPER). An individual's nature only adjusts it slightly. The
state of an aggressive one (warning, charge, cooldown) is in m['temper_state'], as strings and
numbers so that it can be saved as JSON.

Aggressive partners always follow these rules:
- No warning, charge or battle in towns or rooms, while the player is busy (dialogue, menu,
battle, result), protected after a battle, or sneaking.
- They flee when the lead partner is CRUSH_GAP levels or more above.
- A charge follows a warning mark of at least TELEGRAPH seconds and ends after CHARGE_MAX seconds.
- 'engage' is only returned during a charge, at ENGAGE_RANGE or closer.
"""
import math
from typing import NamedTuple, Optional

from creatures.field_data import (SKITTISH, CURIOUS, CHAPTER1_TEMPER, CHAPTER2_TEMPER,
                                  CHAPTER3_TEMPER, CHAPTER4_TEMPER, CHAPTER5_TEMPER)

# Same value as field_data.CRUSH_GAP; a test checks it.
CRUSH_GAP = 3

# Emotes as a small integer in the network view, 0 for none. web/emotes.js uses the same table.
EMOTE_CODES = {None: 0, 'heart': 1, 'question': 2, 'alert': 3, 'sleep': 4, 'note': 5}

KINDS = ('idle', 'wander', 'flee', 'approach', 'follow', 'charge', 'engage', 'sleep', 'hop',
         'chase')

# Tuning.
LEASH = 54  # a calm partner turns back home beyond this distance
LEASH_SOCIAL = 130  # friendly and curious ones may follow a player further
LEASH_CHARGE = 220  # the furthest a charge goes from home
SHY_RADIUS = 73  # shy: flees when a player who is not sneaking comes this close (42 in mist)
SHY_RADIUS_MIST = 42
SIGHT = 120  # sight of an aggressive one (75 in mist)
SIGHT_MIST = 75
TELEGRAPH = .6  # length of the warning before a charge
CHARGE_MAX = 2.4  # longest charge, then it gives up and goes home
# slower than running, so a player can get away; faster than sneaking, but sneaking makes it give
# up
CHARGE_SPEED = 92
ENGAGE_RANGE = 20  # during a charge, a battle starts at this distance
COOL_AFTER_ENGAGE = 8
COOL_AFTER_GIVEUP = 5
COOL_AFTER_ABORT = 3
FRIEND_RANGE = 140
FRIEND_LINGER = 28
CURIOUS_NEAR, CURIOUS_FAR, CURIOUS_RANGE = 60, 90, 170
LAZY_WAKE = 30  # a player who is not sneaking wakes it at this distance
LAZY_BUMP = 18  # bumping into it wakes it even when sneaking
LAZY_AWAKE = 6  # seconds awake before it sleeps again
PLAY_RANGE = 100
BUDDY_RANGE = 120

# Temperament by species. Shy and curious species come from SKITTISH and CURIOUS in field_data.
_GROUPS = {
    'shy': sorted(SKITTISH | {'cyndaquil'}),
    'curious': sorted(CURIOUS | {'ditto', 'beldum', 'aron'}),
    # About 18% are aggressive: species that fight, defend territory or ambush.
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
# Original species of chapter one take theirs from CHAPTER1_TEMPER; chapters three and four
# (original and borrowed) from their own tables.
for _key, _kind in [*CHAPTER1_TEMPER.items(), *CHAPTER3_TEMPER.items(), *CHAPTER4_TEMPER.items()]:
    assert TEMPER.get(_key, _kind) == _kind, _key
    TEMPER[_key] = _kind
# The same for chapters two and five.
for _key, _kind in [*CHAPTER2_TEMPER.items(), *CHAPTER5_TEMPER.items()]:
    assert TEMPER.get(_key, _kind) == _kind, _key
    TEMPER[_key] = _kind
TEMPERAMENTS = tuple(_GROUPS)


def temper(key):
    """Temperament of a species; 'calm' (random strolling) when it is not listed."""
    return TEMPER.get(key, 'calm')


class Action(NamedTuple):
    kind: str
    dx: float = 0.0
    dy: float = 0.0
    speed: float = 0.0
    emote: Optional[str] = None
    hold: float = 1.0


class Ctx(NamedTuple):
    """Environment of decide(). A dict or any object with these attributes works as well."""
    now: float
    rng: object
    sky: str = ''
    zone_is_town: bool = False
    indoor: bool = False
    player_busy: bool = False
    grace_until: float = 0.0
    lead_level: int = 0
    has_line_of_sight: bool = True
    # optional: position of the nearest other wild partner, for playful ones to chase
    buddy: Optional[tuple] = None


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
    """Nature only adjusts the rhythm. Return (speed factor, interval factor)."""
    nature = m.get('nature')
    if nature == '活泼':
        return 1.15, .75
    if nature == '悠闲':
        return .85, 1.4
    return 1.0, 1.0


def _act(m, kind, dx=0.0, dy=0.0, speed=0.0, emote=None, hold=1.0):
    sp, hp = _pace(m)
    # Nature does not affect a charge or an attack, so that the warning stays predictable.
    if kind in ('charge', 'engage'):
        sp = hp = 1.0
    return Action(kind, float(dx), float(dy), round(speed * sp, 3), emote,
                  round(max(.05, hold * hp), 3))


def _wander(m, rng):
    """Random strolling: walk a little or stand for a while."""
    if rng.random() < .55:
        return _act(m, 'wander', rng.uniform(-1, 1), rng.uniform(-1, 1), 12, None,
                    rng.uniform(.6, 1.4))
    return _act(m, 'idle', hold=rng.uniform(1.0, 2.6))


def _home(m, speed=20):
    hx, hy = m['home']
    x, y = m['pos']
    return _act(m, 'wander', hx - x, hy - y, speed, None, 1.0)


def decide(m, player, ctx):
    """Decide the next move of one wild partner.
    m: the partner (pos, home, key, level, nature, down ...); m['temper_state'] may be written.
    player: the nearest trainer (pos, sneak) or None.
    ctx: see Ctx. Random numbers only come from ctx.rng, so the same state gives the same result.
    Return an Action: dx, dy is a direction (not normalised), speed is in pixels per second, hold
    is the seconds until the next decision.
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
        tx, ty = px - x, py - y  # towards the player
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
        _set(s, '')  # the species changed (Ditto, for example), so drop a leftover charge

    if kind == 'calm':
        # Nature only decides the behaviour of calm species.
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
            # Circle around the player: mostly sideways, slightly inwards.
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
            return _act(m, 'wander', rng.uniform(-1, 1), rng.uniform(-1, 1), 8, None,
                        rng.uniform(.8, 1.4))
        return _act(m, 'idle', hold=rng.uniform(1.0, 2.0))
    _set(s, 'sleep', s.get('since', now) if s.get('mode') == 'sleep' else now)
    return _act(m, 'sleep', emote='sleep', hold=rng.uniform(1.6, 2.4))


def _aggressive(m, s, ctx, now, rng, tx, ty, d, sneak, mist, away, has_player):
    unsafe = (not has_player or sneak or bool(_get(ctx, 'zone_is_town', False))
              or bool(_get(ctx, 'indoor', False)) or bool(_get(ctx, 'player_busy', False))
              or now < float(_get(ctx, 'grace_until', 0) or 0))
    crush = (has_player
             and int(_get(ctx, 'lead_level', 0) or 0) - int(m.get('level', 0)) >= CRUSH_GAP)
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

    # Outclassed: flee on sight, without a warning or a charge.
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
        # Stand still and stare during the warning; hold ends exactly with it.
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
