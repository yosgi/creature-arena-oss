"""WORLD: everything static the browser gets once, before the first view of the field."""
from activities import shop
from activities import mount_rules
from activities.life import GOODS, ITEMS
from creatures.field_data import CATALOG, FAMILY, FORM_STATS, FORMS, HABITATS, ability
from creatures.growth import GROWTH
from creatures.roster import TRAINER_NAMES
from stories import maple_town
from stories.registry import PANELS
from world import swimmers, titles
from world.places import SPOTS, TRACKS
from world.regions import (GATES, NAMES, OUTDOORS, REGION_IDS, ROOMS, SIGNS, TILE, link_bend,
                           zone_look)

assert NAMES == [name for name, _ in HABITATS]
# Elites and legends stay secret until found, so the static index carries only what the client
# needs.
PUBLIC_SPOTS = {k: {f: v[f] for f in ('id', 'z', 'kind', 'name') if f in v}
                for k, v in SPOTS.items()}
PUBLIC_SPOTS.update({k: dict(id=k, kind='story', z=z) for k, z in PANELS.items()})
WORLD = dict(catalog=CATALOG, formStats=FORM_STATS, statGrowth=GROWTH,
             skills={k: ability(k) for k in FORMS}, spots=PUBLIC_SPOTS, tracks=TRACKS, items=ITEMS,
             shops=[n+OUTDOORS for n in GOODS], zones=NAMES, parents=[r[0] for r in ROOMS],
             rooms=[r[4] for r in ROOMS], names={k: FORMS[k] for k in FAMILY}, forms=FORMS,
             tile=TILE,
             links=[[z, g['to']] for z in range(OUTDOORS) for g in GATES[z]
                    if z < g['to'] < OUTDOORS])
WORLD['trainerNames'] = TRAINER_NAMES
# The town loop line, its timetable and stalls; the client draws the trains from the same table.
WORLD['town'] = maple_town.public()
WORLD['swimmers'] = swimmers.SCHOOLS
WORLD['shopLabels'] = {n+OUTDOORS: label for n, label in shop.LABELS.items()}
WORLD['signs'] = [list(s) for s in SIGNS]
# Outfit catalogue: name, price, description. The client draws each look by its key.
WORLD['outfits'] = shop.OUTFITS
WORLD['accessorySlots'] = shop.ACCESSORY_SLOTS
WORLD['gearEffects'] = {key: spec[2] for key, spec in shop.GEAR_EFFECTS.items()}
# Zone looks (ground, trees, particles, music family) and world map cells. The client draws from
# these properties, not from fixed indexes.
WORLD['looks'] = [zone_look(z) for z in range(OUTDOORS)]
# Curve of each road on the world map, one entry per item in links.
WORLD['bends'] = [link_bend(a, b) for a, b in WORLD['links']]
# Stable region ids in runtime order (zones, then rooms). Messages still use the integer index.
WORLD['regionIds'] = list(REGION_IDS)
WORLD['titles'] = titles.public()
WORLD['mounts'] = mount_rules.public()
