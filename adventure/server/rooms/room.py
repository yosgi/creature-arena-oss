"""Common room and session lifecycle for the local and hosted transports."""
import asyncio
import ipaddress
import logging
import secrets
import sys
import time

from battle.trials import Trial
from i18n.catalog import SOURCE, languages, pick, translate
from rooms import rewind, saves
from rooms.session import Adventure
from transport.direct import Seat

alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ'
# Save every 8 seconds, and at once at key moments (a catch, a door, field.want_save), but at
# least 1 second apart.
SAVE_EVERY = 8
SAVE_GAP = 1

# Rooms in memory at once.
MAX_ROOMS = 100
# Limits for one address, and for the whole /48 network of an IPv6 address: a home or a rented
# server often has many /64 networks, so the first limit alone would not hold anyone back.
HELD = (5, 20)
# Rooms created or loaded from disk per minute. Loading holds up all other rooms for about a tenth
# of a second.
OPENS_PER_MINUTE = (12, 40)
# Rooms created per day, because every adventure that starts leaves a save on the disk.
CREATES_PER_DAY = (100, 400)
# A room may have to make space for others after this many seconds without anyone in it. Until then
# its players may just be reconnecting.
RECONNECT = 60
# How long a room without anyone in it stays in memory, in seconds. Before the departure nothing is
# saved, so the room only waits for a friend or a reconnect. Afterwards it is on disk and comes back
# from there. A room that cannot be saved stays longer, because it only exists in memory.
LOBBY_KEPT = 10*60
STARTED_KEPT = 15*60
UNSAVED_KEPT = 6*3600
# Seconds between two attempts to save such a room.
SAVE_RETRY = 60


