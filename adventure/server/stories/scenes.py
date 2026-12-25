"""Where the stories show something just now, and what has to wait for it.

Shared code asks here instead of calling the hooks `playing` and `hush` (episode.py) itself: a hook
that fails or answers in a wrong form is logged once and never stops the room.

This module imports nothing of the stories at the top: the field imports it, and they the field.
"""
import logging

from world.places import SPOTS
from world.regions import MAPS, TILE

# What a trainer hears who wants a wild battle in the middle of a scene without words of its own.
HUSH = '嘘，先把这会儿看完。'
BUSY = '好友那边正忙着。'  # it is the friend's scene that has to end first
told = set()  # what has been logged already: (story, what)


def episodes():
    from stories import registry
    return registry.EPISODES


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
    return frozenset().union(*(regions(field, e) for e in episodes() if e.playing and e.name != but))


def showing(field, but=''):
    """Whether any story shows something, also one that cannot say where."""
    return any(e.playing and e.name != but and _on(field, e) for e in episodes())


def _on(field, episode):
    try:
        return bool(episode.playing(field))
    except Exception:
        tell_once(episode, 'playing', logging.exception, 'Story %s: playing failed')
        return False


def scene_of(field, i, but=''):
    """(story, words) of the scene this trainer takes part in or watches from near, or ('', ''). It
    goes by the state of the scenes alone, so it ends with them. but: as for playing()."""
    if field.solo and i:
        return '', ''  # the companion
    z = field.players[i]['region']
    # The easter egg first: it ends at the first other thing.
    for episode in sorted(episodes(), key=lambda e: e.name != 'eggs'):
        if episode.name == but:
            continue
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


ENTER, LEAVE = 9*TILE, 11*TILE  # whoever comes this near watches a scene, until they are so far away


def watches(field, name, start, i, far):
    """For the hook `hush`: whether a trainer this many pixels away watches a scene. The edge is
    wider on the way out, so that no button flickers. start: when the scene began; a new one is
    judged anew. Nothing here is saved."""
    seen = field.__dict__.setdefault('scene_watchers', {})
    near = far < (LEAVE if seen.get((name, i)) == start else ENTER)
    if near:
        seen[name, i] = start
    else:
        seen.pop((name, i), None)
    return near


def hushed(field, i):
    """What a trainer in the middle of a scene hears who wants something else, or ''."""
    return scene_of(field, i)[1]


ENTER, LEAVE = 9*TILE, 11*TILE  # whoever comes this near watches a scene, until they are so far away


def watches(field, name, start, i, far):
    """For the hook `hush`: whether a trainer this many pixels away watches a scene. The edge is
    wider on the way out, so that no button flickers. start: when the scene began; a new one is
    judged anew. Nothing here is saved."""
    seen = field.__dict__.setdefault('scene_watchers', {})
    near = far < (LEAVE if seen.get((name, i)) == start else ENTER)
    if near:
        seen[name, i] = start
    else:
        seen.pop((name, i), None)
    return near


def hands(field, i):
    """What a trainer hears whose hands are full (hook `hands`) and who wants to do something else, or ''."""
    for episode in episodes():
        if episode.hands:
            try:
                words = episode.hands(field, i)
            except Exception:
                tell_once(episode, 'hands', logging.exception, 'Story %s: hands failed')
                continue
            if words:
                return words if isinstance(words, str) else HUSH
    return ''


def star(field, i):
    """Whether the easter egg going on ends when this trainer does something else."""
    s = field.egg_scene
    return bool(s and s['home'] is None and (s['seat'] == i or field.solo and i == 0))


def cuts(field, i):
    """What to say when this trainer would pull the friend out of a scene, or ''. Two in the same
    scene of a story may go on together: it leads to talks and battles of its own. A bell the friend
    has just rung is nothing to wait for."""
    j = 1-i
    if field.solo or field.offline[j]:
        return ''
    if field.held(j):
        return BUSY
    story = scene_of(field, j, but='map_play')[0]
    return BUSY if story and (star(field, j) or story != scene_of(field, i)[0]) else ''


