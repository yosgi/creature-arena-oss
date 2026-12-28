"""The ground and the size of a boss are only pictures (battle/scenery.py)."""
import asyncio
import copy
import json
import unittest

from battle import scenery
from battle.bridge import Match
from field.wild import Field
from world.places import SPOTS
from world.regions import OUTDOORS, REGION_IDS, Z, center

RENDERED = {'neutral', 'grass', 'water', 'electric', 'sand', 'ice', 'lava'}


class Pipe:
    def __init__(self):
        self.lines = []

    def write(self, line):
        self.lines.append(line)

    async def drain(self):
        pass


class Engine:
    """Answers with fixed packets and remembers what it was told."""
    returncode = 0

    def __init__(self, replies):
        self.stdin, self.replies = Pipe(), [b'@battle'+json.dumps(r).encode() for r in replies]
        self.stdout = self

    async def readline(self):
        return self.replies.pop(0)

    async def wait(self):
        return 0


def packet(terrain):
    units = {side+'0': dict(creature_id='magikarp', side=side, visual_scale=1.55, radius=20, hp=99) for side in ('a1', 'b1')}
    return dict(state=dict(terrain=terrain, terrain_time_left=0, units=units), events=[])


class Scenery(unittest.TestCase):
    def fight(self, look):
        replies = [dict(packets=[packet(t), packet(t)], winner=w) for t, w in (('neutral', ''), ('water', ''), ('neutral', ''), ('neutral', 'A'))]
        match = Match([['magikarp']], True, opponents=[], gates=[])
        match.process, match.look, seen = Engine(replies), look, []
        told = match.process.stdin.lines

        async def run():
            for _ in replies:
                match.take(await match.ask(.075))
                seen.append(copy.deepcopy(match.frames))
        asyncio.run(run())
        return told, seen, match.winner

    def test_the_battle_is_the_same_to_the_last_hit(self):
        plain, drawn = self.fight(None), self.fight(dict(ground='sand', boss='magikarp', size=1.8))
        self.assertEqual(plain[0], drawn[0], 'the engine hears nothing of it')
        self.assertEqual(plain[2], drawn[2])
        for a, b in zip(plain[1], drawn[1]):
            for old, new in zip(a, b):
                units = new['state']['units']
                self.assertAlmostEqual(1.55*1.8, units['b10']['visual_scale'])
                self.assertEqual(1.55, units['a10']['visual_scale'], 'only the boss, not the same partner of a trainer')
                units['b10']['visual_scale'] = 1.55
                old['id'] = new['id']
                # A ground that a move has made stays, and afterwards the one of the place is back.
                self.assertEqual('water' if old['state']['terrain'] == 'water' else 'sand', new['state']['terrain'])
                new['state']['terrain'] = old['state']['terrain']
                self.assertEqual(old, new)

    def test_a_flood_is_seen_where_there_is_water_already(self):
        """The second stage of a boss that stands in the water: the tide draws back, then comes in."""
        def grounds(rows, ground):
            match = Match([['magikarp']], True, opponents=[], gates=[])
            match.process, match.look = Engine([]), dict(ground=ground, boss=None, size=1)
            out = []
            for terrain, phase in rows:
                match.take(dict(packets=[packet(terrain), packet(terrain)], winner='', phase=phase))
                pair = [f['state']['terrain'] for f in match.frames]
                self.assertEqual(pair[0], pair[1])
                out.append(pair[0])
            return out
        rows = [('neutral', False)]*3+[('water', True)]*40+[('neutral', True)]*3
        n = scenery.EBB
        self.assertEqual(['water']*3+['sand']*n+['water']*(40-n)+['water']*3, grounds(rows, 'water'))
        self.assertEqual(['grass']*3+['water']*40+['grass']*3, grounds(rows, 'grass'), 'seen anyway')
        self.assertEqual(['water']*9, grounds([('water', False)]*9, 'water'), 'a move of a partner')
        self.assertGreater(n*.075, .55, 'the ground of the engine takes so long to change')

    def test_every_place_has_a_ground_that_can_be_drawn(self):
        self.assertLessEqual(set(scenery.GROUND), set(REGION_IDS))
        self.assertLessEqual({*scenery.GROUND.values(), *scenery.AT.values()}, RENDERED)
        self.assertLessEqual(set(scenery.AT), set(SPOTS))
        self.assertEqual('neutral', scenery.ground(OUTDOORS))

    def test_a_battle_knows_where_it_is(self):
        f = Field([dict(partner=0, name='a'), dict(partner=1, name='b')], False, seed=1)
        bay = SPOTS['bay']
        for p in f.players:
            p.update(region=bay['z'], pos=center(bay['x'], bay['y']))
        f.begin_trial(0, 'bay', True)
        look = f.fights[0].game.look
        self.assertEqual(('water', 'magikarp', scenery.SIZE['gyarados']), (look['ground'], look['boss'], look['size']))
        self.assertNotIn('look', f.fights[0].game.spec)
        self.assertEqual('sand', scenery.of(Z('shipwreck_bay'))['ground'])


if __name__ == '__main__':
    unittest.main()
