"""Character cards in the journal: one card for everyone met, with a saying and the things done
together.
Cards are derived from existing progress and save nothing, so old saves have them at once. Each
story module defines its own:
CARDS = {
    'id': dict(name='...', look=10, zone=TOWN, line='saying', moments=[
        (flag, 'something done together'),      # shown once the flag exists
        (flag, 'give', '...'),                  # the flag has this value, or a longer one such as
'give:3'
        (flag, ('0', '1'), '...'),              # any of these values
    ]),
}
- look: look number of a person, (number, outfit) with other clothes, or the form of a partner
such as 'ampharos'.
- zone: a zone id ('ranch') or the index from regions.Z(...); decides the order of the cards.
- flag: a key in flags, or one of the extra ones from facts() below.
CARDS of every module that provides a parent class of wild.Field is collected automatically. When
several modules use the same id, the first card counts and the moments are joined. A card appears
after its first moment.
"""
import sys
from functools import lru_cache

from world.regions import Z

# Order of the cards: first the maps along the story, then the rest by region index.
ROUTE = [Z(k) for k in ('tide_town', 'windmill_meadow', 'ranch', 'starfall_lake', 'fog_woods',
                        'shipwreck_bay', 'red_rock_valley', 'mist_pines', 'north_wind',
                        'maple_bridge')]


def collect(modules):
    cards = {}
    for module in modules:
        for key, card in getattr(module, 'CARDS', {}).items():
            if key in cards:
                cards[key]['moments'] += list(card['moments'])
            else:
                zone = card['zone']
                cards[key] = dict(card, zone=Z(zone) if isinstance(zone, str) else zone,
                                  moments=list(card['moments']))
    def order(item):
        zone = item[1]['zone']
        return (0, ROUTE.index(zone)) if zone in ROUTE else (1, zone)
    return dict(sorted(cards.items(), key=order))


@lru_cache(maxsize=1)
def cards():
    from field.wild import Field
    return collect(dict.fromkeys(sys.modules[c.__module__] for c in Field.__mro__
                                 if c is not object))


def catalog():
    """Static content sent to the client once; later snapshots only tell which moments have
    happened.
    """
    return {key: dict(name=c['name'], look=c['look'], zone=c['zone'], line=c['line'],
                      moments=[m[-1] for m in c['moments']]) for key, c in cards().items()}


def facts(field, i):
    """Progress as one {key: value}: flags as they are, plus
    keepsake:<id> (one's own keepsakes), seen:<place> (either trainer's result there), and
    tide:accepted / met / heard / give / keep, because the Tide town story is not stored in flags.
    """
    out = dict(field.flags)
    out.update({'keepsake:'+str(page.get('id')): '1' for page in field.keepsakes[i]})
    for seat in ([i] if field.solo else [1-i, i]):
        out.update({'seen:'+key: value for key, value in field.seen[seat].items()})
    story = field.tide_story
    out.update({'tide:'+key: '1' for key in ('accepted', 'met', 'heard') if story[key]})
    out.update({'tide:'+choice: '1' for choice in story['choice'] if choice})
    return out


def happened(known, moment):
    flag, *want, _ = moment
    if flag not in known:
        return False
    if not want:
        return True
    value = str(known[flag])
    return any(value == w or value.startswith(w+':')
               for w in ((want[0],) if isinstance(want[0], str) else want[0]))


def met(field, i):
    """{id: [indexes of moments that happened]}, only for characters already met."""
    known = facts(field, i)
    found = {key: [n for n, m in enumerate(c['moments']) if happened(known, m)]
             for key, c in cards().items()}
    return {key: rows for key, rows in found.items() if rows}
