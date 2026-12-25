"""What happens while the battle engine starts: slow is not broken, broken is noticed at once and
says why, and neither costs a slot. A small Python program stands in for the engine.
"""
import asyncio
import io
import json
import resource
import sys
import unittest
from contextlib import redirect_stderr
from tempfile import TemporaryDirectory
from unittest import mock

from battle import bridge
from battle.encounter import Encounter
from field.catalog import SPOTS
from field.wild import Field
from real_battle import started
from rooms.room import Room
from world.regions import HOME

FRAME = '{\"side\":\"player\",\"state\":{\"active\":{}}}'
ANSWER = ("import sys,time\nsys.stdin.readline();sys.stdin.readline()\ntime.sleep(%s)\n"
          "print('@battle{\"packets\":[%s,%s],\"winner\":\"\"}',flush=True)\nsys.stdin.read()\n") % ('%s', FRAME, FRAME)
SILENT = 'import sys;sys.stdin.read()'
DEAF = ('import signal,sys,time;signal.signal(signal.SIGTERM,signal.SIG_IGN);print("up",flush=True);'
        'time.sleep(600)')
BROKEN = "print('SCRIPT ERROR: Parse Error in battle_sim.gd');sys.exit(1)"


class Start(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.spare = bridge.Spare()
        self.addAsyncCleanup(self.spare.close)
        self.children = []
        for patch in (mock.patch.dict('os.environ', PROLOGUE_DATA=folder.name),
                      mock.patch.object(bridge, 'SLOTS', asyncio.Semaphore(4)),
                      mock.patch.object(bridge, 'LENT', set()), mock.patch.object(bridge, 'STARTING', {}),
                      mock.patch.object(bridge, 'SPARE', self.spare)):
            patch.start()
            self.addCleanup(patch.stop)

    def engine(self, *programs):
        """Stands in for the engine; with several programs each start takes the next one."""
        left = list(programs)

        async def spawn(log):
            log.parent.mkdir(parents=True, exist_ok=True)
            log.write_text('Engine v0\n@battle{"secret":1}\nSCRIPT ERROR: Parse Error in battle_sim.gd\n')
            self.children.append(await asyncio.create_subprocess_exec(
                sys.executable, '-c', left.pop(0) if len(left) > 1 else left[0], stdin=asyncio.subprocess.PIPE,
                stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL))
            return self.children[-1]
        return mock.patch.object(bridge, 'spawn', spawn)

    def match(self):
        game = bridge.Match([[], []], True, opponents=[], gates=[])
        game.meta['loaded'] = [True, True]
        return game

    async def over(self):
        self.assertEqual(4, bridge.SLOTS._value)
        for child in self.children:
            await asyncio.wait_for(child.wait(), 60)

    async def test_a_slow_start_may_take_longer_than_a_step(self):
        with self.engine(ANSWER % 1), mock.patch.object(bridge, 'STEP_LIMIT', .2):
            game = self.match()
            await game.tick()
            self.assertEqual(('', ''), (game.winner, game.failure))
            self.assertTrue(game.frames)
            game.close()
        await self.over()

    async def test_a_dead_engine_ends_the_wait_at_once_and_says_why(self):
        err = io.StringIO()
        with self.engine('import sys;'+BROKEN), redirect_stderr(err):
            game = self.match()
            await game.tick()  # far below START_LIMIT, or the suite would stand still
        self.assertEqual('error', game.winner)
        for text in (game.failure, err.getvalue()):
            self.assertRegex(text, 'at the start after .* Parse Error in battle_sim')
            self.assertNotIn('secret', text)
        await self.over()

    async def test_a_silent_engine_ends_at_the_limit(self):
        with self.engine('import sys;sys.stdin.read()'), redirect_stderr(io.StringIO()), \
                mock.patch.object(bridge, 'START_LIMIT', .3):
            game = self.match()
            await game.tick()
        self.assertIn('TimeoutError at the start', game.failure)
        await self.over()

    async def test_the_limit_during_the_spawn_keeps_the_slot(self):
        async def spawn(log):
            await asyncio.sleep(3600)
        with mock.patch.object(bridge, 'spawn', spawn), redirect_stderr(io.StringIO()), \
                mock.patch.object(bridge, 'START_LIMIT', .05):
            for _ in range(5):
                game = self.match()
                await game.tick()
                self.assertEqual('error', game.winner)
        await self.over()

    async def test_leaving_does_not_wait_for_the_start(self):
        with self.engine('import sys;sys.stdin.read()'), redirect_stderr(io.StringIO()) as err:
            game = self.match()
            fight = Encounter.__new__(Encounter)
            fight.game, fight.outcome, fight.retreating = game, None, False
            tick = asyncio.create_task(game.tick())
            while not game.process:
                await asyncio.sleep(.01)
            fight.act('retreat', None)
            await asyncio.wait_for(tick, 30)
            self.assertEqual(('', '', ''), (game.winner, game.failure, err.getvalue()))
            self.assertEqual('retreat', await fight.tick(None))
        await self.over()

    async def ready(self, game, tick):
        while not game.process:
            self.assertFalse(tick.done())
            await asyncio.sleep(.01)

    def rooms_duel(self):
        r = Room()
        g = r.game
        for i in (0, 1):
            g.act(i, dict(rev=g.revision, action='ok', value=dict(name='小'+str(i), look=i)))
        for i in (0, 1):
            g.choose(i, [i])
        r.clients = [type('C', (), dict(closed=False))() for _ in (0, 1)]
        g.field.act(0, 'duel', None)
        g.field.act(1, 'reply', [g.field.invite['ticket'], True])
        for i in (0, 1):
            g.field.act(i, 'load', None)
        return r

    async def test_who_stays_can_leave_a_duel_whose_friend_drops_while_it_starts(self):
        with self.engine(SILENT):
            r = self.rooms_duel()
            f = r.game.field
            game = f.fights[0].game
            r.step_field(True)
            await self.ready(game, r.encounters[0])
            r.clients[1] = None
            r.act(0, dict(action='retreat'))
            self.assertEqual([None, None], f.fights)
            await asyncio.wait_for(r.encounters[0], 30)
            self.assertEqual(('', None), (game.winner, f.results[0]))
        await self.over()

    async def test_a_gym_may_be_left_until_its_first_picture_without_a_price(self):
        with self.engine(SILENT, ANSWER % 0):
            for shown in (False, True):
                f = Field([dict(partner=0), dict(partner=1)], True, seed=7)
                spot = next(s for s in SPOTS.values() if s['kind'] == 'gym')
                f.life.coins[0] = 100
                f.begin_trial(0, spot['id'], False)
                trial = f.fights[0]
                self.assertTrue(trial.locked_gym)
                f.act(0, 'load', None)
                tick = asyncio.create_task(f.advance(0))
                if shown:
                    await tick
                else:
                    await self.ready(trial.game, tick)
                self.assertEqual(not shown, trial.scene(0)['canRetreat'])
                f.act(0, 'retreat', None)
                f.act(0, 'retreat', None)  # pressed again
                await asyncio.wait_for(tick, 30)
                await f.advance(0)
                self.assertEqual(shown, f.fights[0] is trial)
                self.assertEqual((100, {}), (f.life.coins[0], f.tries))
                trial.game.close()
        await self.over()

    async def test_a_hung_or_dead_spare_is_replaced_by_one_new_engine(self):
        for bad in (SILENT, 'import sys;'+BROKEN):
            with self.subTest(bad), self.engine(bad, ANSWER % 0), redirect_stderr(io.StringIO()) as err, \
                    mock.patch.object(bridge, 'SPARE_LIMIT', .5):
                self.children.clear()
                self.spare.on = True
                await self.spare.start(0)
                game = self.match()
                await game.tick()
                self.assertTrue(game.frames)
                self.assertEqual(('', ''), (game.winner, game.failure))
                self.assertIn('Spare battle engine failed', err.getvalue())
                self.spare.on = False
                game.close()
                self.assertEqual(2, len(self.children))
                await self.over()

    async def test_a_spare_and_its_replacement_that_both_hang_end_at_the_limit(self):
        with self.engine(SILENT), redirect_stderr(io.StringIO()), \
                mock.patch.object(bridge, 'SPARE_LIMIT', .2), mock.patch.object(bridge, 'START_LIMIT', .8):
            self.spare.on = True
            await self.spare.start(0)
            self.spare.on = False
            game = self.match()
            await game.tick()
        self.assertEqual(('error', 2), (game.winner, len(self.children)))
        await self.over()

    async def test_silent_starts_let_others_begin(self):
        with self.engine(*[SILENT]*4, ANSWER % 0):
            hung = [self.match() for _ in range(4)]
            ticks = [asyncio.create_task(game.tick()) for game in hung]
            for game, tick in zip(hung, ticks):
                await self.ready(game, tick)
            late = [self.match() for _ in range(3)]
            await late[0].tick()
            self.assertFalse(late[0].frames)
            for game in hung:  # as if they had been silent for long enough
                bridge.STARTING[game] -= bridge.SILENT+1
            for game in late:
                await game.tick()
            # Two may take the place of a silent one; the third waits.
            self.assertEqual([True, True, False], [bool(game.frames) for game in late])
            for game in [*hung, *late]:
                game.close()
            await asyncio.gather(*ticks)
            self.assertFalse(bridge.LENT)
        await self.over()

    async def test_a_failed_start_brings_a_new_spare(self):
        async def broken(log):
            raise FileNotFoundError('godot')
        self.spare.on, self.spare.REFILL_AFTER = True, 0
        with mock.patch.object(bridge, 'spawn', broken), redirect_stderr(io.StringIO()):
            game = self.match()
            await game.tick()
        self.assertEqual('error', game.winner)
        with self.engine(SILENT):
            await self.spare.task
            self.assertIsNotNone(self.spare.proc)
            await self.spare.close()
        await self.over()

    async def test_an_engine_that_does_not_listen_is_killed(self):
        with self.engine(DEAF), mock.patch.object(bridge, 'GRACE', .2):
            game = self.match()
            tick = asyncio.create_task(game.tick())
            await self.ready(game, tick)
            await asyncio.sleep(.5)  # it ignores the signal from now on
            game.abandon()
            await asyncio.wait_for(tick, 10)
            self.assertEqual(-9, await asyncio.wait_for(self.children[0].wait(), 10))
        await self.over()

    def test_the_limit_leaves_room_for_a_busy_computer(self):
        # Four starts at once on a loaded computer took 24 s; with 10 s all of them failed.
        self.assertGreaterEqual(bridge.START_LIMIT, 45)
        self.assertLess(bridge.SPARE_LIMIT+30, bridge.START_LIMIT)

    def test_a_card_the_engine_cannot_read_is_refused(self):
        game = self.match()
        game.meta['count'] = 0
        for bad in ('\ud83d', 'x\udc00'):
            game.action(0, 'card', dict(card_id=bad, target={}))
            game.action(0, 'card', dict(card_id='a', target={'unit_id': bad}))
            game.action(0, 'card', dict(card_id='a', target={bad: 1}))
        game.action(0, 'card', dict(card_id='a', target=dict(x=float('nan'))))
        self.assertEqual([], game.inbox)
        game.action(0, 'card', dict(card_id='😀', target={}))
        self.assertEqual(1, len(game.inbox))

    async def test_the_next_spare_waits_for_the_first_frame(self):
        self.spare.on, self.spare.REFILL_AFTER = True, 0
        with self.engine(ANSWER % .3):
            game = self.match()
            tick = asyncio.create_task(game.tick())
            while not game.process:
                await asyncio.sleep(.01)
            self.assertIsNone(self.spare.task)
            await tick
            await self.spare.task
            self.assertEqual(2, len(self.children))
            game.close()
            await self.spare.close()
        await self.over()


class Commands(unittest.IsolatedAsyncioTestCase):
    async def test_a_start_costs_little_more_than_today(self):
        # About 3 s of processor time, however busy the computer is; 9 s would be a minute there.
        game = bridge.Match([], True, opponents=[], gates=[])
        proc = await bridge.spawn(game.log)
        before = resource.getrusage(resource.RUSAGE_CHILDREN)
        proc.stdin.close()  # it loads everything, then finds nothing to do
        await asyncio.wait_for(proc.wait(), bridge.START_LIMIT)
        after = resource.getrusage(resource.RUSAGE_CHILDREN)
        game.log.unlink(missing_ok=True)
        self.assertLess(after.ru_utime+after.ru_stime-before.ru_utime-before.ru_stime, 9)

    async def test_many_presses_in_one_slow_step_reach_the_real_engine(self):
        field = Field([dict(partner=0), dict(partner=1)], False, seed=7)
        for player in field.players:
            player['pos'] = HOME.copy()
        field.start(0, field.spawn(field.players[0]['region'], HOME.copy(), 'squirtle'))
        game = field.fights[0].game
        try:
            field.act(0, 'load', None)
            await started(self, field, 0, game)
            field.act(0, 'mount', game.id)
            game.meta['count'] = 0
            field.act(0, 'card', dict(card_id='x'*5000, target={}))  # no page sends this
            self.assertEqual([], game.inbox)
            card = dict(card_id='player_shield', target=dict(unit_id='player_0', auto_aim=True,
                                                             point=dict(x=123.456789, y=234.567891)))
            for _ in range(20):
                field.act(0, 'card', card)
            self.assertGreater(len(json.dumps(game.inbox)), 1024)
            await field.advance(0)
            await field.advance(0)
            self.assertEqual(('', ''), (game.winner, game.failure))
        finally:
            game.close()


if __name__ == '__main__':
    unittest.main()
