"""Every story of the world, and the lookups shared code uses to reach their hooks.

To add a story, import it here and add its EPISODE to EPISODES. Three activities (gyms, map_play and
mounts) use the same record because they run between the stories in every step.
"""
from functools import lru_cache

from activities import gyms, map_play, mounts
from stories import (bay, chapter1, chapter2, chapter3, chapter4, chapter5, elites, fog, home_gyms,
                     homeland, lake, lamplight, maple_town, meadow, north, ranch, ranch_life, reins,
                     school, tide, valley)
from world import places

# Order in which places are registered and hooks are asked. Append new stories. The order of the
# existing ones is part of the world: a place moves aside for one registered earlier in the same
# zone, and the first goal wins.
EPISODES = tuple(module.EPISODE for module in (
    gyms, bay, tide, meadow, home_gyms, ranch, lake, elites, lamplight, homeland, chapter1,
    chapter3, chapter4, chapter5, fog, school, north, valley, chapter2, ranch_life, reins, map_play,
    maple_town, mounts))

# The older stories run in this order in every step. They share random numbers and flags, so do
# not reorder them. Stories that are not listed run afterwards, in the order of EPISODES.
TICK_ORDER = ('chapter2', 'chapter3', 'chapter4', 'chapter5', 'north', 'lake', 'gyms', 'fog',
              'map_play', 'school', 'bay', 'valley', 'maple_town', 'mounts')

for _episode in EPISODES:
    if _episode.register:
        _episode.register(places)


def _owners(field):
    owners = {}
    for episode in EPISODES:
        for key in getattr(episode, field):
            if key in owners:
                raise ValueError('%s and %s both claim %s' % (owners[key].name, episode.name, key))
            owners[key] = episode
    return owners


# Key of a place or a talk -> the episode that handles it.
PLACE_OWNERS = _owners('places')
TALK_OWNERS = _owners('talks')
COMMANDS = {name: act for e in EPISODES for name, act in e.commands.items()}
LEGENDS = {key: ready for e in EPISODES for key, ready in e.legends.items()}
FOES = {key: change for e in EPISODES for key, change in e.foes.items()}
SHARES = {key: flag for e in EPISODES for key, flag in e.shares.items()}
RESULTS = {mark: closed for e in EPISODES for mark, closed in e.results.items()}
GOALS_OVER = {key: over for e in EPISODES for key, over in e.goals_over.items()}
CHAPTERS = {e.chapter: e for e in sorted(EPISODES, key=lambda e: e.chapter) if e.chapter}
RULES = tuple(e.rules for e in EPISODES if e.rules)
PANELS = {key: zone for e in EPISODES for key, zone in (e.panels or {}).items()}


@lru_cache(None)
def hooks(name):
    """Every given hook of this name, in the order of EPISODES (`tick`: TICK_ORDER first)."""
    episodes = EPISODES
    if name == 'tick':
        rank = {key: n for n, key in enumerate(TICK_ORDER)}
        episodes = sorted(EPISODES, key=lambda e: rank.get(e.name, len(rank)))
    return tuple(getattr(e, name) for e in episodes if getattr(e, name))


def place_hook(key, name):
    """The hook of the episode that owns this place, or None."""
    owner = PLACE_OWNERS.get(key)
    return getattr(owner, name) if owner else None


def saved(field):
    """The story entries of a save file."""
    return {e.save_key: e.save(field)
            for e in sorted((e for e in EPISODES if e.save_key), key=lambda e: e.save_key)}


def load(field, save):
    for episode in EPISODES:
        if episode.load:
            episode.load(field, save.get(episode.save_key))
