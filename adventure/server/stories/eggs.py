"""Easter eggs: small optional scenes that happen when a certain partner walks in front.

This module holds what a story module writes down: the records Egg, Take, Cast and Picture, and the
steps of a scene. egg_scene.py plays them and does everything all eggs have in common. A story hands
its eggs over with `Episode(..., eggs=EGGS)`. docs/story_easter_eggs.md has the rules,
docs/episodes.md the guide.
"""
import logging
from dataclasses import dataclass, field as default
from typing import Callable, Optional

from creatures.field_data import CATALOG, FORMS, LINES, ROOT
from stories import egg_names
from world.places import SPOTS
from world.regions import MAPS, Z

FACES = {'south': 0, 'west': 2, 'north': 4, 'northeast': 5, 'east': 6}
POSES = ('hop', 'nod', 'shake', 'lean', 'sit', 'sleep', 'spin', 'puff', 'gaze', 'hold')
EMOTES = {'heart': 1, 'question': 2, 'alert': 3, 'sleep': 4, 'note': 5}  # codes of web/emotes.js
AGAIN = ('', 'day', 'always')
SKIES = ('day', 'dusk', 'night')  # of a picture, as in web/field/egg_page.js
GROUNDS = ('', 'sand', 'grass', 'wood', 'stone', 'snow', 'dirt', 'water')
PARTNER, MATE = 'partner', 'mate'  # the partner the scene is about, and the other leading one
TRAINERS = {'A': 0, 'B': 1}


# ---- Who suits ----
def family(root, *takes):
    """{form: take} of one line of growth. With fewer takes than stages the last one repeats."""
    return {form: takes[min(n, len(takes)-1)] for n, form in enumerate(LINES[root])}


def forms(names, take='any'):
    return dict.fromkeys(names.split() if isinstance(names, str) else names, take)


def of_type(kind, take='any'):
    """Every form with this type, first or second."""
    return forms([form for form, row in CATALOG.items() if kind in (row[0], row[6])], take)


# ---- Records ----
@dataclass(frozen=True, eq=False)
class Cast:
    """Somebody in the scene beside the partners. spot: a place whose person or partner this is; it
    is hidden meanwhile. bond: key of a partner of the story, who may be travelling along."""
    spot: str = ''
    form: str = ''
    look: Optional[int] = None
    outfit: str = ''
    at: tuple = ()
    face: str = 'south'
    bond: str = ''
    scale: float = 1  # a child is smaller; somebody of a place keeps the size it has there


@dataclass(frozen=True, eq=False)
class Picture:
    """The small picture in the journal, 160 x 100, with feet as positions. partner may be left out
    (None) when the background of the map file shows it already."""
    ground: str = ''  # '': the ground of the zone
    sky: str = 'day'
    things: tuple = ()  # (kind of map_props, x, y[, variant])
    cast: tuple = ()  # (name in the cast, x, y, face)
    partner: Optional[tuple] = (80, 78, 'south')


@dataclass(frozen=True, eq=False)
class Take:
    """One version of an egg, usually one stage of growth."""
    steps: tuple
    note: str  # one line under the picture
    picture: Picture = Picture()
    stays: dict = default(default_factory=dict)  # {prop: state} left behind
    until: str = ''  # 'day': gone the next morning
    gift: tuple = ()  # ((item, count), ...) for each trainer, the first time
    short: tuple = ()  # steps of a repeat
    done: Optional[Callable] = None  # (field, seats): the first time it counts


@dataclass(frozen=True, eq=False)
class Egg:
    id: str  # in saves; never rename it
    name: str  # in the journal
    zone: str
    at: tuple
    who: dict  # {form: name of the take}
    takes: dict
    place: str = ''  # key of a place whose button starts it
    label: object = ''  # text, or (field) -> text when the thing changes
    verb: str = '去看看'
    both: bool = True  # the leading partner of either trainer counts
    other: object = None  # rows, or (field, i) -> rows: the ordinary reaction
    local: tuple = ()  # (name, sentence, more sentences said in turn)
    local_at: tuple = ()
    when: Optional[Callable] = None  # (field) -> bool
    start: str = 'press'  # or 'near', or 'told': only its story begins it (egg_tell)
    again: str = ''
    # (field, seat) -> words for that trainer when the scene can no longer count, asked at its mark(): what was true when it
    # was chosen may have changed. The partner then simply comes back, and nothing is kept.
    turns_back: Optional[Callable] = None
    # (field, swapped) -> words when the scene ends before its mark() because another partner leads now
    # (swapped) or its trainer has left: what was asked for has not happened.
    broken_off: Optional[Callable] = None
    grows: bool = True  # another take may come later
    cast: dict = default(default_factory=dict)
    hush: str = ''  # to who wants a wild battle meanwhile; a neutral sentence without it
    own: bool = False  # written for the person of the story itself
    bond: str = ''  # only this partner of a story plays it, not another one of the same form
    props: dict = default(default_factory=dict)  # {name: (x, y[, 'flat'])}
    hint: int = 7  # cells
    reach: int = 46  # pixels
    # Trainers inside this box (left, top, right, bottom; cells) step aside when the scene begins, to
    # the first of the sides where all of them find a way: each side is a row of places, nearest first.
    front: tuple = ()
    sides: tuple = ()

    @property
    def z(self):
        return Z(self.zone)

    @property
    def key(self):
        """What the browser sends to use the place."""
        return self.place or 'egg.'+self.id


