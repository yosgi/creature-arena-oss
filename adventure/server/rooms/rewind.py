"""Takes a room back to before a mistake in the game, so that a bug costs one action and not the room.

A room that forgives (app['forgiving'], on in the servers that people play on, off in tests, where a
mistake has to be seen) keeps copies of its whole game in memory. The game is one thing: money,
partners, items, stories and both trainers go back together, so nothing is doubled or lost.

- An error in an action: the game is again as it was right before this action. Walking comes many
  times a second and shares a copy that is at most WALK seconds old.
- An error in a step of the room: the newest copy. If the same moment fails again, the one before,
  and so on. After the last copy the room closes without saving, as it does without this module.

A battle runs in an engine of its own that cannot go back. The copies share it, and a battle that
was closed in the meantime ends as one that was cut off.
"""
import copyreg
import io
import pickle
import time
from weakref import WeakValueDictionary

from battle.bridge import Match
from stories.eggs import TABLE, Egg

# What the page sends by itself or many times a second. None of it gives or takes anything.
SMALL = {'axis', 'move', 'approach', 'here', 'title', 'load', 'mount', 'card', 'timing'}
WALK = 1  # seconds of the game
STEP = 5  # seconds of the game between two copies on the ladder
LADDER = 4
# Copies for actions in one second. A page that sends more than any player shares them.
BUDGET = 12
# So many failed actions of a seat within a minute, and the connection closes as it would without
# this module.
PATIENCE = 30

MATCHES = WeakValueDictionary()
UNDONE = '咦，刚才那一下没成。先试试别的吧。'
BACK = '刚才卡了一下，退回去几步，接着走吧。'


def known_match(ident):
    return MATCHES[ident]


def known_egg(ident):
    return TABLE[ident]


def share_egg(egg):
    if TABLE.get(egg.id) is egg:
        return known_egg, (egg.id,)
    return egg.__reduce_ex__(pickle.HIGHEST_PROTOCOL)


def fights(game):
    """The different battles of a game."""
    return list({id(f): f for f in (game.field.fights if game.field else ()) if f}.values())


class Copy:
    """A whole game at one moment."""

    def __init__(self, game):
        self.matches = []  # alive as long as this copy

        def share_match(match):
            self.matches.append(match)
            MATCHES[id(match)] = match
            return known_match, (id(match),)
        out = io.BytesIO()
        pickler = pickle.Pickler(out, pickle.HIGHEST_PROTOCOL)
        pickler.dispatch_table = {**copyreg.dispatch_table, Match: share_match, Egg: share_egg}
        pickler.dump(game)
        self.data = out.getvalue()
        self.at = moment(game)
        self.started = bool(game.field)

    def game(self):
        return pickle.loads(self.data)


def moment(game):
    return game.field.now if game.field else 0


class Rewind:
    def __init__(self, room):
        self.room = room
        self.last = None  # the newest copy
        self.ladder = []  # older ones, oldest first
        self.touched = True  # an action that matters came after the newest copy
        self.used = None  # the copy that the last failed step went back to
        self.until = 0  # moment of the game when that failure counts as passed
        self.taken = []  # when the copies for actions were taken
        self.failed = [[], []]

    # ---- Copies ----
    def current(self):
        """Whether there is a copy of this part of the game: the choice of the partners, or the
        adventure itself, which nobody may lose for the sake of an error."""
        return bool(self.last and self.last.started == bool(self.room.game.field))

    def take(self):
        try:
            self.last = Copy(self.room.game)
        except Exception:
            # Something that cannot be copied. The older copies would undo too much for an action,
            # so there is none for now.
            self.room.complain('copy', 'The game cannot be copied')
            self.last = None
            self.touched = True
            return
        self.touched = False
        if not self.used and (not self.ladder or self.last.at-self.ladder[-1].at >= STEP):
            self.ladder = [*self.ladder, self.last][-LADDER:]

    def before(self, name):
        """Called before each action of a seat."""
        matters, now = name not in SMALL, time.monotonic()
        self.taken = [t for t in self.taken if now-t < 1]
        if not self.current() or (len(self.taken) < BUDGET and (
                matters or self.touched or moment(self.room.game)-self.last.at >= WALK)):
            self.taken.append(now)
            self.take()
        self.touched |= matters

    def step(self):
        """Called before each step of the room."""
        now = moment(self.room.game)
        if self.used and now > self.until:
            self.used = None
        if self.room.game.field and (not self.current() or now-self.last.at >= STEP):
            self.take()

    # ---- Going back ----
    def undo(self, i):
        """An action of this seat failed. Return whether the game is as it was before."""
        now = time.monotonic()
        self.failed[i] = [t for t in self.failed[i] if now-t < 60]+[now]
        if not self.current():
            return False
        self.put(self.last)
        self.touched = False
        if self.room.game.field:
            self.room.game.field.notice(i, UNDONE)
        return len(self.failed[i]) <= PATIENCE

    def back(self):
        """A step of the room failed. Return whether the game could go back to before it."""
        rungs = self.ladder+([self.last] if self.last and self.last not in self.ladder else [])
        if self.used:
            # That copy led to the same failure, and so would those taken after it.
            rungs = rungs[:rungs.index(self.used)] if self.used in rungs else []
        rungs = [c for c in rungs if c.started == bool(self.room.game.field)]
        if not rungs:
            return False
        failed = moment(self.room.game)
        self.until = max(self.until, failed+1) if self.used else failed+1
        self.used = self.last = rungs[-1]
        self.ladder = rungs
        self.touched = False
        self.put(self.used)
        field = self.room.game.field
        for i in (0, 1) if field else ():
            field.stop(i)
            field.notice(i, BACK)
        return True

    def put(self, copy):
        room, old, new = self.room, self.room.game, copy.game()
        # Numbers that tell the pages what is new must not come a second time.
        new.revision = max(old.revision_for(i) for i in (0, 1))+1
        if old.field and new.field:
            for name in ('ticket', 'gain_serial'):
                setattr(new.field, name, max(getattr(old.field, name), getattr(new.field, name)))
        kept = {f.game for f in fights(new)}
        for f in fights(old):
            if f.game not in kept:
                f.game.close()
        for f in fights(new):
            if f.game.closed and not f.game.winner:
                f.game.winner = 'error'
        if old.field:
            old.field.fights = [None, None]  # a step that still waits for its engine changes nothing
        for task in room.encounters:
            if task:
                room.waiting.add(task)
                task.add_done_callback(room.forget_step)
        room.game = new
        room.encounters = [None, None]
        room.latest = [None, None]
        room.absent = room.moment = None
        room.presence()
        room.change = True


def forgive(room):
    """Let this room go on after a mistake."""
    room.rewind = Rewind(room)
    return room
