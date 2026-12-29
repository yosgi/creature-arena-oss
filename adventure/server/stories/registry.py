"""Every story of the world, and the lookups shared code uses to reach their hooks.

To add a story, import it here and add its EPISODE to EPISODES. Four activities (gyms, map_play,
mounts and bond) use the same record because they run between the stories in every step.
"""
from functools import lru_cache

from activities import bay_play, bond, gyms, lake_play, map_play, mounts, north_play, pines_play, tide_play, valley_play  # noqa: F401, the plays add to map_play
from stories import (bay, chapter1, chapter2, chapter3, chapter4, chapter5, egg_scene, eggs, elites, fog, fog_folk,
                     gym_practice, home_gyms, homeland, homes, lake, lake_folk, lake_hut, lamplight, maple_town, meadow, north, pines_folk, ranch, ranch_life,
                     reins, school, sprout, story_order, tide, tide_folk, tide_grill, valley)
from world import places

# Order in which places are registered and hooks are asked. Append new stories. The order of the
# existing ones is part of the world: a place moves aside for one registered earlier in the same
# zone, and the first goal wins.
EPISODES = tuple(module.EPISODE for module in (
    gyms, bay, tide, meadow, home_gyms, ranch, lake, elites, lamplight, homeland, chapter1,
    chapter3, chapter4, chapter5, fog, school, north, valley, chapter2, ranch_life, reins, map_play,
    maple_town, mounts, homes, sprout, bond, story_order, egg_scene, tide_grill, tide_folk,
    gym_practice, fog_folk, lake_folk, lake_hut, pines_folk))

# The older stories run in this order in every step. They share random numbers and flags, so do
# not reorder them. Stories that are not listed run afterwards, in the order of EPISODES.
TICK_ORDER = ('chapter2', 'chapter3', 'chapter4', 'chapter5', 'north', 'lake', 'gyms', 'fog',
              'map_play', 'school', 'bay', 'valley', 'maple_town', 'mounts')

for _episode in EPISODES:
    if _episode.register:
        _episode.register(places)
for _episode in EPISODES:
    eggs.install(_episode.eggs)


def _owners(field):
    """Key -> the one episode that lists it in this field. Two owners are an error."""
    owners = {}
    for episode in EPISODES:
        for key in getattr(episode, field) or ():
            if key in owners:
                raise ValueError('%s and %s both claim %s %r'
                                 % (owners[key].name, episode.name, field, key))
            owners[key] = episode
    return owners


def _merged(field):
    """The tables all episodes give for this field, as one."""
    return {key: getattr(episode, field)[key] for key, episode in _owners(field).items()}


def _check_unique(field):
    values = [getattr(e, field) for e in EPISODES if getattr(e, field)]
    for value in values:
        if values.count(value) > 1:
            raise ValueError('Two episodes use the %s %r' % (field, value))


# Key of a place or a talk -> the episode that handles it.
PLACE_OWNERS = _owners('places')
TALK_OWNERS = _owners('talks')
COMMANDS = _merged('commands')
LEGENDS = _merged('legends')
FOES = _merged('foes')
SHARES = _merged('shares')
PARTNERS = _merged('partners')
RESULTS = _merged('results')
GOALS_OVER = _merged('goals_over')
CHAPTERS = {e.chapter: e for e in sorted(EPISODES, key=lambda e: e.chapter) if e.chapter}
# Talks said only once, and those the stories open that can be heard again.
ONCE = _merged('once')
AGAIN = _merged('again')
TOLD = _merged('told')
RULES = tuple(e.rules for e in EPISODES if e.rules)
PANELS = _merged('panels')
for _key in (*ONCE, *AGAIN):
    if _key not in TALK_OWNERS or _key in ONCE and _key in AGAIN:
        raise ValueError('%r must be in talks, and in only one of once and again' % _key)
for _field in ('name', 'save_key', 'chapter'):
    _check_unique(_field)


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