class Room:
    def __init__(self):
        self.game = Adventure()
        self.tokens = [None, None]
        self.clients = [None, None]
        self._view_errors = {}  # when each error was last logged, see complain()
        self.last = time.monotonic()
        self.change = True
        self.latest = [None, None]
        self.encounters = [None, None]
        self.absent = None
        self.path = None
        # Who opened the room, see holder().
        self.holder = ()
        self.saved_keys = None
        self.saved_at = 0
        self.save_error = False
        # Counts saves at key moments; the client flashes a save icon when it changes.
        self.save_tick = 0
        self.moment = None
        self.clock = time.monotonic
        self.rewind = None  # rooms/rewind.py, only where people play
        self.waiting = set()  # steps of battles that a rewind left behind

    def save(self, noted=False):
        try:
            saves.checkpoint(self)
            self.save_error = False
            if noted and self.path:
                self.save_tick += 1
        except Exception:
            # A full disk, or a state that cannot be written. The other rooms and the player who is
            # just joining or leaving must not notice.
            logging.exception('Checkpoint failed')
            self.save_error = True
        self.saved_at = self.clock()
        if self.rewind:
            self.rewind.touched |= self.gained()
        if self.game.field:
            self.game.field.want_save = False

    def key_moment(self):
        """A longer partner book or a trainer in another region counts as a key moment."""
        now = self.standing()
        changed = self.moment is not None and now != self.moment
        self.moment = now
        return changed

    def standing(self):
        f = self.game.field
        return tuple(len(b) for b in f.books), tuple(p['region'] for p in f.players)

    def gained(self):
        """Whether something happened that is or will be saved at once."""
        f = self.game.field
        return bool(f and (f.want_save or self.moment not in (None, self.standing())))

    def autosave(self, now=None):
        """Called once per main loop step. Return whether it saved."""
        f = self.game.field
        if not f:
            return False
        now = self.clock() if now is None else now
        if self.key_moment():
            f.want_save = True
        urgent = bool(getattr(f, 'want_save', False))
        if now-self.saved_at >= SAVE_EVERY or (urgent and now-self.saved_at >= SAVE_GAP):
            self.save(noted=urgent)
            return True
        return False

    def presence(self):
        if self.game.field:
            self.game.field.set_presence([not on and not self.game.solo for on in self.connected()])

    def connected(self):
        return [c is not None and not c.closed for c in self.clients]

    def can_start_solo(self):
        return self.game.kind == 'lobby' and self.tokens[1] is None

    def running(self):
        online = self.connected()
        if self.game.field and not self.game.solo:
            if any(isinstance(f, Trial) and f.duel for f in self.game.field.fights):
                return all(online)
            return any(online)
        return online[0] and (self.game.solo or online[1])

    def match(self, i):
        field = self.game.field
        if field and field.fights[i]:
            f = field.fights[i]
            side = f.seats.index(i)
            client = self.clients[i]
            if client:
                language = getattr(client, 'language', SOURCE)
                f.game.locales[side] = languages()[language]['battle']
            return f.game, side
        return None, i

    def count_matches(self):
        if not self.game.field:
            return 0
        return len({f for f in self.game.field.fights if f})

    def close_matches(self):
        if self.game.field:
            for f in self.game.field.fights:
                if f:
                    f.game.close()

    def stored(self):
        """Save and return whether the room can leave memory without losing anything."""
        if not self.path or self.count_matches():
            return False
        if self.save_error and self.clock()-self.saved_at < SAVE_RETRY:
            return False
        self.save()
        return not self.save_error

    def expendable(self):
        """Nobody is here, and everything worth keeping is on disk."""
        return (all(c is None for c in self.clients)
                and (self.game.field is None or self.stored()))

    def expired(self, now):
        if any(c is not None for c in self.clients):
            return False
        away = now-self.last
        if away > UNSAVED_KEPT:
            return True
        return away > (STARTED_KEPT if self.game.field else LOBBY_KEPT) and self.expendable()

    def step_field(self, active):
        field = self.game.field
        for i, step in enumerate(self.encounters):
            if step and step.done() and not step.cancelled() and step.exception():
                self.encounters[i] = None
                raise step.exception()
        for i, f in enumerate(field.fights):
            if not f or f.host != i or (self.encounters[i] and not self.encounters[i].done()):
                continue
            if active:
                self.encounters[i] = asyncio.create_task(field.advance(i))
            else:
                field.finish(i, f.outcome or 'error')
            self.change = True

    def paused_duel(self):
        field = self.game.field
        if not field or self.game.solo or all(self.connected()):
            return None
        duel = next((f for f in field.fights if isinstance(f, Trial) and f.duel), None)
        # A step ends by itself in a moment. An engine that is still starting may take a minute, and
        # end_duel gives it up.
        if duel and (not duel.game.frames or all(not e or e.done() for e in self.encounters)):
            return duel
        return None

    def end_duel(self, duel, note):
        field = self.game.field
        field.finish_trial(duel, 'retreat')
        for seat in duel.seats:
            field.notice(seat, note)
        self.absent = None
        self.change = True

    def forget_step(self, step):
        self.waiting.discard(step)
        if not step.cancelled():
            step.exception()

    def act(self, i, action):
        """An action of a seat. An error in it costs this action where the room forgives."""
        if not isinstance(action, dict):
            return
        if not self.rewind:
            return self.perform(i, action)
        self.rewind.before(action.get('action'))
        try:
            self.perform(i, action)
        except Exception:
            self.complain('act', 'Action of seat %d failed', i)
            if not self.rewind.undo(i):
                raise

    def perform(self, i, action):
        name = action.get('action')
        duel = self.paused_duel()
        if duel and name == 'retreat' and i in duel.seats:
            # The friend dropped out mid-duel. Let the one still here walk away instead of waiting.
            return self.end_duel(duel, '约战已取消，好友断线了。')
        if name == 'solo':
            # Seat allocation and this transition run on the same event loop, without an await.
            if i == 0 and self.can_start_solo():
                self.game.start_solo(action.get('rev'), action.get('value'))
        elif (self.game.kind == 'lobby' or (self.match(i)[0] and name in ('load', 'mount'))
              or self.running()):
            self.game.act(i, action)
            if self.game.field and not self.saved_at:
                self.save()
        self.change = True

    async def broadcast(self):
        for i in range(len(self.clients)):
            # Read for each seat: anybody may have left or come back while the last one was sent.
            c, online = self.clients[i], self.connected()
            if online[i]:
                try:
                    obj = dict(**self.game.view(i), online=online,
                               canSolo=i == 0 and self.can_start_solo())
                    if self.game.field:
                        obj['saved'] = bool(self.path and self.saved_at and not self.save_error)
                        obj['saveTick'] = self.save_tick
                    match, side = self.match(i)
                    frame = match.frame(side) if match else None
                    if not match:
                        self.latest[i] = None
                    if frame is not None and self.latest[i] is not frame:
                        obj['frame'] = frame
                        self.latest[i] = frame
                    await asyncio.wait_for(c.send_json(translate(obj,
                                                                 getattr(c, 'language', SOURCE))),
                                                                 2)
                except (OSError, asyncio.TimeoutError):
                    if self.clients[i] is c:
                        await c.close()
                except asyncio.CancelledError:
                    raise
                except Exception:
                    # One seat's broken view must not stop the other seat's updates (or later
                    # broadcasts).
                    self.complain(i, 'Broadcast to seat %d failed', i)

    def complain(self, kind, message, *args):
        """Log the error being handled, with the full stack of the same error once a minute. Errors
        are told apart by kind, type and innermost file:line rather than by message, so that ids in
        a message do not flood the log.
        """
        e = sys.exc_info()[1]
        tb = e.__traceback__
        while tb and tb.tb_next:
            tb = tb.tb_next
        key = (kind, type(e).__name__, (tb.tb_frame.f_code.co_filename, tb.tb_lineno) if tb else None)
        now, seen = time.monotonic(), self._view_errors
        for k in [k for k, t in seen.items() if now-t >= VIEW_ERROR_EVERY]:
            del seen[k]
        if key not in seen and len(seen) < VIEW_ERROR_KEYS:
            seen[key] = now
            logging.exception(message, *args)


