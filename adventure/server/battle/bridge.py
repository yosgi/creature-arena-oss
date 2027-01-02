"""Transport only. Godot supplies the entire battle, snapshots, events and result."""
import asyncio
import json
import os
from pathlib import Path
import secrets
import sys
import time

from battle import scenery, timing

PROJECT = Path(__file__).resolve().parents[3]
SLOTS = asyncio.Semaphore(4)
# When all slots are taken, a start that has said nothing for SILENT seconds gives its slot to the
# next battle, at most LENT_LIMIT at a time: hung engines must not keep everybody waiting for the
# whole START_LIMIT.
STARTING = {}  # match: when its start began
LENT = set()
LENT_LIMIT = 2
SILENT = 20
# Seconds until a battle counts as lost. A cold start is about two seconds of pure computing (mostly
# compiling the battle scripts): 3 to 4 s on a quiet computer, up to 15 s on a busy or small one. A
# step takes about 0.01 s. An engine that exits is noticed at once, whatever the limit.
START_LIMIT = 60
STEP_LIMIT = 10
# A spare has done most of that already. One that says nothing for so long hangs, and the battle
# starts cold instead.
SPARE_LIMIT = 15
# Seconds between asking an engine to stop and killing it.
GRACE = 3
# Characters of one card press. All that wait for a step must fit into a line of referee.gd.
CARD_LIMIT = 2000
# Seconds that a battle stays on the screen after the last blow: who struck, the fall and the cheer (RESULT_BEAT in
# scripts/ui/hud_layout.gd, CHEER_AT in scripts/view/arena_ending.gd).
ENDING = 2.4


def log_path(name):
    return Path(os.environ.get('PROLOGUE_DATA',
                               PROJECT/'build/prologue-battle'))/('ref-'+name+'.log')


async def spawn(log):
    log.parent.mkdir(parents=True, exist_ok=True)
    return await asyncio.create_subprocess_exec(
        os.environ.get('PROLOGUE_GODOT', 'godot'), '--headless', '--path', str(PROJECT),
        '--log-file', str(log),
        '-s', 'adventure/battle/referee.gd', stdin=asyncio.subprocess.PIPE,
        stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL, limit=1024*1024)


async def stopped(proc, log):
    """Wait for an engine that was told to stop. One that does not listen is killed."""
    try:
        await asyncio.wait_for(proc.wait(), GRACE)
    except asyncio.TimeoutError:
        try:
            proc.kill()
        except ProcessLookupError:
            pass
        await proc.wait()
    log.unlink(missing_ok=True)


def terminate(proc):
    if proc.returncode is None:
        try:
            proc.terminate()
        except ProcessLookupError:
            pass


class Spare:
    """One referee process started in advance: Godot is running, the project scripts are loaded,
    and referee.gd waits for stdin.
    A cold headless start takes 1.0 to 2.6 seconds, most of the wait before a wild battle; a
    prepared process needs 0.3 to 0.4. Only one is kept, and the next one starts a few seconds
    after the battle has its first frame, so that it does not compete with a battle that starts.
    Only the servers turn this on. A Match in a unit test still starts cold and leaves no process
    behind.
    The spare has loaded its scripts already: restart the server after changing the referee or
    battle GDScript, or set PROLOGUE_SPARE=0 during development.
    When the server dies, stdin of the spare closes and referee.gd exits by itself.
    """
    REFILL_AFTER = 3

    def __init__(self):
        self.on = False
        self.proc = None
        self.log = None
        self.task = None

    def enable(self):
        if os.environ.get('PROLOGUE_SPARE', '1') == '0':
            return
        self.on = True
        self.refill(0)

    def refill(self, delay=None):
        if delay is None:
            delay = self.REFILL_AFTER
        if self.on and self.proc is None and (self.task is None or self.task.done()):
            self.task = asyncio.create_task(self.start(delay))

    async def start(self, delay):
        if delay:
            await asyncio.sleep(delay)
        log = log_path('spare-'+secrets.token_hex(8))
        try:
            proc = await spawn(log)
        except Exception:
            # No spare (Godot missing, for example): the battle starts cold and reports the error
            # there.
            log.unlink(missing_ok=True)
            return
        if not self.on:
            await self.discard(proc, log)
            return
        self.proc, self.log = proc, log

    def take(self):
        """Take the spare, or (None, None) when there is none or it has exited. Match calls
        refill() once its battle runs or is over.
        """
        proc, log = self.proc, self.log
        self.proc = self.log = None
        if proc and proc.returncode is not None:
            log.unlink(missing_ok=True)
            proc = log = None
        return proc, log

    @staticmethod
    async def discard(proc, log):
        terminate(proc)
        await stopped(proc, log)

    async def close(self):
        self.on = False
        if self.task and not self.task.done():
            self.task.cancel()
            await asyncio.gather(self.task, return_exceptions=True)
        if self.proc:
            proc, log = self.proc, self.log
            self.proc = self.log = None
            await self.discard(proc, log)


