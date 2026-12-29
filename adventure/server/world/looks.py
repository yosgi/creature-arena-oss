"""How each zone looks and sounds in the browser. No game rules."""
from world import map_detail
from world.zones import ZONES

# Zone looks. The client draws ground, trees, rocks, particles and music from these properties.
# land / water / rock / boulder  colours of grass, water, rocky ground and standing stones
# crystal  crystals on the stones (colour); frost snow on the stones; pine pine trees; maple
# 'some' or 'all' maples
# roof     underground: no rain or sky, and storms sound muffled (weather.js)
# night    colour of the land by night, for snow and lava (web/daylight.js)
# fruit    fruit on the trees; soil no small grass; lava the water is lava; coast glitter on the
# sea, Dragonite in a storm
# wind     a breeze: grass leans in gusts, leaves and soft curls (wind.js); spray has it too
# tufts    grass beside the road; decor town decoration (tide fences and flags, station rails and
# platform)
# particles what drifts through the air: fireflies, snow, embers, spray, leaves, petals
# scenery  permanent scenery (web/fog_art.js): bridge railing (left, right, top, bottom in cells),
# ditch, roots
# haze     mist between the trees behind a battle, where the map itself has none on the ground
# mist     mist on the ground; detail small things on the ground; pond small things on the water
# straight cells [x0, y0, x1, y1] (ends included) where a wall holds the water: canals and quays
#          keep a straight stone rim there, all other shores are curves (web/shores.js)
# music    family and variant of the generated music (STYLES and VARIANTS in audio.js)
LOOKS = {
    'mist_pines': dict(land='#b3834a', rock='#8a7868', boulder='#94806c', water='#6fb3b8', dirt='#dfc28c', pine=True,
                       soil=True, haze=True, particles='fireflies',
                       music=dict(family='forest')),
    'north_wind': dict(land='#a5bcba', rock='#82979f', boulder='#788d9a', frost=True, night=(.79, .8, .8),
                       particles='snow', music=dict(family='mountain')),
    'moonview_cave': dict(land='#777186', rock='#4d4a66', boulder='#524765', crystal='#ad84e0',
                          roof=True,
                          particles='fireflies', mist=True, detail='crystal',
                          music=dict(family='cave')),
    'red_rock_valley': dict(land='#c68050', water='#d64120', rock='#a44939', boulder='#864236',
                            crystal='#f87547', night=(.38, .51, .87),
                            particles='embers', detail='cracks', pond='lava',
                            music=dict(family='mountain')),
    'evergreen_wood': dict(land='#75ae5c', particles='fireflies', detail='mushroom-red',
                           music=dict(family='forest')),
    'windmill_meadow': dict(land='#acce65', particles='fireflies', detail='wheat',
                            straight=[(41, 12, 41, 13)],  # below the gate of the sluice
                            music=dict(family='meadow')),
    'ranch': dict(land='#93bc61', maple='some', wind=True, music=dict(family='meadow')),
    'starfall_lake': dict(land='#76b88a', water='#317caf', particles='fireflies', pond='lily', pine=True,
                          music=dict(family='sea')),
    'rocky_shore': dict(land='#b2a074', particles='spray', detail='pebbles',
                        music=dict(family='sea')),
    'tide_town': dict(land='#9cc76e', particles='spray', tufts=True, decor='tide',
                      # The quay with its piers and the deck of the gym; rock and beach are curves.
                      straight=[(30, 31, 50, 40)], music=dict(family='town')),
    'white_sand': dict(land='#efd08b', water='#41b7bd', particles='spray', detail='shells',
                       music=dict(family='sea')),
    'shipwreck_bay': dict(land='#dda96b', water='#226480', particles='spray', detail='driftwood',
                          music=dict(family='sea')),
    # Chapter one: autumn woods, a bright orchard, and the station town.
    'maple_wood': dict(land='#a99a5a', water='#3a8c96', boulder='#8a7458', maple='all',
                       particles='leaves',
                       mist=True, detail='leaves', music=dict(family='forest', variant='autumn')),
    'orchard_slope': dict(land='#a9d26a', fruit=True, particles='petals', detail='fruit',
                          music=dict(family='forest', variant='bright')),
    'maple_bridge': dict(land='#b9b47c', maple='some', particles='leaves', tufts=True,
                         decor='station', straight=[(14, 0, 16, 35)],
                         music=dict(family='town', variant='station')),
    # Chapter two: a lane at dusk and a gravel waste beside the railway.
    # rails  map rows with railway tracks, where the client draws sleepers and rails
    'persimmon_lane': dict(land='#c2a878', boulder='#8a6a52', persimmon=True, particles='leaves',
                           tufts=True,
                           decor='lane', detail='leaves',
                           music=dict(family='town', variant='dusk')),
    'railside_waste': dict(land='#a49a7c', rock='#7d7466', boulder='#7a6e62', decor='rails',
                           rails=30,
                           detail='pebbles', particles='spray',
                           music=dict(family='mountain', variant='rails')),
    # Chapter three: deep forest, the old tree, windy ruins and an echoing gallery.
    'deepwood': dict(land='#4f8051', water='#2f6f6a', boulder='#6f6a58', pine=True,
                     particles='fireflies',
                     mist=True, detail='mushroom-purple',
                     music=dict(family='forest', variant='deep')),
    'elder_heart': dict(land='#6aa866', water='#3f8f88', particles='fireflies', mist=True,
                        detail='daisies',
                        music=dict(family='forest', variant='harp')),
    'wind_stones': dict(land='#d8bf88', rock='#b08a5a', boulder='#b9915e', particles='dust',
                        detail='pebbles',
                        music=dict(family='town', variant='ruins')),
    'sand_halls': dict(land='#a48a66', rock='#6e5843', boulder='#8a6a4a', crystal='#e7c873',
                       particles='dust',
                       mist=True, roof=True, detail='cracks',
                       music=dict(family='cave', variant='sandglass')),
    # Chapter four: the misty harbour, the clock district and the misty woods outside.
    # fog    a thin veil over the whole view, lighter than the ground mist of `mist`
    # veil   the map brings its own fog; its evening is violet and damp, never golden
    # dirt   the colour of its roads
    'fog_harbor': dict(land='#8fa89a', water='#3d6f7f', rock='#6f7a7c', boulder='#7c8584',
                       particles='spray', tufts=True,
                       mist=True, fog=True, decor='canals', detail='pebbles',
                       straight=[(18, 6, 19, 36), (44, 6, 45, 37)],
                       music=dict(family='town', variant='harbor')),
    'clock_district': dict(land='#a39e94', rock='#6e6a66', boulder='#7d7770', mist=True, fog=True,
                           decor='belfry',
                           detail='cracks', music=dict(family='town', variant='belfry')),
    'fog_woods': dict(land='#5f8670', water='#35675f', boulder='#6a7064', pine=True,
                      particles='fireflies',
                      mist=True, fog=True, veil=True, dirt='#a4937c',
                      music=dict(family='forest', variant='fogwood'),
                      scenery=[('bridge', 0, 6, 23, 26)]),
    # Chapter five: mountains in a thunderstorm, a high wind pass, and the industrial research
    # yard.
    'thunder_gorge': dict(land='#8e8c7c', rock='#5c5866', boulder='#6c6676', particles='dust',
                          detail='pebbles',
                          music=dict(family='mountain', variant='thunder')),
    'cliff_wind': dict(land='#a6ae94', rock='#7a828e', boulder='#868e98', particles='leaves',
                       detail='pebbles',
                       music=dict(family='mountain', variant='gale')),
    'lab_yard': dict(land='#8a9282', rock='#585c66', boulder='#6c707a', particles='dust', mist=True,
                     detail='cracks',
                     music=dict(family='cave', variant='industrial')),
}


def zone_look(z):
    """Look of a zone for the client (a copy)."""
    zone = ZONES[z]
    # Zones without a look only exist in tests and get the grass of Tide town.
    look = {'water': '#3c99a6', 'rock': '#806857', 'boulder': '#8e7356',
            **LOOKS.get(zone['id'], {'land': '#9cc76e'})}
    look.update(soil=bool(zone.get('stone')), coast=bool(zone.get('coast')),
                lava=bool(zone.get('lava')), grid=list(zone_grid(z)),
                chapter=zone.get('chapter', 0), seed=zone.get('seed', z),
                **map_detail.look(zone['id']))
    return look


def zone_grid(z):
    """Cell on the world map (column, row). The twelve home zones fill 4 columns x 3 rows by
    index; newer zones set `grid`.
    """
    return tuple(ZONES[z].get('grid', (z % 4, z // 4)))


def link_bend(a, b):
    """Curve in pixels of a road on the world map. A few long home roads are arcs; the rest are
    straight.
    """
    if a < 12 and b < 12 and b-a in (2, 5):
        return -132 if a == 0 else 130
    return 0
