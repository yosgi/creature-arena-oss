"""Bite schedule, reeling prompts and catch table. The server judges time and input."""
import json
from pathlib import Path

TABLE = json.loads(
    (Path(__file__).resolve().parents[2]/'data/progression.json').read_text(encoding='utf-8'))[
        'fishing']
# Seconds a hooked partner waits on the shore.
HOOK_STAY = TABLE['stay']

TIERS = ('loot', 'common', 'rare', 'very-rare')
RANKS = {'common': 2, 'rare': 3, 'very-rare': 5}
KEYS = ('a', 'b', 'x', 'y')
# Seconds a page draws the float on by itself without news of the server (see elapsed in fishing.js).
AHEAD = .5
HELP_NEAR = 60  # a friend standing this close can help to reel in (pixels)
# Chance that the catch is the fish visible beside the float, when the rarity matches.
FAVOUR = .7


class Reel:
    """Reeling in, one beat per correct key: four beats for a normal catch, up to six for the rarest."""

    def __init__(self, rng, tier, bait, now):
        rules = TABLE['reel']
        self.window = rules[tier]['seconds'] + (rules['bait_bonus'] if bait else 0)
        keys = []
        while len(keys) < rules[tier]['beats']:
            # All four keys come up before one repeats, and never twice in a row.
            keys += [k for k in rng.sample(KEYS, len(KEYS))]
            for n in range(1, len(keys)):
                if keys[n] == keys[n-1]:
                    keys[n], keys[n+1] = keys[n+1], keys[n]
        self.keys = tuple(keys[:rules[tier]['beats']])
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
        # The turn grows with every answer, so a resent key from the last prompt cannot count for
        # the new one.
        self.turn += 1
        self.deadline = now + self.window

    def view(self, now):
        return dict(turn=self.turn, key=self.key, done=self.done, total=len(self.keys),
                    left=round(max(0, self.deadline-now), 3), window=self.window,
                    retries=TABLE['reel']['retries']-self.mistakes)


def tap_ok(value):
    return (isinstance(value, list) and len(value) == 3 and type(value[0]) is int
            and type(value[1]) is int and isinstance(value[2], str) and value[2] in KEYS)


def schedule(rng, bait):
    """Schedule after a cast, in seconds from the cast: the nibbles, the real bite, and how long
    the window stays open.
    """
    n = rng.randint(*TABLE['nibbles'])
    nibbles = [round(rng.uniform(*TABLE['first']), 2)]
    for _ in range(n - 1):
        nibbles.append(round(nibbles[-1] + rng.uniform(*TABLE['gap']), 2))
    bite = round(nibbles[-1] + rng.uniform(*TABLE['bite']), 2)
    return nibbles, bite, TABLE['window_bait' if bait else 'window']


def outcome(rng, bait, coast, night, region=None, nearby=()):
    """Decide the catch at the bite: ('loot', item, count) or ('common' / 'rare' / 'very-rare',
    species key, lowest level, highest level).
    nearby: fish visible beside the float [(rarity, species key)]. The odds of each rarity stay
    the same; within one, the visible fish is more likely.
    """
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