# Shortest time in seconds between two full stacks of the same error for the same seat.
VIEW_ERROR_EVERY = 60
# At most this many different errors are remembered per room; beyond that, no stacks within the
# interval.
VIEW_ERROR_KEYS = 64

# A duel pauses while either rival is offline. The one still online can retreat at once,
# and the duel is called off automatically after this many seconds.
DUEL_WAIT = 90


CLOSING = set()  # connections being closed; asyncio itself keeps no reference to a task


def drop_room(rooms, code, r):
    """Remove a failing room from the table, stop its battles and disconnect both seats. Its own
    errors never escape. The connections close by themselves: a slow one must not hold up the other
    rooms, and they close even if the main loop ends right now.
    """
    if rooms.get(code) is r:
        del rooms[code]
    try:
        r.close_matches()
    except Exception:
        logging.exception('Closing matches of a failed room')
    for i, c in enumerate(r.clients):
        # Clear the seat before disconnecting: leave() then sees that the seat is no longer its
        # own and does not save a broken state.
        r.clients[i] = None
        if c is not None:
            task = asyncio.create_task(c.close(code=1011))
            CLOSING.add(task)
            task.add_done_callback(closed)


def closed(task):
    CLOSING.discard(task)
    if not task.cancelled() and task.exception():
        logging.info('Closing a connection of a failed room: %r', task.exception())


