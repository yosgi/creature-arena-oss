"""Evolution under pressure: a partner that would evolve by winning this battle does so during it,
the first time it is down to half health (scripts/battle/comeback.gd).

Everything is decided here before the battle starts. The referee only reports whose moment came,
and what players send is never asked. The evolution is stored as soon as it is reported, whatever
the result: the next battle and the next result then see the new form, so nothing is given twice.
"""
from battle.encounter import reward
from creatures.field_data import LINES, unit


def target(field, seat, n, foe):
    """The form partner n of this seat would have after beating `foe`, or None if that does not
    change it.
    """
    before = field.books[seat][n]
    after = reward(before, foe, LINES[before['key']], field.level_cap(seat))
    return after['form'] if after['form'] != before['form'] else None


def prepare(field, fight, seat, slots, party, foe):
    """Mark the members of `party` that may evolve. Only for trainers who are people: the AI
    companion of solo play has no such moment.
    """
    if field.solo and seat == 1:
        return
    side = fight.seats.index(seat)
    for j, (n, member) in enumerate(zip(slots, party)):
        form = target(field, seat, n, foe)
        if form:
            fight.comebacks[side, j] = (n, form)
            new = unit(dict(field.books[seat][n], form=form))
            member['comeback'] = dict(family=new['family'], stage=new['stage'])


def settle(field, fight):
    """Store the evolutions the referee has reported since the last call."""
    for side, j in fight.game.evolved:
        chance = fight.comebacks.pop((side, j), None)
        if not chance:
            continue
        n, form = chance
        seat = fight.seats[side]
        before = field.books[seat][n]
        after = field.settle_growth(seat, n, before, dict(before, form=form))
        fight.evolved.setdefault(seat, []).append([before['form'], form])
        # The result of a wild battle compares with this copy.
        if hasattr(fight, 'partner') and seat == fight.host and n == fight.slots[0]:
            fight.partner = after
        field.want_save = True
