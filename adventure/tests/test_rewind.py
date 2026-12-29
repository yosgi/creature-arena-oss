"""A mistake in the game costs one action or a moment, not the room (server/rooms/rewind.py)."""
import asyncio
import dataclasses
import json
import tempfile
import unittest
from collections import Counter
from pathlib import Path
from unittest.mock import patch

from battle.encounter import member
from battle.trials import Trial
from field.wild import Field
from rooms import rewind
from rooms.room import Room, join, leave, loop
from rooms.sending import APART
from sample_egg import SAMPLE
from stories import eggs
from stories.bay_data import BAY, MET
from stories.lake import NET
from stories.north_data import STEP, WIND
from test_eggs import EggCase
from test_growth import Peer
from world.places import SPOTS
from world.regions import center, clear

ROOT = Path(__file__).resolve().parents[1]
EGGS = tuple(eggs.TABLE.values())  # test_eggs.py empties the table while it runs


def play(room, solo=False):
    """Both trainers on the map, past the opening."""
    g = room.game
    if solo:
        room.act(0, dict(action='solo', rev=g.revision, value=dict(name='小', look=0)))
    else:
        for i in (0, 1):
            room.act(i, dict(action='ok', rev=g.revision_for(i), value=dict(name='小', look=i)))
    for i in (0,) if solo else (0, 1):
        room.act(i, dict(action='ok', rev=room.game.revision_for(i), value=[i]))
    f = room.game.field
    f.panel, f.words = [None, None], [[], []]
    return f


def state(room):
    """What both trainers have and where they are."""
    f = room.game.field
    return json.loads(json.dumps([f.books, f.party, f.life.coins, f.life.bags, f.flags, f.players], default=str))


