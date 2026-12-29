"""What a battle looks like beside its rules: the ground it stands on, and how large a boss is drawn.

Both are only pictures. The engine never hears of them, they are written into the packets on their way to the page
(Match.take in bridge.py): the same seed gives the same battle to the last hit. It gives nobody any strength.

One ground lies there from the first frame to the last. Only what everybody sees happen changes it for a while: a
move, a partner who lends a hand, or the second stage of a boss. What a battle merely begins with (rain, a
creature in the water, the ground of a place) is a rule of its first seconds; drawn, the floor would change once
more for no reason when it runs out. In a room with a floor of its own that floor stays: what a gym begins with, because
its partners are built around it, and what comes with the second stage of a boss lie on top of it, as long as they count
(`laid`). So a classroom gets frost on its boards and does not turn into a frozen lake.
"""
from creatures.field_data import ROOT
from world.regions import MAPS, OUTDOORS, REGION_IDS, TILE

# Every place -> what lies there, one of the grounds of scripts/view/terrain_renderer.gd. The last four of them are only
# looks: no rule knows them, a battle on them is one on neutral ground. A place that is missing here fails a test.
GROUND = {
    **dict.fromkeys(('mist_pines', 'evergreen_wood', 'windmill_meadow', 'ranch', 'starfall_lake', 'tide_town', 'maple_wood',
                     'orchard_slope', 'deepwood', 'elder_heart', 'fog_woods'), 'grass'),
    **dict.fromkeys(('rocky_shore', 'white_sand', 'shipwreck_bay', 'wind_stones', 'sand_halls'), 'sand'),
    **dict.fromkeys(('red_rock_valley', 'persimmon_lane', 'railside_waste', 'thunder_gorge', 'cliff_wind'), 'neutral'),
    'north_wind': 'snow', 'moonview_cave': 'cave',
    **dict.fromkeys(('maple_bridge', 'fog_harbor', 'clock_district', 'lab_yard'), 'stone'),
}
# Paved streets with green beside them: off the road it is grass.
GREEN = {'maple_bridge', 'fog_harbor'}
# Style of every room (MAPS[z]['style']) -> the same. None: a gym that is a field of its own, where the floor is the one its
# battle asks for.
ROOMS = {
    **dict.fromkeys(('tide_photo', 'tide_tackle', 'tide_boat', 'meadow_mill', 'ranch_herder', 'ranch_wool', 'ranch_dog', 'wreck',
                     'gym_wind', 'gym_maple', 'school', 'lake_hut', 'fog_cabin', 'bay_hut', 'north_shed', 'north_home', 'signal',
                     'red', 'blue', 'city_hall', 'town_inn', 'town_tea', 'town_post', 'town_star', 'town_lantern', 'town_clock',
                     'town_toy'), 'wood'),
    **dict.fromkeys(('tide_lab', 'tide_bakery', 'tide_light', 'ranch_herbs', 'ranch_cheese', 'station', 'sprout', 'sprout_floor',
                     'town_station', 'town_bread', 'town_candy', 'town_flower', 'town_flats', 'town_depot', 'town_green'), 'stone'),
    'cave': 'cave',
    **dict.fromkeys(('gym_tide', 'gym_sandstone', 'gym_deepwood', 'gym_gorge', 'city_gym')),
}
# A place that is fought at in the water.
AT = {'bay': 'water', 'lake_first': 'water', 'suicune': 'water'}
SEASIDE, BEACH = {'tide_town'}, 3  # a green map with sand along the sea, so many cells wide
# Form of a boss -> how many times as large as a partner of the same form. Its ring, its bar and what it hits stay
# as they are, so nothing is drawn much larger than its ring can carry.
SIZE = {'gyarados': 1.5, 'weezing': 1.35}
STAGE = 4  # packets within which the engine tells of the ground that comes with the second stage


def by_the_sea(z, pos):
    rows, x, y = MAPS[z]['rows'], int(pos[0]//TILE), int(pos[1]//TILE)
    return any('~' in row[max(0, x-BEACH):x+BEACH+1] for row in rows[max(0, y-BEACH):y+BEACH+1])


def ground(z, site=None, water=False, pos=None):
    """site: the entry of SPOTS or GYM_STAFF that is fought at, if any; water: a wild one that swims; pos: where the
    trainer stands."""
    site = site or {}
    if water or site.get('id') in AT:
        return 'water' if water else AT[site['id']]
    if 0 <= z < OUTDOORS:
        name = REGION_IDS[z]
        if pos and name in SEASIDE and by_the_sea(z, pos):
            return 'sand'
        if pos and name in GREEN and MAPS[z]['rows'][int(pos[1]//TILE)][int(pos[0]//TILE)] not in '=+':
            return 'grass'
        return GROUND[name]
    return ROOMS[MAPS[z]['style']] or site.get('terrain') or 'neutral'


def of(z, site=None, water=False, pos=None, smoke=False):
    """For Match.look. smoke: houses burn around it."""
    site = site or {}
    large = site.get('form') if site.get('kind') in ('boss', 'legend', 'elite') else None
    room = z >= OUTDOORS and bool(ROOMS[MAPS[z]['style']])
    return dict(ground=ground(z, site, water, pos), room=room, lays=room and site.get('kind') == 'gym', smoke=smoke, boss=ROOT.get(large), size=SIZE.get(large, 1))



def at(field, i, site=None, water=False):
    """The same for the place where trainer i stands."""
    p = field.players[i]
    return of(p['region'], site, water, p['pos'], REGION_IDS[p['region']] == 'shipwreck_bay' and field.bay_burning())


def opening(look):
    """What the picture before the battle has to know, so that it shows the same place (web/battle_intro.js)."""
    return dict(floor=look['ground'], smoke=look['smoke'], foeSize=look['size']) if look else {}


OURS = ('player', 'a1', 'a2')


def step(look, phase):
    """One step of the battle. phase: whether the boss is in its second stage."""
    if look and phase:
        look['since'] = look.get('since', -1)+1


def makes(look, event):
    """Whether everybody sees this ground being made, in place of the one that lies there."""
    return bool(event.get('by_unit')) or not look.get('room') and 0 <= look.get('since', -1) < STAGE


def paint(frame, look):
    """Write the look into one packet."""
    state = frame.get('state')
    if not state or not look:
        return
    # Both seats get the same news one after the other, so each keeps its own account.
    made, side, kept = look.setdefault('made', {}), frame.get('side'), []
    for event in frame.get('events') or ():
        if event.get('type') == 'terrain_changed':
            made[side] = makes(look, event)
            if not made[side] or event.get('terrain') == look['ground']:
                continue  # the page would draw it, or a wave of what lies there already
        elif event.get('type') == 'terrain_expired' and not made.pop(side, False):
            continue
        kept.append(event)
    if 'events' in frame:
        frame['events'] = kept
    if (look.get('lays') or look.get('room') and look.get('since', -1) >= 0) and not made.get(side) and state.get('terrain') not in (None, 'neutral', look['ground']):
        state['laid'] = state['terrain']
    if state.get('terrain') == 'neutral' or not made.get(side):
        state['terrain'] = look['ground']
    if look['size'] != 1:
        units = state.get('units') or []
        for unit in units.values() if isinstance(units, dict) else units:
            if unit.get('creature_id') == look['boss'] and unit.get('side') not in OURS:
                unit['visual_scale'] = unit.get('visual_scale', 1)*look['size']
