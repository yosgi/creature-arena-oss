"""Whose creatures fight on which side of a battle, for the labels on the screen.

The names travel beside the battle, never into it: the referee does not know them. The page adds
them to the packets of the arena (web/game/arena.js) and chooses the colour of each player.
"""
from creatures.field_data import FORMS
from i18n import Name
from world.places import GYM_DIALOGUE

LONGEST = 12  # characters shown; names chosen in the lobby have at most 8


def shown(name):
    """A name as one short line without control characters. It keeps the type of the text, because
    names of players are never translated and names of the story are.
    """
    clean = ''.join(c for c in name if c.isprintable()).strip()[:LONGEST]
    return Name(clean) if isinstance(name, Name) else clean


def player_names(players):
    """The names of both players, told apart when they chose the same one."""
    names = [shown(p.get('name') or '') or Name(f'{i+1}P') for i, p in enumerate(players)]
    if names[0].casefold() == names[1].casefold():
        names = [Name(f'{name} {i+1}P') for i, name in enumerate(names)]
    return names


def opponents(site):
    """The people behind the opposing sides of a challenge: the leaders of a gym, or a student.
    Empty for wild creatures and guardians, which the arena calls by their own name.
    """
    if site.get('leader'):
        return [site['name']]
    if site['kind'] != 'gym':
        return []
    return list(dict.fromkeys(speaker for speaker, _ in GYM_DIALOGUE.get(site['id'], [])))


def rival_name(site):
    """Whom one fights there, for the battle, its result and the album. A place may be called after
    what there is to see (a net, a cage) and says with `foe` who guards it; a hidden creature is
    known by its own name once it is there."""
    return site.get('foe') or (FORMS[site['form']] if site.get('kind') in ('elite', 'legend') else site['name'])


def trainers(fight, players):
    """{side: {name, player}} for every side with a person behind it. player is the seat in the
    room, and is missing for people of the story.
    """
    names = player_names(players)
    out = {side: dict(name=names[i], player=i) for side, i in zip(fight.sides, fight.seats)}
    out.update({side: dict(name=shown(name)) for side, name in fight.foes.items()})
    return out
