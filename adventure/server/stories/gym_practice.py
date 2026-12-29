"""After a defeat in a gym somebody says what helps, and the journal leads to the wild ones.

The leader says it in the room (activities/gyms.py), and in solo play the companion offers to come
along. From then on the goal of the journal is the grass nearby, until the three who fight are up to
the leader (battle/readiness.py, which the label at the gym follows as well). The journal names the
level and who has not reached it. It is only a reminder: the gym stays open, and it is as hard as before.
While it lasts, a few wild ones of a fitting level stay at that place.

A new gym needs one entry in PLACES and a goal in readiness.py. So does another battle of the story that is
as hard, with `texts` of its own, since there is no gym to go back to: Ninetales (valley.py). At the Tide gym
the story of Ampharos has goals of its own that lead to the same grass, and Coraline gives her advice herself (tide.py).
"""
from collections import namedtuple
from functools import lru_cache
from math import dist

from battle.readiness import BATTLE_SIZE, GOALS, gap, lack, level_for, up_to_it
from battle.trials import active_slots
from creatures.field_data import FORMS, on_land
from i18n import listing, say
from stories.episode import Episode
from world.places import SPOTS
from world.regions import TILE, Z, ZONES, cell, center, clear, neighbours

# grass: where the wild ones are, (zone, x, y); where: the words of the journal for it. home: where the
# helper lives, and find: the words of the journal until it is caught. beaten: what the leader begins with.
# texts: what the journal says instead of TEXTS.
Practice = namedtuple('Practice', 'grass where home find beaten texts', defaults=(None, '', '', {}))
FOX = dict(few='上场能带三只，还少 {n} 只。抓来带上，都到 {level} 级再去见九尾。',
           bring='上场能带三只，还少 {n} 只。带上在家的伙伴，都到 {level} 级再去见九尾。',
           swap='换{who}上场，就可以去见九尾了。',
           levels='自己的三只都到 {level} 级再去见九尾。还没到的：{who}。',
           mate='选「两个人一起上前」，{name}就一起上。')
PLACES = {
    'tide': Practice((Z('tide_town'), 44, 9), '镇子北边的草丛里有野生宝可梦。', beaten='别泄气。'),
    'wind': Practice((Z('ranch'), 27, 4), '谷仓后面的草地上正好练。', (Z('windmill_meadow'), 49, 27),
                     '铃野的伙伴全靠电，毽子草不怎么怕。去风车草原上抓一只，三只都到 {level} 级再去找她。'),
    'maple': Practice((Z('maple_wood'), 54, 9), '枫林小路那头的草地上正好练。', beaten='别泄气，饭还热着。'),
    'village': Practice((Z('red_rock_valley'), 45, 32), '村子东边的草地上正好练。', texts=FOX),
}
# What the journal says about a team that is not up to the leader.
FEW = '上场能带三只，还少 {n} 只。抓来带上，都到 {level} 级再去道馆。'
BRING = '上场能带三只，还少 {n} 只。带上在家的伙伴，都到 {level} 级再去道馆。'
HELPER = '让{mon}也上场，它不怎么怕电。三只都到 {level} 级再去道馆。'
SWAP = '换{who}上场，就可以去道馆了。'
LEVELS = '自己的三只都到 {level} 级再去道馆。还没到的：{who}。'
READY = '自己的三只都到 {level} 级了，可以去道馆了。'
# The same while the friend is not ready: together the label at the gym says strong.
WAIT = '你的伙伴准备好了，等{name}也练到 {level} 级，一起去更稳。独自挑战也可以。'
WAIT_MORE = '你的伙伴准备好了，等{name}也准备好，一起去更稳。独自挑战也可以。'
WAIT_TWO = '你的伙伴准备好了，等{name}的三只也都到 {level} 级，一起去更稳。'  # where only two can fight
# The same from the leader, after the battle.
TELL = {
    'few': '上场能带三只呢，凑齐了，都练到 {level} 级再来！',
    'bring': '上场能带三只呢，带齐了，都练到 {level} 级再来！',
    'find': '我的伙伴全靠电，毽子草不怎么怕。抓一只，三只都练到 {level} 级再来！',
    'helper': '{mon}不怎么怕电，让它也上场。三只都练到 {level} 级再来！',
    'swap': '换{who}上场，再来一次！',
    'levels': '上场的三只都练到 {level} 级，再来一次！',
}
NAMED = '{name}的伙伴再练到 {level} 级，就更稳了。'  # after a battle together
WITH_MATE = '挑战时选「邀请同伴」，{name}就一起上。'
AFTER_THAT = '练好了，挑战时选「邀请同伴」，{name}就一起上。'
OFFERS = ('下回叫上我嘛，我们一起上！', '两个人一起，总比一个人强。下回带上我！')
OFFER_AFTER = 4.5  # seconds after the result is closed: the leader speaks first
# The wild ones to practise with: how many stay near the place, how far from it (cells), how often this is
# checked (seconds), and the part of the map that a screen shows around a trainer (cells to each side).
STOCK, NEAR, CHECK, VIEW = 3, 9, 2, (12, 8)


