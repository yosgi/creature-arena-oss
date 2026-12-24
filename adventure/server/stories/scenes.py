"""Where the stories show something just now, and what has to wait for it.

Shared code asks here instead of calling the hooks `playing` and `hush` (episode.py) itself: a hook
that fails or answers in a wrong form is logged once and never stops the room.
"""
import logging

from stories import registry  # which may still be loading
from world.places import SPOTS
from world.regions import MAPS

# What a trainer hears who wants a wild battle in the middle of a scene without words of its own.
HUSH = '嘘，先把这会儿看完。'
told = set()  # what has been logged already: (story, what)


def tell_once(episode, what, log, text):
    if (episode.name, what) not in told:
        told.add((episode.name, what))
        log(text, episode.name)


def own_regions(episode):
    """The regions with places of this story."""
    return ({SPOTS[key]['z'] for key in episode.places if key in SPOTS} | set((episode.panels or {}).values()))


def regions(field, episode):
    """The regions where this story shows something, as a set."""
    try:
        found = episode.playing(field) if episode.playing else None
        if not found:
            return frozenset()
        if isinstance(found, (tuple, list, set, frozenset)) and all(type(z) is int for z in found):
            return frozenset(found)
    except Exception:
        tell_once(episode, 'playing', logging.exception, 'Story %s: playing failed')
        return frozenset()
    tell_once(episode, 'form', logging.warning, 'Story %s: playing must return a tuple of regions')
    return frozenset(own_regions(episode))


def playing(field, but=''):
    """Every region where a story shows something; but: the name of a story that does not count."""
    return frozenset().union(*(regions(field, e) for e in registry.EPISODES if e.playing and e.name != but))


def showing(field, but=''):
    """Whether any story shows something, also one that cannot say where."""
    return any(e.playing and e.name != but and _on(field, e) for e in registry.EPISODES)


def _on(field, episode):
    try:
        return bool(episode.playing(field))
    except Exception:
        tell_once(episode, 'playing', logging.exception, 'Story %s: playing failed')
        return False


def scene_of(field, i):
    """(story, words) of the scene this trainer takes part in or watches from near, or ('', ''). It
    goes by the state of the scenes alone, so it ends with them."""
    if field.solo and i:
        return '', ''  # the companion
    z = field.players[i]['region']
    # The easter egg first: it ends at the first other thing.
    for episode in sorted(registry.EPISODES, key=lambda e: e.name != 'eggs'):
        if episode.hush:
            try:
                words = episode.hush(field, i)
            except Exception:
                tell_once(episode, 'hush', logging.exception, 'Story %s: hush failed')
                continue
        else:
            words = episode.playing and z in regions(field, episode)
        if words:
            return episode.name, words if isinstance(words, str) else HUSH
    return '', ''


def hushed(field, i):
    """What a trainer in the middle of a scene hears who wants something else, or ''."""
    return scene_of(field, i)[1]


def star(field, i):
    """Whether the easter egg going on ends when this trainer does something else."""
    s = field.egg_scene
    return bool(s and s['home'] is None and (s['seat'] == i or field.solo and i == 0))


def cuts(field, i):
    """What to say when this trainer would pull the friend out of a scene, or ''. Two in the same
    scene of a story may go on together: it leads to talks and battles of its own."""
    j = 1-i
    if field.solo or field.offline[j]:
        return ''
    if field.held(j):
        return HUSH
    story, words = scene_of(field, j)
    return words if story and (star(field, j) or story != scene_of(field, i)[0]) else ''


# ---- What a trainer may still do in a scene ----
# Every action has its place here (tests/test_hush.py finds a new one that has none).
GOES_ON = {
    'title', 'here', 'run', 'timingMode', 'mark', 'share',  # nothing happens on the map
    'axis', 'move', 'approach', 'sneak', 'meet',  # walking, and walking away
    'lead', 'team',  # another partner in front, chosen on purpose, ends an egg
    'warp', 'fly', 'shortcut',  # leaving on purpose; Together.leaving asks for the friend
    'egg', 'resolve', 'dismiss', 'pledge', 'bye', 'ok', 'reel',  # inside a scene, a talk, a catch
    'skill', 'use', 'gym', 'gymReady',  # no talk, no battle in the middle of a scene
}
# Starts a battle, a game or a wait, in the middle of any scene.
WAITS = {'throw', 'challenge', 'joinWild', 'duel', 'fish'}
# Opens a talk or a page. A story needs these for its own scene; an easter egg has none.
TALKS = {'site', 'sign', 'search', 'rest', 'buy'}
PARTS = {'reply', 'bond', 'town', 'interact'}  # it depends on the value, see part()


def part(field, i, action, value):
    """The kind of action, as one of the sets above, for the PARTS."""
    first = value[0] if isinstance(value, list) and value else value
    if action == 'reply':
        return WAITS if isinstance(value, list) and len(value) == 2 and value[1] is True else GOES_ON
    if action == 'bond':
        return GOES_ON if first in ('poke', 'choose') else WAITS
    if action == 'town':
        return WAITS if first == 'join' else GOES_ON
    if type(value) is int or isinstance(value, dict) and ('play' in value or 'skill' in value):
        return GOES_ON  # a door, a thing for the hands, a tree or a rock in the way
    return WAITS if value == 'pier' or isinstance(value, list) and water(field, i, value) else TALKS


def water(field, i, spot):
    x, y = spot if len(spot) == 2 and all(type(n) is int for n in spot) else (-1, -1)
    rows = MAPS[field.players[i]['region']].get('rows') or []
    return 0 <= y < len(rows) and 0 <= x < len(rows[y]) and rows[y][x] == '~'


def refuses(field, i, action, value):
    """What to say when this action has to wait for the end of a scene, or ''."""
    kind = part(field, i, action, value) if action in PARTS else (
        WAITS if action in WAITS else TALKS if action in TALKS else GOES_ON)
    if kind is GOES_ON or action == 'challenge' and type(value) is not int or field.fights[i] or field.results[i]:
        return ''
    story, words = scene_of(field, i)
    if kind is WAITS:
        # What both do together waits for the friend's scene as well.
        return words or (cuts(field, i) if action in ('duel', 'reply', 'bond') else '')
    return words if story == 'eggs' else ''