SPARE = Spare()


def sendable(card):
    """Whether the engine can read this card press: not too long, no NaN, and no half of a surrogate
    pair, which cannot be written as UTF-8. Such a press would end the battle with an error.
    """
    try:
        json.dumps(card, ensure_ascii=False, allow_nan=False).encode()
    except ValueError:
        return False
    return len(json.dumps(card)) < CARD_LIMIT


class Match:
    def __init__(self, picks, solo, *, opponents, gates):
        self.assist = [False, False]
        self.phase = False
        self.spec = dict(coop=bool(opponents), opponents=opponents, picks=picks, solo=solo,
                         gates=gates)
        self.process = None
        self.slot = False  # holds one of SLOTS
        self.id = secrets.token_hex(8)
        self.log = log_path(self.id)
        self.look = None  # how it is drawn (battle/scenery.py); the engine is not told
        # Locale of the names in each seat's packets. The room sets it (Room.match).
        self.locales = ['zh_CN', 'zh_CN']
        self.meta = dict(id=self.id, loaded=[False, solo], mounted=[False, solo], count=3)
        self.inbox = []
        # Cards played at the right moment (battle/timing.py): the settings of the seats, and the seats
        # that have managed it once.
        self.timing = [None, None]
        # Whom each trainer wants to come in next: the last word of each seat, and those not sent yet.
        self.next_n = [0, 0]
        self.next_up = {}
        self.passes = {}  # seat -> its prompt that was not answered in time, for the next step
        self.resting = {}  # seat -> last press of a trainer who put the controller down before the battle, or None
        self.timed = []
        self.frames = None
        self.over = 0
        self.winner = ''
        self.knocked_out = False
        self.lock = False
        self.closed = False
        self.failure = ''  # why the battle is unavailable, with the last lines of the engine
        self.join_party = None
        self.joined = False
        # [side index, party index] of every partner that evolved during the battle.
        self.evolved = []

    def action(self, i, name, val):
        if name == 'load':
            self.meta['loaded'][i] = True
        elif name == 'mount' and val == self.id:
            self.meta['mounted'][i] = True
        elif (name == 'card' and self.meta['count'] == 0 and not self.winner
              and isinstance(val, dict)):
            if (len(self.inbox) < 14 and isinstance(val.get('target'), dict)
                and isinstance(val.get('card_id'), str) and sendable(val)):
                self.inbox.append(dict(seat=i, card=timing.clean(val)))

        elif name == 'next' and not self.winner and isinstance(val, dict):
            # Said twice, too late or in the wrong order, or meant for the last battle: not heard.
            unit, n = val.get('unit'), val.get('n')
            if (val.get('fight') == self.id and isinstance(unit, str) and len(unit) < 40 and unit.isascii()
                    and type(n) is int and self.next_n[i] < n < 1 << 31):
                self.next_n[i] = n
                self.next_up[i] = dict(seat=i, unit=unit, n=n)

        elif name == 'pass' and not self.winner and isinstance(val, dict):
            # Always about the seat that says it.
            prompt = val.get('prompt')
            if val.get('fight') == self.id and type(prompt) is int and 0 < prompt < 1 << 31:
                self.passes[i] = dict(seat=i, prompt=prompt)

    def close(self):
        # A fight can end (retreat, lost connection) while its referee is still starting. advance()
        # reads this once the process is there; otherwise it would run on and keep its slot, and
        # after four of those no battle could start any more.
        self.closed = True
        if self.process:
            self.drop()
            self.free()
        # Also when no process came to be: the spare may have been used up for it.
        SPARE.refill()

    def drop(self):
        """Stop the engine, but keep the slot."""
        terminate(self.process)
        asyncio.create_task(stopped(self.process, self.log))
        self.process = None

    def free(self):
        LENT.discard(self)
        if self.slot:
            self.slot = False
            SLOTS.release()

    @staticmethod
    def full():
        """Whether this battle has to wait for a slot."""
        if SLOTS.locked() and len(LENT) < LENT_LIMIT:
            for match, began in STARTING.items():
                if match.slot and time.monotonic()-began > SILENT:
                    match.free()
                    LENT.add(match)
                    break
        return SLOTS.locked()

    def last_words(self):
        """What the engine wrote last, without the packets of the battle."""
        try:
            lines = self.log.read_text(errors='replace').splitlines()
        except OSError:
            return ''
        lines = [line.strip() for line in lines if line.strip() and not line.startswith('@battle')]
        return '; engine: '+' | '.join(lines[-6:])[-800:] if lines else ''

    def abandon(self):
        """Somebody leaves. Do not wait for a start to finish."""
        if self.lock and not self.frames:
            self.close()

    def write(self, value):
        self.process.stdin.write(json.dumps(value, separators=(',', ':'),
                                            ensure_ascii=False).encode()+b'\n')

    async def begin(self):
        """The first answer of an engine: of the spare, or of a new one. None when somebody left."""
        await SLOTS.acquire()
        self.slot = True
        STARTING[self] = time.monotonic()
        try:
            proc, log = SPARE.take()
            if proc:
                self.process, own, self.log = proc, self.log, log
                try:
                    return await asyncio.wait_for(self.first(), SPARE_LIMIT)
                except (OSError, EOFError, asyncio.TimeoutError) as e:
                    if self.closed:
                        return None
                    print('Spare battle engine failed, starting a new one:', type(e).__name__,
                          file=sys.stderr, flush=True)
                self.drop()
                self.log = own
            self.process = await spawn(self.log)
            if self.closed:
                self.close()
                return None
            return await self.first()
        except BaseException:  # cancelled by the time limit as well
            if not self.process:
                self.free()
            raise
        finally:
            STARTING.pop(self, None)

    async def first(self):
        self.write(self.spec)
        return await self.ask(0, self.newcomer())

    def newcomer(self):
        """The party of the second trainer, until the engine has it."""
        return None if self.joined else self.join_party

    async def ask(self, delta, join=None):
        """Send what the seats did and wait for the answer."""
        proc = self.process
        self.write(dict(cards=self.inbox, assist=self.assist, delta=delta, join=join,
                        locales=self.locales, timing=self.timing, next_up=list(self.next_up.values()),
                        passes=list(self.passes.values())))
        self.inbox = []
        self.next_up = {}
        self.passes = {}
        await proc.stdin.drain()
        while True:
            raw = await proc.stdout.readline()
            if not raw:
                raise EOFError('battle child exited')
            if raw.startswith(b'@battle'):
                return json.loads(raw[7:])

    async def advance(self):
        if not self.process:
            if self.closed or self.full():
                return
            reply = await self.begin()
            if reply:
                self.take(reply)
            return
        adding = self.newcomer() is not None
        if not all(self.meta['mounted']) and not adding:
            return
        if self.meta['count'] > 0 and not adding:
            self.meta['count'] = max(0, round(self.meta['count']-.075, 3))
            return
        self.take(await self.ask(0 if adding else .075, self.newcomer()))

    def take(self, reply):
        if not self.frames:
            SPARE.refill()
        self.phase = reply.get('phase', False)
        self.joined = reply.get('joined', False)
        self.evolved = reply.get('evolved', [])
        self.timed = reply.get('timed', [])
        self.frames = reply['packets']
        scenery.step(self.look, self.phase)
        for frame in self.frames:
            frame['id'] = self.id
            scenery.paint(frame, self.look)
        self.winner = reply['winner']
        if self.winner:
            self.knocked_out = any(event.get('type') == 'battle_ended' and event.get('reason') == 'knockout'
                                   for frame in self.frames for event in frame.get('events', ()))
            self.close()

    async def tick(self):
        if self.winner:
            self.over += .075
        elif all(self.meta['loaded']) and not self.lock:
            self.lock = True
            began, limit = time.monotonic(), STEP_LIMIT if self.frames else START_LIMIT
            try:
                await asyncio.wait_for(self.advance(), limit)
            except (OSError, ValueError, EOFError, asyncio.TimeoutError) as e:
                if self.closed:
                    return  # somebody left while it was starting
                self.failure = '%s %s after %.1f s (limit %d)%s' % (
                    type(e).__name__, 'in a step' if self.frames else 'at the start',
                    time.monotonic()-began, limit, self.last_words())
                self.close()
                print('Battle unavailable:', self.failure, file=sys.stderr, flush=True)
                self.winner = 'error'
                self.over = 4
            finally:
                self.lock = False

    def frame(self, i):
        if i == 1 and self.join_party is not None and not self.joined:
            return None
        return self.frames[i] if self.frames and not self.winner == 'error' else None