def fighters(field, i):
    return [field.books[i][n] for n in active_slots(field, i)]


def missing(field, i, gym):
    """What the team of trainer i lacks for this gym (readiness.Lack), or None."""
    return lack(field, i, gym, fighters(field, i))


def lost(field, i, gym):
    return gym in PLACES and gym in field.gym_defeats[i] and not field.goal_done(i, gym)


def untrained(field, i, gym):
    """Whether to remind trainer i, beaten in this gym."""
    return lost(field, i, gym) and not up_to_it(fighters(field, i), gym)


def words(field, i, short, text):
    """Fill in what `short` says about the team of trainer i."""
    return say(text, level=short.level, n=BATTLE_SIZE-len(active_slots(field, i)),
               mon=FORMS[short.who[0]['form']] if short.who else '',
               who=listing([say('{mon} {level} 级', mon=FORMS[m['form']], level=m['level']) for m in short.who]
                           if short.what == 'levels' else [FORMS[m['form']] for m in short.who]))


def advice(field, i, gym):
    """What the journal says to a beaten trainer."""
    place, short = PLACES[gym], missing(field, i, gym)
    if not short:
        return say(READY, level=level_for(fighters(field, i), gym))
    text = words(field, i, short, {**dict(few=FEW, bring=BRING, helper=HELPER, swap=SWAP, levels=LEVELS,
                                          find=place.find), **place.texts}[short.what])
    return text if short.what in ('find', 'swap') else say('{hint}{where}', hint=text, where=say(place.where))


def told(field, i, gym):
    """The same in the words of the leader."""
    short = missing(field, i, gym)
    return words(field, i, short, TELL[short.what])


def leader_line(field, gym, seats):
    """What the leader says after a battle lost by these trainers: to the one without the badge whose team
    lacks most, or '' when there is nothing to tell them."""
    judged = [i for i in seats if not field.offline[i] and not (field.solo and i)]  # not the companion
    new = [i for i in judged if gym in PLACES and field.seen[i].get(gym) != '胜利']
    if not new:
        return ''
    i = max(new, key=lambda n: gap(fighters(field, n), gym))
    short = missing(field, i, gym)
    if not short:
        return ''
    line, first = told(field, i, gym), PLACES[gym].beaten
    if len(judged) > 1:
        name = field.partner_name(1-i)
        line = (say(NAMED, name=name, level=short.level) if short.what == 'levels' else
                say('{name}，{advice}', name=name, advice=line))
    return say('{beaten}{advice}', beaten=say(first), advice=line) if first else line


# ---- The wild ones to practise with ----
@lru_cache(None)
def around(z, x, y):
    """Cells within NEAR steps on foot from this one."""
    reached = {(x, y)}
    edge = {(x, y)}
    for _ in range(NEAR):
        edge = {n for q in edge for n in neighbours(*q) if clear(center(*n), z)}-reached
        reached |= edge
    return frozenset(reached)


def fitting(field, i, gym):
    """(place, species or '', lowest and highest level) of what trainer i should look for now, or None."""
    short = missing(field, i, gym)
    if not short or short.what == 'swap':
        return None
    place = PLACES[gym]
    if short.what == 'find':
        return place.home, GOALS[gym].helper, (1, 100)
    top = min(short.level-1, min(m['level'] for m in fighters(field, i))+1)
    return place.grass, '', (max(1, top-1), top)


def wild_ones(field, spot, key, levels):
    """Those that fit, the nearest to this place first: a wanted species anywhere on the map, others
    only around the place."""
    z, at = spot[0], center(*spot[1:])
    return sorted((m for m in field.local[z].values()
                   if not m['down'] and not m.get('hooked') and not m.get('water') and key in ('', m['key'])
                   and levels[0] <= m['level'] <= levels[1] and (key or cell(m['home']) in around(*spot))),
                  key=lambda m: dist(m['home'], at))


