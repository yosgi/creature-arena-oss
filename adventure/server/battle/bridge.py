"""Transport only. Godot supplies the entire battle, snapshots, events and result."""
import asyncio
import json
import os
from pathlib import Path
import secrets
import sys
import time

from battle import timing

PROJECT = Path(__file__).resolve().parents[3]
SLOTS = asyncio.Semaphore(4)
# Seconds until a battle counts as lost. A cold start is about two seconds of pure computing (mostly
# compiling the battle scripts): 3 to 4 s on a quiet computer, up to 15 s on a busy or small one. A
# step takes about 0.01 s. An engine that exits is noticed at once, whatever the limit.
START_LIMIT = 60
STEP_LIMIT = 10
# Characters of one card press. All that wait for a step must fit into a line of referee.gd.
CARD_LIMIT = 2000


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
        if proc.returncode is None:
            try:
                proc.terminate()
            except ProcessLookupError:
                pass
        await proc.wait()
        log.unlink(missing_ok=True)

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


class Match:
    def __init__(self, picks, solo, *, opponents, gates):
        self.assist = [False, False]
        self.phase = False
        self.spec = dict(coop=bool(opponents), opponents=opponents, picks=picks, solo=solo,
                         gates=gates)
        self.process = None
        self.id = secrets.token_hex(8)
        self.log = log_path(self.id)
        # Locale of the names in each seat's packets. The room sets it (Room.match).
        self.locales = ['zh_CN', 'zh_CN']
        self.meta = dict(id=self.id, loaded=[False, solo], mounted=[False, solo], count=3)
        self.inbox = []
        # Timed presses (battle/timing.py): what the seats pressed, the settings of the seats, and
        # the seats that have pressed in time once.
        self.presses = []
        self.timing = [None, None]
        self.timed = []
        self.frames = None
        self.over = 0
        self.winner = ''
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
                and isinstance(val.get('card_id'), str)
                and len(json.dumps(val)) < CARD_LIMIT):
                self.inbox.append(dict(seat=i, card=val))
        elif name == 'timing' and self.meta['count'] == 0 and not self.winner:
            press = timing.clean(val)
            # One press per seat and step is enough: a prompt can only be answered once.
            if press and all(p['seat'] != i for p in self.presses):
                self.presses.append(dict(seat=i, **press))

    def close(self):
        # A fight can end (retreat, lost connection) while its referee is still starting. advance()
        # reads this once the process is there; otherwise it would run on and keep its slot, and
        # after four of those no battle could start any more.
        self.closed = True
        if self.process:
            if self.process.returncode is None:
                try:
                    self.process.terminate()
                except ProcessLookupError:
                    pass
            asyncio.create_task(self.reap(self.process))
            self.process = None
            SLOTS.release()
            SPARE.refill()

    async def reap(self, proc):
        await proc.wait()
        self.log.unlink(missing_ok=True)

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

    async def advance(self):
        proc = self.process
        if not proc:
            if self.closed or SLOTS.locked():
                return
            await SLOTS.acquire()
            try:
                proc, log = SPARE.take()
                if proc:
                    self.log = log
                else:
                    proc = await spawn(self.log)
                self.process = proc
            except BaseException:  # cancelled by the time limit as well
                SLOTS.release()
                raise
            if self.closed:
                self.close()
                return
            self.write(self.spec)
        adding = self.join_party is not None and not self.joined
        if self.frames and not all(self.meta['mounted']) and not adding:
            return
        if self.frames and self.meta['count'] > 0 and not adding:
            self.meta['count'] = max(0, round(self.meta['count']-.075, 3))
            return
        self.write(dict(cards=self.inbox, assist=self.assist,
                        delta=.075 if self.frames and not adding else 0,
                        join=self.join_party if adding else None, locales=self.locales,
                        presses=self.presses, timing=self.timing))
        self.inbox = []
        self.presses = []
        await proc.stdin.drain()
        while True:
            raw = await proc.stdout.readline()
            if not raw:
                raise EOFError('battle child exited')
            if raw.startswith(b'@battle'):
                break
        reply = json.loads(raw[7:])
        if not self.frames:
            SPARE.refill()
        self.phase = reply.get('phase', False)
        self.joined = reply.get('joined', False)
        self.evolved = reply.get('evolved', [])
        self.timed = reply.get('timed', [])
        self.frames = reply['packets']
        for frame in self.frames:
            frame['id'] = self.id
        self.winner = reply['winner']
        if self.winner:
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
