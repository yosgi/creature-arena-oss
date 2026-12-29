"""Takes a room back to before a mistake in the game, so that a bug costs one action and not the room.

A room that forgives (app['forgiving'], on in the servers that people play on, off in tests, where a
mistake has to be seen) keeps two copies of its whole game in memory. The game is one thing: money,
partners, items, stories and both trainers go back together, so nothing is doubled or lost.

- An error in an action: the game is again as it was right before this action. Walking comes many
  times a second and shares a copy that is at most WALK seconds old, but never one from before
  something was gained, paid or done.
- An error in a step of the room: the newest copy. If the same moment fails again, the older one.
  If that fails too, the room closes without saving, as it does without this module.

A battle runs in an engine of its own that cannot go back. The copies share it, and a battle that
was closed in the meantime ends as one that was cut off.
"""
import copyreg
import io
import logging
import pickle
import time
from collections import Counter
from weakref import WeakValueDictionary

from battle.bridge import Match
from battle.encounter import Encounter
from stories.eggs import TABLE, Egg

# What the page sends by itself or many times a second. None of it gives or takes anything.
SMALL = {'axis', 'move', 'approach', 'here', 'title', 'load', 'mount', 'card', 'next', 'pass'}
WALK = 1  # seconds of the game
STEP = 5  # seconds of the game after which a room without actions is copied
APART = 10  # seconds of the game after which the older copy is replaced
# Copies for actions in one second. A page that sends more than any player shares them.
BUDGET = 12
# So many failed actions of a seat within a minute, and the connection closes as it would without
# this module.
PATIENCE = 30
# Numbers that tell the pages what is new. They must not come a second time.
SERIALS = {'': ('ticket', 'gain_serial', 'egg_serial', 'speech_id'), 'life': ('ticket', 'casts', 'hauls_serial')}

MATCHES = WeakValueDictionary()
UNDONE = '咦，刚才那一下没成。先试试别的吧。'
BACK = '刚才卡了一下，退回去几步，接着走吧。'
COUNT = Counter()  # how often rooms went back since the last report


def report():
    """Once a minute: errors that cost the players little must not stay unseen."""
    if COUNT:
        logging.warning('Rooms went back after an error: %d actions, %d steps in the last minute',
                        COUNT['action'], COUNT['step'])
        COUNT.clear()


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
        self.wealth = wealth(game)

    def game(self):
        return pickle.loads(self.data)


def moment(game):
    return game.field.now if game.field else 0


def wealth(game):
    """What was gained or paid: money, things and partners."""
    f = game.field
    return f and pickle.dumps((f.life.coins, f.life.bags, f.books), pickle.HIGHEST_PROTOCOL)


class Rewind:
    def __init__(self, room):
        self.room = room
        self.last = self.older = None  # copies
        self.touched = True  # something that matters came after the newest copy
        self.tries = 0  # how often the same moment has failed
        self.until = 0  # moment of the game when that failure counts as passed
        self.taken = []  # when the copies for actions were taken
        self.failed = [[], []]

    # ---- Copies ----
    def current(self):
        """Whether there is a copy of this part of the game: the choice of the partners, or the
        adventure itself, which nobody may lose for the sake of an error."""
        return self.fits(self.last)

    def fits(self, copy):
        return bool(copy and copy.started == bool(self.room.game.field))

    def take(self):
        before = self.last
        try:
            self.last = Copy(self.room.game)
        except Exception:
            # Something that cannot be copied. The older copy would undo too much for an action, so
            # there is none for now.
            self.room.complain('copy', 'The game cannot be copied')
            self.last = None
            self.touched = True
        else:
            self.touched = False
        if before and not self.tries and (
                not self.fits(self.older) or moment(self.room.game)-self.older.at >= APART):
            self.older = before

    def before(self, name):
        """Called before each action of a seat."""
        matters, now, game = name not in SMALL, time.monotonic(), self.room.game
        self.taken = [t for t in self.taken if now-t < 1]
        if (not self.current() or wealth(game) != self.last.wealth
            or len(self.taken) < BUDGET and (matters or self.touched or self.room.gained()
                                             or moment(game)-self.last.at >= WALK)):
            self.taken.append(now)
            self.take()
        self.touched |= matters

    def step(self):
        """Called before each step of the room."""
        now = moment(self.room.game)
        if now > self.until:
            self.tries = 0
        if self.room.game.field and (not self.current() or now-self.last.at >= STEP):
            self.take()

    # ---- Going back ----
    def undo(self, i):
        """An action of this seat failed. Return whether the game is as it was before."""
        now = time.monotonic()
        self.failed[i] = [t for t in self.failed[i] if now-t < 60]+[now]
        if not self.current():
            return False
        COUNT['action'] += 1
        self.put(self.last)
        field = self.room.game.field
        if field:
            field.notice(i, UNDONE)
            if field.panel[i]:
                # Perhaps the page cannot be closed: then leaving the game closes it for good.
                field.last_return(i, field.panel[i][0])
        return len(self.failed[i]) <= PATIENCE

    def back(self):
        """A step of the room failed. Return whether the game could go back to before it."""
        copies = [c for c in (self.last, self.older) if self.fits(c)] if not self.tries else (
            [self.older] if self.tries == 1 and self.fits(self.older) else [])
        if not copies:
            return False
        COUNT['step'] += 1
        # Without a newest copy the older one is the last chance.
        self.tries = 2 if copies[0] is self.older else 1
        self.until = max(self.until, moment(self.room.game)+1)
        self.last = copies[0]
        before = self.room.game.field
        self.put(self.last)
        field = self.room.game.field
        for i in (0, 1) if field else ():
            # The talk that was open may be the mistake: it closes and does not come back, or the
            # room would fail again and again, also from its save.
            for panel in (before and before.panel[i], field.panel[i]):
                if panel:
                    field.drop_talk(i, panel[0])
            field.stop(i)
            field.notice(i, BACK)
        return True

    def put(self, copy):
        room, old, new = self.room, self.room.game, copy.game()
        new.revision = max(old.revision_for(i) for i in (0, 1))+1
        if old.field and new.field:
            for part, names in SERIALS.items():
                was, now = [getattr(f, part) if part else f for f in (old.field, new.field)]
                for name in names:
                    setattr(now, name, max(getattr(was, name), getattr(now, name)))
            new.field.keep_read(old.field)
            new.field.bond_ticket = list(map(max, old.field.bond_ticket, new.field.bond_ticket))
        kept = {f.game for f in fights(new)}
        for f in fights(old):
            if f.game not in kept:
                f.game.close()
        for f in fights(new):
            if f.game.closed and not f.game.winner:
                f.game.winner = 'error'
            if isinstance(f, Encounter):
                f.alone_again()
        if old.field:
            old.field.fights = [None, None]  # a step that still waits for its engine changes nothing
        for task in room.encounters:
            if task:
                room.waiting.add(task)
                task.add_done_callback(room.forget_step)
        room.game = new
        self.touched = False
        room.encounters = [None, None]
        room.latest = [None, None]
        room.absent = room.moment = None
        room.presence()
        room.change = True


def forgive(room):
    """Let this room go on after a mistake."""
    room.rewind = Rewind(room)
    return room
