"""The record through which a story joins the game.

Each story module ends with `EPISODE = Episode(...)`, and stories/registry.py lists the records.
Shared code (places, panels, signposts, saves, the main loop) only knows this record, never a
particular story. docs/episodes.md explains every field with an example.

A hook is a plain function whose first argument is the running field.wild.Field. `i` is always the
seat of a trainer, 0 or 1. Hooks that are not given are skipped.
"""
from dataclasses import dataclass, field as default
from typing import Callable, Optional

Hook = Optional[Callable]

# A resolve hook returns this to leave the pressed button to the common rules.
COMMON = object()


@dataclass(frozen=True, eq=False)
class Once:
    """How a talk that is said only once comes back to a trainer whose connection broke before its
    end (field/dialogue.py). Hooks that are not given say yes, or do nothing.
    """
    # (field, i, ticket) -> does this panel hold the words said only once? For talks that say
    # something else later. i is the trainer who opened it, also when the friend listens.
    first: Hook = None
    still: Hook = None  # (field, i) -> False when the story went on and the words no longer fit
    ready: Hook = None  # (field, i): the panel opened again; restore what else it needs
    both: bool = True  # for both trainers (field/both.py); False: each has a part of their own, or only one is told
    near: Hook = None  # (field, i) -> whether they are close enough on the map; the others get it once they are
    # (field, i) -> boxes in pixels of all who matter in this talk (field/staging.py): both trainers come to them, and one
    # picture shows everybody. None once they are gone.
    cast: Hook = None
    # (field, i) -> Aside (world/boxes.py, field/beside.py): whom nobody may hide and where somebody will walk; trainers and partners
    # step to the side when the talk opens. None: nothing now.
    aside: Hook = None
    mark: str = ''  # mark in `results` that opens this talk when the result of a battle is closed


