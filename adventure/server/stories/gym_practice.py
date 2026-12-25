"""After a defeat in a gym somebody says what helps, and the journal leads to the wild ones.

The leader says it in the room (LINES in activities/gym_puzzles.py), and in solo play the companion
offers to come along. From then on the goal of the journal is the grass nearby, until the team of this
trainer is up to it. It is only a reminder: the gym stays open, and it is as hard as before.

A new gym needs one entry in PLACES. At the Tide gym the story of Ampharos has goals of its own that
lead to the same grass, and Coraline gives her advice herself (tide.py).
"""
from collections import namedtuple
from math import dist

from battle.trials import BATTLE_SIZE, active_slots
from i18n import say
from stories.episode import Episode
from world.places import SPOTS
from world.regions import Z, cell

# trained: levels of a trainer's best three, together, from which on the reminder stops;
# grass: where the wild ones are, (zone, x, y); hint: the words of the journal.
# helper: a wild partner that does well against this leader, or '' where any new partner ends the
# reminder; helped: the levels of the three who fight, together, with a helper of at least level GROWN
# among them; home: where it lives, and find: the words of the journal until it is caught.
# more: levels together a team that was up to it and lost anyway trains before the reminder ends again;
# 0: such a team is not reminded.
MORE = 3
Practice = namedtuple('Practice', 'trained grass hint helper helped home find more', defaults=('', 0, None, '', MORE))
# Bellamy has nothing but Electric partners at level 9, and no Ground type can be reached before her. Won
# alone, from the balance report: with three of any kind 9 of 48 at 16 together, 15 of 32 at 27 and 24 of
# 32 at 30; with a Hoppip among the three 65 of 96 at 21 and 85 of 96 at 24. At 21 with an untrained one
# (level 9, 8 and Hoppip 4) 5 of 48, but 34 of 48 with Hoppip at 5. With the companion and a
# Hoppip at 21: 24 of 24.
GROWN = 5
# Coraline, alone: Lv 5 with two Lv 4 from the grass wins 94 percent, Lv 4 with two Lv 3 wins 71, one Lv 2
# none. Whoever has 13 together and loses needs no more levels.
PLACES = {
    'tide': Practice(13, (Z('tide_town'), 44, 9), '镇子北边的草丛里有野生宝可梦。抓几个伙伴，练一练，再去道馆。',
                     more=0),
    'wind': Practice(30, (Z('ranch'), 27, 4), '带上毽子草，在谷仓后面的草地上练一练，再去找铃野。',
                     'hoppip', 21, (Z('windmill_meadow'), 49, 27),
                     '铃野的伙伴全靠电，毽子草不怎么怕。去风车草原上抓一只。'),
}
FEW = '上场能带三只伙伴。再抓一只带上，练一练再去。'
BRING = '上场能带三只伙伴。再带上一只，练一练再去。'  # for whoever has one at home
WITH_MATE = '挑战时选「邀请同伴」，{name}就一起上。'
OFFERS = ('下回叫上我嘛，我们一起上！', '两个人一起，总比一个人强。下回带上我！')
OFFER_AFTER = 4.5  # seconds after the result is closed: the leader speaks first


def strength(field, i, place):
    """Levels of the best three together, and of the three who fight if the helper is among them."""
    levels = sorted((field.books[i][n]['level'] for n in field.party[i]), reverse=True)
    three = [field.books[i][n] for n in active_slots(field, i)]
    helped = any(m['key'] == place.helper and m['level'] >= GROWN for m in three)
    return sum(levels[:3]), sum(m['level'] for m in three) if helped else 0


def trained(field, i, gym):
    """Whether the team of trainer i is up to the leader."""
    best, helped = strength(field, i, PLACES[gym])
    _, need, with_helper = field.gym_defeats[i][gym]
    return best >= need or bool(helped) and helped >= with_helper


def defeat(field, i, gym):
    """What is kept of a defeat: how many partners there were, and what the team needs from now on.
    Whoever was up to it and lost anyway is reminded again. With the helper nothing is asked beyond
    the level cap; without, the helper is still the way."""
    place = PLACES[gym]
    best, helped = strength(field, i, place)
    _, need, with_helper = field.gym_defeats[i].get(gym) or (0, place.trained, place.helped)
    if place.more and best >= need:
        need = best+place.more
    if place.more and helped and helped >= with_helper:
        with_helper = min(helped+place.more, 3*field.level_cap(i))
    return [len(field.books[i]), need, with_helper]


def untrained(field, i, gym):
    """Whether to remind trainer i, beaten in this gym."""
    lost = field.gym_defeats[i].get(gym)
    if gym not in PLACES or not lost or field.seen[i].get(gym) == '胜利':
        return False
    place = PLACES[gym]
    if not place.helper and len(field.books[i]) > lost[0]:
        return False
    return not trained(field, i, gym)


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
    finds = place.helper and all(m['key'] != place.helper or m.get('released') for m in field.books[i])
    at, hint = (helper_place(field, i, place), place.find) if finds else (place.grass, place.hint)
    if place.helper and not finds and len(field.party[i]) < BATTLE_SIZE:
        rest = set(field.kept(i))-set(field.party[i])
        hint = BRING if rest else FEW
    if field.solo:
        hint = say('{mate}{hint}', hint=say(hint), mate=say(WITH_MATE, name=field.partner_name(i)))
    return dict(SPOTS[key], **dict(zip('zxy', at)), next=hint)


def after_battle(field, trial, outcome):
    gym = trial.site['id']
    field.gym_offer = None
    if gym in PLACES and outcome == 'B':
        for seat in trial.seats:
            field.gym_defeats[seat][gym] = defeat(field, seat, gym)
        if field.solo and not trial.coop:
            field.gym_offer = [gym, None]
        field.want_save = True


def tick(field, dt):
    """In solo play the companion watched it and would have liked to help."""
    offer = field.gym_offer
    if field.fights[0]:
        field.gym_offer = None  # straight into the next battle: too late for "next time"
        return
    if not offer or field.results[0]:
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
    field.gym_defeats = [{}, {}]  # by seat: {gym: [partners at that time, levels needed, levels needed with the helper]}


def load(field, value):
    rows = value if isinstance(value, list) and len(value) == 2 else [{}, {}]
    field.gym_defeats = [{gym: kept for gym, kept in row.items()
                          if gym in PLACES and isinstance(kept, list) and len(kept) == 3
                          and all(type(n) is int for n in kept)}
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
