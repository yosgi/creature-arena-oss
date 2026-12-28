"""Where the story of the broken bridge happens on North Wind Mountain (stories/north.py). The ground itself, with
the gorge, is drawn in world/maps/north_wind.py. Only coordinates, without imports.

- The three bridge columns are always road on the map. The story treats them as a wall until the bridge stands.
- The path along the cliff in the west is always open, so nobody is ever shut in on one side.
"""
DEPTH = 5

# The bridge: three columns from the north rim to the south rim.
BRIDGE_X = (31, 32, 33)
BRIDGE_TOP = 9
BRIDGE = frozenset((x, y) for x in BRIDGE_X for y in range(BRIDGE_TOP, BRIDGE_TOP+DEPTH))
SOUTH, NORTH = (32, 14), (32, 8)

# Houses. The cell below each door is road (`landmarks` in regions).
SHED, FARM, FORGE, STALL, HOME = (39, 18), (7, 18), (52, 16), (25, 31), (41, 5)
HOUSES = ((*FARM, 'north_farm'), (*FORGE, 'north_forge'), (*STALL, 'north_stall'))  # the other two can be entered

# The sheep pen: a fence with a two-cell gate in the east; outside it is the snow where the sheep
# run.
PEN = (11, 16, 18, 21)
PEN_GATE = ((18, 18), (18, 19))
FIELD = (19, 15, 30, 22)
# The slope where Hoppip gets blown to, and the front of the tea stall.
SLOPE = (5, 26, 29, 38)
TEA = (25, 33)
# The table with the soup, in the yard beside the house on the northern side, while the evening lasts. Everybody sits
# round it above row 6, which stays free: it is the only way to the door, the snowmen and the wind gap.
TABLE = frozenset((x, 5) for x in (45, 46, 47))
# Beside the old post with the lighthouse: here Mubo waits after the soup.
POST_MUBO = (30, 7)