def seen_by(field, z, q):
    """Whether a trainer has this point on the screen."""
    return any(p['region'] == z and all(abs(a-b) <= n for a, b, n in zip(cell(q), cell(p['pos']), VIEW))
               for p in field.players)


def restock(field, i, gym):
    """Keep some wild ones of a fitting level at the place the journal leads to. They come out of the
    grass where nobody looks, or as far from the trainers as can be."""
    from field.spacing import open_sites  # which looks at the places of the stories
    want = fitting(field, i, gym)
    if not want:
        return
    spot, key, levels = want
    z = spot[0]
    sites = [q for q in open_sites(z) if cell(q) in around(*spot)]
    for _ in range((1 if key else STOCK)-len(wild_ones(field, *want))):
        others = [m['pos'] for m in field.local[z].values()]
        people = [p['pos'] for p in field.players if p['region'] == z]
        free = [q for q in sites if all(dist(q, o) >= 1.5*TILE for o in others)] or sites
        if not free:
            return
        hidden = [q for q in free if not seen_by(field, z, q)]
        at = (field.rng.choice(hidden) if hidden else
              max(free, key=lambda q: min((dist(q, p) for p in people), default=0)))
        odd = {ZONES[z].get('night_key'), ZONES[z].get('dusk_key')}
        kinds = [(k, w) for k, w in zip(*on_land(z)) if k not in odd]
        m = field.spawn(z, list(at), key or field.rng.choices(*zip(*kinds))[0])
        if not key:
            m['level'] = field.rng.randint(*levels)
        field.want_save = True


def goal_place(field, i, gym):
    """(zone, x, y) of the wild ones that fit, or of the gym when the three only have to be changed."""
    want = fitting(field, i, gym)
    if not want:
        return tuple(SPOTS[gym][k] for k in 'zxy')
    near = wild_ones(field, *want)
    return (want[0][0], *cell(near[0]['home'])) if near else want[0]


def goal_location(field, i, key):
    if not lost(field, i, key):
        return None
    hint, name, both = advice(field, i, key), field.partner_name(i), SPOTS[key].get('duo')
    own = PLACES[key].texts.get('mate')
    if untrained(field, i, key):
        if field.solo and not both:  # in the twin gym she comes along anyway
            only_change = missing(field, i, key).what == 'swap'
            hint = say('{hint}{mate}', hint=hint,
                       mate=say(own or (WITH_MATE if only_change else AFTER_THAT), name=name))
    elif field.solo:
        if not both:
            hint = say('{hint}{mate}', hint=hint, mate=say(own or WITH_MATE, name=name))
    elif not field.offline[1-i] and (mate := missing(field, 1-i, key)):
        hint = say(WAIT_TWO if both else WAIT if mate.what == 'levels' else WAIT_MORE, name=name, level=mate.level)
    return dict(SPOTS[key], **dict(zip('zxy', goal_place(field, i, key))), next=hint)


def before_the_fox(field, i, key):
    """Asked by the valley before its own answer: beaten by Ninetales and not up to it yet, the journal leads to the
    wild ones first, while the two still want to stop it."""
    return goal_location(field, i, key) if (key == 'village' and field.valley_can_fight()
                                            and untrained(field, i, key)) else None


def after_battle(field, trial, outcome):
    gym = trial.site['id']
    field.gym_offer = None
    if gym in PLACES and outcome == 'B':
        for seat in trial.seats:
            field.gym_defeats[seat][gym] = 1
        if field.solo and not trial.coop and SPOTS[gym]['kind'] == 'gym':
            field.gym_offer = [gym, None]
        field.want_save = True


def tick(field, dt):
    if field.now >= field.gym_stock_at:
        field.gym_stock_at = field.now+CHECK
        for i in [0] if field.solo else [0, 1]:
            for gym in field.gym_defeats[i]:
                if lost(field, i, gym) and not field.offline[i]:
                    restock(field, i, gym)
    offer_help(field)


def offer_help(field):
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
    field.gym_defeats = [{}, {}]  # by seat: {gym: 1}
    field.gym_stock_at = 0  # when to look after the wild ones again


def load(field, value):
    rows = value if isinstance(value, list) and len(value) == 2 else [{}, {}]
    # Older saves kept three numbers with each defeat; what a team needs is no longer saved.
    field.gym_defeats = [{gym: 1 for gym, kept in row.items()
                          if gym in PLACES and (kept == 1 or isinstance(kept, list) and len(kept) == 3)}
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
