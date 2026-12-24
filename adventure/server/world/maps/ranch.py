"""The ranch."""
from world.maps.common import rail

GROUND = [
    ('~', 14, 10, 12), ('~', 15, 9, 13), ('~', 16, 10, 11),
]

PROPS = [('hayroll', 14, 18), ('hayroll', 4, 13), ('hayroll', 53, 39), ('hayroll', 57, 42),
          ('hayroll', 6, 38),
          *rail(19, 33), ('lowrail', 21, 39), ('lowrail', 7, 29), ('lowrail', 55, 28)]

DECALS = [('daisies', 3, 10, 16, 20), ('poolrim', 8, 13, 14, 17), ('daisies', 49, 34, 61, 45),
          ('daisies', 3, 33, 14, 44)]
