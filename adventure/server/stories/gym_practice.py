"""After a defeat in a gym somebody says what helps, and the journal leads to the wild ones.

The leader says it in the room (LINES in activities/gym_puzzles.py). From then on the goal of the
journal is the grass nearby, until this trainer has caught another partner or their best three are up
to it. It is only a reminder: the gym stays open, and it is as hard as before.

A new gym needs one entry in PLACES. The Tide gym has a reminder of its own, woven into the story of
Ampharos (tide_untrained in tide.py).
"""
from collections import namedtuple

from stories.episode import Episode
from world.places import SPOTS
from world.regions import Z

# trained: levels of a trainer's best three, together, from which on the reminder stops;
# grass: where the wild ones are, (zone, x, y); hint: the words of the journal.
Practice = namedtuple('Practice', 'trained grass hint')
PLACES = {
    # Measured alone, a starter with Sentret and Mareep (simulated, 32 to 48 fights each): three of
    # Lv 8 or 9 (25 together) win 35 percent, 27 or 28 together 44 to 47, three of Lv 10, the cap here, 75.
    'wind': Practice(27, (Z('ranch'), 27, 4), '谷仓后面的草地上有野生宝可梦。抓几个伙伴，练一练，再去找铃野。'),
}


def untrained(field, i, gym):
    """Whether to remind trainer i, beaten in this gym."""
    lost = field.gym_defeats[i].get(gym)
    if gym not in PLACES or lost is None or field.seen[i].get(gym) == '胜利' or len(field.books[i]) > lost:
        return False
    best = sorted((field.books[i][n]['level'] for n in field.party[i]), reverse=True)[:3]
    return sum(best) < PLACES[gym].trained


def goal_location(field, i, key):
    if not untrained(field, i, key):
        return None
    place = PLACES[key]
    return dict(SPOTS[key], **dict(zip('zxy', place.grass)), next=place.hint)


def after_battle(field, trial, outcome):
    gym = trial.site['id']
    if gym in PLACES and outcome == 'B':
        for seat in trial.seats:
            field.gym_defeats[seat][gym] = len(field.books[seat])
        field.want_save = True


def start(field):
    field.gym_defeats = [{}, {}]  # by seat: {gym: how many partners they had when they lost there}


def load(field, value):
    rows = value if isinstance(value, list) and len(value) == 2 else [{}, {}]
    field.gym_defeats = [{gym: n for gym, n in row.items() if gym in PLACES and type(n) is int}
                         if isinstance(row, dict) else {} for row in rows]


EPISODE = Episode(
    'gym_practice',
    start=start,
    goal_location=goal_location,
    after_battle=after_battle,
    save_key='gymPractice',
    save=lambda f: f.gym_defeats,
    load=load)