async def loop(app):
    rooms = app['rooms']
    # LAN movement and input acknowledgments run at 40 Hz. The Godot referee
    # expects exactly one 75 ms step, including its countdown and end delay.
    substeps = 3 if app['lan'] or (app['direct'] and app['direct'].enabled) else 1
    dt = .075/substeps
    counter = 0
    due = time.monotonic()+dt
    while True:
        # Steps follow the clock: sleeping a full step after the work of the last one made the
        # whole game run slow on a busy computer. After a long stall it goes on from now.
        await asyncio.sleep(max(0, due-time.monotonic()))
        now = time.monotonic()
        due = max(due, now-2*dt)+dt
        counter += 1
        if counter%(800*substeps) == 0:
            forget(app['creates'], day=counter%(800*60*24*substeps) == 0)
            rewind.report()
        sends = []
        for code, r in list(rooms.items()):
            try:
                fast = app['lan'] or any(c and c.channel for c in r.clients)
                if not fast and counter%substeps:
                    continue
                if r.expired(now):
                    r.close_matches()
                    del rooms[code]
                    continue
                if r.running() and r.game.field:
                    try:
                        if r.autosave(now):
                            r.change = True
                    except Exception:
                        # A failed save must not affect other rooms.
                        logging.exception('Autosave failed')
                        r.saved_at = now
                if r.running():
                    r.absent = None
                    if r.rewind:
                        r.rewind.step()
                    r.change |= r.game.tick(dt if fast else .075)
                    if r.game.field and counter%substeps == 0:
                        r.step_field(True)
                elif r.game.field and r.count_matches():
                    if r.absent is None:
                        r.absent = now
                    duel = r.paused_duel()
                    if duel and any(r.connected()) and now-r.absent > DUEL_WAIT:
                        r.end_duel(duel, '好友迟迟没有回来，约战取消了。')
                    elif now-r.absent > 600:
                        r.step_field(False)
                if r.change or counter%(100*substeps) == 0:
                    r.change = False
                    sends.append(r.broadcast())
            except Exception:
                # A failing tick must not stop the main loop. The room goes back to before it, or
                # else only this room closes. Do not save, because the state may be broken; players
                # return to the last autosave.
                if r.rewind:
                    r.complain('tick', 'Room tick failed')
                    try:
                        if r.rewind.back():
                            continue
                    except Exception:
                        r.complain('rewind', 'The room cannot go back')
                logging.exception('Room tick failed, closing the room')
                drop_room(rooms, code, r)
        if app.get('report'):
            app['report'](sum(r.count_matches() for r in rooms.values() if r.running()))
        if sends:
            await asyncio.gather(*sends, return_exceptions=True)


# Why a connection was refused. The browser acts on the code and shows the text.
REFUSALS = {
    'invalid': '连接无效',
    'timeout': '连接超时，请重试',
    'updating': '服务正在更新，请稍后再试',
    'busy': '房间繁忙，请稍后再开房',
    'missing': '房间不存在或已结束，请核对邀请码',
    'other_device': '请用原来的设备继续这次冒险',
    'unreadable': '存档暂时无法读取，请稍后再试',
    'solo_started': '房主已开始单人冒险，请另建房间',
    'full': '房间已满，请使用原设备和浏览器返回',
}


async def refuse(ws, reason, language=None):
    await ws.send_json(dict(error=translate(REFUSALS[reason], pick(language)), reason=reason))
    await ws.close()


def holder(ip):
    """The groups that the limits count for this address: an IPv4 address, or the /64 and the /48
    network of an IPv6 address. Empty for this computer and for an unknown address: no limits.
    """
    if not ip:
        return ()
    try:
        address = ipaddress.ip_address(ip)
    except ValueError:
        # Nonsense from a header. All of it counts as one visitor.
        return ('invalid',)
    address = getattr(address, 'ipv4_mapped', None) or address
    if address.is_loopback:
        return ()
    if address.version == 6:
        return tuple(str(ipaddress.IPv6Network((int(address), size), strict=False))
                     for size in (64, 48))
    return (str(address),)


def allowed(creates, who, period, limits):
    return all(creates[group, period] < limit for group, limit in zip(who, limits))


def count(creates, who, period):
    for group in who:
        creates[group, period] += 1


def forget(creates, day):
    """Start a new minute, and a new day as well if asked."""
    for key in [k for k in creates if day or k[1] == 'minute']:
        del creates[key]


def admit(rooms, who):
    """Whether there is space for one more room of this address. At a limit, the room that has been
    empty longest makes space, so that only rooms in use can refuse a player.
    """
    for group, limit in (*zip(who, HELD), (None, MAX_ROOMS)):
        held = [(code, r) for code, r in rooms.items() if group is None or group in r.holder]
        if len(held) < limit:
            continue
        for code, r in sorted(held, key=lambda pair: pair[1].last):
            if time.monotonic()-r.last >= RECONNECT and r.expendable():
                del rooms[code]
                break
        else:
            return False
    return True


