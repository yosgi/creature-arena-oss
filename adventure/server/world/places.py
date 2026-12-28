"""Places that can be visited, and the tables of texts and rules that belong to them.

Every story adds its own through the `register` hook of its Episode (stories/registry.py). Shared
code only reads these tables, and they are complete once the registry has been imported.
"""
from math import atan2, dist, pi

from world.regions import GYM_ROOMS, MAPS, NAMES, OUTDOORS, ROOMS, Z

# Key -> dict(id, z, x, y, name, kind, form, level, ...). Keys are stored in saves.
SPOTS = {}
# Text of a place, by key: the panel of a challenge, the panel of a clue, the note written when a
# clue is settled, the label of its button, and the journal line of the first win.
DETAIL, CLUES, SETTLED, VERBS, AFTER = {}, {}, {}, {}, {}
# Legend -> (name of the place, text of its panel).
LEGENDS = {}
# Challenge -> clues to find first. Its key becomes a flag once the way is open.
STEPS = {}
# Challenge -> flags of which any one makes its battle calmer.
HELP = {}
# Gym -> [(speaker, line)] spoken before the battle.
GYM_DIALOGUE = {}
GYM_AGAIN = {}  # what the leader says instead after a loss: (speaker, line)
GYM_ASKED = {}  # the same after the friend was asked along and did not come
# Students of the gyms, by key. Their battles use the same diary as the leaders, without goals.
GYM_STAFF = {}
# Clue -> field ability of the lead partner that settles it.
SKILLS = {'rock': '碎岩', 'lamp': '照明', 'ford': '渡水', 'reed': '寻物'}
# Where a trainer steps off such a road, by its key and the zone it leads to; elsewhere in the middle of the map.
TRACK_ENDS = {('village', 'red_rock_valley'): (6, 32)}
# Shortcuts: [flag that opens it, name, zone, zone].
TRACKS = [[key, name, Z(a), Z(b)] for key, name, a, b in [
    ['bay', '潮汐暗道', 'shipwreck_bay', 'starfall_lake'],
    ['bridge', '山脊石桥', 'north_wind', 'red_rock_valley'],
    ['road', '麦田小径', 'windmill_meadow', 'ranch'],
    ['village', '褪色的古道', 'red_rock_valley', 'mist_pines'],
    ['school', '放学小路', 'mist_pines', 'windmill_meadow'],
    ['rock', '穿岩隧道', 'rocky_shore', 'moonview_cave'],
    ['lamp', '矿灯小径', 'moonview_cave', 'north_wind'],
    ['ford', '浅水航道', 'starfall_lake', 'white_sand']]]

COMPASS = ['东', '东南', '南', '西南', '西', '西北', '北', '东北']


def spot(key, z, x, y, name, kind='clue', form='', level=0, **extra):
    # Anchor interactions on reachable land, including those drawn over water.
    used = {(s['x'], s['y']) for s in SPOTS.values() if s['z'] == z}
    x, y = min(((a, b) for b, row in enumerate(MAPS[z]['rows']) for a, k in enumerate(row)
                if k in '.,=+' and (a, b) not in used),
               key=lambda q: dist(q, (x, y)))
    SPOTS[key] = dict(id=key, z=z, x=x, y=y, name=name, kind=kind, form=form, level=level, **extra)


def gym_staff(leader, room, terrain, crew, looks=(7, 9)):
    """Register the students of a gym: crew is [(name, form, level, line)]. looks has one entry for each: the
    number of a figure, or (figure, outfit) for somebody with clothes of their own, as for a spot."""
    for n, ((name, form, level, line), (x, y)) in enumerate(
            zip(crew, GYM_ROOMS[room]['checkpoints'])):
        key = f'gym_staff:{leader}:{n}'
        GYM_STAFF[key] = dict(id=key, z=Z(room), name=name, line=line, form=form, level=level,
                              kind='gym_staff', leader=leader, x=x, y=y-1, look=looks[n],
                              terrain=terrain, prize=8)


def place_name(z):
    """Name of an outdoor zone or a room; story places can be indoors."""
    return NAMES[z] if 0 <= z < OUTDOORS else ROOMS[z-OUTDOORS][4]


def heading(a, b):
    return COMPASS[round(atan2(b[1]-a[1], b[0]-a[0])/(pi/4))%8]
