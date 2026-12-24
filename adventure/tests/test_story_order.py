"""The story after the lake opens in one fixed order, for roads and for every other way to travel."""
import unittest
from unittest import mock

from activities.life import PASSAGES
from field.wild import Field
from stories.bay_data import BOX, GYARADOS, HOLD, PHOTO
from stories.fog import END as FOG_END
from stories.lake import FIRST, LAPRAS, NET
from stories.north_data import MACHAMP
from stories.ranch import FRAUD
from stories.school import END as SCHOOL_END
from stories.story_order import STAGES
from stories.valley import FOX
from world.places import TRACKS
from world.regions import GATES, OUTDOORS, TOWN, Z, center

HOME = {TOWN, *map(Z, ('windmill_meadow', 'ranch'))}
# What finishes each part, in the order of the story.
PARTS = [{FRAUD: '1', FIRST: '1'}, {NET: '1'},
         {'fog_started': '1', FOG_END: 'straight'}, {GYARADOS: '1', PHOTO: '1'},
         {FOX: '散去幻境'}, {SCHOOL_END: 'stay'}, {MACHAMP: '1'}]
LAST = {TOWN, *map(Z, ('maple_wood', 'maple_bridge'))}


def game(parts=0, solo=False):
    f = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], solo, seed=5)
    f.tide_story.update(active=True, met=True, heard=True, accepted=True, choice=['keep', 'keep'],
                        opening=[True, True], departure=[True, True])
    for row in f.seen:
        row.update(tide='胜利', wind='胜利')
    f.flags['road'] = '1'
    for part in PARTS[:parts]:
        f.flags.update(part)
    return f


def stand(f, z):
    for p in f.players:
        p.update(region=z, pos=center(32, 24))


def reachable(f):
    """Zones one can walk to from Tide town without having been anywhere yet."""
    shown, todo, got = f.story_regions(), [TOWN], {TOWN}
    while todo:
        z = todo.pop()
        ways = [g['to'] for g in GATES[z] if g['kind'] == 'gate' and f.gate_open(z, g['to'], shown)]
        for to in ways:
            if to not in got:
                got.add(to)
                todo.append(to)
    return got


