"""What a battle looks like beside its rules: the ground it stands on, and how large a boss is drawn.

Both are only pictures. The engine never hears of them, they are written into the packets on their way to the page
(Match.take in bridge.py): the same seed gives the same battle to the last hit. The ground lies there while no
move or rule has made another one, and comes back when that one is over. It gives nobody any strength.
"""
from creatures.field_data import ROOT
from world.regions import OUTDOORS, REGION_IDS

# Zone -> one of the grounds of scripts/view/terrain_renderer.gd. What is not here, and every room, keeps the bare
# earth: a gym makes grounds of its own, and they have to be seen coming.
GROUND = {
    **dict.fromkeys(('mist_pines', 'evergreen_wood', 'windmill_meadow', 'ranch', 'starfall_lake', 'tide_town', 'maple_wood',
                     'orchard_slope', 'deepwood', 'elder_heart', 'fog_woods'), 'grass'),
    **dict.fromkeys(('rocky_shore', 'white_sand', 'shipwreck_bay', 'wind_stones', 'sand_halls'), 'sand'),
}
# A place that is fought at in the water.
AT = {'bay': 'water', 'lake_first': 'water', 'suicune': 'water'}
# Form of a boss -> how many times as large as a partner of the same form. Its ring, its bar and what it hits stay
# as they are, so nothing is drawn much larger than its ring can carry.
SIZE = {'gyarados': 1.5, 'weezing': 1.35}
EBB = 12  # steps of .075 s for which the tide draws back before a boss in the water calls the flood


def ground(z, site=None):
    if site in AT:
        return AT[site]
    return GROUND.get(REGION_IDS[z], 'neutral') if 0 <= z < OUTDOORS else 'neutral'


def of(z, site=None):
    """For Match.look. site: the entry of SPOTS or GYM_STAFF that is fought at, if any."""
    site = site or {}
    large = site.get('form') if site.get('kind') in ('boss', 'legend', 'elite') else None
    return dict(ground=ground(z, site.get('id')), boss=ROOT.get(large), size=SIZE.get(large, 1))


OURS = ('player', 'a1', 'a2')


def step(look, phase):
    """One step of the battle. The second stage of a boss makes its ground, and where that lies there already nobody
    would see it: first the sea bed shows, then the water comes in with the wave of the engine."""
    if look and phase:
        look['since'] = look.get('since', -1)+1


def paint(frame, look):
    """Write the look into one packet."""
    state = frame.get('state')
    if not state or not look:
        return
    if state.get('terrain') == 'neutral':
        state['terrain'] = look['ground']
    elif state.get('terrain') == look['ground'] == 'water' and 0 <= look.get('since', -1) < EBB:
        state['terrain'] = 'sand'
    if look['size'] != 1:
        units = state.get('units') or []
        for unit in units.values() if isinstance(units, dict) else units:
            if unit.get('creature_id') == look['boss'] and unit.get('side') not in OURS:
                unit['visual_scale'] = unit.get('visual_scale', 1)*look['size']