# ---- What a trainer may still do in a scene ----
# Every action has its place here (tests/test_hush.py finds a new one that has none).
GOES_ON = {
    'title', 'here', 'run', 'timingMode', 'mark', 'share',  # nothing happens on the map
    'axis', 'move', 'approach', 'sneak', 'meet',  # walking, and walking away
    'lead', 'team',  # another partner in front, chosen on purpose, ends an egg
    'warp', 'fly', 'shortcut', 'along',  # leaving on purpose; Together.leaving asks for the friend
    'egg', 'resolve', 'dismiss', 'pledge', 'heard', 'bye', 'ok',  # inside a scene or a talk
    'fish', 'reel',  # the line is out already: pulling up, and the keys while reeling in
    'skill', 'use', 'gym', 'gymReady',  # no talk, no battle in the middle of a scene
}
# Starts a battle, a game or a wait, in the middle of any scene.
WAITS = {'throw', 'challenge', 'joinWild', 'duel'}
# Opens a talk or a page. A story needs these for its own scene; an easter egg has none.
TALKS = {'site', 'sign', 'search', 'rest', 'buy'}
# Answers something that has already begun, so a scene around it is no reason to refuse. Only an
# egg waits, which would end: the gift and the invitation are still there afterwards.
ANSWERS = frozenset({'yes', 'give', 'join'})
# Goes on in a scene, but not with full hands; everything else that does is walking, menus or answers.
HANDY = {'skill', 'use', 'egg', 'fish'}
PARTS = {'reply', 'bond', 'town', 'interact'}  # it depends on the value, see part()


def part(field, i, action, value):
    """The kind of action, as one of the sets above, for the PARTS."""
    first = value[0] if isinstance(value, list) and value else value
    first = first if isinstance(first, str) else ''
    if action == 'reply':
        return WAITS if isinstance(value, list) and len(value) == 2 and value[1] is True else GOES_ON
    if action == 'bond':
        return ANSWERS if first in ANSWERS else GOES_ON if first in ('poke', 'choose') else WAITS
    if action == 'town':
        return ANSWERS if first in ANSWERS else GOES_ON
    if isinstance(value, dict) and 'ride' in value:
        # Getting off, petting and waving go on.
        return WAITS if value['ride'] == 'fish' else TALKS if value['ride'] in ('on', 'join') else GOES_ON
    if type(value) is int or isinstance(value, dict) and ('play' in value or 'skill' in value):
        return GOES_ON  # a door, a thing for the hands, a tree or a rock in the way
    return WAITS if value in ('pier', 'cast') or isinstance(value, list) and water(field, i, value) else TALKS


def water(field, i, spot):
    x, y = spot if len(spot) == 2 and all(type(n) is int for n in spot) else (-1, -1)
    rows = MAPS[field.players[i]['region']].get('rows') or []
    return 0 <= y < len(rows) and 0 <= x < len(rows[y]) and rows[y][x] == '~'


def handy(kind, action, value):
    """Whether this action needs a free hand. Getting off a mount does not, nor does walking away."""
    if kind is not GOES_ON:
        return True
    if action == 'bond':
        return value == 'poke' or isinstance(value, list) and value[:1] == ['poke']
    return action in HANDY or action == 'interact' and not (isinstance(value, dict) and 'ride' in value)


def refuses(field, i, action, value):
    """What to say when this action has to wait for the end of a scene, or ''."""
    kind = part(field, i, action, value) if action in PARTS else (
        WAITS if action in WAITS else TALKS if action in TALKS else GOES_ON)
    if handy(kind, action, value) and (words := hands(field, i)):
        return words
    if action in ('rest', 'duel') and not field.solo and hands(field, 1-i):
        return BUSY  # it would pull the friend along
    if kind is GOES_ON or action == 'challenge' and type(value) is not int or field.fights[i] or field.results[i]:
        return ''
    if kind is ANSWERS:
        return HUSH if star(field, i) else BUSY if star(field, 1-i) and action == 'bond' else ''
    # An invitation is shown, and can be accepted, while a bell still rings.
    story, words = scene_of(field, i, but='map_play' if action == 'reply' else '')
    if kind is WAITS:
        # What both do together waits for the friend's scene as well.
        return words or (cuts(field, i) if action in ('duel', 'reply', 'bond') else '')
    if action == 'rest' and story != 'eggs':
        return cuts(field, i)  # the hour would change for both
    return words if story == 'eggs' else ''