class StoryOrder(unittest.TestCase):
    def test_each_part_opens_exactly_its_zones_and_they_can_be_walked_to(self):
        want = set(HOME)
        self.assertEqual(len(PARTS), len(STAGES))
        for n in range(len(STAGES)+1):
            if n:
                want |= STAGES[n-1].zones
            for solo in (False, True):
                f = game(n, solo)
                self.assertEqual(want, f.story_regions(), n)
                self.assertEqual(want, reachable(f), n)
        self.assertEqual(set(range(OUTDOORS))-f.roadworks, want)

    def test_a_later_part_alone_opens_nothing(self):
        for n in range(1, len(PARTS)):
            f = game()
            f.flags.update(PARTS[n])
            self.assertEqual(HOME, f.story_regions(), n)

    def test_the_bay_is_not_over_without_the_old_photo(self):
        f = game(3)
        f.flags[GYARADOS] = '1'
        self.assertNotIn(Z('red_rock_valley'), f.story_regions())
        stand(f, Z('shipwreck_bay'))
        goal = f.view(0)['goal']
        self.assertEqual((BOX, HOLD), (goal['id'], goal['z']))
        self.assertIn(goal['via'], f.view(0)['openGates'])
        f.flags[PHOTO] = '1'
        self.assertIn(Z('red_rock_valley'), f.story_regions())
        self.assertNotEqual(BOX, f.goal(0)['id'])

    def test_no_shortcut_boat_signpost_or_flight_goes_ahead(self):
        for n in range(len(STAGES)):
            f = game(n)
            closed = set(range(OUTDOORS))-f.story_regions()
            for z in f.story_regions():
                stand(f, z)
                for seat in (0, 1):
                    f.signs[seat] = set(range(OUTDOORS))
                for to in closed:
                    self.assertIsNotNone(f.warp_refusal(0, to))
                    with mock.patch('field.signs.equipped', return_value=True):
                        self.assertIsNotNone(f.warp_refusal(0, to, flying=True))
                for k, (key, _, a, b) in enumerate(TRACKS):
                    if z in (a, b) and (b if z == a else a) in closed:
                        with mock.patch.object(f, 'open_track', return_value=True):
                            f.travel_track(0, k)
                        self.assertEqual(z, f.players[0]['region'], key)
                f.life.found = set(range(len(PASSAGES)))
                for _, a, b, _ in PASSAGES:
                    if a[0] == z and b[0] in closed or b[0] == z and a[0] in closed:
                        f.life.passage(f, 0, a if a[0] == z else b)
                        self.assertEqual(z, f.players[0]['region'])

    def test_the_goal_is_always_open_and_can_be_walked_to(self):
        for n in range(len(STAGES)+1):
            f = game(n)
            goal = f.view(0)['goal']
            self.assertIsNotNone(goal, n)
            z = f.players[0]['region']
            if goal['z'] != z:
                self.assertIn(goal.get('via'), f.view(0)['openGates'], n)

    def test_an_unfinished_ranch_or_lake_is_pointed_at_from_afar(self):
        for solo in (False, True):
            f = game(1, solo)
            self.assertEqual(NET, f.view(0)['goal']['id'])
            del f.flags[FRAUD]
            self.assertEqual(FRAUD, f.view(0)['goal']['id'])

    def test_the_ranch_gym_belongs_to_the_main_story(self):
        lake = Z('starfall_lake')
        for solo in (False, True):
            f = game(1, solo)
            del f.seen[0]['wind'], f.seen[1]['wind']
            self.assertNotIn(lake, f.story_regions())
            for z in (TOWN, Z('ranch')):
                stand(f, z)
                goal = f.view(0)['goal']
                self.assertEqual('wind', goal['id'])
                self.assertIn(goal['via'], f.view(0)['openGates'])
            f.seen[1]['wind'] = '胜利'
            self.assertEqual(not solo, lake in f.story_regions(), 'one badge in the team is enough')
            f.seen[0]['wind'] = '胜利'
            self.assertIn(lake, f.story_regions())

    def test_following_the_signpost_leads_through_the_whole_story(self):
        for solo in (False, True):
            f = game(0, solo)
            for row in f.seen:
                del row['wind']
            f.tick_order()
            done, told = [], []
            f.big_all = lambda text, who='旁白': told.append(str(text))
            parts = iter([{FRAUD: '1'}, 'wind', {FIRST: 'met'}, {NET: 'free'}, {LAPRAS: 'joined'},
                          PARTS[2], {GYARADOS: '1'}, {PHOTO: '1'}, *PARTS[4:]])
            for _ in range(80):
                goal = f.view(0)['goal']
                self.assertIsNotNone(goal, done)
                z = f.players[0]['region']
                if goal['id'] == 'maple':
                    break
                if goal['z'] == z:
                    part = next(parts, None)
                    self.assertIsNotNone(part, (done, goal))
                    done.append(goal['id'])
                    if part == 'wind':
                        self.assertEqual('wind', goal['id'])
                        f.seen[0]['wind'] = '胜利'
                    else:
                        f.flags.update(part)
                    f.panel, f.words, f.listen = [None, None], [[], []], [None, None]
                    f.tick_order()
                    if z >= OUTDOORS:  # step outside again
                        home = GATES[z][0]
                        for p in f.players:
                            p.update(region=home['to'], pos=center(*home['landing']))
                    continue
                gate = GATES[z][goal['via']]
                f.now += 9
                f.panel = [None, None]
                for p in f.players:
                    p.update(region=z, pos=center(gate['x'], gate['y']))
                f.cross(0, gate)
                self.assertEqual(gate['to'], f.players[0]['region'], done)
            else:
                self.fail(done)
            self.assertEqual([], list(parts), done)
            self.assertEqual([stage.news for stage in STAGES], told)

    def test_old_saves_keep_the_places_they_have_been_to(self):
        f = game(2)
        f.visited[1].append(Z('maple_wood'))
        for z in LAST | {Z('north_wind'), Z('shipwreck_bay')}:
            self.assertIn(z, f.story_regions())
        self.assertTrue(LAST <= reachable(f))
        # The journal still asks for the part that was skipped.
        self.assertEqual('fog_enter', f.goal(0)['id'])

    def test_an_old_save_that_skipped_the_ranch_gym_goes_on(self):
        f = game(2)
        del f.seen[0]['wind'], f.seen[1]['wind']
        f.visited[0].append(Z('starfall_lake'))
        self.assertIn(Z('fog_woods'), f.story_regions())
        self.assertIsNotNone(f.view(0)['goal'])

    def test_each_opening_is_told_once_and_waits_for_a_quiet_moment(self):
        f = game(2)
        stand(f, Z('fog_woods'))
        told = []
        f.big_all = lambda text, who='旁白': told.append(str(text))
        f.tick_order()
        self.assertEqual([], told, 'a loaded game says nothing')
        f.flags.update(PARTS[2])
        f.panel[0] = ('fog_ending', 1)
        f.tick_order()
        self.assertEqual([], told)
        f.panel[0] = None
        f.offline = [True, True]
        f.tick_order()
        self.assertEqual([], told)
        f.offline = [False, False]
        f.tick_order()
        f.tick_order()
        self.assertEqual([STAGES[2].news], told)


if __name__ == '__main__':
    unittest.main()
