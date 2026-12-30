"""The seven floors of Sprout Biotech: lift, stairs, and the two things that take two people."""
import unittest
from collections import deque

from stories import maple_town as mt, sprout
from test_maple_town import Town
from world.places import SPOTS
from world.regions import GATES, MAPS, OUTDOORS, cell, center, clear, neighbours


def walk(start, z):
    seen, todo = {start}, deque([start])
    while todo:
        for n in neighbours(*todo.popleft()):
            if n not in seen and clear(center(*n), z):
                seen.add(n)
                todo.append(n)
    return seen


class Tower(Town):
    def test_stairs_join_every_floor_with_the_next(self):
        f = self.f
        f.players[0].update(region=mt.LOBBY, pos=center(5, 12))
        for z, above in zip(mt.FLOORS, mt.FLOORS[1:]):
            up = next(g for g in GATES[z] if g['to'] == above)
            f.cross(0, up)
            self.assertEqual(above, f.players[0]['region'])
            self.assertTrue(clear(f.players[0]['pos'], above))
        for z, below in zip(mt.FLOORS[::-1], mt.FLOORS[-2::-1]):
            f.cross(0, GATES[z][0])
            self.assertEqual(below, f.players[0]['region'])
            self.assertTrue(clear(f.players[0]['pos'], below))
        self.assertTrue(all(z >= OUTDOORS for z in mt.FLOORS))

    def test_the_stairs_count_as_a_tour_too(self):
        f = self.f
        f.players[0].update(region=mt.LOBBY, pos=center(5, 12))
        f.cross(0, next(g for g in GATES[mt.LOBBY] if g['to'] == mt.FLOORS[1]))
        self.assertTrue(f.town_flag('maple_tour', 0))

    def test_every_house_of_the_town_keeps_the_parcel(self):
        self.assertEqual({g['to'] for g in GATES[mt.TOWN] if g['to'] >= OUTDOORS}, mt.TOWN_HOUSES)
        self.assertTrue(mt.TOWN_HOUSES)

    def test_everything_on_a_floor_can_be_reached_from_stairs_and_lift(self):
        for n, z in enumerate(mt.FLOORS):
            free = walk((3, 4), z)
            wanted = [(g['x'], g['y']) for g in GATES[z]]
            wanted += [(s['x'], s['y']) for s in SPOTS.values() if s['z'] == z]
            x, y = MAPS[z]['inspect']
            self.assertFalse([q for q in [*wanted, (x, y+1)] if q not in free], mt.FLOOR_NAMES[n])

    def test_lift_names_every_other_floor(self):
        for here, key in enumerate(mt.LIFTS):
            self.go(0, key)
            names = [b[1] for b in self.f.actions(0)['buttons']]
            self.assertEqual([n for n in mt.FLOOR_NAMES[::-1] if n != mt.FLOOR_NAMES[here]],
                             names[:-1])
            self.assertEqual('地下一层 · 停车场', names[-1])

    def stand(self, i, key):
        self.f.players[i].update(region=SPOTS[key]['z'], moving=False,
                                 pos=center(SPOTS[key]['x'], SPOTS[key]['y']))

    def test_mirror_needs_both(self):
        f = self.f
        f.players[1].update(region=sprout.SHOWROOM, pos=center(6, 10))
        f.pressed_at = [f.now]*2
        self.stand(0, sprout.PADS[0])
        self.run_for(3)
        self.assertIsNone(f.sprout_show)
        self.stand(1, sprout.PADS[1])
        self.run_for(2)
        self.assertEqual([p['lead'] for p in f.players], f.sprout_show[1])
        self.assertEqual([0, 1], f.trip_view(0)['sprout']['pads'])
        self.assertTrue(f.bond_watching(), 'nobody chats while the mirror is on')
        f.sprout_show = None
        for i in (0, 1):
            f.players[i]['pos'] = center(6+i, 10)
        self.assertFalse(f.bond_watching())

    def test_whoever_stands_on_a_footprint_is_not_asked_to_step_on_it(self):
        f, pad = self.f, sprout.PADS[0]
        f.players[1].update(region=sprout.SHOWROOM, pos=center(6, 10))
        here = lambda i: {s['id'] for s in f.trip_view(i)['spots']} & {*sprout.PADS}
        self.stand(0, sprout.PADS[0])
        self.assertEqual({sprout.PADS[1]}, here(0))
        self.assertEqual({*sprout.PADS}, here(1))
        f.notices[0] = None
        f.act(0, 'site', pad)  # pressed just before the button went
        self.assertIsNone(f.notices[0])
        f.players[0]['pos'][1] += sprout.ON_PAD+1
        self.assertEqual({*sprout.PADS}, here(0))

    def test_one_reads_and_the_other_turns_the_dial(self):
        f = self.f
        bags = [dict(b) for b in f.life.bags]
        f.players[0].update(region=sprout.ARCHIVE, pos=center(9, 9))
        self.go(1, sprout.BOX)
        self.assertIn('值班册', f.actions(1)['text'])
        f.act(1, 'resolve', [f.actions(1)['ticket'], 'sign0'])
        self.go(0, sprout.LEDGER)
        code = list(f.sprout_code)
        self.assertEqual(4, len(code))
        # A wrong sign starts over.
        f.act(1, 'resolve', [f.actions(1)['ticket'], 'sign%d' % code[0]])
        self.assertEqual(1, len(f.sprout_dial))
        f.act(1, 'resolve', [f.actions(1)['ticket'], 'sign%d' % ((code[1]+1) % 4)])
        self.assertEqual([], f.sprout_dial)
        # Letting go of the page closes it.
        f.players[0]['pos'][0] += 40
        self.run_for(.1)
        self.assertEqual([], f.sprout_code)
        self.go(0, sprout.LEDGER)
        for n in list(f.sprout_code):
            f.act(1, 'resolve', [f.actions(1)['ticket'], 'sign%d' % n])
        self.assertIn(sprout.BOX, f.flags)
        self.assertEqual(['看看信'], [s['verb'] for s in f.trip_view(1)['spots'] if s['id'] == sprout.BOX])
        for i in (0, 1):
            self.assertEqual(sprout.LETTER, f.actions(i)['id'])
            self.assertEqual(bags[i].get('tonic', 0)+1, f.life.bags[i]['tonic'])
            f.act(i, 'dismiss', None)
        # Later the cabinet only shows the letters.
        self.go(0, sprout.BOX)
        self.assertEqual(sprout.LETTER, f.actions(0)['id'])
        self.assertEqual(bags[0].get('tonic', 0)+1, f.life.bags[0]['tonic'])

    def test_a_friend_asleep_or_away_is_replaced_by_the_own_partner(self):
        f = self.f
        for away in ('offline', 'asleep', 'elsewhere'):
            with self.subTest(away):
                f.flags.pop(sprout.BOX, None)
                f.panel = [None, None]
                self.stand(1, sprout.PADS[1] if away != 'elsewhere' else sprout.LEDGER)
                f.players[1]['pos'] = center(6, 10) if away != 'elsewhere' else f.players[1]['pos']
                f.offline[1] = away == 'offline'
                self.stand(0, sprout.PADS[0])
                f.sprout_show = None
                f.pressed_at = [f.now, f.now-(500 if away == 'asleep' else 0)]
                self.until(lambda: f.sprout_show, 6)
                self.assertEqual([[0, *center(13, 6), 4, 0]], f.trip_view(0)['sprout']['paws'])
                self.assertEqual(f.players[0]['lead'], f.sprout_show[1][0])
                f.players[1].update(region=sprout.ARCHIVE if away != 'elsewhere' else mt.TOWN, pos=center(6, 10))
                f.pressed_at = [f.now, f.now-(500 if away == 'asleep' else 0)]
                self.go(0, sprout.BOX)
                self.assertEqual([], f.sprout_code, 'the partner is on its way')
                self.until(lambda: f.sprout_code, 6)
                self.assertEqual([[0, *center(9, 7), 4, 0]], f.trip_view(0)['sprout']['paws'])
                self.run_for(3)
                self.assertEqual(4, len(f.sprout_code), 'and stays there')
                for n in list(f.sprout_code):
                    f.act(0, 'resolve', [f.actions(0)['ticket'], 'sign%d' % n])
                self.assertIn('小圆', str(f.actions(0)['text']))
                self.run_for(.1)
                self.assertEqual([], f.trip_view(0)['sprout']['paws'])