class Rooms(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        env = patch.dict('os.environ', PROLOGUE_DATA=tmp.name)
        env.start()
        self.addCleanup(env.stop)
        self.app = dict(rooms={}, creates=Counter(), lan=None, direct=None, forgiving=True)

    async def open(self, solo=False):
        peers = [Peer()]
        seats = [await join(self.app, peers[0], dict(code=''), 'a')]
        room = seats[0].room
        if not solo:
            code = next(reversed(self.app['rooms']))
            peers.append(Peer())
            seats.append(await join(self.app, peers[1], dict(code=code), 'b'))
        play(room, solo)
        return room, peers, seats

    async def run_for(self, until, tries=200):
        task = asyncio.create_task(loop(self.app))
        try:
            for _ in range(tries):
                await asyncio.sleep(.02)
                if until():
                    return True
            return False
        finally:
            task.cancel()
            await asyncio.gather(task, return_exceptions=True)

    def send(self, room, i, action, value=None):
        room.act(i, dict(action=action, value=value, rev=room.game.revision_for(i)))


def pays_and_breaks(field, i, value):
    """The mistake of the tests: half of a trade, then an error."""
    field.life.coins[i] -= 20
    field.life.bags[i]['balls'] += 5
    field.flags['half'] = '1'
    raise KeyError('sleeper')


class Actions(Rooms):
    async def test_an_error_costs_only_this_action(self):
        room, peers, seats = await self.open()
        room.game.field.life.coins[:] = [50, 60]
        self.send(room, 1, 'sneak')
        before, old = state(room), room.game.revision_for(0)
        with patch.object(Field, 'interact', pays_and_breaks), self.assertLogs(level='ERROR') as logs:
            for _ in range(5):
                self.send(room, 0, 'interact', 'inspect')
        self.assertEqual(before, state(room))
        self.assertTrue(room.game.field.players[1]['sneak'])
        self.assertEqual(rewind.UNDONE, room.game.field.notices[0][1])
        self.assertNotEqual(rewind.UNDONE, (room.game.field.notices[1] or [0, ''])[1])
        # The page gets a newer picture of the game; what it still sends from the old one is void.
        self.assertGreater(room.game.revision_for(0), old)
        self.assertFalse(any(p.closed for p in peers))
        # The full stack once, not at every press.
        self.assertEqual(1, len(logs.output))
        self.assertIn('Traceback', logs.output[0])
        self.assertIn('pays_and_breaks', logs.output[0])
        self.send(room, 0, 'sneak')
        self.assertTrue(room.game.field.players[0]['sneak'])

    async def test_an_error_while_walking_keeps_what_was_done_before(self):
        room, _, _ = await self.open()
        self.send(room, 0, 'axis', [1, 0])
        self.send(room, 1, 'sneak')
        with patch.object(Field, 'stroll', lambda *a: 1/0), self.assertLogs(level='ERROR'):
            self.send(room, 0, 'axis', [1, 0])
        self.assertTrue(room.game.field.players[1]['sneak'])

    async def test_what_was_won_in_a_step_is_not_undone_by_walking(self):
        for what in ('partner', 'coins', 'saved'):
            with self.subTest(what):
                room, _, _ = await self.open()
                self.send(room, 1, 'axis', [1, 0])
                room.game.tick(.075)
                f = room.game.field
                if what == 'partner':
                    f.books[0].append(dict(f.books[0][0]))
                elif what == 'coins':
                    f.life.coins[0] += 100
                else:
                    f.flags['won'] = '1'
                    f.want_save = True
                    room.save()
                before = state(room)
                with patch.object(Field, 'stroll', lambda *a: 1/0), self.assertLogs(level='ERROR'):
                    self.send(room, 1, 'axis', [1, 0])
                self.assertEqual(before[:4], state(room)[:4])
                self.assertEqual(before[4], state(room)[4])

    async def test_a_shared_copy_is_never_older_than_a_payment(self):
        room, _, _ = await self.open()
        room.game.field.life.coins[:] = [500, 500]
        for _ in range(rewind.BUDGET+3):
            self.send(room, 0, 'sneak')

        def pay(field, i, value):
            field.life.coins[i] -= 100
        with patch.object(Field, 'interact', pay):
            self.send(room, 1, 'interact', 'inspect')
            self.send(room, 0, 'interact', 'inspect')
        with patch.object(Field, 'interact', pays_and_breaks), self.assertLogs(level='ERROR'):
            self.send(room, 0, 'interact', 'inspect')
        self.assertEqual([400, 400], room.game.field.life.coins)

    async def test_numbers_that_a_page_remembers_do_not_come_twice(self):
        room, _, _ = await self.open()
        room.rewind.take()

        def numbers(f):
            return [getattr(getattr(f, part) if part else f, name)
                    for part, names in rewind.SERIALS.items() for name in names]+f.bond_ticket
        f = room.game.field
        for part, names in rewind.SERIALS.items():
            for name in names:
                holder = getattr(f, part) if part else f
                setattr(holder, name, getattr(holder, name)+3)
        f.bond_ticket[1] += 2
        late = numbers(f)
        room.rewind.back()
        self.assertEqual(late, numbers(room.game.field))

    async def test_how_often_rooms_went_back_is_told_once_a_minute(self):
        rewind.COUNT.clear()
        room, _, _ = await self.open()
        with patch.object(Field, 'interact', pays_and_breaks), self.assertLogs(level='ERROR'):
            for _ in range(3):
                self.send(room, 0, 'interact', 'inspect')
        with self.assertLogs(level='WARNING') as logs:
            rewind.report()
        self.assertIn('3 actions, 0 steps', logs.output[0])
        with self.assertNoLogs():
            rewind.report()

    async def test_a_page_that_only_fails_loses_its_connection_and_never_the_game(self):
        room, _, seats = await self.open()
        before = state(room)
        with patch.object(Field, 'interact', pays_and_breaks), self.assertLogs(level='ERROR'):
            with self.assertRaises(KeyError):
                for _ in range(rewind.PATIENCE+1):
                    self.send(room, 0, 'interact', 'inspect')
        self.assertEqual(before, state(room))

    async def test_a_room_of_the_tests_shows_every_mistake(self):
        room = Room()
        room.clients = [Peer(), None]
        play(room, True)
        self.assertIsNone(room.rewind)
        with patch.object(Field, 'interact', pays_and_breaks), self.assertRaises(KeyError):
            self.send(room, 0, 'interact', 'inspect')

    async def test_the_servers_that_people_play_on_forgive(self):
        from server import make_app
        self.assertFalse(make_app()['forgiving'])
        self.assertTrue(make_app(forgiving=True)['forgiving'])
        for path, words in (('server/server.py', "app['forgiving'] = True"), ('server/worker.py', 'forgiving=True'),
                            ('../tools/macos/local_server.py', 'forgiving=True')):
            self.assertIn(words, (ROOT/path).read_text())

    async def test_many_actions_share_their_copies(self):
        room, _, _ = await self.open()
        with patch.object(rewind, 'Copy', wraps=rewind.Copy) as copies:
            for _ in range(40):
                self.send(room, 0, 'axis', [1, 0])
            self.assertLessEqual(copies.call_count, 1)
            for _ in range(200):
                self.send(room, 0, 'sneak')
            self.assertLessEqual(copies.call_count, rewind.BUDGET+1)

    async def test_the_copy_is_the_game(self):
        room, _, _ = await self.open()
        again = rewind.Copy(room.game).game()
        self.assertIs(again.players, again.field.players)
        for i in (0, 1):
            self.assertEqual(json.dumps(room.game.view(i), default=str), json.dumps(again.view(i), default=str))
        for _ in range(100):
            room.game.tick(.075)
            again.tick(.075)
        self.assertEqual(json.dumps(room.game.view(0), default=str), json.dumps(again.view(0), default=str))


class Steps(Rooms):
    def broken(self, when):
        """Breaks the step of a field at the moments when(field) says, after half a change."""
        real = Field.tick

        def tick(field, dt):
            if when(field):
                field.life.coins[0] += 100
                raise TypeError('broken step')
            return real(field, dt)
        return patch.object(Field, 'tick', tick)

    async def test_an_action_that_breaks_the_next_step_is_taken_back(self):
        room, peers, _ = await self.open()
        room.game.field.life.coins[:] = [50, 60]

        def poison(field, i, value):
            field.flags['poison'] = '1'
        with patch.object(Field, 'interact', poison), self.broken(lambda f: 'poison' in f.flags), \
                self.assertLogs(level='ERROR') as logs:
            self.send(room, 0, 'interact', 'inspect')
            self.assertTrue(await self.run_for(lambda: room.game.field.now > 1))
        self.assertIn(room, self.app['rooms'].values())
        self.assertNotIn('poison', room.game.field.flags)
        self.assertEqual([50, 60], room.game.field.life.coins)
        self.assertEqual([rewind.BACK]*2, [n[1] for n in room.game.field.notices])
        self.assertFalse(any(p.closed for p in peers))
        self.assertEqual(1, len(logs.output))

    async def test_the_same_moment_that_fails_again_goes_further_back_and_then_closes_unsaved(self):
        room, peers, _ = await self.open()
        guard, times = room.rewind, []
        for _ in range(4):
            guard.step()
            room.game.field.now += rewind.STEP
        put = guard.put
        guard.put = lambda copy: (times.append(copy.at), put(copy))
        with self.broken(lambda f: True), self.assertLogs(level='ERROR') as logs, patch.object(room, 'save') as save:
            self.assertTrue(await self.run_for(lambda: not self.app['rooms'] and all(p.closed for p in peers)))
            save.assert_not_called()
        self.assertEqual(2, len(times))
        self.assertGreater(times[0], times[1])
        self.assertTrue(all(p.closed for p in peers))
        self.assertTrue(any('closing the room' in line for line in logs.output))

    async def test_a_connection_that_closes_slowly_changes_nothing_any_more(self):
        """The room is gone from the table before its connections are closed."""
        _, _, healthy = await self.open()
        room, peers, seats = await self.open()
        code, key, may_close = peers[0].data['code'], peers[0].data['key'], asyncio.Event()

        async def close(**kwargs):
            await may_close.wait()
            peers[0].closed = True
        peers[0].close = close
        room.save()
        saved = room.path.read_bytes()
        room.game.field.life.coins[0] += 1000  # the broken state

        class Table(dict):
            def __delitem__(self, k):
                super().__delitem__(k)
                task.cancel()  # the main loop ends at the first moment it can after this
        self.app['rooms'] = Table(self.app['rooms'])
        room.rewind = None
        room.running = lambda: 1/0
        with self.assertLogs(level='ERROR'):
            task = asyncio.create_task(loop(self.app))
            await asyncio.gather(task, return_exceptions=True)
        await asyncio.sleep(0)
        self.assertEqual([False, True], [p.closed for p in peers])
        # The other rooms go on meanwhile.
        field = healthy[0].room.game.field
        then = field.now
        self.assertTrue(await self.run_for(lambda: field.now > then+.3))
        # The page still sends, comes back with a new connection, and the old one ends late.
        with self.assertRaises(ValueError):
            await seats[0].receive(json.dumps(dict(action='sneak', rev=room.game.revision_for(0))))
        back = await join(self.app, Peer(), dict(code=code, key=key), 'a')
        self.assertIsNot(room, back.room)
        coins = back.room.game.field.life.coins[0]
        leave(seats[0])
        leave(seats[0])
        self.assertEqual(saved, room.path.read_bytes())
        self.assertIs(back, back.room.clients[0])
        self.assertEqual(coins+1000, room.game.field.life.coins[0])
        may_close.set()
        while APART:
            await asyncio.gather(*APART)
        self.assertTrue(peers[0].closed)

    async def test_a_passed_failure_is_forgotten(self):
        room, _, _ = await self.open()
        failed = []

        def once(field):
            if field.now > .5 and not failed:
                failed.append(field.now)
                return True
        with self.broken(once), self.assertLogs(level='ERROR'):
            self.assertTrue(await self.run_for(lambda: failed and room.game.field.now > failed[0]+1.3))
        self.assertEqual(0, room.rewind.tries)

    async def test_other_rooms_go_on(self):
        room, _, _ = await self.open()
        other, _, _ = await self.open(solo=True)
        with self.broken(lambda f: f.players is room.game.players), self.assertLogs(level='ERROR'):
            self.assertTrue(await self.run_for(lambda: room not in self.app['rooms'].values()))
        self.assertIn(other, self.app['rooms'].values())
        self.assertGreater(other.game.field.now, 0)

    async def test_a_room_without_players_keeps_no_copies(self):
        room, _, seats = await self.open()
        self.assertIsNotNone(room.rewind.last)
        for seat in seats:
            leave(seat)
        self.assertIsNone(room.rewind.last)


class Battles(Rooms):
    async def fight(self):
        room, peers, _ = await self.open()
        f = room.game.field
        f.flags.update({'lake_first': '1'})
        f.begin_trial(0, NET, False)
        self.assertIsInstance(f.fights[0], Trial)
        return room, peers

    async def test_an_error_in_a_battle_leaves_the_battle_running(self):
        room, _ = await self.fight()
        match = room.game.field.fights[0].game
        with patch.object(Trial, 'act', lambda *a: 1/0), self.assertLogs(level='ERROR'):
            self.send(room, 0, 'use', 'x')
        self.assertIs(match, room.game.field.fights[0].game)
        self.assertFalse(match.closed)

    async def test_an_error_in_a_step_of_the_battle_is_noticed(self):
        room, _ = await self.fight()
        room.rewind.take()
        calls = []

        async def advance(field, i):
            calls.append(i)
            if len(calls) == 1:
                raise KeyError('reward')
        with patch.object(Field, 'advance', advance), self.assertLogs(level='ERROR') as logs:
            self.assertTrue(await self.run_for(lambda: len(calls) > 3))
        self.assertTrue(any('reward' in line for line in logs.output))
        self.assertIn(room, self.app['rooms'].values())

    async def test_a_prize_is_paid_once(self):
        """The error comes in the middle of the end of a battle, and the end happens again."""
        room, _ = await self.fight()
        f = room.game.field
        coins, match = list(f.life.coins), f.fights[0].game
        room.rewind.take()
        match.winner = 'A'
        real, calls = Field.finish, []

        def finish(field, i, outcome):
            real(field, i, outcome)
            calls.append(list(field.life.coins))
            if len(calls) == 1:
                raise KeyError('after the prize')
        with patch.object(Field, 'finish', finish), self.assertLogs(level='ERROR'):
            self.assertTrue(await self.run_for(lambda: len(calls) > 1))
        self.assertEqual(calls[0], calls[1])
        self.assertEqual(calls[1], list(room.game.field.life.coins))
        self.assertEqual([None, None], room.game.field.fights)
        self.assertGreaterEqual(calls[1][0], coins[0])

    async def test_a_battle_that_was_left_since_then_ends_as_cut_off(self):
        room, _ = await self.fight()
        room.rewind.take()
        old = room.game.field.fights[0].game
        old.close()
        room.game.field.fights = [None, None]
        self.assertTrue(room.rewind.back())
        self.assertIs(old, room.game.field.fights[0].game)
        self.assertEqual('error', old.winner)
        self.assertTrue(await self.run_for(lambda: room.game.field.fights == [None, None]))

    async def test_a_battle_that_began_since_then_stops(self):
        room, _, _ = await self.open()
        f = room.game.field
        room.rewind.take()
        f.flags.update({'lake_first': '1'})
        f.begin_trial(0, NET, False)
        match = f.fights[0].game
        self.assertTrue(room.rewind.back())
        self.assertTrue(match.closed)
        self.assertEqual([None, None], room.game.field.fights)

    async def test_a_friend_whose_joining_is_undone_does_not_hold_up_the_battle(self):
        from field.encounters import active_slots
        for known in (False, True):  # whether the engine has the second party already
            with self.subTest(known=known):
                room, _, _ = await self.open()
                f = room.game.field
                mon = next(iter(f.wild.values()))
                for p in f.players:
                    p.update(region=mon['region'], pos=list(mon['pos']))
                f.start(0, mon)
                match = f.fights[0].game
                match.meta.update(loaded=[True, True], mounted=[True, True], count=0)
                room.rewind.take()
                f.enter_wild(1, f.fights[0])
                self.assertEqual([True, False], match.meta['mounted'])
                self.assertTrue(active_slots(f, 1))
                match.joined = known
                self.assertTrue(room.rewind.back())
                self.assertIs(match, room.game.field.fights[0].game)
                self.assertIsNone(room.game.field.fights[1])
                self.assertIsNone(match.newcomer())
                self.assertEqual([True, True], match.meta['mounted'])
                self.assertEqual([False, known], match.assist)


class EveryEgg(EggCase):
    """An easter egg can be copied at every step, and the copy plays on to the same end."""

    def test_the_copy_of_a_scene_plays_on(self):
        # Those of the stories, whatever they are, and the one of the tests.
        for egg in (*EGGS, SAMPLE):
            if getattr(egg, 'turns_back', None):
                egg = dataclasses.replace(egg, turns_back=None)  # the story would not let it count yet
            for take in egg.takes:
                with self.subTest(egg=egg.id, take=take), patch.dict(eggs.TABLE, {egg.id: egg}), self.assertNoLogs(level='ERROR'):
                    self.setUpScene(egg, take)
                    steps, scene = len(egg.takes[take].steps), self.f.egg_scene
                    reached = 0
                    for _ in range(3000):
                        if not self.f.egg_scene:
                            break
                        scene = self.f.egg_scene
                        reached = max(reached, scene['next'])
                        self.room.game = rewind.Copy(self.room.game).game()
                        self.f = self.room.game.field
                        self.f.tick(.05)
                        json.dumps([self.f.view(i) for i in (0, 1)], default=str)
                    self.assertIsNone(self.f.egg_scene)
                    self.assertEqual(steps, reached)
                    self.assertTrue(self.f.egg_seen(egg.id, take))

    def setUpScene(self, egg, take):
        self.room.game = Room().game
        game = self.room.game
        game.open_picker()
        for i in (0, 1):
            game.choose(i, [0])
        self.f = f = game.field
        self.settle(f)
        if egg.z == BAY:  # it waits for the fire; before, the bay plays the scene of the arrival
            f.flags[MET] = '1'
        elif egg.z == WIND:  # with the story over, as arms_open asks; before, the mountain plays its first scene
            f.flags.update({'bridge': '1', STEP: 'done'})
        form = next(form for form, name in egg.who.items() if name == take)
        f.books[0][0].update(member(form, 8, egg.z), form=form)
        f.sync_lead(0)
        f.wild.clear()
        for i, p in enumerate(f.players):
            beside = [center(egg.at[0]+x, egg.at[1]+y) for x, y in ((0, 1), (1, 1), (-1, 1), (0, 2), (1, 0), (-1, 0), (0, -1))]
            p.update(region=egg.z, pos=[at for at in beside if clear(at, egg.z, ())][i], slot=0)
        self.calm(f, .1)
        # Somebody of a story who is only there at a certain point of it.
        real = f.location

        def location(key, z=None):
            spot = SPOTS[key]
            return real(key, z) or dict(spot, id=key, kind=spot.get('kind', 'story'), trainer=spot.get('trainer', 3))
        with patch.object(f, 'location', location):
            f.egg_begin(egg, take, 0, 0)
        vars(f).pop('location', None)
        self.assertTrue(f.egg_scene)


class Scenes(Rooms):
    async def test_an_error_in_a_talk_keeps_the_talk_open(self):
        room, _, _ = await self.open()
        f = room.game.field
        f.panel = [None, None]
        f.start_tide_story()
        f.tick(.05)
        panel = f.panel[0]
        self.assertTrue(panel)
        with patch.object(Field, 'resolve', pays_and_breaks), patch.object(Field, 'dialogue_act', pays_and_breaks), \
                self.assertLogs(level='ERROR'):
            self.send(room, 0, 'dismiss', panel[1])
        self.assertEqual(panel, room.game.field.panel[0])
        self.assertNotIn('half', room.game.field.flags)


if __name__ == '__main__':
    unittest.main()