# ---- Steps ----
def go(who, x, y, run=False, straight=False):
    return ('go', who, x, y, run, straight)


def face(who, to):
    return ('face', who, to)


def pose(who, kind, seconds=1):
    return ('pose', who, kind, seconds)


def emote(who, kind, seconds=1.6):
    return ('emote', who, kind, seconds)


def line(who, text, either=False):
    """either: words of a trainer that the other one says when this one is not there."""
    return ('line', who, text, either)


def prop(name, state):
    return ('prop', name, state)


def sound(cue):
    return ('sound', cue)


def wait(seconds):
    return ('wait', seconds)


def roam(seconds, over=None):
    """The trainers run about on this map, for so many seconds at most. over: (field, scene) -> bool, asked in every
    step, ends it before (found, or caught); s['over'] says afterwards whether it did. Nobody has to stay near then,
    nor for the rest of the scene. A battle, another map, a lost connection or a page that opens for the one who began
    it ends the scene as always: it can be played again."""
    return ('roam', seconds, over)


def hide(who):
    return ('hide', who)


def show(who, x, y):
    return ('show', who, x, y)


def run(function):
    return ('run', function)


def mark():
    return ('mark',)


def together(*steps):
    return ('together', *steps)


def flat(steps):
    """All steps with the parts of `together` one by one."""
    for step in steps:
        if step[0] == 'together':
            yield from flat(step[1:])
        else:
            yield step


def sleepers(table):
    """Forms that sleep in these eggs; the browser gets their sleeping animation as well."""
    out = set()
    for egg in table:
        for name, take in egg.takes.items():
            for step in flat(take.steps+take.short):
                if step[0] == 'pose' and step[2] == 'sleep':
                    person = egg.cast.get(step[1])
                    if person:  # a partner of the story may have grown meanwhile
                        form = person.form or SPOTS.get(person.spot, {}).get('form')
                        out |= {form, *(LINES[ROOT[form]] if person.bond and form in ROOT else ())}
                    else:
                        out |= {form for form, does in egg.who.items() if does == name}
    return out-{'', None}


# ---- All eggs ----
TABLE = {}  # id -> Egg, filled by the registry


def refuse(message):
    raise ValueError(message)