@dataclass(frozen=True, eq=False)
class Episode:
    name: str
    # Class with the methods and state of the story; Field inherits from it.
    rules: Optional[type] = None

    # --- Places and talks ---
    register: Hook = None  # (places): add places and texts to world.places
    places: frozenset = frozenset()  # keys of SPOTS whose hooks below belong to this story
    talks: frozenset = frozenset()  # keys whose panel this story writes, with or without a place
    panels: Optional[dict] = None  # {talk without a place: zone} known to the browser

    visible: Hook = None  # (field, key) -> bool, or None for the common rules
    visible_to: Hook = None  # (field, i, key) -> bool: hide a visible place from one trainer
    point: Hook = None  # (field, point) -> the place as the browser gets it, or None to hide it
    extra_points: Hook = None  # (field, z) -> places outside SPOTS
    actions_here: Hook = None  # (field, i, z) -> places only for this trainer, such as "push"
    legends: dict = default(default_factory=dict)  # {key: (field) -> is it there now}

    visit: Hook = None  # (field, i, key, spot) -> True when choosing the place was handled here
    touch: Hook = None  # (field, i, key) -> True when arriving was handled without a panel
    open: Hook = None  # (field, i, key): open the panel in the story's own way
    opened: Hook = None  # (field, i, key): after the common code opened the panel
    dismiss: Hook = None  # (field, i): before a panel is closed without a choice
    # {talk: Once()}: the story counts it as told once it is open, so it has to come back to a
    # trainer whose connection broke while reading.
    once: dict = default(default_factory=dict)
    # {talk: why}: the story opens it by itself, and the player can hear the same words again.
    again: dict = default(default_factory=dict)
    # {name of a long talk (f.told_long): (field, i) -> has this trainer heard it?}, asked once for a
    # save from before the talk was told to each trainer. Without an entry it is told again in full.
    told: dict = default(default_factory=dict)

    # --- Panels ---
    panel: Hook = None  # (field, i, key, ticket) -> panel, or None for the common panel
    resolve: Hook = None  # (field, i, key, command) -> anything, or COMMON
    beside: bool = False  # resolve only runs while the trainer still stands beside the place
    gate: Hook = None  # (field, i, key, ticket) -> panel shown instead of a common one, or None
    clues: Hook = None  # (field, i, key, text, buttons, found) -> text of a fight with open clues
    dress: Hook = None  # (field, i, point) -> the finished common panel
    solve: Hook = None  # (field, i, key, command) -> True when the clue was dealt with here
    commands: dict = default(default_factory=dict)  # {button: (field, i, key)} on common panels
    shares: dict = default(default_factory=dict)  # {place: flag} set once its partner came along
    # {key: (form, level, zone)} of a partner who joins (join_team) and is not the one of its place
    partners: dict = default(default_factory=dict)
    search: Hook = None  # (field, i, room) -> True when searching this room was handled here
    talk: Hook = None  # (field, i, resident) -> True when the story speaks for this resident
    line: Hook = None  # (field, name, usual) -> other words for a resident or shop assistant

    # --- Time ---
    start: Hook = None  # (field): state of a new game
    tick: Hook = None  # (field, dt): every step; true keeps the browser updated at full rate
    tick_first: Hook = None  # (field): before invitations and gym staff
    refuses: Hook = None  # (field, i, key) -> True when this battle must not begin now
    foes: dict = default(default_factory=dict)  # {key: (field, site) -> site}: own strength rule
    after_battle: Hook = None  # (field, trial, outcome)
    results: dict = default(default_factory=dict)  # {mark on a result: (field, i, its value)}

    # --- Moving around ---
    walls: Hook = None  # (field, z) -> cells closed to trainers
    shuns: Hook = None  # (field, z) -> cells that a walk by itself keeps out of while another way leads there
    wild_walls: Hook = None  # (field, z) -> cells closed to wild partners
    opens: Hook = None  # (field) -> outdoor zones this story has revealed
    shuts: Hook = None  # (field, gate) -> True while this door is closed and not offered
    bars: Hook = None  # (field, i, gate) -> True to keep the trainer on this side
    crossed: Hook = None  # (field, i, origin, z): after a trainer changed zone
    skip: Hook = None  # (field, i, action, value) -> True when this ends the scene that holds the trainer (holds)
    act: Hook = None  # (field, i, action, value) -> True when the story used up this input
    holds: Hook = None  # (field, i) -> True while the trainer can neither act nor walk
    seated: Hook = None  # (field, i) -> True while the trainer can act but not walk
    engaged: Hook = None  # (field, i) -> True while nobody should stand in front of this trainer
    busy: Hook = None  # (field, i) -> True while nothing else may start with this trainer
    # (field) -> the regions, in a tuple, where people are watching a scene, from its first to its last
    # moment and the gaps between its parts included; else something false. What can wait, such as
    # news of an open road, waits for it, and nothing wild attacks there.
    playing: Hook = None
    away: Hook = None  # (field, i) -> {index in the book: where it is} of partners on an errand
    # (field, i) -> boxes in pixels of all who matter in a scene that runs by itself, from its first to its last
    # moment, else None: the picture stays on them. f.gather_scene brings both there first (field/staging.py).
    stage: Hook = None
    # (field, i) -> True, or words of the story's own, while this trainer takes part in something that
    # runs by itself or watches it from near: no wild battle and no ball then. Without this hook it is
    # everybody in the regions of `playing`.
    hush: Hook = None
    # (field, z) -> True while something grave goes on in this zone: the two make no small talk.
    tense: Hook = None
    # (field, i) -> True while nothing cheers on this trainer's page, also not a victory (Bond.quiet_day).
    soft: Hook = None
    # (field, z) -> True while nobody can fish in this zone.
    dry: Hook = None
    # (field, z) -> boxes (x0, y0, x1, y1) in pixels in which no float may land now: something of the story is there.
    no_float: Hook = None
    # (field, i) -> words while this trainer has both hands full and can do nothing but walk away.
    hands: Hook = None
    # (field, i) -> True while this trainer holds something down for the friend: a page of the friend that they read
    # along asks nothing of them.
    works: Hook = None
    # (field, i) -> the point [x, y] in pixels this trainer handles, talks to or watches in a scene, or
    # None: their partner steps out of the way of it. Talks, eggs and things of map_detail.PLAY are known.
    attends: Hook = None
    # (field, z) -> points [x, y] in pixels of the people (or sleeping creatures) this story draws itself:
    # trainers walk round them. Residents and places with a `trainer` look are known.
    people: Hook = None
    posts: Hook = None  # (field, resident) -> True when the story places this resident
    # (first number, hour, sky) -> more people for the map, see activities/life.py and stories/tide_folk.py
    folk: Hook = None

    calls_rain: Hook = None  # (field) -> True while the story wants rain where its trainers are

    # --- What the browser sees ---
    view: Hook = None  # (field, i, z) -> entries for the trip part of the view
    decorate: Hook = None  # (field, i, spots): labels and marks of the places in sight
    escort: Hook = None  # (field) -> [look, seat] of someone walking along, or None; a third number is its scale (.62), a fourth how far
    # behind it walks in pixels (62)

    eggs: tuple = ()  # optional scenes for certain partners, see stories/eggs.py

    # --- Memory cards ---
    cards: dict = default(default_factory=dict)  # see stories/people.py

    # --- Goals of the signposts ---
    # {goal of field/signs.GOALS: (field, i) -> is it reached}, when a win is not the end
    goals_over: dict = default(default_factory=dict)
    goal: Hook = None  # (field, i, home) -> next place, asked first; home is the outdoor zone
    later_goal: Hook = None  # (field, i) -> next place when nothing nearer is open
    # (field, i, z) -> what to go to first on this map, {id, x, y, hint}, when the way to zone z is no gate; else None
    way_on: Hook = None
    # (field, i, key) -> dict(id, name, z, x, y), or None. Add exact=True to point there even
    # while clues in STEPS are open.
    goal_location: Hook = None
    chapter: int = 0  # number of the chapter; its goals come first inside its zones
    chapter_goals: Hook = None  # (field, i) -> places of the chapter's open goals, in order

    # --- Saves ---
    save_key: str = ''  # entry in the save file; never rename it. Flags need no entry.
    save: Hook = None  # (field) -> JSON value
    load: Hook = None  # (field, value): value is None in saves older than the story
    migrate: Hook = None  # (field): correct old flags before the teams are checked
    settle: Hook = None  # (field, save): once everything is loaded, move old saves on