async def join(app, ws, data, ip):
    rooms = app['rooms']
    who = () if app.get('lan') else holder(ip)
    creates = app['creates']
    language = pick(data.get('lang') if isinstance(data, dict) else None)
    async def error(reason):
        await refuse(ws, reason, language)
    if not isinstance(data, dict):
        return await error('invalid')
    code = data.get('code')
    if code == '':
        if app.get('draining'):
            return await error('updating')
        if (not allowed(creates, who, 'minute', OPENS_PER_MINUTE)
            or not allowed(creates, who, 'day', CREATES_PER_DAY)):
            return await error('busy')
        # A refused attempt counts for the minute, but not for the day.
        count(creates, who, 'minute')
        if not admit(rooms, who):
            return await error('busy')
        count(creates, who, 'day')
        while True:
            code = ''.join(secrets.choice(alphabet) for _ in range(8))
            if (code not in rooms
                and not (saves.directory(bool(app.get('lan')))/(code+'.gz')).exists()):
                break
        rooms[code] = Room()
        if app.get('forgiving'):
            rewind.forgive(rooms[code])
        rooms[code].holder = who
        rooms[code].path = saves.directory(bool(app.get('lan')))/(code+'.gz')
    if (type(code) != str
        or (code not in rooms and (len(code) != 8 or any(c not in alphabet for c in code)))):
        return await error('missing')
    if code not in rooms:
        room = Room()
        room.path = saves.directory(bool(app.get('lan')))/(code+'.gz')
        room.holder = who
        if not room.path.exists():
            return await error('missing')
        if not allowed(creates, who, 'minute', OPENS_PER_MINUTE):
            return await error('busy')
        count(creates, who, 'minute')
        try:
            if not saves.restore(room, data.get('key')):
                return await error('other_device')
        except (ValueError, KeyError, IndexError, OSError, EOFError, TypeError, AttributeError):
            # A broken save or an unknown version (also one newer than this server) only refuses
            # this room; the exception must not reach the main loop.
            logging.exception('Restore failed')
            return await error('unreadable')
        # Only the owner of the save gets here. 'busy' and not 'missing': the browser forgets a
        # missing save.
        if not admit(rooms, who):
            return await error('busy')
        if app.get('forgiving'):
            rewind.forgive(room)
        rooms[code] = room
    r = rooms[code]
    key = data.get('key')
    if r.saved_keys and isinstance(key, str) and key and saves.digest(key) in r.saved_keys:
        i = r.saved_keys.index(saves.digest(key))
        r.tokens[i] = key
    elif type(key) == str and key in r.tokens:
        i = r.tokens.index(key)
    elif r.game.solo:
        return await error('solo_started')
    elif None in r.tokens:
        i = r.tokens.index(None)
        r.tokens[i] = secrets.token_urlsafe(24)
    else:
        return await error('full')
    previous = r.clients[i]
    seat = r.clients[i] = Seat(ws, app['direct'], r, i, language)
    r.latest[i] = None
    r.presence()
    if r.game.field:
        r.game.field.arrival(i)  # their picture starts in the dark, as after a door
        r.game.field.talk_back(i)
    match, side = r.match(i)
    if match:
        match.meta['loaded'][side] = False
        match.meta['mounted'][side] = False
    try:
        if previous is not None:
            await previous.close(code=4000)
        # build: the server's build id. The client compares it with its own and reloads when they
        # differ (build_id.py, web/build.js).
        await ws.send_json(dict(code=code, seat=i, key=r.tokens[i], build=app.get('build', '')))
        r.change = True
        return seat
    except BaseException:
        leave(seat)
        raise


def leave(seat):
    r, i = seat.room, seat.index
    seat.fallback()
    if r.clients[i] is seat:
        r.clients[i] = None
        if r.game.field:
            r.game.field.talk_left(i)
        r.game.stop(i)
        match, side = r.match(i)
        if match:
            match.meta['loaded'][side] = False
            match.meta['mounted'][side] = False
        r.last = time.monotonic()
        r.change = True
        r.presence()
        if r.game.field:
            r.save()
        if r.rewind and not any(r.clients):
            rewind.forgive(r)  # nobody plays: the copies only take memory
