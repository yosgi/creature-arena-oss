"""Type-aware team suggestions for a known opponent. Uses the battle core's own type chart."""
from creatures.field_data import CATALOG, FORMS
from creatures.roster import read
from i18n import say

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


def advice(form, foe):
    """How the partner in front stands against this opponent, as a trainer would say it."""
    offense, defense = edge(form, foe)
    if offense > 1:
        line = ('{mon}正好克制{foe}，就让它打头阵吧。' if defense <= 1
                else '{mon}和{foe}互相克制，谁快谁占便宜。')
    elif defense > 1:
        line = '{mon}怕{foe}的招式，换个伙伴打头阵会轻松些。'
    elif defense < 1:
        line = '{foe}的招式伤不了{mon}多少，可以慢慢来。'
    else:
        line = '{mon}和{foe}谁也不怕谁，就看你们的配合了。'
    return say(line, mon=FORMS[form], foe=FORMS[foe])