class Alone(Town):
    solo = True

    def test_mirror_still_works_after_the_cabinet(self):
        f = self.f
        f.flags[sprout.BOX] = '1'
        f.players[0].update(region=sprout.SHOWROOM, pos=center(9, 6), moving=False)
        f.players[1].update(region=sprout.SHOWROOM, pos=center(10, 7), moving=False)
        self.until(lambda: f.sprout_show, 12)

    def test_companion_takes_the_other_part(self):
        f = self.f
        f.players[0].update(region=sprout.SHOWROOM, pos=center(9, 6), moving=False)
        f.players[1].update(region=sprout.SHOWROOM, pos=center(10, 7), moving=False)
        self.until(lambda: f.sprout_show, 12)
        f.players[0]['pos'] = center(5, 10)
        self.until(lambda: not f.sprout_errand, 2)
        f.players[1].update(region=sprout.ARCHIVE, pos=center(14, 7))
        self.go(0, sprout.BOX)
        self.until(lambda: f.sprout_code, 12)
        self.assertEqual(center(9, 7), f.players[1]['pos'])
        for n in list(f.sprout_code):
            f.act(0, 'resolve', [f.actions(0)['ticket'], 'sign%d' % n])
        self.assertIn(sprout.BOX, f.flags)
        self.assertTrue(cell(f.players[1]['pos']))


if __name__ == '__main__':
    unittest.main()
