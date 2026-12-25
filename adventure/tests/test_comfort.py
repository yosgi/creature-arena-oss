"""Convenience: always run, saving at once at key moments, and the run setting in saves."""
import gzip
import json
import math
import tempfile
import unittest
from pathlib import Path

from field.movement import OUTDOOR_COMPANION_GAP, SNEAK_SPEED, WALK, walk_speed
from field.wild import Field
from pages import broadcast
from rooms import saves
from rooms.room import Room
from world.regions import GATES, HOME, TOWN, center


def field_room(folder):
    r = Room()
    r.path = Path(folder)/'save.gz'
    r.tokens = ['Alice', 'Bob']
    g = r.game
    for i in (0, 1):
        g.act(i, dict(rev=g.revision, action='ok', value=dict(name='小'+str(i), look=i)))
    for i in (0, 1):
        g.choose(i, [i])
    return r


class RunSpeed(unittest.TestCase):
    def test_rules(self):
        self.assertEqual(walk_speed(False), WALK)
        self.assertEqual(walk_speed(False, run=True), WALK*1.25)
        self.assertEqual(walk_speed(False, bread=True), WALK*1.5)
        # Running and bread do not add up; the larger one counts.
        self.assertEqual(walk_speed(False, run=True, bread=True), WALK*1.5)
        # Sneaking wins.
        for run in (False, True):
            for bread in (False, True):
                self.assertEqual(walk_speed(True, run, bread), SNEAK_SPEED)

    def setUp(self):
        self.f = Field([dict(partner=0), dict(partner=1)], False, seed=3)
        self.f.players[1]['region'] = TOWN

    def walked(self, value=(1, 0)):
        f, p = self.f, self.f.players[0]
        p['pos'] = list(center(*[c//24 for c in HOME]))
        start = p['pos'][0]
        f.act(0, 'axis', list(value))
        f.tick(.1)
        return p['pos'][0]-start

    def test_toggle_and_set(self):
        f, p = self.f, self.f.players[0]
        self.assertFalse(p['run'])
        f.act(0, 'run', None)
        self.assertTrue(p['run'])
        f.act(0, 'run', None)
        self.assertFalse(p['run'])
        f.act(0, 'run', True)
        f.act(0, 'run', True)
        self.assertTrue(p['run'])
        f.act(0, 'run', False)
        self.assertFalse(p['run'])
        # Only one's own setting changes.
        f.act(1, 'run', True)
        self.assertFalse(p['run'])
        self.assertTrue(f.players[1]['run'])

    def test_tick_uses_speed(self):
        f, p = self.f, self.f.players[0]
        walk = self.walked()
        self.assertAlmostEqual(walk, WALK*.1, places=3)
        f.act(0, 'run', True)
        self.assertAlmostEqual(self.walked(), WALK*1.25*.1, places=3)
        f.life.sprint[0] = f.now+60
        self.assertAlmostEqual(self.walked(), WALK*1.5*.1, places=3)
        f.act(0, 'sneak', None)
        self.assertAlmostEqual(self.walked(), SNEAK_SPEED*.1, places=3)

    def test_touch_dash(self):
        f = self.f
        self.assertAlmostEqual(self.walked((1, 0, 1)), WALK*1.25*.1, places=3)
        self.assertTrue(f.dash[0])
        # Letting go of the stick ends the run.
        self.assertAlmostEqual(self.walked((1, 0)), WALK*.1, places=3)
        self.assertFalse(f.dash[0])
        f.act(0, 'axis', [1, 0, 1])
        f.stop(0)
        self.assertFalse(f.dash[0])
        # Invalid input does nothing.
        f.act(0, 'axis', [1, 0, 2])
        f.act(0, 'axis', [1, 0, 1, 1])
        f.act(0, 'axis', [1, 0, 'x'])
        self.assertIsNone(f.axis[0])

    def test_path_respects_run(self):
        f, p = self.f, self.f.players[0]
        f.act(0, 'run', True)
        p['pos'] = list(center(*[c//24 for c in HOME]))
        x, y = p['pos']
        f.paths[0] = [[x+500, y]]
        f.tick(.1)
        self.assertAlmostEqual(math.dist(p['pos'], [x, y]), WALK*1.25*.1, places=3)

    def test_solo_companion_follows_run(self):
        f = Field([dict(partner=0), dict(partner=1)], True, seed=3)
        f.act(0, 'run', True)
        a, b = f.players
        b['region'] = a['region']
        x, y = a['pos']
        b['pos'] = [x-200, y]
        f.brain = 0
        before = list(b['pos'])
        f.tick(.1)
        moved = math.dist(before, b['pos'])
        self.assertAlmostEqual(moved, WALK*1.25*.1, places=2)

    def test_solo_companion_stops_before_reaching_player(self):
        f = Field([dict(partner=0), dict(partner=1)], True, seed=3)
        leader, follower = f.players
        x, y = leader['pos']
        follower['pos'] = [x-160, y]
        for _ in range(45):
            f.tick(.075)
        distance = math.dist(leader['pos'], follower['pos'])
        self.assertGreaterEqual(distance, OUTDOOR_COMPANION_GAP-WALK*.075)
        self.assertLessEqual(distance, OUTDOOR_COMPANION_GAP)
        self.assertFalse(follower['moving'])


class ImmediateSave(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.r = field_room(self.tmp.name)
        self.t = 100.0
        self.r.clock = lambda: self.t
        self.f = self.r.game.field
        # The first check only notes the state and makes a regular save.
        self.assertTrue(self.r.autosave())
        self.ticks = self.r.save_tick

    def tearDown(self):
        self.tmp.cleanup()

    def test_periodic_save_is_quiet(self):
        self.t += 3
        self.assertFalse(self.r.autosave())
        self.t += 5
        self.assertTrue(self.r.autosave())
        # A regular save does not flash the icon.
        self.assertEqual(self.r.save_tick, self.ticks)

    def test_hook_saves_soon_and_throttles(self):
        r, f = self.r, self.f
        self.t += .4
        f.want_save = True
        self.assertFalse(r.autosave())
        self.t += .5
        self.assertFalse(r.autosave())
        self.assertTrue(f.want_save)
        self.t += .1
        self.assertTrue(r.autosave())
        self.assertFalse(f.want_save)
        self.assertEqual(r.save_tick, self.ticks+1)
        # Two key moments in a row: the second waits until a full second has passed.
        f.want_save = True
        self.t += .3
        self.assertFalse(r.autosave())
        self.t += .7
        self.assertTrue(r.autosave())
        self.assertEqual(r.save_tick, self.ticks+2)

    def test_catch_triggers_save(self):
        from battle.encounter import member
        self.t += 2
        self.f.books[0].append(member('pichu', 3, TOWN))
        self.assertTrue(self.r.autosave())
        self.assertEqual(self.r.save_tick, self.ticks+1)
        data = json.loads(gzip.decompress(self.r.path.read_bytes()))
        self.assertEqual(len(data['data']['books'][0]), len(self.f.books[0]))

    def test_door_triggers_save(self):
        f = self.f
        gate = next(g for g in GATES[TOWN] if g['kind'] == 'door')
        f.panel[:] = [None, None]
        f.players[1]['pos'] = list(f.players[0]['pos'])
        self.t += 2
        f.cross(0, gate)
        self.assertTrue(self.r.autosave())
        self.assertEqual(self.r.save_tick, self.ticks+1)
        # Returning to the same place counts as well.
        self.t += 2
        back = next(g for g in GATES[gate['to']] if g['to'] == TOWN)
        f.cross(0, back)
        self.assertTrue(self.r.autosave())
        self.assertEqual(self.r.save_tick, self.ticks+2)

    def test_no_change_no_noted_save(self):
        for _ in range(5):
            self.t += 1
            self.r.autosave()
        self.assertEqual(self.r.save_tick, self.ticks)

    def test_broadcast_carries_tick(self):
        view_keys = []

        class Client:
            closed = False
            channel = None

            async def send_json(self, obj):
                view_keys.append(obj)
        import asyncio
        self.r.clients = [Client(), None]
        asyncio.run(broadcast(self.r))
        self.assertEqual(view_keys[0]['saveTick'], self.r.save_tick)
        self.assertTrue(view_keys[0]['saved'])

    def test_failed_save_does_not_count(self):
        self.r.path = Path(self.tmp.name)/'missing'/'deep'/'x.gz'
        self.r.path.parent.parent.write_text('not a dir')
        self.t += 2
        self.f.want_save = True
        with self.assertLogs(level='ERROR'):
            self.assertTrue(self.r.autosave())
        self.assertTrue(self.r.save_error)
        self.assertEqual(self.r.save_tick, self.ticks)
        self.assertFalse(self.f.want_save)


class RunSetting(unittest.TestCase):
    def test_save_and_restore(self):
        # "Always run" was removed: it is off after loading even if it was on in the save.
        with tempfile.TemporaryDirectory() as folder:
            r = field_room(folder)
            r.game.field.act(0, 'run', True)
            r.save()
            restored = Room()
            restored.path = r.path
            self.assertTrue(saves.restore(restored, 'Alice'))
            ps = restored.game.field.players
            self.assertEqual([False, False], [p['run'] for p in ps])
            self.assertFalse(restored.game.view(0)['players'][0]['run'])

    def test_old_save_without_run(self):
        with tempfile.TemporaryDirectory() as folder:
            r = field_room(folder)
            r.save()
            data = json.loads(gzip.decompress(r.path.read_bytes()))
            for p in data['players']:
                del p['run']
            r.path.write_bytes(gzip.compress(json.dumps(data).encode()))
            restored = Room()
            restored.path = r.path
            self.assertTrue(saves.restore(restored, 'Alice'))
            f = restored.game.field
            self.assertEqual([p['run'] for p in f.players], [False, False])
            for p in f.players:
                p['moving'] = True
            for _ in range(3):
                f.tick(.075)


if __name__ == '__main__':
    unittest.main()