def check(egg, undrawn=refuse):
    """Mistakes in a record, found when the server starts instead of in the middle of a scene.
    undrawn is told about names of pictures, people and clothes that the browser's files do not
    seem to have."""
    def need(ok, *what, tell=refuse):
        if not ok:
            tell('Egg %s: %s' % (egg.id, ' '.join(map(str, what))))
    names = {PARTNER, MATE, *egg.cast}
    need(egg.id.isidentifier(), 'the id may only have letters, digits and _')
    need(egg.takes and egg.who, 'needs who and takes')
    need(not set(egg.who)-set(FORMS), 'unknown forms', sorted(set(egg.who)-set(FORMS)))
    need(set(egg.who.values()) == set(egg.takes), 'who and takes name different takes')
    need(egg.again in AGAIN and egg.start in ('press', 'near', 'told'), 'unknown again or start')
    need(not egg.local or len(egg.local) >= 2 and egg.local_at, 'local needs name, text and local_at')
    need(not {PARTNER, MATE, *TRAINERS} & set(egg.cast), 'a name of the cast is reserved')
    rows = MAPS[egg.z]['rows']
    for at in (egg.at, egg.local_at, *egg.props.values()):
        need(not at or 0 <= at[0] < len(rows[0]) and 0 <= at[1] < len(rows), 'outside the map', at)
    need(not egg.place or egg_names.place(egg.place, egg.z), 'no such place in', egg.zone+':', egg.place)
    for name, person in egg.cast.items():
        need(person.spot or person.at, 'somebody of the cast has no place')
        need(person.spot or person.form in FORMS or person.look is not None, 'and no look')
        need(not person.spot or egg_names.place(person.spot, egg.z), name, 'no such place in', egg.zone+':', person.spot)
        need(not person.form or person.form in FORMS, name, 'unknown form', person.form)
        if person.look is not None:
            people = egg_names.looks()
            need(people, 'cannot read the table PEOPLE of web/trainer_art.js', tell=undrawn)
            need(not people or person.look in range(people), name, 'unknown look', person.look, tell=undrawn)
        need(not person.outfit or person.outfit in egg_names.outfits(), name, 'unknown outfit', person.outfit, tell=undrawn)
        need(person.face in FACES, name, 'unknown face', person.face)
    def drawable(prop, state):
        return not state or egg_names.drawn(egg.id, prop) or egg_names.pictured(state)
    for name, take in egg.takes.items():
        need(not set(take.stays)-set(egg.props), name, 'leaves an unknown prop')
        need(take.until in ('', 'day'), name, 'until')
        for thing, state in take.stays.items():
            need(drawable(thing, state), name, 'nobody draws', thing, 'as', state, tell=undrawn)
        for item, count in take.gift:
            need(egg_names.gift(item, count), name, 'unknown gift', item, count)
        for step in flat(take.steps+take.short):
            kind, *args = step
            if kind in ('go', 'pose', 'hide', 'show', 'face', 'emote', 'line'):
                allowed = names | (set(TRAINERS) | {''} if kind == 'line' else
                                   set(TRAINERS) if kind == 'emote' else set())
                need(args[0] in allowed, name, 'unknown', kind, args[0])
            need(kind != 'pose' or args[1] in POSES, name, step)
            need(kind != 'roam' or step in (*take.steps, *take.short), name, 'roam stands by itself, not in together')
            person = egg.cast.get(args[0]) if args else None
            need(kind != 'pose' or args[1] != 'sleep' or args[0] == PARTNER
                 or person and person.look is None and (person.form or person.spot),
                 name, 'only a known partner can sleep', step)
            need(kind != 'emote' or args[1] in EMOTES, name, step)
            need(kind != 'face' or args[1] in FACES or args[1] in names | set(TRAINERS), name, step)
            need(kind != 'prop' or args[0] in egg.props, name, step)
            need(kind != 'prop' or drawable(*args), name, 'nobody draws', step, tell=undrawn)
        shown = take.picture
        need(shown.sky in SKIES and shown.ground in GROUNDS, name, 'unknown sky or ground', shown.sky, shown.ground)
        for kind, *_ in shown.things:
            need(egg_names.pictured(kind), name, 'nobody draws in the picture', kind, tell=undrawn)
        for who, *_, to in shown.cast:
            need(who in egg.cast, name, 'unknown in the picture', who)
            need(to in FACES, name, 'unknown face in the picture', to)
        need(not shown.partner or shown.partner[2] in FACES, name, 'unknown face in the picture', shown.partner)


UNDRAWN = []  # what `check` said about pictures; the tests want this to stay empty


def install(eggs):
    """A picture that seems to be missing is only logged: the names are read out of the browser's
    source by its layout, and that must not keep the server from starting."""
    def undrawn(message):
        UNDRAWN.append(message)
        logging.error(message)
    for egg in eggs:
        if egg.id in TABLE:
            raise ValueError('Two eggs are called '+egg.id)
        check(egg, undrawn)
        TABLE[egg.id] = egg


def public():
    """What the browser gets once: titles, lines and pictures of the journal page."""
    def view(egg, take):
        p = take.picture
        cast = [[egg.cast[who].form or egg.cast[who].look or 0, egg.cast[who].outfit, x, y, FACES[to]]
                for who, x, y, to in p.cast]
        return dict(note=take.note, ground=p.ground, sky=p.sky, things=[list(t) for t in p.things],
                    cast=cast, partner=p.partner and [*p.partner[:2], FACES[p.partner[2]]])
    # forms: sprites to load before the scene begins; grown: drawn larger in the pictures.
    def grown(form):
        return form in ROOT and LINES[ROOT[form]].index(form) == 2
    return {egg.id: dict(name=egg.name, z=egg.z, forms=[c.form for c in egg.cast.values() if c.form],
                         grown=[form for form in egg.who if grown(form)],
                         takes={name: view(egg, take) for name, take in egg.takes.items()})
            for egg in TABLE.values()}
