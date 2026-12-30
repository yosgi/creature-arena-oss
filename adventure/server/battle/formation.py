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


NEARLY = 2  # levels a partner from the box may be below the one whose place it takes


def improve(book, foes, team, box, size=6):
    """The team made better against foes with partners from the box. Whoever comes in is rated higher than the
    one who leaves and is not much lower in level: the types alone put a level 1 starter in place of a level 13."""
    def score(n):  # the level counts for more than in rating: a level 2 goes before a level 13
        return sum(rating(book[n], foe) for foe in foes) * book[n]['level']
    team, box, again = list(team), list(box), True
    while again:  # whoever left may still be better than somebody else; every step makes the team better, so it ends
        again = False
        for n in sorted(box, key=score, reverse=True):
            level = book[n]['level']
            weaker = [m for m in team if score(m) < score(n) and book[m]['level'] <= level+NEARLY]
            if len(team) < size and level >= min((book[m]['level'] for m in team), default=0)-NEARLY:
                team.append(n)
                box.remove(n)
            elif len(team) >= size and weaker:
                out = min(weaker, key=score)
                team[team.index(out)] = n
                box[box.index(n)] = out
            else:
                continue
            again = True
            break
    top = max(book[n]['level'] for n in team)
    ready = [n for n in team if book[n]['level'] >= top-5]
    lead = max(ready, key=lambda n: rating(book[n], foes[0]))
    return [lead]+sorted((n for n in team if n != lead), key=score, reverse=True)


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
