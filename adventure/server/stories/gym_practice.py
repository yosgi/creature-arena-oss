"""After a defeat in a gym somebody says what helps, and the journal leads to the wild ones.

The leader says it in the room (LINES in activities/gym_puzzles.py), and in solo play the companion
offers to come along. From then on the goal of the journal is the grass nearby, until the team of this
trainer is up to it. It is only a reminder: the gym stays open, and it is as hard as before.

A new gym needs one entry in PLACES. The Tide gym has a reminder of its own, woven into the story of
Ampharos (tide_untrained in tide.py).
"""
from collections import namedtuple
from math import dist

from battle.trials import active_slots
from i18n import say
from stories.episode import Episode
from world.places import SPOTS
from world.regions import Z, cell

# trained: levels of a trainer's best three, together, from which on the reminder stops;
# grass: where the wild ones are, (zone, x, y); hint: the words of the journal.
# helper: a wild partner that does well against this leader, or '' where any new partner ends the
# reminder; helped: the levels of the three who fight, together, with a helper of at least level GROWN
# among them; home: where it lives, and find: the words of the journal until it is caught.
Practice = namedtuple('Practice', 'trained grass hint helper helped home find', defaults=('', 0, None, ''))
# Bellamy has nothing but Electric partners at level 9, and no Ground type can be reached before her. Won
# alone, from the balance report: with three of any kind 9 of 48 at 16 together, 15 of 32 at 27 and 24 of
# 32 at 30; with a Hoppip among the three 65 of 96 at 21 and 85 of 96 at 24. At 21 with an untrained one
# (level 9, 8 and Hoppip 4) 5 of 48, but 34 of 48 with Hoppip at 5. With the companion and a
# Hoppip at 21: 24 of 24.
GROWN = 5
PLACES = {
    'wind': Practice(30, (Z('ranch'), 27, 4), '带上毽子草，在谷仓后面的草地上练一练，再去找铃野。',
                     'hoppip', 21, (Z('windmill_meadow'), 49, 27),
                     '铃野的伙伴全靠电，毽子草不怎么怕。去风车草原上抓一只。'),
}
WITH_MATE = '挑战时选「邀请同伴」，{name}就一起上。'
OFFERS = ('下回叫上我嘛，我们一起上！', '两个人一起，总比一个人强。下回带上我！')
OFFER_AFTER = 4.5  # seconds after the result is closed: the leader speaks first


def trained(field, i, place):
    """Whether the team of trainer i is up to the leader."""
    levels = sorted((field.books[i][n]['level'] for n in field.party[i]), reverse=True)
    if sum(levels[:3]) >= place.trained:
        return True
    three = [field.books[i][n] for n in active_slots(field, i)]
    return (any(m['key'] == place.helper and m['level'] >= GROWN for m in three)
            and sum(m['level'] for m in three) >= place.helped)


def untrained(field, i, gym):
    """Whether to remind trainer i, beaten in this gym."""
    lost = field.gym_defeats[i].get(gym)
    if gym not in PLACES or lost is None or field.seen[i].get(gym) == '胜利':
        return False
    place = PLACES[gym]
    if not place.helper and len(field.books[i]) > lost:
        return False
    return not trained(field, i, place)


def helper_place(field, i, place):
    """Where the helper lives: beside the nearest one that is about today."""
    z, x, y = place.home
    wild = [m['home'] for m in field.local[z].values() if m['key'] == place.helper]
    p = field.players[i]
    if wild:
        at = p['pos'] if p['region'] == z else wild[0]
        x, y = cell(min(wild, key=lambda q: dist(q, at)))
    return z, x, y


def goal_location(field, i, key):
    if not untrained(field, i, key):
        return None
    place = PLACES[key]
    finds = place.helper and all(m['key'] != place.helper for m in field.books[i])
    at, hint = (helper_place(field, i, place), place.find) if finds else (place.grass, place.hint)
    if field.solo:
        hint = say('{mate}{hint}', hint=say(hint), mate=say(WITH_MATE, name=field.partner_name(i)))
    return dict(SPOTS[key], **dict(zip('zxy', at)), next=hint)


def after_battle(field, trial, outcome):
    gym = trial.site['id']
    if gym in PLACES and outcome == 'B':
        for seat in trial.seats:
            field.gym_defeats[seat][gym] = len(field.books[seat])
        if field.solo and not trial.coop:
            field.gym_offer = [gym, None]
        field.want_save = True


def tick(field, dt):
    """In solo play the companion watched it and would have liked to help."""
    offer = field.gym_offer
    if not offer or field.fights[0] or field.results[0]:
        return
    gym, at = offer
    if at is None:
        offer[1] = field.now+OFFER_AFTER
    elif field.now >= at:
        field.gym_offer = None
        if field.players[0]['region'] == field.players[1]['region'] == SPOTS[gym]['z'] and not field.panel[0]:
            field.speak_up(1, OFFERS[field.tries.get(gym, 1) % len(OFFERS)])


def start(field):
    field.gym_offer = None  # [gym, when the companion says that she would come along]
    field.gym_defeats = [{}, {}]  # by seat: {gym: how many partners they had when they lost there}


def load(field, value):
    rows = value if isinstance(value, list) and len(value) == 2 else [{}, {}]
    field.gym_defeats = [{gym: n for gym, n in row.items() if gym in PLACES and type(n) is int}
                         if isinstance(row, dict) else {} for row in rows]


EPISODE = Episode(
    'gym_practice',
    start=start,
    tick=tick,
    goal_location=goal_location,
    after_battle=after_battle,
    save_key='gymPractice',
    save=lambda f: f.gym_defeats,
    load=load)
