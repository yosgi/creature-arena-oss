"""Type-aware team suggestions for a known opponent. Uses the battle core's own type chart."""
from creatures.field_data import CATALOG, FORMS
from creatures.roster import read
from i18n import listing, say

CHART = read('data/battle_config.json')['type_chart']


def types(form):
    row = CATALOG[form]
    return [t for t in (row[0], row[6]) if t]


def effect(attack, defender):
    value = 1.0
    for t in defender:
        value *= CHART.get(attack, {}).get(t, 1.0)
    return value


def edge(form, foe):
    """Best hit we land divided by the best hit we take. Above 1 favours us."""
    mine, theirs = types(form), types(foe)
    offense = max(effect(t, theirs) for t in mine)
    defense = max(effect(t, mine) for t in theirs)
    return offense, defense


def rating(mon, foe):
    offense, defense = edge(mon['form'], foe)
    hp, attack, guard = CATALOG[mon['form']][3:6]
    body = (hp/250 + attack/15 + guard/12) / 3
    # Type swings damage by 2x; a level only adds 2% to stats, a later stage far more.
    return (offense / max(defense, .25)) ** .6 * body * (1 + .02*(mon['level']-1))


def suggest(book, foes, size=6, pool=None):
    """Suggest a team against foes. pool: indexes that may fight (the whole book by default; the
    field leaves out released partners).
    """
    pool = range(len(book)) if pool is None else pool
    ranked = sorted(pool, key=lambda n: -sum(rating(book[n], f) for f in foes))[:size]
    lead = max(ranked, key=lambda n: rating(book[n], foes[0]))
    return [lead] + [n for n in ranked if n != lead]


def verdict(form, foe):
    offense, defense = edge(form, foe)
    if offense > 1 and defense <= 1:
        return '有利'
    if defense > 1 and offense <= 1:
        return '不利'
    return '一般'


def advice(form, foe):
    offense, defense = edge(form, foe)
    bits = []
    if offense > 1:
        bits.append(say('招式克制{mon}', mon=FORMS[foe]))
    if defense < 1:
        bits.append('不怕它的属性招式')
    elif defense > 1:
        bits.append('小心被克制')
    return listing(bits, '，') or '属性上互不克制'
